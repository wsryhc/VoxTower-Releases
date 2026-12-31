package main

import (
	"archive/zip"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"time"
)

const snapshotManifest = "VoxTower-backup-v1.json"

var blobPath = regexp.MustCompile(`^files/[a-zA-Z0-9_-]{32}\.blob$`)

func snapshotName(name string) bool {
	switch name {
	case "channels.json", "admin.key", "password.txt", "traffic.json", "security.json", "coordinator.json":
		return true
	}
	return blobPath.MatchString(name)
}

func backupStation(dir, dest string) (err error) {
	if dir == "" || dest == "" {
		return errors.New("specify -station-dir and -backup")
	}
	folder := filepath.Join(dir, "files")
	if info, err := os.Lstat(folder); err != nil || !info.IsDir() {
		return errors.New("invalid station files directory")
	}
	entries, err := os.ReadDir(folder)
	if err != nil {
		return err
	}
	names := []string{"channels.json", "admin.key", "password.txt"}
	for _, name := range []string{"coordinator.json", "security.json", "traffic.json"} {
		if _, e := os.Lstat(filepath.Join(dir, name)); !os.IsNotExist(e) {
			names = append(names, name)
		}
	}
	for _, entry := range entries {
		if name := "files/" + entry.Name(); blobPath.MatchString(name) {
			names = append(names, name)
		}
	}
	out, err := os.OpenFile(dest, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	defer func() {
		out.Close()
		if err != nil {
			os.Remove(dest)
		}
	}()
	root, e := os.OpenRoot(dir)
	if e != nil {
		return e
	}
	defer root.Close()
	// Keep credentials and station settings from the same generation while a live
	// server is running. These files are replaced atomically by the station.
	stable := map[string]os.FileInfo{}
	for _, name := range []string{"password.txt", "admin.key", "channels.json", "coordinator.json"} {
		info, e := root.Lstat(name)
		if name == "coordinator.json" && os.IsNotExist(e) {
			stable[name] = nil
			continue
		}
		if e != nil || !info.Mode().IsRegular() {
			return errors.New("invalid station snapshot source")
		}
		stable[name] = info
	}
	w := zip.NewWriter(out)
	hashes := map[string]string{}
	for _, name := range names {
		path := filepath.Join(dir, name)
		info, e := os.Lstat(path)
		if e != nil || !info.Mode().IsRegular() {
			return fmt.Errorf("not a station file: %s", name)
		}
		dst, e := w.Create(name)
		if e != nil {
			return e
		}
		src, e := root.Open(name)
		if e != nil {
			return e
		}
		if current, err := src.Stat(); err != nil || !os.SameFile(info, current) {
			src.Close()
			return errors.New("backup source changed")
		}
		h := sha256.New()
		n, e := io.Copy(io.MultiWriter(dst, h), src)
		src.Close()
		if e != nil || n != info.Size() {
			return fmt.Errorf("unable to snapshot %s", name)
		}
		hashes[name] = hex.EncodeToString(h.Sum(nil))
	}
	for name, old := range stable {
		current, e := root.Lstat(name)
		if old == nil && os.IsNotExist(e) {
			continue
		}
		if e != nil || old == nil || !os.SameFile(old, current) {
			return errors.New("station changed during snapshot, please retry")
		}
	}
	m, err := w.Create(snapshotManifest)
	if err != nil {
		return err
	}
	if err = json.NewEncoder(m).Encode(hashes); err != nil {
		return err
	}
	if err = w.Close(); err != nil {
		return err
	}
	if err = out.Sync(); err != nil {
		return err
	}
	if err = out.Close(); err != nil {
		return err
	}
	return restoreStation(dest, "")
}

// Restore only into a fresh directory. Never extract arbitrary ZIP paths.
// Verification performs the same read and validation without touching live data.
func restoreStation(source, dest string) error {
	z, err := zip.OpenReader(source)
	if err != nil {
		return err
	}
	defer z.Close()
	if len(z.File) > 30000 {
		return errors.New("too many archive entries")
	}
	root := ""
	if dest != "" {
		root = filepath.Dir(dest)
		if _, e := os.Lstat(dest); !os.IsNotExist(e) {
			return errors.New("restore destination must not exist")
		}
	}
	stage, err := os.MkdirTemp(root, ".voxtower-restore-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(stage)
	if err = os.Mkdir(filepath.Join(stage, "files"), 0700); err != nil {
		return err
	}
	expected := map[string]string{}
	actual := map[string]string{}
	var total uint64
	seen := false
	for _, f := range z.File {
		if !f.Mode().IsRegular() || f.UncompressedSize64 > 128<<20 || (!snapshotName(f.Name) && f.Name != snapshotManifest) {
			return errors.New("invalid backup entry")
		}
		total += f.UncompressedSize64
		if total > 512<<20 {
			return errors.New("oversize backup")
		}
		r, e := f.Open()
		if e != nil {
			return e
		}
		if f.Name == snapshotManifest {
			b, e := io.ReadAll(io.LimitReader(r, 4<<20))
			r.Close()
			if seen || e != nil || f.UncompressedSize64 >= 4<<20 || json.Unmarshal(b, &expected) != nil {
				return errors.New("invalid backup manifest")
			}
			seen = true
			continue
		}
		out, e := os.OpenFile(filepath.Join(stage, f.Name), os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
		if e != nil {
			r.Close()
			return e
		}
		h := sha256.New()
		_, e = io.Copy(io.MultiWriter(out, h), r)
		r.Close()
		closed := out.Close()
		if e != nil {
			return e
		}
		if closed != nil {
			return closed
		}
		actual[f.Name] = hex.EncodeToString(h.Sum(nil))
	}
	if len(expected) != len(actual) || !seen || actual["admin.key"] == "" || actual["password.txt"] == "" || actual["channels.json"] == "" {
		return errors.New("incomplete station backup")
	}
	for k, sum := range actual {
		if sum != expected[k] {
			return fmt.Errorf("backup checksum mismatch: %s", k)
		}
	}
	s, err := newStation(stage, nil)
	if err != nil {
		return err
	}
	if err = (&hub{}).configure(s); err != nil {
		return err
	}
	now := time.Now().Unix()
	for _, list := range s.db.History {
		for _, m := range list {
			if m.File == "" || m.Expires <= now || m.Removed {
				continue
			}
			name := "files/" + m.File + ".blob"
			if actual[name] == "" || (m.Digest != "" && actual[name] != m.Digest) {
				return errors.New("station backup is missing an active attachment or its contents changed")
			}
		}
	}
	if dest == "" {
		return nil
	}
	return os.Rename(stage, dest)
}

package main

import (
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"

	"filippo.io/age"
)

func secureSnapshot(dir, dst, src, pass string) error {
	work, e := os.MkdirTemp("", ".voxtower-protected-")
	if e != nil {
		return e
	}
	defer os.RemoveAll(work)
	plain := filepath.Join(work, "station.zip")
	if dst != "" {
		if e = backupStation(dir, plain); e != nil {
			return e
		}
		if e = transformFile(plain, dst, pass, false); e != nil {
			return e
		}
		if e = transformFile(dst, "", pass, true); e != nil {
			os.Remove(dst)
		}
		return e
	}
	if e = transformFile(src, plain, pass, true); e != nil {
		return e
	}
	return restoreStation(plain, dir)
}

// age's streaming format authenticates the final chunk. Never publish a
// plaintext output until the entire input has been verified.
func transformFile(src, dst, passFile string, decrypt bool) error {
	b, e := os.ReadFile(passFile)
	if e != nil {
		return e
	}
	pass := strings.TrimSpace(string(b))
	if len(pass) < 16 || len(pass) > 512 || strings.ContainsAny(pass, "\r\n") {
		return errors.New("backup passphrase must be a single line of 16-512 bytes")
	}
	in, e := os.Open(src)
	if e != nil {
		return e
	}
	defer in.Close()
	var r io.Reader = in
	var recipient *age.ScryptRecipient
	if decrypt {
		id, e := age.NewScryptIdentity(pass)
		if e != nil {
			return e
		}
		id.SetMaxWorkFactor(18)
		r, e = age.Decrypt(in, id)
		if e != nil {
			return errors.New("backup password or header is invalid")
		}
	} else {
		recipient, e = age.NewScryptRecipient(pass)
		if e != nil {
			return e
		}
		recipient.SetWorkFactor(16)
	}
	var out *os.File
	var w io.Writer = io.Discard
	if dst != "" {
		out, e = os.OpenFile(dst, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
		if e != nil {
			return e
		}
		w = out
	} else if !decrypt {
		return errors.New("output required")
	}
	done := false
	defer func() {
		if out != nil && !done {
			out.Close()
			os.Remove(dst)
		}
	}()
	var stream io.WriteCloser
	if !decrypt {
		stream, e = age.Encrypt(w, recipient)
		if e != nil {
			return e
		}
		w = stream
	}
	if _, e = io.Copy(w, r); e != nil {
		return errors.New("backup stream incomplete, invalid or unreadable")
	}
	if stream != nil {
		if e = stream.Close(); e != nil {
			return e
		}
	}
	if out != nil {
		if e = out.Sync(); e != nil {
			return e
		}
		if e = out.Close(); e != nil {
			return e
		}
	}
	done = true
	return nil
}

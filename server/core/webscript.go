package main

import (
	"bytes"
	"compress/gzip"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

// Cache only the public JS bundle. A static-only upgrade invalidates it
// without restarting the station. Never compress user messages or secrets.
type scriptCache struct {
	sync.Mutex
	info       os.FileInfo
	compressed []byte
}

func (c *scriptCache) serve(w http.ResponseWriter, r *http.Request, root string) bool {
	w.Header().Add("Vary", "Accept-Encoding")
	accepted := false
	for _, coding := range strings.Split(r.Header.Get("Accept-Encoding"), ",") {
		if strings.EqualFold(strings.TrimSpace(coding), "gzip") {
			accepted = true
			break
		}
	}
	if !accepted || r.Header.Get("Range") != "" {
		return false
	}
	path := filepath.Join(root, "voxtower.js")
	info, err := os.Stat(path)
	if err != nil || !info.Mode().IsRegular() || info.Size() > 4<<20 {
		return false
	}
	data := c.get(path, info)
	if len(data) == 0 {
		return false
	}
	w.Header().Set("Content-Type", "text/javascript; charset=utf-8")
	w.Header().Set("Content-Encoding", "gzip")
	http.ServeContent(w, r, "voxtower.js", info.ModTime(), bytes.NewReader(data))
	return true
}
func (c *scriptCache) get(path string, info os.FileInfo) []byte {
	c.Lock()
	defer c.Unlock()
	if c.info != nil && c.info.ModTime() == info.ModTime() && c.info.Size() == info.Size() && os.SameFile(info, c.info) {
		return c.compressed
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return nil
	}
	var buf bytes.Buffer
	z := gzip.NewWriter(&buf)
	if _, err := z.Write(data); err != nil {
		return nil
	}
	if z.Close() != nil {
		return nil
	}
	c.info = info
	c.compressed = buf.Bytes()
	return c.compressed
}

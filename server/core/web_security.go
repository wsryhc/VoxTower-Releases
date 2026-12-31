package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"os"
	"path/filepath"
)

func webVersion(dir string) string {
	if dir == "" {
		return ""
	}

	b, _ := os.ReadFile(filepath.Join(dir, "index.html"))
	if m := webBuild.FindSubmatch(b); len(m) == 2 {
		return string(m[1])
	}
	return ""
}
func webPolicy(dir string) string {
	script := ""
	if dir != "" {
		b, _ := os.ReadFile(filepath.Join(dir, "index.html"))
		if _, rest, ok := bytes.Cut(b, []byte("<script>")); ok {
			if js, _, end := bytes.Cut(rest, []byte("</script>")); end {
				hash := sha256.Sum256(bytes.ReplaceAll(js, []byte("\r\n"), []byte("\n")))
				script = " 'sha256-" + base64.StdEncoding.EncodeToString(hash[:]) + "'"
			}
		}
	}
	return "default-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; object-src 'none'; script-src 'self' blob: 'wasm-unsafe-eval'" + script + "; style-src 'self' 'unsafe-inline'; worker-src 'self' blob:; img-src 'self' data: blob:; media-src 'self' blob: data:; connect-src 'self' wss: ws: https: blob: data:"
}

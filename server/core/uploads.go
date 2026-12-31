package main

import (
	"bytes"
	"net/http"
	"path/filepath"
	"strings"
)

func unsafeName(name string) bool {
	if strings.HasSuffix(name, ".") || strings.ContainsAny(name, "<>\"|?*") {
		return true
	}
	base, _, _ := strings.Cut(name, ".")
	switch strings.ToUpper(strings.TrimSpace(base)) {
	case "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$":
		return true
	}
	upper := strings.ToUpper(base)
	if len(upper) == 4 && (strings.HasPrefix(upper, "COM") || strings.HasPrefix(upper, "LPT")) && upper[3] >= '0' && upper[3] <= '9' {
		return true
	}
	switch strings.ToLower(filepath.Ext(name)) {
	case ".exe", ".msi", ".msp", ".scr", ".com", ".pif", ".bat", ".cmd", ".ps1", ".sh", ".reg", ".hta", ".js", ".cjs", ".mjs", ".vbs", ".vbe", ".jse", ".wsf", ".wsh", ".lnk", ".url", ".scf", ".dll", ".sys", ".cpl", ".jar", ".apk", ".appx", ".msix", ".svg", ".svgz", ".html", ".htm", ".xhtml", ".iso", ".img", ".docm", ".xlsm", ".pptm", ".desktop":
		return true
	}
	return false
}
func riskyPayload(name string, b []byte) bool {
	if bytes.HasPrefix(b, []byte("MZ")) || bytes.HasPrefix(b, []byte("\x7fELF")) || bytes.HasPrefix(b, []byte("#!")) {
		return true
	}
	mime := http.DetectContentType(b)
	if strings.HasPrefix(mime, "text/html") {
		return true
	}
	switch strings.ToLower(filepath.Ext(name)) {
	case ".jpeg", ".jpg":
		return mime != "image/jpeg"
	case ".png":
		return mime != "image/png"
	case ".webp":
		return mime != "image/webp"
	case ".gif":
		return mime != "image/gif"
	case ".bmp":
		return mime != "image/bmp"
	}
	return false
}
func (s *station) diskLow(want int) bool {
	free := diskFree(s.dir)
	return free >= 0 && free < reserveBytes+int64(want)
}

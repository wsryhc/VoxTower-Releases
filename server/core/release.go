package main

import (
	"net/http"
	"os"
	"path/filepath"
	"regexp"
)

var webBuild = regexp.MustCompile(`Web V([0-9]{1,6})<`)

// Web clients only need to know when this site's actual page has changed.
// No client binaries, public release feed or upstream requests on the voice host.
func setWebVersion(w http.ResponseWriter, root string) {
	data, err := os.ReadFile(filepath.Join(root, "index.html"))
	if err != nil {
		return
	}
	if m := webBuild.FindSubmatch(data); len(m) == 2 {
		w.Header().Set("X-VoxTower-Web", string(m[1]))
	}
}

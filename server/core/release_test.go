package main

import (
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestDeployedWebVersion(t *testing.T) {
	dir := t.TempDir()
	for page, want := range map[string]string{"<small>Web V28</small>": "28", "<span>Web V29</span>": "29", "unversioned": ""} {
		if err := os.WriteFile(filepath.Join(dir, "index.html"), []byte(page), 0600); err != nil {
			t.Fatal(err)
		}
		w := httptest.NewRecorder()
		setWebVersion(w, dir)
		if w.Header().Get("X-VoxTower-Web") != want || w.Body.Len() != 0 {
			t.Fatal(page)
		}
	}
}

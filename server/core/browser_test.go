package main

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

// The browser supplies both ends of a real local peer connection. There is
// no external ICE service and no microphone permission is granted.
func TestBrowserLoopback(t *testing.T) {
	chrome := os.Getenv("VOX_TEST_CHROME")
	if chrome == "" {
		t.Skip("set VOX_TEST_CHROME and compile test/browser/loopback.dart first")
	}
	dir := filepath.Join("..", "..", "apps", "client", "build", "loopback")
	if _, err := os.Stat(filepath.Join(dir, "main.dart.js")); err != nil {
		t.Fatal(err)
	}
	result := make(chan string, 1)
	mux := http.NewServeMux()
	mux.HandleFunc("POST /result", func(w http.ResponseWriter, r *http.Request) {
		data, _ := io.ReadAll(io.LimitReader(r.Body, 4096))
		select {
		case result <- string(data):
		default:
		}
	})
	mux.Handle("GET /", http.FileServer(http.Dir(dir)))
	site := httptest.NewServer(mux)
	defer site.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, chrome, "--headless", "--no-first-run", "--disable-background-networking", "--mute-audio", "--autoplay-policy=no-user-gesture-required", "--user-data-dir="+t.TempDir(), site.URL)
	cmd.Stderr = os.Stderr
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() {
		cancel()
		cmd.Wait()
		// Chromium helpers release the temporary profile asynchronously on Windows.
		time.Sleep(time.Second)
	}()
	select {
	case report := <-result:
		if report != "ok" {
			t.Fatal(report)
		}
	case <-ctx.Done():
		t.Fatal("browser test timed out")
	}
}

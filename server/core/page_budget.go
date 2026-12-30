package main

import (
	"crypto/sha256"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// Shared across all browsers. Pace actual response bytes, including compressed JS.
// Never throttle station audio or WebSocket upgrades in the static file handler.
const pageRate = 128 * 1024

type webBudget struct {
	sync.Mutex
	next   time.Time
	active chan struct{}
}
type pacedPage struct {
	http.ResponseWriter
	req     *http.Request
	pool    *webBudget
	meter   *nodeMeter
	guard   *egressGuard
	sponsor bool
}

func (w *pacedPage) Write(b []byte) (int, error) {
	total := 0
	for len(b) > 0 {
		size := min(len(b), 8192)
		var delay time.Duration
		if w.sponsor {
			w.pool.Lock()
			now := time.Now()
			if w.pool.next.Before(now) {
				w.pool.next = now
			}
			delay = w.pool.next.Sub(now)
			w.pool.next = w.pool.next.Add(time.Duration(size) * time.Second / pageRate)
			w.pool.Unlock()
		}
		if w.guard != nil {
			d, _ := w.guard.reserve(time.Now().Add(delay), size, time.Hour)
			delay += d
		}
		if delay > 0 {
			select {
			case <-time.After(delay):
			case <-w.req.Context().Done():
				return total, w.req.Context().Err()
			}
		}
		n, e := w.ResponseWriter.Write(b[:size])
		w.meter.pages.Add(int64(n))
		total += n
		if e != nil || n == 0 {
			return total, e
		}
		b = b[n:]
	}
	return total, nil
}
func (h *hub) siteHandler(root string, serve http.HandlerFunc) http.HandlerFunc {
	budget := &webBudget{active: make(chan struct{}, 8)}
	var cache sync.Mutex
	var js os.FileInfo
	var tag string
	return func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/voxtower.js" {
			version := r.URL.Query().Get("v")
			if len(version) == 12 {
				cache.Lock()
				path := filepath.Join(root, "voxtower.js")
				info, err := os.Stat(path)
				if err == nil && (js == nil || !os.SameFile(js, info) || js.Size() != info.Size() || js.ModTime() != info.ModTime()) {
					if data, e := os.ReadFile(path); e == nil {
						tag = fmt.Sprintf("%x", sha256.Sum256(data))[:12]
						js = info
					}
				}
				ok := err == nil && version == tag
				cache.Unlock()
				if ok {
					w.Header().Set("Cache-Control", "public, max-age=31536000, immutable")
				}
			}
		}
		if (h.public == sponsorOrigin || h.guard.limit.Load() > 0) && r.Method == "GET" && (r.URL.Path == "/" || r.URL.Path == "/index.html" || r.URL.Path == "/voxtower.js") {
			select {
			case budget.active <- struct{}{}:
				defer func() { <-budget.active }()
			default:
				h.meter.blocked.Add(1)
				w.Header().Set("Cache-Control", "no-store")
				w.Header().Set("Retry-After", "5")
				http.Error(w, "Busy. Retry in 5s.", 429)
				return
			}
			_ = http.NewResponseController(w).SetWriteDeadline(time.Now().Add(60 * time.Second))
			w = &pacedPage{w, r, budget, &h.meter, &h.guard, h.public == sponsorOrigin}
		}
		serve(w, r)
	}
}

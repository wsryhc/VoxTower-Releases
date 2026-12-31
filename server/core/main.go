package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"

	"github.com/gorilla/websocket"
)

func main() {
	listen := flag.String("listen", "127.0.0.1:8787", "HTTP listen address")
	lan := flag.String("lan", "", "desktop managed room on a private IPv4 interface")
	public := flag.String("public", "", "public HTTPS origin behind a reverse proxy (requires host key)")
	keyFile := flag.String("host-key-file", "host.key", "private file containing desktop room creation key")
	initKey := flag.Bool("init-key", false, "create a new host key file without overwriting an existing key and exit")
	stunPort := flag.Int("stun-port", 3478, "built-in public STUN UDP port (unless -stun is set)")
	stationDir := flag.String("station-dir", "", "enable permanent server with private storage in this directory")
	mediaIP := flag.String("media-ip", "", "public IPv4 advertised by the permanent voice server (default: resolve public site)")
	mediaPort := flag.Int("media-port", 18988, "single UDP port for permanent voice channels")
	web := flag.String("web", "", "optional directory containing Flutter web build")
	origin := flag.String("origin", "", "external browser origin behind HTTPS proxy, e.g. https://voice.example")
	stun := flag.String("stun", "", "optional self-hosted STUN URI (stun:host:port)")
	backup := flag.String("backup", "", "offline station backup to a new private ZIP")
	restore := flag.String("restore", "", "restore a private ZIP to a new -station-dir")
	verify := flag.String("verify-backup", "", "verify a backup in isolation")
	createMaster := flag.String("init-master", "", "create a new protected 32-byte master key file")
	createOTP := flag.String("init-admin-totp", "", "create a new administrator authenticator secret file")
	protect := flag.Bool("protect-secrets", false, "offline: seal existing station credentials using VOX_MASTER_FILE")
	enc := flag.String("encrypt-file", "", "encrypt backup with age")
	dec := flag.String("decrypt-file", "", "decrypt age backup (without -out: verify only)")
	out := flag.String("out", "", "new output file")
	passFile := flag.String("backup-pass-file", "", "private file containing the backup passphrase")
	flag.Parse()
	var cliErr error
	switch {
	case *createMaster != "":
		cliErr = initPrivate(*createMaster, false)
	case *createOTP != "":
		cliErr = initPrivate(*createOTP, true)
	case *protect:
		host := ""
		flag.Visit(func(f *flag.Flag) {
			if f.Name == "host-key-file" {
				host = *keyFile
			}
		})
		cliErr = protectSecrets(*stationDir, host)
	case *enc != "" && *dec == "":
		cliErr = transformFile(*enc, *out, *passFile, false)
	case *dec != "" && *enc == "":
		cliErr = transformFile(*dec, *out, *passFile, true)
	case *enc != "" || *dec != "" || (*passFile != "" && *backup == "" && *restore == "" && *verify == "") || *out != "":
		cliErr = fmt.Errorf("choose -encrypt-file or -decrypt-file, -backup-pass-file and -out")
	}
	if cliErr != nil {
		log.Fatal(cliErr)
	}
	if *createMaster != "" || *createOTP != "" || *protect || *enc != "" || *dec != "" {
		return
	}
	if *backup != "" || *restore != "" || *verify != "" {
		var err error
		switch {
		case *backup != "" && *restore == "" && *verify == "":
			if *passFile != "" {
				err = secureSnapshot(*stationDir, *backup, "", *passFile)
			} else {
				err = backupStation(*stationDir, *backup)
			}
		case *restore != "" && *stationDir != "" && *backup == "" && *verify == "":
			if *passFile != "" {
				err = secureSnapshot(*stationDir, "", *restore, *passFile)
			} else {
				err = restoreStation(*restore, *stationDir)
			}
		case *verify != "" && *restore == "" && *backup == "":
			if *passFile != "" {
				err = secureSnapshot("", "", *verify, *passFile)
			} else {
				err = restoreStation(*verify, "")
			}
		default:
			log.Fatal("choose backup, verify-backup, or restore with a new station-dir")
		}
		if err != nil {
			log.Fatal(err)
		}
		log.Print("Station backup operation completed and verified")
		return
	}
	if *initKey {
		if err := initHostKey(*keyFile); err != nil {
			log.Fatal(err)
		}
		return
	}
	if *public != "" && (*lan != "" || *origin != "") {
		log.Fatal("-public sets its own origin and cannot be combined with -lan or -origin")
	}
	if *lan != "" {
		if err := serveLAN(*lan, *web); err != nil {
			log.Fatal(err)
		}
		return
	}
	if *stun != "" && (!strings.HasPrefix(*stun, "stun:") || strings.ContainsAny(*stun, "@/?# ")) {
		log.Fatal("invalid STUN address")
	}
	h := newHub(*stun)
	if *public != "" {
		if err := h.enablePublic(*public, *listen, *keyFile, *web, *stunPort); err != nil {
			log.Fatal(err)
		}
		*origin = h.public
	}
	mux := http.NewServeMux()
	if *stationDir != "" {
		if *public == "" {
			host, _, err := net.SplitHostPort(*listen)
			if err != nil || !net.ParseIP(host).IsLoopback() || *origin != "" {
				log.Fatal("station requires -public or an isolated loopback listener")
			}
			if *mediaIP == "" {
				*mediaIP = "127.0.0.1"
			} else if ip := net.ParseIP(*mediaIP); !ip.IsPrivate() && !ip.IsLoopback() {
				log.Fatal("local testing requires a private or loopback media address")
			}
		} else if *mediaIP == "" {
			u, _ := url.Parse(*public)
			ip, err := net.ResolveIPAddr("ip4", u.Hostname())
			if err != nil {
				log.Fatal("cannot resolve station domain, set -media-ip")
			}
			*mediaIP = ip.String()
		}
		if *mediaPort < 1024 || *mediaPort > 65535 {
			log.Fatal("invalid media-port")
		}
		router, err := newAudioRouter(*mediaIP, *mediaPort)
		if err != nil {
			log.Fatal(err)
		}
		node, err := newStation(*stationDir, router)
		if err != nil {
			log.Fatal(err)
		}
		if err := node.loadOTP(os.Getenv("VOX_ADMIN_TOTP_FILE")); err != nil {
			log.Fatal(err)
		}
		node.webVersion = webVersion(*web)
		node.loadEvents()
		if err := h.configure(node); err != nil {
			log.Fatal(err)
		}
		go func() {
			for tick := 1; ; tick++ {
				time.Sleep(2 * time.Second)
				node.Lock()
				node.sampleTraffic(time.Now())
				node.expireParts()
				if tick%5 == 0 {
					node.flushEvents(time.Now())
				}
				if !node.flushRead() && tick%30 == 0 {
					log.Print("Unable to save station read positions")
				}
				if tick%30 == 0 {
					node.saveTraffic()
					node.sweep()
				}
				node.Unlock()
			}
		}()
		mux.HandleFunc("GET /v1/station", node.serve(*origin))
		log.Printf("Station enabled, voice UDP %s:%d", *mediaIP, *mediaPort)
	}
	if *stationDir == "" {
		if err := h.configure(nil); err != nil {
			log.Fatal(err)
		}
	}
	if h.public != "" {
		go func() {
			tick := time.NewTicker(15 * time.Second)
			defer tick.Stop()
			for now := range tick.C {
				h.sweepCommunity(now)
			}
		}()
	}
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) { w.Write([]byte("ok\n")) })
	mux.HandleFunc("GET /v1/events", h.serve(*origin))
	if *web != "" {
		files := http.FileServer(http.Dir(*web))
		bundle := &scriptCache{}
		mux.HandleFunc("GET /", h.siteHandler(*web, func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path == "/" && r.URL.Query().Has("vtRelease") {
				http.NotFound(w, r)
				return
			}
			if (h.public != "" || *stationDir != "") && r.URL.Path != "/" && r.URL.Path != "/index.html" && r.URL.Path != "/voxtower.js" {
				http.NotFound(w, r)
				return
			}
			if r.URL.Path == "/" || r.URL.Path == "/index.html" || r.URL.Path == "/flutter_service_worker.js" {
				w.Header().Set("Cache-Control", "no-store")
				if r.Method == http.MethodHead {
					setWebVersion(w, *web)
				}
			}
			if r.URL.Path == "/voxtower.js" && bundle.serve(w, r, *web) {
				return
			}
			files.ServeHTTP(w, r)
		}))
	}
	policy := webPolicy(*web)
	server := &http.Server{Addr: *listen, ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 16384,
		Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Security-Policy", policy)
			w.Header().Set("Referrer-Policy", "no-referrer")
			w.Header().Set("X-Content-Type-Options", "nosniff")
			w.Header().Set("Permissions-Policy", "camera=(), microphone=(self)")
			w.Header().Set("X-Frame-Options", "DENY")
			mux.ServeHTTP(w, r)
		})}
	log.Printf("VoxTower Core listening on %s", *listen)
	log.Fatal(server.ListenAndServe())
}

func (h *hub) serve(origin string) http.HandlerFunc {
	return h.serveEndpoint(origin, false)
}

func (h *hub) serveEndpoint(origin string, guestsOnly bool) http.HandlerFunc {
	upgrade := websocket.Upgrader{CheckOrigin: func(r *http.Request) bool {
		o := r.Header.Get("Origin")
		if o == "" {
			return true
		} // native apps
		if origin != "" {
			return o == origin
		}
		u, err := url.Parse(o)
		return err == nil && (u.Scheme == "http" || u.Scheme == "https") && u.Host == r.Host
	}}
	slots := make(chan struct{}, 128)
	return func(w http.ResponseWriter, r *http.Request) {
		select {
		case slots <- struct{}{}:
			defer func() { <-slots }()
		default:
			http.Error(w, "busy", 503)
			return
		}
		ip := ""
		if h.public != "" {
			ip = networkID(stationAddress(r))
			if ip != "" {
				if !h.limits.start(ip, time.Now()) {
					h.meter.blocked.Add(1)
					http.Error(w, "busy", http.StatusTooManyRequests)
					return
				}
				defer h.limits.done(ip)
			}
		}
		ws, err := upgrade.Upgrade(w, r, nil)
		if err != nil {
			return
		}
		p := &peer{id: token(), out: make(chan event, 64), ws: ws, ip: ip, meter: &h.meter}
		h.meter.online.Add(1)
		defer h.meter.online.Add(-1)
		defer h.disconnect(p)
		go p.write()
		ws.SetReadLimit(65536)
		ws.SetReadDeadline(time.Now().Add(10 * time.Second))
		refresh := func() { ws.SetReadDeadline(time.Now().Add(55 * time.Second)) }
		ws.SetPongHandler(func(string) error { refresh(); return nil })
		start := time.Now()
		count, bytesRead := 0, 0
		for {
			var msg command
			kind, raw, err := ws.ReadMessage()
			if err != nil {
				if websocket.IsCloseError(err, websocket.CloseNormalClosure) {
					h.handle(p, command{Type: "leave"}, false)
				}
				return
			}
			h.meter.rx.Add(int64(len(raw)))
			if kind != websocket.TextMessage || json.Unmarshal(raw, &msg) != nil {
				return
			}
			if time.Since(start) > time.Second {
				bytesRead = 0
				count = 0
				start = time.Now()
			}
			count++
			bytesRead += len(raw)
			if count > 100 || bytesRead > 256*1024 || (h.public == sponsorOrigin && bytesRead > 64*1024) {
				h.meter.blocked.Add(1)
				return
			}
			if !h.handle(p, msg, guestsOnly || r.Header.Get("Origin") != "") {
				return
			}
			refresh()
		}
	}
}

func (p *peer) write() {
	defer p.ws.Close()
	tick := time.NewTicker(20 * time.Second)
	defer tick.Stop()
	for {
		select {
		case msg, ok := <-p.out:
			p.ws.SetWriteDeadline(time.Now().Add(5 * time.Second))
			if !ok {
				p.ws.WriteMessage(websocket.CloseMessage, websocket.FormatCloseMessage(1000, ""))
				return
			}
			raw, err := json.Marshal(msg)
			if err != nil {
				return
			}
			if err := p.ws.WriteMessage(websocket.TextMessage, raw); err != nil {
				return
			}
			if p.meter != nil {
				p.meter.tx.Add(int64(len(raw)))
			}
		case <-tick.C:
			if err := p.ws.WriteControl(websocket.PingMessage, nil, time.Now().Add(5*time.Second)); err != nil {
				return
			}
		}
	}
}

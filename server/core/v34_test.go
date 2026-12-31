package main

import (
	"archive/zip"
	"encoding/base64"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestSessionHandoff(t *testing.T) {
	for _, mode := range []string{"guest", "register"} {
		s, err := newStation(stationTestDir(t), nil)
		if err != nil {
			t.Fatal(err)
		}
		old := accessClient("alex")
		c := instruction{Mode: mode, Secret: "test-pass-34"}
		if msg := s.authorize(old, c); msg != "" {
			t.Fatal(msg)
		}
		if mode == "register" {
			c.Mode = "login"
		}
		if old.handoff == "" || old.handoff == old.memberID {
			t.Fatal("missing private session credential")
		}
		other := accessClient("sam")
		if s.authorize(other, instruction{}) != "" {
			t.Fatal("join")
		}
		s.joinVoice(old, "大厅", true)
		s.state()
		if !old.publish || strings.Contains(drainAccess(other), old.handoff) {
			t.Fatal("credential leak or missing publisher")
		}
		c.Handoff = old.memberID
		if s.authorize(accessClient("alex"), c) == "" {
			t.Fatal("replaced without matching handoff")
		}
		c.Handoff = old.handoff
		fresh := accessClient("alex")
		oldSeat := old.seat
		if msg := s.authorize(fresh, c); msg != "" {
			t.Fatal(msg)
		}
		if len(s.clients) != 2 || fresh.memberID != old.memberID || s.clients["alex"] != fresh || fresh.seat == oldSeat || fresh.voice != "大厅" || !fresh.publish || len(old.terminal) != 1 {
			t.Fatal("broken handoff")
		}
		if strings.Contains(drainAccess(other), fresh.handoff) {
			t.Fatal("private credential in roster")
		}
		fresh.quiet = true
		again := accessClient("alex")
		if s.authorize(again, c) != "" || again.publish || !again.quiet {
			t.Fatal("mute lost")
		}
		if mode == "register" {
			if s.authorize(accessClient("alex"), instruction{Mode: "login", Secret: c.Secret, Takeover: true}) != "" {
				t.Fatal("explicit login")
			}
			if s.authorize(accessClient("alex"), c) == "" {
				t.Fatal("stale reconnect took over new login")
			}
		}
	}
}
func TestEgressGuard(t *testing.T) {
	s, err := newStation(stationTestDir(t), nil)
	if err != nil {
		t.Fatal(err)
	}
	h := &hub{}
	if err = h.configure(s); err != nil {
		t.Fatal(err)
	}
	a := accessClient("owner")
	a.admin = true
	g := accessClient("guest")
	s.authorize(a, instruction{})
	s.authorize(g, instruction{})
	cap := 3000
	c := instruction{Type: "account", Mode: "bandwidth", BandwidthKbps: &cap}
	if s.accountCommand(g, c)["error"] == nil {
		t.Fatal("unauthorized")
	}
	if r := s.accountCommand(a, c); r["error"] != nil {
		t.Fatal(r)
	}
	if h.guard.allowance() != 300000 {
		t.Fatal("3 Mbps preset")
	}
	now := time.Now()
	if d, ok := h.guard.reserve(now, 150000, time.Second); d != 0 || !ok {
		t.Fatal("first reservation")
	}
	if d, ok := h.guard.reserve(now, 10000, time.Second); d != time.Second/2 || !ok {
		t.Fatal("shared budget")
	}
	s.sample.up = 2450000
	for i := 0; i < 12; i++ {
		s.measureEgress(now.Add(time.Duration(2*i)*time.Second), 2000, nodeTotals{}, nodeTotals{})
	}
	if h.guard.allowance() != 16000 || !s.sample.egress.active || strings.Count(drainAccess(a), "bandwidthAlert") != 1 || strings.Contains(drainAccess(g), "bandwidthAlert") {
		t.Fatal("alert audience, rate or congestion")
	}
	cap = 1
	if s.accountCommand(a, c)["error"] == nil {
		t.Fatal("invalid allowed")
	}
	cap = 0
	if s.accountCommand(a, c)["error"] != nil || h.guard.allowance() != 0 {
		t.Fatal("disable")
	}
}
func TestPrivateSnapshot(t *testing.T) {
	root := stationTestDir(t)
	dir := filepath.Join(root, "station")
	s, err := newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	p := accessClient("owner")
	p.admin = true
	if msg := s.authorize(p, instruction{Mode: "register", Secret: "test-password", BindAdmin: true}); msg != "" {
		t.Fatal(msg)
	}
	data := []byte("v34 file contents")
	if msg := s.action(p, instruction{Type: "upload", Channel: p.text, Text: "test.bin", Data: base64.StdEncoding.EncodeToString(data)}); msg != "" {
		t.Fatal(msg)
	}
	if err = os.WriteFile(filepath.Join(dir, "files", ".vox-test.part"), data, 0600); err != nil {
		t.Fatal(err)
	}
	dest := filepath.Join(root, "new")
	file := filepath.Join(root, "backup.zip")
	if err = backupStation(dir, file); err != nil {
		t.Fatal(err)
	}
	if backupStation(dir, file) == nil || restoreStation(file, dir) == nil {
		t.Fatal("overwrite")
	}
	if err = restoreStation(file, dest); err != nil {
		t.Fatal(err)
	}
	x, err := newStation(dest, nil)
	if err != nil || x.pass != s.pass || x.admin != s.admin || !x.bound("owner") {
		t.Fatal("restored settings", err)
	}
	m := x.db.History[p.text][0]
	got, e := os.ReadFile(filepath.Join(dest, "files", m.File+".blob"))
	if e != nil || string(got) != string(data) {
		t.Fatal("missing attachment", e)
	}
	if f, _ := os.ReadDir(filepath.Join(dest, "files")); len(f) != 1 {
		t.Fatal("pending upload copied")
	}
	if err = os.WriteFile(filepath.Join(dir, "files", m.File+".blob"), []byte("changed"), 0600); err != nil {
		t.Fatal(err)
	}
	if backupStation(dir, filepath.Join(root, "corrupt.zip")) == nil {
		t.Fatal("corrupt active file was accepted")
	}
	broken := filepath.Join(root, "broken.zip")
	f, _ := os.Create(broken)
	w := zip.NewWriter(f)
	w.Create("../unexpected")
	w.Close()
	f.Close()
	if restoreStation(broken, filepath.Join(root, "fail")) == nil {
		t.Fatal("invalid snapshot")
	}
}

func BenchmarkStationEgress(b *testing.B) {
	h := &hub{}
	h.guard.configure(3000)
	s := &station{coordinator: h}
	now := time.Now()
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		h.guard.sockets.Add(48000)
		s.measureEgress(now, 2000, nodeTotals{}, nodeTotals{Pages: 12000, SignalOut: 4000})
	}
}

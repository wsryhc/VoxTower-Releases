package main

import (
	"net"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/pion/stun/v3"
)

func TestPublicAdmission(t *testing.T) {
	h, dial := start(t)
	h.public = "https://voice.example"
	h.stun = "stun:voice.example:3478"
	h.hostKey = token()
	probe := dial(h.public)
	probe.send(command{Type: "probe"})
	if got := probe.want("ready"); got.Origin != h.public || got.Stun != h.stun {
		t.Fatal("probe")
	}
	for _, key := range []string{"", token()} {
		denied := dial("")
		denied.send(command{Type: "create", Name: "A", HostKey: key})
		if denied.want("error").Code != "host_key" {
			t.Fatal("unauthorized room creation")
		}
	}
	browser := dial(h.public)
	browser.send(command{Type: "create", Name: "B", HostKey: h.hostKey})
	if browser.want("error").Code != "desktop_only" {
		t.Fatal("browser should only join")
	}
	host := dial("")
	host.send(command{Type: "create", Name: "A", HostKey: h.hostKey})
	r := host.want("created")
	if r.Stun != h.stun || r.Invite == h.hostKey {
		t.Fatal("invalid response")
	}
	guest := dial(h.public)
	guest.send(command{Type: "join", Name: "B", Invite: r.Invite})
	guest.want("waiting")
	host.send(command{Type: "accept", To: host.want("request").ID})
	if guest.want("joined").Stun != h.stun {
		t.Fatal("guest missing STUN")
	}
}

func TestPublicConfig(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "host.key")
	if err := initHostKey(path); err != nil {
		t.Fatal(err)
	}
	if initHostKey(path) == nil {
		t.Fatal("overwrote host.key")
	}
	for _, file := range []string{"index.html", "voxtower.js"} {
		if err := os.WriteFile(filepath.Join(dir, file), []byte("test"), 0600); err != nil {
			t.Fatal(err)
		}
	}
	h := newHub("stun:voice.example:3478")
	for _, bad := range []string{"http://voice.example", "https://voice.example/room", "https://guest@voice.example", "https://voice.example/#x", "https://voice.example:99999"} {
		if h.enablePublic(bad, "127.0.0.1:8787", path, dir, 3478) == nil {
			t.Fatal(bad)
		}
	}
	if h.enablePublic("https://voice.example", "0.0.0.0:8787", path, dir, 3478) == nil {
		t.Fatal("exposed plaintext")
	}
	if err := h.enablePublic("https://voice.example", "127.0.0.1:8787", path, dir, 3478); err != nil {
		t.Fatal(err)
	}
	if strings.TrimSpace(h.hostKey) == "" {
		t.Fatal("empty key")
	}
}

func TestBindingOnly(t *testing.T) {
	req := stun.MustBuild(stun.TransactionID, stun.BindingRequest, stun.Fingerprint)
	for _, source := range []string{"192.0.2.5:54321", "[2001:db8::7]:12345"} {
		from := netip.MustParseAddrPort(source)
		var result stun.Message
		if stun.Decode(bindingResponse(req.Raw, from), &result) != nil || result.Type != stun.BindingSuccess || req.TransactionID != result.TransactionID || stun.Fingerprint.Check(&result) != nil {
			t.Fatal("invalid response")
		}
		var address stun.XORMappedAddress
		if err := address.GetFrom(&result); err != nil || !address.IP.Equal(from.Addr().AsSlice()) || address.Port != int(from.Port()) {
			t.Fatal("wrong mapping")
		}
		other := stun.MustBuild(stun.TransactionID, stun.BindingSuccess)
		if bindingResponse(other.Raw, from) != nil || bindingResponse([]byte("invalid"), from) != nil {
			t.Fatal("answered invalid request")
		}
	}
	var budget stunBudget
	for i := 0; i < 61; i++ {
		if budget.allow(netip.IPv4Unspecified(), 1) != (i < 60) {
			t.Fatal("budget")
		}
	}
	if !budget.allow(netip.IPv4Unspecified(), 2) {
		t.Fatal("budget not reset")
	}
}

func TestSTUNUDP(t *testing.T) {
	listener, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	go serveSTUN(listener)
	conn, err := net.DialUDP("udp4", nil, listener.LocalAddr().(*net.UDPAddr))
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	req := stun.MustBuild(stun.TransactionID, stun.BindingRequest)
	conn.SetDeadline(time.Now().Add(2 * time.Second))
	if _, err = conn.Write(req.Raw); err != nil {
		t.Fatal(err)
	}
	var buf [256]byte
	n, err := conn.Read(buf[:])
	if err != nil {
		t.Fatal(err)
	}
	var res stun.Message
	if stun.Decode(buf[:n], &res) != nil || res.TransactionID != req.TransactionID {
		t.Fatal("invalid UDP reply")
	}
}

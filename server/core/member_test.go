package main

import (
	"encoding/json"
	"net/http/httptest"
	"testing"
	"time"
)

func TestMemberTools(t *testing.T) {
	s, e := newStation(stationTestDir(t), nil)
	if e != nil {
		t.Fatal(e)
	}
	join := func(name string, admin bool) *stationClient {
		p := &stationClient{name: name, memberID: name, ip: "192.0.2.14", since: time.Now(), admin: admin, out: make(chan []byte, 16)}
		s.clients[name] = p
		return p
	}
	a, b, c := join("admin", true), join("b", false), join("c", false)
	read := func(p *stationClient) frame {
		t.Helper()
		var out frame
		select {
		case data := <-p.out:
			if json.Unmarshal(data, &out) != nil {
				t.Fatal("frame")
			}
		default:
			t.Fatal("missing frame")
		}
		return out
	}
	s.state()
	for _, p := range s.clients {
		for _, m := range read(p)["members"].([]any) {
			if m.(map[string]any)["ip"] != nil {
				t.Fatal("ip broadcast")
			}
		}
	}
	cmd := instruction{Type: "info", To: "c", Member: "c"}
	for _, p := range []*stationClient{a, b, c} {
		if s.action(p, cmd) != "" {
			t.Fatal("info")
		}
		data := read(p)
		if (data["ip"] == c.ip) != (p != b) {
			t.Fatal("privacy")
		}
	}
	cmd.Type = "poke"
	cmd.Text = "hello"
	if s.action(b, cmd) != "" || read(c)["name"] != "b" || len(a.out) != 0 || s.action(b, cmd) == "" {
		t.Fatal("poke")
	}
	s.joinVoice(c, "大厅", true)
	cmd.Type = "eject"
	cmd.Seat = c.seat
	if s.action(b, cmd) == "" {
		t.Fatal("guest eject")
	}
	s.joinVoice(c, "游戏", true)
	if s.action(a, cmd) == "" {
		t.Fatal("stale eject")
	}
	cmd.Seat = c.seat
	if s.action(a, cmd) != "" || c.voice != "" || c.publish || s.clients["c"] != c {
		t.Fatal("eject")
	}
	r := httptest.NewRequest("GET", "http://localhost/", nil)
	r.RemoteAddr = "192.0.2.3:4000"
	r.Header.Set("X-Real-IP", "198.51.100.3")
	if stationAddress(r) != "192.0.2.3" {
		t.Fatal("spoof")
	}
	r.RemoteAddr = "127.0.0.1:18987"
	if stationAddress(r) != "198.51.100.3" {
		t.Fatal("proxy")
	}
}

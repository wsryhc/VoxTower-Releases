package main

import (
	"encoding/json"
	"github.com/gorilla/websocket"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestCommunityLimits(t *testing.T) {
	now := time.Now()
	l := nodeLimits{}
	for i := 0; i < 17; i++ {
		if l.start("one", now) != (i < 16) {
			t.Fatal("concurrency")
		}
	}
	for i := 0; i < 16; i++ {
		l.done("one")
	}
	for i := 0; i < 7; i++ {
		if l.allow("one", true, now) != (i < 6) {
			t.Fatal("rolling window")
		}
	}
	if !l.allow("one", true, now.Add(10*time.Minute)) {
		t.Fatal("expiry")
	}
	if networkID("2001:db8:1::1") != networkID("2001:db8:1::123") {
		t.Fatal("IPv6")
	}
	if networkID("::ffff:192.0.2.1") != "192.0.2.1" || networkID("bad") != "" {
		t.Fatal("IPv4")
	}
	h := newHub("")
	h.public = sponsorOrigin
	h.hostKey = token()
	if h.configure(nil) != nil {
		t.Fatal("configure")
	}
	if h.hostAdmission(&peer{}, command{Community: true}, now) != "proxy_ip" {
		t.Fatal("proxy must overwrite X-Real-IP")
	}
	if h.hostAdmission(&peer{ip: "192.0.2.2"}, command{Community: true, HostKey: h.hostKey}, now) != "community_key" {
		t.Fatal("separate keys")
	}
	if h.hostAdmission(&peer{ip: "192.0.2.2"}, command{HostKey: h.hostKey}, now) != "" {
		t.Fatal("old host key")
	}
	h.public = "https://other.example"
	if h.hostAdmission(&peer{}, command{Community: true}, now) != "community_off" {
		t.Fatal("other origin")
	}
}
func TestNegotiationCapacity(t *testing.T) {
	now := time.Now()
	var b negotiationBudget
	if !b.grant(96*1024, now) || b.grant(1, now) || !b.grant(48*1024, now.Add(time.Second)) || b.grant(1, now.Add(time.Second)) {
		t.Fatal("negotiation pacing")
	}
}
func TestSponsorSocket(t *testing.T) {
	code := os.Getenv("VT_TEST_VOUCHER")
	if code == "" {
		t.Skip("optional real public voucher")
	}
	h := newHub("stun:voice.example")
	h.public = sponsorOrigin
	h.hostKey = token()
	if h.configure(nil) != nil {
		t.Fatal("config")
	}
	s := httptest.NewServer(h.serve(h.public))
	defer s.Close()
	dial := func(ip string) client {
		c, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(s.URL, "http"), http.Header{"X-Real-Ip": []string{ip}})
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { c.Close() })
		return client{c, t}
	}
	makeRoom := func() client {
		c := dial("192.0.2.3")
		c.send(command{Type: "create", Name: "host", Pass: code, Community: true})
		return c
	}
	a := makeRoom()
	created := a.want("created")
	if !created.Community || len(created.Invite) != 32 {
		t.Fatal("community")
	}
	b := dial("192.0.2.4")
	b.send(command{Type: "join", Invite: created.Invite, Name: "guest"})
	b.want("waiting")
	a.send(command{Type: "accept", To: a.want("request").ID})
	if !b.want("joined").Community {
		t.Fatal("guest")
	}
	a.want("offerTo")
	b.want("peer")
	empty := makeRoom()
	empty.want("created")
	if makeRoom().want("error").Code != "rate_limit" {
		t.Fatal("per-network")
	}
	private := dial("192.0.2.6")
	private.send(command{Type: "create", Name: "untrusted", HostKey: code})
	if private.want("error").Code != "host_key" {
		t.Fatal("public/private")
	}
	h.sweepCommunity(time.Now().Add(21 * time.Minute))
	if empty.want("error").Code != "community_timeout" {
		t.Fatal("idle")
	}
	if h.summary()["community"] != 1 {
		t.Fatal("active room must survive")
	}
	h.sweepCommunity(time.Now().Add(9 * time.Hour))
	if b.want("error").Code != "community_timeout" {
		t.Fatal("max age")
	}
	if h.meter.created.Load() != 2 || h.meter.rx.Load() == 0 || h.meter.tx.Load() == 0 {
		t.Fatal("counters")
	}
}
func TestNodeAdministration(t *testing.T) {
	d := stationTestDir(t)
	s, e := newStation(d, nil)
	if e != nil {
		t.Fatal(e)
	}
	h := newHub("")
	h.public = sponsorOrigin
	h.hostKey = token()
	if e = h.configure(s); e != nil {
		t.Fatal(e)
	}
	p := &stationClient{name: "owner", admin: true}
	s.clients[p.name] = p
	c := instruction{Mode: "serverPassword", Secret: "test-new-entry-29"}
	if s.accountCommand(p, c)["error"] == nil {
		t.Fatal("reconfirmation required")
	}
	c.AdminKey = s.admin
	p.admin = false
	if s.accountCommand(p, c)["error"] == nil {
		t.Fatal("admin required")
	}
	p.admin = true
	if s.accountCommand(p, c)["error"] != nil {
		t.Fatal("change password")
	}
	c.Mode = "hostSecret"
	c.Secret = token()
	if s.accountCommand(p, c)["error"] != nil || h.privateMatch(h.hostKey) || !h.privateMatch(c.Secret) {
		t.Fatal("rotate")
	}
	c.Mode = "community"
	c.Closed = true
	if s.accountCommand(p, c)["error"] != nil || h.config.Enabled {
		t.Fatal("disable")
	}
	bytes, _ := json.Marshal(s.summary())
	if strings.Contains(string(bytes), c.Secret) || strings.Contains(string(bytes), s.pass) || strings.Contains(string(bytes), s.admin) {
		t.Fatal("secret leak")
	}
	restored, e := newStation(d, nil)
	if e != nil {
		t.Fatal(e)
	}
	h2 := newHub("")
	h2.public = sponsorOrigin
	h2.hostKey = h.hostKey
	if h2.configure(restored) != nil || h2.config.Enabled || !h2.privateMatch(c.Secret) || restored.pass != "test-new-entry-29" {
		t.Fatal("persistence")
	}
}
func TestSizedPageAndDailyCounters(t *testing.T) {
	h := newHub("")
	h.public = sponsorOrigin
	mux := h.siteHandler(stationTestDir(t), func(w http.ResponseWriter, r *http.Request) { _, _ = w.Write(make([]byte, 24576)) })
	now := time.Now()
	w := httptest.NewRecorder()
	mux(w, httptest.NewRequest("GET", "/", nil))
	if time.Since(now) < 110*time.Millisecond || h.meter.pages.Load() != 24576 {
		t.Fatal("page not paced")
	}
	s := &station{dir: stationTestDir(t), coordinator: h, router: &audioRouter{traffic: &trafficConn{}}}
	s.sampleTraffic(now)
	s.sampleTraffic(now.Add(2 * time.Second))
	s.saveTraffic()
	restored := &station{dir: s.dir}
	restored.loadTraffic()
	if len(restored.days) != 1 || restored.days[0].Pages != 24576 {
		t.Fatal("daily usage")
	}
}

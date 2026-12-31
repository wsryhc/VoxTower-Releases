package main

import (
	"encoding/base64"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestBoundAdminLifecycle(t *testing.T) {
	dir := stationTestDir(t)
	var s *station
	restart := func() {
		t.Helper()
		var e error
		s, e = newStation(dir, nil)
		if e != nil {
			t.Fatal(e)
		}
	}
	restart()
	name := "owner"
	c := instruction{Mode: "register", Secret: "long-password", BindAdmin: true}
	login := func(key bool) *stationClient {
		t.Helper()
		p := accessClient(name)
		p.admin = key
		if msg := s.authorize(p, c); msg != "" {
			t.Fatal(msg)
		}
		return p
	}
	p := login(false)
	if p.admin || s.bound(name) {
		t.Fatal("unauthenticated binding")
	}
	restart()
	c.Mode = "login"
	c.BindAdmin = false
	p = login(true)
	if !p.admin || s.bound(name) {
		t.Fatal("session-only administration")
	}
	restart()
	c.BindAdmin = true
	p = login(true)
	if !s.bound(name) {
		t.Fatal("not bound")
	}
	s.controlView(p)
	frames := drainAccess(p)
	if strings.Contains(frames, s.admin) || strings.Contains(frames, s.db.Accounts[name].Binding) {
		t.Fatal("management credential disclosed")
	}
	disk, _ := os.ReadFile(filepath.Join(dir, "channels.json"))
	if strings.Contains(string(disk), s.admin) {
		t.Fatal("key persisted")
	}
	restart()
	c.BindAdmin = false
	p = login(false)
	if !p.admin {
		t.Fatal("no administration after restart")
	}
	if s.accountCommand(p, instruction{Mode: "issue", To: name})["error"] == nil {
		t.Fatal("unprotected reset of admin")
	}
	if s.accountCommand(p, instruction{Mode: "change", Current: c.Secret, Secret: "new-password"})["error"] != nil {
		t.Fatal("change")
	}
	c.Secret = "new-password"
	restart()
	p = login(false)
	if !p.admin {
		t.Fatal("normal change lost binding")
	}
	result := s.accountCommand(p, instruction{Mode: "backup", Current: c.Secret})
	if msg := s.recoverAccount(accessClient(name), instruction{Code: result["code"].(string), Secret: "recovered-pass"}); msg != "" {
		t.Fatal(msg)
	}
	c.Secret = "recovered-pass"
	p = login(false)
	if p.admin || s.bound(name) {
		t.Fatal("reset retained binding")
	}
	restart()
	c.BindAdmin = true
	p = login(true)
	revoke := instruction{Mode: "unbind", To: name, AdminKey: "wrong"}
	if s.accountCommand(p, revoke)["error"] == nil || !s.bound(name) {
		t.Fatal("revoked without key")
	}
	revoke.AdminKey = s.admin
	if s.accountCommand(p, revoke)["error"] != nil || s.bound(name) || s.clients[name] != nil {
		t.Fatal("revoke unsuccessful")
	}
	p = login(true)
	previous := s.admin
	keyPath := filepath.Join(dir, "admin.key")
	if e := os.WriteFile(keyPath, []byte(token()), 0600); e != nil {
		t.Fatal(e)
	}
	restart()
	if login(false).admin || s.db.Accounts[name].Binding != "" {
		t.Fatal("rotation did not revoke")
	}
	if e := os.WriteFile(keyPath, []byte(previous), 0600); e != nil {
		t.Fatal(e)
	}
	restart()
	if login(false).admin {
		t.Fatal("stale binding restored")
	}
	guest := accessClient("other")
	guest.admin = true
	if msg := s.authorize(guest, instruction{Mode: "guest", BindAdmin: true}); msg != "" || s.bound(guest.name) {
		t.Fatal("guest binding")
	}
	if s.accountCommand(guest, instruction{Mode: "upgrade", Secret: "other-password", BindAdmin: true})["error"] != nil || !s.bound(guest.name) {
		t.Fatal("guest upgrade binding")
	}
}

func TestManagementArchiveAndPolicy(t *testing.T) {
	dir := stationTestDir(t)
	s, e := newStation(dir, nil)
	if e != nil {
		t.Fatal(e)
	}
	admin, g := accessClient("owner"), accessClient("guest")
	admin.admin = true
	for _, p := range []*stationClient{admin, g} {
		if msg := s.authorize(p, instruction{}); msg != "" {
			t.Fatal(msg)
		}
	}
	manage := func(p *stationClient, c instruction, ok bool) {
		t.Helper()
		if r := s.accountCommand(p, c); (r["error"] == nil) != ok {
			t.Fatalf("%v %v", c.Mode, r["error"])
		}
	}
	for _, key := range []string{"text:综合", "voice:大厅", "text:不存在"} {
		manage(admin, instruction{Mode: "archive", To: key}, false)
	}
	s.action(g, instruction{Type: "voice", Channel: "游戏", Publish: true})
	s.action(g, instruction{Type: "text", Channel: "组队"})
	s.action(admin, instruction{Type: "text", Channel: "组队"})
	for i := 0; i < 32; i++ {
		if msg := s.action(g, instruction{Type: "message", Channel: "组队", Text: "test"}); msg != "" {
			t.Fatal(msg)
		}
	}
	for _, key := range []string{"text:组队", "voice:游戏"} {
		manage(g, instruction{Mode: "archive", To: key}, false)
		manage(admin, instruction{Mode: "archive", To: key}, true)
	}
	if g.voice != "" || g.text != "综合" || s.action(admin, instruction{Type: "message", Channel: "组队", Text: "blocked"}) == "" {
		t.Fatal("active archive")
	}
	if s.action(g, instruction{Type: "text", Channel: "组队"}) == "" || s.action(admin, instruction{Type: "voice", Channel: "游戏"}) == "" {
		t.Fatal("archive access")
	}
	limits := instruction{Mode: "content", Limits: &contentPolicy{Lines: 25, Minutes: 15, Quota: 25, FileMiB: 5, MembersUpload: true, UploadsOff: true}}
	manage(g, limits, false)
	manage(admin, instruction{Mode: "content", Limits: &contentPolicy{Lines: -1}}, false)
	manage(admin, limits, true)
	// A V24/V25 editor does not send the two new fields.
	manage(admin, instruction{Mode: "content", Limits: &contentPolicy{Lines: 25, Minutes: 15, Quota: 25, UploadsOff: true}}, true)
	s, e = newStation(dir, nil)
	if e != nil {
		t.Fatal(e)
	}
	if s.db.limits() != *limits.Limits || len(s.db.History["组队"]) != 25 || !s.db.Gates["text:组队"].Archived {
		t.Fatal("archive persistence")
	}
	admin = accessClient("owner")
	admin.admin = true
	if msg := s.authorize(admin, instruction{}); msg != "" {
		t.Fatal(msg)
	}
	manage(admin, instruction{Mode: "restore", To: "text:组队"}, true)
	s.action(admin, instruction{Type: "text", Channel: "组队"})
	file := instruction{Type: "upload", Text: "a.txt", Channel: "组队", Data: base64.StdEncoding.EncodeToString([]byte("a"))}
	if s.action(admin, file) == "" {
		t.Fatal("upload not blocked")
	}
	limits.Limits.UploadsOff = false
	manage(admin, limits, true)
	if msg := s.action(admin, file); msg != "" {
		t.Fatal(msg)
	}
	m := s.db.History[admin.text][24]
	if m.Expires-m.Sent < 899 || m.Expires-m.Sent > 901 {
		t.Fatal("attachment duration")
	}
	info, _ := json.Marshal(s.summary())
	if strings.Contains(string(info), "a.txt") || !strings.Contains(string(info), "\"bytes\":1") {
		t.Fatal("overview")
	}
}

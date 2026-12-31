package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestAccountLifecycle(t *testing.T) {
	dir := stationTestDir(t)
	s, err := newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	admin := accessClient("owner")
	admin.admin = true
	u := accessClient("player")
	g := accessClient("other")
	for _, q := range []*stationClient{admin, u, g} {
		if msg := s.authorize(q, instruction{}); msg != "" {
			t.Fatal(msg)
		}
	}
	cmd := func(p *stationClient, c instruction, ok bool) frame {
		t.Helper()
		result := s.accountCommand(p, c)
		if (result["error"] == nil) != ok {
			t.Fatalf("%s expected %v: %v", c.Mode, ok, result["error"])
		}
		return result
	}
	policy := instruction{Mode: "policy", Guests: "listen", Closed: true}
	cmd(u, policy, false)
	if msg := s.action(u, instruction{Type: "voice", Channel: "大厅", Publish: true}); msg != "" {
		t.Fatal(msg)
	}
	cmd(admin, policy, true)
	if u.publish || !s.flag(u, "noFiles") || !s.flag(u, "readOnly") {
		t.Fatal("live guest limits")
	}
	old, newPw, reset := "guest-password", "new-password", "reset-password"
	upgrade := instruction{Mode: "upgrade", Secret: old}
	cmd(u, upgrade, false)
	if s.authorize(accessClient("blocked"), instruction{Mode: "register", Secret: old}) == "" {
		t.Fatal("signup bypass")
	}
	policy.Closed = false
	policy.Guests = "limited"
	cmd(admin, policy, true)
	seat := u.seat
	cmd(u, upgrade, true)
	if !u.registered || u.seat != seat || s.flag(u, "noFiles") {
		t.Fatal("in-place registration")
	}
	cmd(u, upgrade, false)
	if msg := s.action(admin, instruction{Type: "access", Channel: "组队", Kind: "text", Private: true, Members: true}); msg != "" {
		t.Fatal(msg)
	}
	if s.allowed(g, "text:组队") || !s.allowed(u, "text:组队") {
		t.Fatal("members-only access")
	}
	policy.Guests = "members"
	cmd(admin, policy, true)
	if s.clients[g.name] != nil || s.authorize(accessClient("guest"), instruction{}) == "" {
		t.Fatal("guest access was not closed")
	}
	for _, c := range []instruction{{Type: "group", Name: "friends"}, {Type: "assign", To: u.name, Group: "friends"}} {
		if msg := s.action(admin, c); msg != "" {
			t.Fatal(msg)
		}
	}
	issue := instruction{Mode: "issue", To: u.name}
	cmd(u, issue, false)
	cmd(u, instruction{Mode: "change", Secret: newPw, Current: "wrong"}, false)
	first := cmd(u, instruction{Mode: "backup", Current: old}, true)["code"].(string)
	cmd(u, instruction{Mode: "change", Secret: newPw, Current: old}, true)
	if s.db.Accounts[u.name].accepts(first) {
		t.Fatal("old code survived change")
	}
	second := cmd(u, instruction{Mode: "backup", Current: newPw}, true)["code"].(string)
	temp := cmd(admin, issue, true)["code"].(string)
	cmd(admin, instruction{Mode: "revoke", To: u.name}, true)
	if s.db.Accounts[u.name].accepts(temp) {
		t.Fatal("revoke failed")
	}
	temp = cmd(admin, issue, true)["code"].(string)
	a := s.db.Accounts[u.name]
	a.Expires = time.Now().Unix() - 1
	if a.accepts(temp) {
		t.Fatal("expired code accepted")
	}
	disk, _ := os.ReadFile(filepath.Join(dir, "channels.json"))
	for _, v := range []string{old, newPw, first, second, temp} {
		if strings.Contains(string(disk), v) {
			t.Fatal("credential leaked")
		}
	}
	s.controlView(admin)
	for _, raw := range []string{drainAccess(admin), drainAccess(u)} {
		if strings.Contains(raw, temp) || strings.Contains(raw, second) || strings.Contains(raw, a.Recovery) {
			t.Fatal("credentials disclosed")
		}
	}
	if msg := s.recoverAccount(accessClient("player"), instruction{Code: temp, Secret: reset}); msg != "" {
		t.Fatal(msg)
	}
	if s.clients[u.name] != nil || len(u.terminal) != 1 {
		t.Fatal("old session active")
	}
	if msg := s.recoverAccount(accessClient("player"), instruction{Code: temp, Secret: newPw}); msg == "" {
		t.Fatal("replay")
	}
	s, err = newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	u = accessClient("player")
	if msg := s.authorize(u, instruction{Mode: "login", Secret: reset}); msg != "" {
		t.Fatal(msg)
	}
	if s.group(u) != "friends" || s.db.Guests != "members" || s.db.Accounts[u.name].accepts(second) {
		t.Fatal("lost restrictions or stale code")
	}
	third := cmd(u, instruction{Mode: "backup", Current: reset}, true)["code"].(string)
	s, err = newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	if msg := s.recoverAccount(accessClient(u.name), instruction{Code: third, Secret: "final-password"}); msg != "" {
		t.Fatal(msg)
	}
	if s.db.Accounts[u.name].accepts(third) {
		t.Fatal("self-service code still valid")
	}
}

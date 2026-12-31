package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func accessClient(name string) *stationClient {
	return &stationClient{name: name, chat: true, memberID: token(), out: make(chan []byte, 256), terminal: make(chan []byte, 1)}
}
func drainAccess(p *stationClient) string {
	var buf strings.Builder
	for len(p.out) > 0 {
		buf.Write(<-p.out)
	}
	return buf.String()
}
func TestStationAccessLifecycle(t *testing.T) {
	dir := stationTestDir(t)
	s, e := newStation(dir, nil)
	if e != nil {
		t.Fatal(e)
	}
	admin := accessClient("管理")
	admin.admin = true
	user, guest := accessClient("Player"), accessClient("visitor")
	guest.ip = "192.0.2.41"
	auth := instruction{Mode: "register", Secret: "private-user-pass"}
	for p, c := range map[*stationClient]instruction{admin: {}, user: auth, guest: {}} {
		if msg := s.authorize(p, c); msg != "" {
			t.Fatal(msg)
		}
	}
	run := func(p *stationClient, c instruction, ok bool) {
		t.Helper()
		s.prepareSecret(p, &c)
		if msg := s.action(p, c); (msg == "") != ok {
			t.Fatalf("%s %s: success expected %v, got %s", p.name, c.Type, ok, msg)
		}
	}
	run(guest, instruction{Type: "control"}, false)
	run(guest, instruction{Type: "group", Name: "权限"}, false)
	run(admin, instruction{Type: "group", Name: "朋友", Permit: []string{"broadcast", "moderate", "chat"}}, true)
	assign := instruction{Type: "assign", Group: "朋友", To: user.name}
	run(admin, assign, true)
	run(admin, instruction{Type: "dropGroup", Name: "朋友"}, false)
	run(admin, instruction{Type: "access", Kind: "text", Channel: "综合", Private: true}, false)
	text := instruction{Type: "access", Kind: "text", Channel: "组队", Private: true, Allowed: []string{"朋友"}, Category: "赛事", Secret: "private-room-pass"}
	drainAccess(guest)
	run(admin, text, true)
	drainAccess(guest) // Voice channel is still public until the next operation.
	run(admin, instruction{Type: "access", Kind: "voice", Channel: "游戏", Private: true, Allowed: text.Allowed}, true)
	run(admin, instruction{Type: "configureVoice", Channel: "游戏", Rule: &voiceRule{Broadcast: true}}, true)
	join := instruction{Type: "text", Channel: "组队", Secret: text.Secret}
	run(guest, join, false)
	run(user, instruction{Type: "text", Channel: "组队", Secret: "incorrect"}, false)
	run(admin, instruction{Type: "text", Channel: "组队"}, true)
	drainAccess(user)
	run(admin, instruction{Type: "message", Channel: "组队", Text: "hidden-message"}, true)
	if frames := drainAccess(user); strings.Contains(frames, "hidden-message") || strings.Contains(frames, "activity") {
		t.Fatal("locked text notified")
	}
	run(user, join, true)
	if !strings.Contains(drainAccess(user), "hidden-message") {
		t.Fatal("missing history")
	}
	run(user, instruction{Type: "pin", Channel: "组队", ID: s.db.History["组队"][0].ID}, true)
	run(guest, instruction{Type: "voice", Channel: "游戏"}, false)
	run(user, instruction{Type: "voice", Channel: "游戏", Publish: true}, true)
	if !user.publish {
		t.Fatal("broadcast privilege")
	}
	run(user, instruction{Type: "move", Channel: "游戏", To: guest.name, Member: guest.memberID}, false)
	run(user, instruction{Type: "kick", To: admin.name, Member: admin.memberID}, false)
	run(user, instruction{Type: "ban", To: guest.name, Member: guest.memberID}, false)
	frames := drainAccess(guest)
	for _, secret := range []string{"组队", "赛事", "游戏", "hidden-message", user.seat, "activity"} {
		if strings.Contains(frames, secret) {
			t.Fatalf("private data in guest projection: %s", secret)
		}
	}
	run(admin, instruction{Type: "group", Name: "朋友", Permit: []string{"listenOnly", "readOnly", "noPoke", "noFiles"}}, true)
	if user.publish || user.voice != "游戏" {
		t.Fatal("live voice downgrade")
	}
	for _, kind := range []string{"message", "upload", "download", "poke"} {
		run(user, instruction{Type: kind, Channel: "组队", Text: "hi", To: guest.name, Member: guest.memberID}, false)
	}
	assign.Group = ""
	run(admin, assign, true)
	if user.text != "综合" || user.voice != "" || user.seat != "" || len(user.unlocked) > 0 {
		t.Fatal("access not revoked")
	}
	run(admin, instruction{Type: "ban", To: guest.name, Member: guest.memberID, Hours: 1}, true)
	if s.clients[guest.name] != nil || s.blocked("someone", guest.ip) || !s.blocked("VISITOR", "") {
		t.Fatal("nickname ban scope")
	}
	run(admin, instruction{Type: "control"}, true)
	frames = drainAccess(admin)
	for _, secret := range []string{s.db.Accounts[user.name].Hash, s.db.Gates["text:组队"].Hash, auth.Secret, text.Secret} {
		if strings.Contains(frames, secret) {
			t.Fatal("credentials returned")
		}
	}
	disk, _ := os.ReadFile(filepath.Join(dir, "channels.json"))
	if strings.Contains(string(disk), auth.Secret) || strings.Contains(string(disk), text.Secret) {
		t.Fatal("plaintext")
	}
	s, e = newStation(dir, nil)
	if e != nil {
		t.Fatal(e)
	}
	if len(s.db.Log) < 5 || !s.blocked(guest.name, "") || s.db.Gates["text:组队"].Category != "赛事" {
		t.Fatal("lost permissions on restart")
	}
	if s.authorize(accessClient("player"), instruction{}) == "" {
		t.Fatal("guest took registered name")
	}
	if s.authorize(accessClient(user.name), instruction{Mode: "login", Secret: "wrong"}) == "" {
		t.Fatal("accepted wrong password")
	}
	auth.Mode = "login"
	if msg := s.authorize(accessClient(user.name), auth); msg != "" {
		t.Fatal(msg)
	}
	run(admin, instruction{Type: "unban", ID: s.db.Bans[0].ID}, true)
	guest = accessClient("visitor")
	guest.ip = "192.0.2.41"
	if msg := s.authorize(guest, instruction{}); msg != "" {
		t.Fatal(msg)
	}
	run(admin, instruction{Type: "ban", To: guest.name, Member: guest.memberID, BlockIP: true}, true)
	if !s.blocked("someone", guest.ip) {
		t.Fatal("IP ban missing")
	}
	s.db.Bans[0].Until = time.Now().Unix() - 1
	if s.blocked(guest.name, guest.ip) {
		t.Fatal("expired ban")
	}
}

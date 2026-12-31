package main

import (
	"strings"
	"testing"
)

func TestAccountReadIndex(t *testing.T) {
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
	const room = "组队"
	join := func(name, mode string) *stationClient {
		t.Helper()
		p := accessClient(name)
		p.syncRead = true
		if msg := s.authorize(p, instruction{Mode: mode, Secret: "long-login-pass"}); msg != "" {
			t.Fatal(msg)
		}
		return p
	}
	run := func(p *stationClient, c instruction) {
		t.Helper()
		s.prepareSecret(p, &c)
		if msg := s.action(p, c); msg != "" {
			t.Fatal(msg)
		}
	}
	post := func(p *stationClient, body, reply string) stationMessage {
		t.Helper()
		run(p, instruction{Type: "message", Text: body, Channel: room, Reply: reply})
		list := s.db.History[room]
		return list[len(list)-1]
	}
	read := func(p *stationClient, id string) {
		t.Helper()
		run(p, instruction{Type: "read", Read: map[string]string{room: id}})
	}
	peer := join("peer", "guest")
	run(peer, instruction{Type: "text", Channel: room})
	post(peer, "before register", "")
	first := join("player", "register")
	if len(s.pending(first, room)["items"].([]frame)) != 0 {
		t.Fatal("old messages unread on registration")
	}
	run(first, instruction{Type: "text", Channel: room})
	parent := post(first, "question", "")
	read(first, parent.ID)
	delete(s.clients, first.name)
	reply := post(peer, "offline-reply", parent.ID)
	mention := post(peer, "@player hello", "")
	removed := post(peer, "removed", "")
	run(peer, instruction{Type: "recall", Channel: room, ID: removed.ID})
	restart()
	second := join("player", "login")
	frames := drainAccess(second)
	if !strings.Contains(frames, reply.ID) || strings.Contains(frames, "offline-reply") {
		t.Fatal("missing notification or body leak")
	}
	unread := s.pending(second, room)["items"].([]frame)
	if len(unread) != 2 || unread[0]["mention"] != true || unread[1]["mention"] != true {
		t.Fatalf("reply, mention, recall %v", unread)
	}
	read(second, mention.ID)
	read(second, reply.ID)
	read(second, "unknown")
	if !s.flushRead() {
		t.Fatal("checkpoint failed")
	}
	restart()
	third := join("player", "login")
	if len(s.pending(third, room)["items"].([]frame)) != 0 {
		t.Fatal("stale cursor")
	}
	admin := join("owner", "guest")
	admin.admin = true
	if s.action(admin, instruction{Type: "read", Read: map[string]string{room: reply.ID}}) == "" {
		t.Fatal("guest wrote checkpoint")
	}
	run(admin, instruction{Type: "access", Kind: "text", Channel: room, Secret: "channel-secret"})
	run(admin, instruction{Type: "text", Channel: room})
	drainAccess(third)
	hidden := post(admin, "secret-body", "")
	if strings.Contains(drainAccess(third), hidden.ID) {
		t.Fatal("locked event")
	}
	read(third, hidden.ID)
	if s.db.Cursors[room][third.name] >= hidden.Seq {
		t.Fatal("locked read advanced")
	}
	delete(s.clients, third.name)
	fourth := join("player", "login")
	if strings.Contains(drainAccess(fourth), hidden.ID) {
		t.Fatal("locked login disclosed message")
	}
	run(fourth, instruction{Type: "text", Channel: room, Secret: "channel-secret"})
	if !strings.Contains(drainAccess(fourth), hidden.ID) {
		t.Fatal("missing history after unlock")
	}
	run(admin, instruction{Type: "access", Kind: "text", Channel: room, Private: true})
	if fourth.text == room || fourth.indexed[room] {
		t.Fatal("revoked access kept sync rights")
	}
	run(admin, instruction{Type: "access", Kind: "text", Channel: room, Reset: true})
	if result := s.accountCommand(admin, instruction{Mode: "content", Limits: &contentPolicy{Lines: 25, Minutes: 15, Quota: 25}}); result["error"] != nil {
		t.Fatal(result)
	}
	for i := 0; i < 26; i++ {
		post(admin, "trim", "")
	}
	info := s.pending(fourth, room)
	if info["gap"] != true || len(info["items"].([]frame)) != 25 {
		t.Fatal("missing trim boundary")
	}
	run(admin, instruction{Type: "remove", Kind: "text", Channel: room})
	if s.db.Cursors[room] != nil {
		t.Fatal("deleted channel kept cursors")
	}
	run(admin, instruction{Type: "add", Kind: "text", Channel: room})
	if s.db.Cursors[room][fourth.name] != 0 {
		t.Fatal("recreated channel inherited cursor")
	}
}
func TestExplicitHandoff(t *testing.T) {
	s, err := newStation(stationTestDir(t), nil)
	if err != nil {
		t.Fatal(err)
	}
	first := accessClient("account")
	c := instruction{Mode: "register", Secret: "current-password"}
	if msg := s.authorize(first, c); msg != "" {
		t.Fatal(msg)
	}
	s.joinVoice(first, "大厅", true)
	old := first.seat
	s.joinVoice(first, "游戏", false)
	if s.action(first, instruction{Type: "voice", Channel: "大厅", Seat: old, Publish: true}) == "" || first.voice != "游戏" {
		t.Fatal("stale repair moved user")
	}
	c.Mode = "login"
	if s.authorize(accessClient(first.name), c) == "" {
		t.Fatal("implicit takeover")
	}
	c.Takeover = true
	c.Secret = "wrong"
	if s.authorize(accessClient(first.name), c) == "" || len(first.terminal) > 0 {
		t.Fatal("wrong password disconnected current user")
	}
	if s.authorize(accessClient(first.name), instruction{Mode: "guest", Takeover: true}) == "" {
		t.Fatal("guest takeover")
	}
	second := accessClient(first.name)
	c.Secret = "current-password"
	if msg := s.authorize(second, c); msg != "" {
		t.Fatal(msg)
	}
	if first.voice != "" || len(first.terminal) != 1 || s.clients[first.name] != second || second.voice != "" || second.publish {
		t.Fatal("handoff state")
	}
}

package main

import (
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func TestStationVoiceRules(t *testing.T) {
	dir := stationTestDir(t)
	s, err := newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	client := func(name string, admin bool) *stationClient {
		p := &stationClient{name: name, memberID: name, admin: admin, out: make(chan []byte, 64), text: "综合"}
		s.clients[name] = p
		return p
	}
	a, b, c := client("a", true), client("b", false), client("c", false)
	must := func(p *stationClient, i instruction) {
		t.Helper()
		if msg := s.action(p, i); msg != "" {
			t.Fatal(msg)
		}
	}
	deny := func(p *stationClient, i instruction) {
		t.Helper()
		if s.action(p, i) == "" {
			t.Fatalf("unexpected success: %s", i.Type)
		}
	}
	rule := voiceRule{Capacity: 2}
	room := instruction{Type: "createVoice", Channel: "组队语音", Rule: &rule}
	deny(b, room)
	must(a, room)
	deny(a, room)
	join := instruction{Type: "voice", Channel: room.Channel, Publish: true}
	must(a, join)
	must(b, join)
	s.joinVoice(c, "大厅", true)
	before := c.seat
	deny(c, join)
	deny(a, instruction{Type: "move", To: c.name, Channel: room.Channel})
	if c.seat != before || !c.publish {
		t.Fatal("full channel broke existing seat")
	}
	must(b, join)
	room.Type = "configureVoice"
	deny(c, room)
	for _, bad := range []int{-1, 1, 21} {
		rule.Capacity = bad
		deny(a, room)
	}
	rule.Capacity = 2
	rule.Broadcast = true
	old := b.seat
	must(a, room)
	if b.track != nil || b.publish || old == b.seat || !a.publish {
		t.Fatal("publisher was not revoked")
	}
	must(b, join)
	if b.publish || b.track != nil {
		t.Fatal("client bypassed broadcast rule")
	}
	rule.Temporary = true
	deny(a, room)
	room.Type = "createVoice"
	room.Channel = "一局即散"
	room.Publish = true
	must(a, room)
	if a.voice != room.Channel || !a.publish {
		t.Fatal("creator must join")
	}
	must(c, instruction{Type: "voice", Channel: room.Channel, Publish: true})
	must(a, instruction{Type: "message", Channel: "综合", Text: "在吗"})
	snap, err := newStation(dir, nil)
	if err != nil || snap.db.VoiceRules[join.Channel].Capacity != 2 || !snap.db.VoiceRules[join.Channel].Broadcast || slices.Contains(snap.db.Voice, room.Channel) || len(snap.db.History["综合"]) != 1 {
		t.Fatal("snapshot", err)
	}
	must(a, join)
	must(a, instruction{Type: "quiet", To: c.name})
	if !slices.Contains(s.db.Voice, room.Channel) {
		t.Fatal("occupied temporary room removed")
	}
	must(a, instruction{Type: "eject", To: c.name, Member: c.memberID, Seat: c.seat})
	if slices.Contains(s.db.Voice, room.Channel) {
		t.Fatal("empty temporary room survived eject")
	}
	must(a, room)
	s.clearVoice(a)
	delete(s.clients, a.name)
	s.state()
	if slices.Contains(s.db.Voice, room.Channel) {
		t.Fatal("temporary room survived disconnect")
	}
}

func TestVoiceLegacyArchive(t *testing.T) {
	dir := stationTestDir(t)
	if err := os.WriteFile(filepath.Join(dir, "channels.json"), []byte(`{"Text":["聊天"],"Voice":["客厅"],"History":{}}`), 0600); err != nil {
		t.Fatal(err)
	}
	s, err := newStation(dir, nil)
	if err != nil || s.db.VoiceRules["客厅"] != (voiceRule{}) {
		t.Fatal("legacy migration", err)
	}
}

package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestChatLifecycle(t *testing.T) {
	dir := stationTestDir(t)
	s, err := newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	user := func(name string, admin bool) *stationClient {
		q := &stationClient{name: name, memberID: token(), text: "综合", chat: true, admin: admin, out: make(chan []byte, 40)}
		s.clients[name] = q
		return q
	}
	a, b, mod := user("甲", false), user("乙", false), user("管理员", true)
	b.text = "组队"
	send := func(p *stationClient, kind, id, text, reply string, ok bool) {
		t.Helper()
		msg := s.action(p, instruction{Type: kind, Channel: p.text, Text: text, ID: id, Reply: reply, Data: "YWJj"})
		if (msg == "") != ok {
			t.Fatalf("unexpected result %s: %s", kind, msg)
		}
	}
	send(a, "message", "", "@乙 机密文字", "", true)
	first := s.db.History[a.text][0]
	var activity frame
	raw := <-b.out
	if json.Unmarshal(raw, &activity) != nil || activity["mention"] != true || strings.Contains(string(raw), "机密") || activity["type"] != "activity" {
		t.Fatal("incorrect channel notification")
	}
	if first.ID == "" || first.Owner != a.memberID || first.Sent == 0 {
		t.Fatal("missing stamp")
	}
	send(b, "message", "", "跨频道回复", first.ID, false)
	send(b, "recall", first.ID, "", "", false)
	b.text = a.text
	send(b, "edit", first.ID, "替换", "", false)
	send(mod, "edit", first.ID, "替换", "", false)
	send(a, "edit", first.ID, "修改后", "", true)
	send(b, "message", "", "已读", first.ID, true)
	send(a, "pin", first.ID, "", "", false)
	send(mod, "pin", first.ID, "", "", true)
	copy, err := newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	list := copy.db.History[a.text]
	if len(list) != 2 || !list[0].Pinned || !list[0].Edited || list[1].Reply != first.ID || list[0].Text != "修改后" {
		t.Fatal("chat metadata lost")
	}
	a.memberID = token()
	send(a, "recall", first.ID, "", "", false)
	send(mod, "recall", first.ID, "", "", true)
	send(a, "message", "", "过期", first.ID, false)
	send(a, "upload", "", "doc.txt", "", true)
	f := s.db.History[a.text][2]
	send(a, "edit", f.ID, "renamed", "", false)
	send(a, "recall", f.ID, "", "", true)
	if _, err = os.Stat(filepath.Join(dir, "files", f.File+".blob")); !os.IsNotExist(err) {
		t.Fatal("attachment was not removed")
	}
	if s.action(b, instruction{Type: "download", File: f.File}) == "" {
		t.Fatal("withdrawn download")
	}
	raw, err = os.ReadFile(filepath.Join(dir, "channels.json"))
	if err != nil || strings.Contains(string(raw), "修改后") || strings.Contains(string(raw), "doc.txt") {
		t.Fatal("retained recalled body")
	}
	if mentions("@乙方", "乙") || !mentions("@乙，", "乙") {
		t.Fatal("bad mention match")
	}
}

package main

import (
	"slices"
	"strings"
	"testing"
)

func TestChannelLayout(t *testing.T) {
	dir := stationTestDir(t)
	s, err := newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	admin := &stationClient{admin: true}
	cmd := instruction{Type: "layout", Kind: "voice", Channel: "闲聊", Position: 1, Text: "组队"}
	if s.action(&stationClient{}, cmd) == "" {
		t.Fatal("accepted non-admin")
	}
	for _, pos := range []int{-1, 0, 3} {
		bad := cmd
		bad.Position = pos
		if s.action(admin, bad) == "" {
			t.Fatal("accepted bad position")
		}
	}
	bad := cmd
	bad.Text = "不存在"
	if s.action(admin, bad) == "" {
		t.Fatal("accepted unknown link")
	}
	bad = cmd
	bad.Channel = "大厅"
	if s.action(admin, bad) == "" {
		t.Fatal("moved default")
	}
	must := func(c instruction) {
		t.Helper()
		if msg := s.action(admin, c); msg != "" {
			t.Fatal(msg)
		}
	}
	must(cmd)
	topic := instruction{Type: "layout", Kind: "text", Channel: "组队", Position: 1, Text: "开黑集合"}
	must(topic)
	for _, v := range []string{strings.Repeat("名", 97), "a\nb"} {
		topic.Text = v
		if s.action(admin, topic) == "" {
			t.Fatal("accepted invalid topic")
		}
	}
	s, err = newStation(dir, nil)
	if err != nil || !slices.Equal(s.db.Voice, []string{"大厅", "闲聊", "游戏"}) || s.db.LinkedText["闲聊"] != "组队" || s.db.Topics["组队"] != "开黑集合" {
		t.Fatal("lost layout after restart", err)
	}
	s.db.Voice = append(s.db.Voice, "临时")
	s.db.setRule("临时", voiceRule{Temporary: true})
	s.db.LinkedText["临时"] = "组队"
	snapshot := s.db.persistent()
	if snapshot.LinkedText["临时"] != "" || s.db.LinkedText["临时"] == "" {
		t.Fatal("temporary link leaked or changed live state")
	}
	s.removeVacant()
	if s.db.LinkedText["临时"] != "" {
		t.Fatal("stale temporary link")
	}
	must(instruction{Type: "remove", Kind: "text", Channel: "组队"})
	if len(s.db.LinkedText) != 0 || len(s.db.Topics) != 0 {
		t.Fatal("orphaned layout")
	}
}

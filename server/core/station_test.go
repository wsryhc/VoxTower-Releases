package main

import (
	"encoding/base64"
	"github.com/gorilla/websocket"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestStationLogin(t *testing.T) {
	s, e := newStation(stationTestDir(t), nil)
	if e != nil {
		t.Fatal(e)
	}
	srv := httptest.NewServer(s.serve("https://voice.example"))
	defer srv.Close()
	enter := func(name, password, key, expect string) *websocket.Conn {
		t.Helper()
		conn, _, e := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(srv.URL, "http"), nil)
		if e != nil {
			t.Fatal(e)
		}
		t.Cleanup(func() { conn.Close() })
		conn.SetReadDeadline(time.Now().Add(4 * time.Second))
		if conn.WriteJSON(instruction{Type: "login", Name: name, Password: password, AdminKey: key}) != nil {
			t.Fatal("login")
		}
		var event frame
		if conn.ReadJSON(&event) != nil || event["type"] != expect {
			t.Fatalf("expected %s", expect)
		}
		return conn
	}
	enter("guest", "incorrect", "", "denied")
	enter("guest", s.pass, "incorrect", "denied")
	enter("admin", s.pass, s.admin, "welcome")
	enter("ADMIN", s.pass, "", "denied")
	guest := enter("guest", s.pass, "", "welcome")
	if guest.WriteJSON(instruction{Type: "add", Kind: "voice", Channel: "private"}) != nil {
		t.Fatal("send")
	}
	for _, expected := range []string{"state", "history", "warning"} {
		var event frame
		if guest.ReadJSON(&event) != nil || event["type"] != expected {
			t.Fatal(expected)
		}
	}
}
func TestStationData(t *testing.T) {
	dir := stationTestDir(t)
	s, err := newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	user := func(name string, admin bool) *stationClient {
		p := &stationClient{name: name, admin: admin, text: s.db.Text[0], out: make(chan []byte, 200)}
		s.clients[name] = p
		return p
	}
	p, q := user("a", true), user("b", false)
	for _, cmd := range []string{"add", "remove", "quiet", "move", "kick"} {
		if s.action(q, instruction{Type: cmd, Channel: "test", To: "a", Kind: "text"}) == "" {
			t.Fatal("guest " + cmd)
		}
	}
	if s.action(p, instruction{Type: "add", Kind: "text", Channel: "test"}) != "" {
		t.Fatal("add")
	}
	if s.action(p, instruction{Type: "remove", Kind: "text", Channel: p.text}) == "" {
		t.Fatal("remove default")
	}
	s.action(q, instruction{Type: "text", Channel: "test"})
	s.action(q, instruction{Type: "voice", Channel: "大厅", Publish: true})
	s.action(p, instruction{Type: "move", To: q.name, Channel: "游戏"})
	if q.voice != "游戏" || q.publish {
		t.Fatal("forced move cannot enable capture")
	}
	s.action(p, instruction{Type: "quiet", To: q.name})
	s.action(q, instruction{Type: "voice", Channel: "大厅", Publish: true})
	if q.track != nil || q.publish || !q.quiet {
		t.Fatal("muted publish")
	}
	if s.action(q, instruction{Type: "message", Text: "wrong", Channel: p.text}) == "" {
		t.Fatal("channel mismatch")
	}
	for i := 0; i < 102; i++ {
		if s.action(p, instruction{Type: "message", Channel: p.text, Text: "ok"}) != "" {
			t.Fatal("write")
		}
	}
	if len(s.db.History[p.text]) != maxHistory {
		t.Fatal("limit")
	}
	upload := instruction{Type: "upload", Channel: q.text, Text: "../admin.key", Data: base64.StdEncoding.EncodeToString([]byte("sample"))}
	if s.action(q, upload) == "" {
		t.Fatal("bad filename")
	}
	upload.Text = "文件.txt"
	if s.action(q, upload) != "" {
		t.Fatal("upload")
	}
	id := s.db.History[q.text][0].File
	if s.action(p, instruction{Type: "download", File: id}) == "" {
		t.Fatal("unrelated channel")
	}
	recovered, e := newStation(dir, nil)
	if e != nil || recovered.pass != s.pass || recovered.admin != s.admin || len(recovered.db.History[p.text]) != 100 || recovered.db.History[q.text][0].File != id {
		t.Fatal("persistence")
	}
	recovered.db.History[q.text][0].Expires = time.Now().Unix() - 5
	recovered.sweep()
	if _, err := os.Stat(filepath.Join(dir, "files", id+".blob")); !os.IsNotExist(err) {
		t.Fatal("expired file")
	}
	if s.action(p, instruction{Type: "remove", Kind: "text", Channel: "test"}) != "" || q.text != p.text {
		t.Fatal("delete")
	}
}

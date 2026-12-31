package main

import (
	"bytes"
	"encoding/base64"
	"testing"
	"time"
)

func TestChannelDelegation(t *testing.T) {
	dir := stationTestDir(t)
	s, e := newStation(dir, nil)
	if e != nil {
		t.Fatal(e)
	}
	a, d, q := accessClient("owner"), accessClient("mod"), accessClient("member")
	a.admin = true
	for _, p := range []*stationClient{a, d, q} {
		c := instruction{}
		if p == d {
			c.Mode = "register"
			c.Secret = "test-account-password"
		}
		if msg := s.authorize(p, c); msg != "" {
			t.Fatal(msg)
		}
	}
	check := func(p *stationClient, c instruction, ok bool) {
		t.Helper()
		if msg := s.action(p, c); (msg == "") != ok {
			t.Fatalf("%s: %s expected %v", c.Type, msg, ok)
		}
	}
	check(a, instruction{Type: "group", Name: "helpers"}, true)
	check(a, instruction{Type: "assign", To: d.name, Group: "helpers"}, true)
	grant := instruction{Type: "access", Kind: "voice", Channel: "游戏", Managers: []string{"helpers"}}
	check(d, grant, false)
	check(a, grant, true)
	check(q, instruction{Type: "voice", Channel: "大厅"}, true)
	op := instruction{Type: "eject", To: q.name, Member: q.memberID, Seat: q.seat}
	check(d, op, false)
	check(q, instruction{Type: "voice", Channel: "游戏"}, true)
	check(d, op, false)
	op.Seat = q.seat
	op.Type = "kick"
	check(d, op, false)
	op.Type = "quiet"
	check(d, op, true)
	if !q.localQuiet || q.quiet {
		t.Fatal("local mute")
	}
	s.joinVoice(q, "游戏", true)
	if q.publish {
		t.Fatal("mute evasion")
	}
	s.joinVoice(q, "大厅", true)
	if !q.publish || q.localQuiet {
		t.Fatal("mute leaked")
	}
	s.joinVoice(q, "游戏", true)
	op.Type = "eject"
	op.Seat = q.seat
	check(d, op, true)
	grant.Kind = "text"
	grant.Channel = q.text
	check(a, grant, true)
	check(q, instruction{Type: "message", Text: "hello", Channel: q.text}, true)
	pin := instruction{Type: "pin", ID: s.db.History[q.text][0].ID, Channel: q.text}
	check(d, pin, true)
	check(a, instruction{Type: "dropGroup", Name: "helpers"}, false)
	grant.Managers = []string{}
	check(a, grant, true)
	pin.Type = "unpin"
	check(d, pin, false)
	if _, e := newStation(dir, nil); e != nil {
		t.Fatal(e)
	}
}
func TestResumedAttachmentAndDailyTraffic(t *testing.T) {
	dir := stationTestDir(t)
	s, e := newStation(dir, nil)
	if e != nil {
		t.Fatal(e)
	}
	p := accessClient("member")
	p.text = s.db.Text[0]
	data := bytes.Repeat([]byte{3}, blockSize+4)
	c := instruction{Type: "upload", Mode: "part", Channel: p.text, ID: "2", Text: "resume.txt", Size: len(data), Digest: digestBytes(data), Data: base64.StdEncoding.EncodeToString(data[:blockSize])}
	if msg := s.action(p, c); msg != "" {
		t.Fatal(msg)
	}
	u := p.staging
	s.park(p)
	c.Data = ""
	c.Resume = "wrong"
	c.Offset = blockSize
	if s.action(p, c) == "" {
		t.Fatal("invalid receipt")
	}
	c.Resume = u.receipt
	q := accessClient("other")
	q.text = p.text
	if s.action(q, c) == "" {
		t.Fatal("different owner")
	}
	if msg := s.action(p, c); msg != "" {
		t.Fatal(msg)
	}
	c.Resume = ""
	c.Data = base64.StdEncoding.EncodeToString(data[blockSize:])
	if msg := s.action(p, c); msg != "" {
		t.Fatal(msg)
	}
	if len(s.db.History[p.text]) != 1 || s.db.History[p.text][0].Digest != c.Digest {
		t.Fatal("incomplete")
	}
	wire := &trafficConn{}
	s.router = &audioRouter{traffic: wire}
	for i := 1; i <= 32; i++ {
		wire.tx.Add(400)
		wire.rx.Add(90)
		s.sampleTraffic(s.sample.last.Add(24 * time.Hour))
	}
	s.saveTraffic()
	fresh, e := newStation(dir, nil)
	if e != nil || len(fresh.days) != 30 || fresh.days[29].Tx != 400 {
		t.Fatal("traffic persistence")
	}
}

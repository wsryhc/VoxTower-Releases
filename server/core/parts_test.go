package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"os"
	"testing"
	"time"
)

func TestStationParts(t *testing.T) {
	s, e := newStation(stationTestDir(t), nil)
	if e != nil {
		t.Fatal(e)
	}
	p := accessClient("reader")
	if err := s.authorize(p, instruction{}); err != "" {
		t.Fatal(err)
	}
	drainAccess(p)
	body := bytes.Repeat([]byte("file."), 500000)
	c := instruction{ID: "42", Type: "upload", Mode: "part", Channel: p.text, Text: "demo.bin", Digest: digestBytes(body), Size: len(body), Data: base64.StdEncoding.EncodeToString(body[:blockSize])}
	check := func(i instruction, ok bool) {
		t.Helper()
		if msg := s.action(p, i); (msg == "") != ok {
			t.Fatalf("offset %d: %s (want success %v)", i.Offset, msg, ok)
		}
	}
	check(c, false)
	s.db.Content = &contentPolicy{Lines: 100, Minutes: 60, Quota: 100}
	limits := s.db.limits()
	if limits.FileMiB != 2 || limits.MembersUpload {
		t.Fatal("legacy policy")
	}
	limits.FileMiB = 5
	limits.MembersUpload = true
	s.db.Content = &limits
	check(c, false)
	limits.MembersUpload = false
	check(c, true)
	if len(s.db.History[p.text]) != 0 || s.reserved(nil) != int64(len(body)) {
		t.Fatal("partial publish")
	}
	path := p.staging.path
	check(instruction{Type: "cancelUpload", ID: "42"}, true)
	if _, err := os.Stat(path); !os.IsNotExist(err) {
		t.Fatal("cancel")
	}
	check(c, true)
	p.staging.updated = time.Now().Add(-resumeTTL - time.Second)
	s.expireParts()
	if p.staging != nil {
		t.Fatal("expiry")
	}
	check(c, true)
	c.Offset = blockSize * 2
	check(c, false)
	c.Offset = 0
	check(c, true)
	check(instruction{Type: "text", Channel: "组队"}, true)
	if p.staging != nil {
		t.Fatal("change")
	}
	check(instruction{Type: "text", Channel: c.Channel}, true)
	bad := c
	bad.Size = blockSize
	check(bad, false)
	if len(s.db.History[p.text]) != 0 {
		t.Fatal("hash mismatch")
	}
	for i := 0; i < len(body); i += blockSize {
		c.Offset = i
		c.Data = base64.StdEncoding.EncodeToString(body[i:min(i+blockSize, len(body))])
		check(c, true)
	}
	msg := s.db.History[p.text][0]
	if msg.Digest != c.Digest || p.staging != nil {
		t.Fatal("finalization")
	}
	drainAccess(p)
	c = instruction{Type: "download", ID: "43", Mode: "part", Channel: p.text, File: msg.File}
	check(instruction{Type: "download", File: msg.File}, false)
	for i := 0; i < len(body); i += blockSize {
		c.Offset = i
		check(c, true)
		var reply struct {
			Data   []byte
			Offset int
			Digest string
		}
		if json.Unmarshal(<-p.out, &reply) != nil || reply.Offset != i || reply.Digest != msg.Digest || !bytes.Equal(reply.Data, body[i:min(i+blockSize, len(body))]) {
			t.Fatal("mismatch")
		}
	}
	check(instruction{Type: "text", Channel: "组队"}, true)
	originalChannel := c.Channel
	c.Channel = p.text
	check(c, false)
	// Expired completed uploads must also release their storage quota.
	s.db.History[originalChannel][0].Expires = time.Now().Add(-time.Minute).Unix()
	if s.sweep() != 0 {
		t.Fatal("expired attachment still uses storage")
	}
}
func TestMediaSnapshot(t *testing.T) {
	conn := &trafficConn{}
	s, e := newStation(stationTestDir(t), &audioRouter{traffic: conn})
	if e != nil {
		t.Fatal(e)
	}
	conn.rx.Add(2000)
	conn.tx.Add(3000)
	s.sampleTraffic(s.sample.last.Add(2 * time.Second))
	if s.health()["inBps"] != int64(8000) || s.health()["outBps"] != int64(12000) {
		t.Fatal("rates")
	}
}

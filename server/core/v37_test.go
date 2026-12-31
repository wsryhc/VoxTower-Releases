package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/pquerna/otp/totp"
)

func testPeer37(name string) *stationClient {
	return &stationClient{name: name, memberID: token(), device: "Web", since: time.Now(), out: make(chan []byte, 128), terminal: make(chan []byte, 1)}
}
func TestV37Management(t *testing.T) {
	dir := stationTestDir(t)
	s, err := newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	if err = newHub("").configure(s); err != nil {
		t.Fatal(err)
	}
	owner := testPeer37("owner")
	owner.admin = true
	if msg := s.authorize(owner, instruction{Mode: "register", Secret: "test account password", BindAdmin: true}); msg != "" {
		t.Fatal(msg)
	}
	if !s.bound(owner.name) {
		t.Fatal("binding")
	}
	visitor := testPeer37("member")
	if msg := s.authorize(visitor, instruction{}); msg != "" {
		t.Fatal(msg)
	}
	if s.accountCommand(visitor, instruction{Mode: "maintenance", Closed: true})["error"] == nil {
		t.Fatal("visitor")
	}
	if s.accountCommand(owner, instruction{Mode: "maintenance", Closed: true, Text: "test"})["error"] != nil {
		t.Fatal("maintenance")
	}
	if !strings.Contains(s.authorize(testPeer37("guest"), instruction{}), "test") {
		t.Fatal("maintenance admission")
	}
	if s.accountCommand(owner, instruction{Mode: "signOut", To: visitor.name, Member: "old"})["error"] == nil {
		t.Fatal("stale session")
	}
	if s.accountCommand(owner, instruction{Mode: "signOut", To: visitor.name, Member: visitor.memberID})["error"] != nil || len(s.clients) != 1 {
		t.Fatal("logout")
	}
	old, next := s.admin, token()
	if s.accountCommand(owner, instruction{Mode: "rotateAdmin", Secret: next, AdminKey: old})["error"] != nil || len(s.clients) != 0 {
		t.Fatal("rotation")
	}
	s, err = newStation(dir, nil)
	if err != nil {
		t.Fatal(err)
	}
	if s.admin != next || s.bound("owner") || s.db.Maintenance != "test" {
		t.Fatal("reboot")
	}
	b, _ := json.Marshal(s.summary())
	log, _ := json.Marshal(s.db.Log)
	for _, value := range []string{old, next, s.pass, "test account password"} {
		if bytes.Contains(b, []byte(value)) || bytes.Contains(log, []byte(value)) {
			t.Fatal("credential returned")
		}
	}
}
func TestV37CredentialsAndBackup(t *testing.T) {
	root := stationTestDir(t)
	dir := filepath.Join(root, "old")
	s, e := newStation(dir, nil)
	if e != nil {
		t.Fatal(e)
	}
	master := filepath.Join(root, "master")
	pass := filepath.Join(root, "backup.pass")
	host := filepath.Join(root, "host.key")
	if initPrivate(master, false) != nil || initPrivate(pass, false) != nil || initHostKey(host) != nil {
		t.Fatal("initialize")
	}
	t.Setenv("VOX_MASTER_FILE", master)
	if e = protectSecrets(dir, host); e != nil {
		t.Fatal(e)
	}
	for _, path := range []string{host, filepath.Join(dir, "password.txt"), filepath.Join(dir, "admin.key")} {
		b, _ := os.ReadFile(path)
		if !bytes.HasPrefix(b, []byte(sealedPrefix)) || bytes.Contains(b, []byte(s.pass)) || bytes.Contains(b, []byte(s.admin)) {
			t.Fatal("not protected")
		}
	}
	t.Setenv("VOX_MASTER_FILE", pass)
	if _, e = newStation(dir, nil); e == nil {
		t.Fatal("wrong master")
	}
	t.Setenv("VOX_MASTER_FILE", master)
	out := filepath.Join(root, "test.age")
	dst := filepath.Join(root, "restored")
	if e = secureSnapshot(dir, out, "", pass); e != nil {
		t.Fatal(e)
	}
	if e = secureSnapshot(dst, "", out, master); e == nil {
		t.Fatal("wrong password accepted")
	}
	if e = secureSnapshot(dst, "", out, pass); e != nil {
		t.Fatal(e)
	}
	restored, e := newStation(dst, nil)
	if e != nil || restored.admin != s.admin || restored.pass != s.pass {
		t.Fatal("restore", e)
	}
	b, _ := os.ReadFile(out)
	if e = os.WriteFile(out, b[:len(b)-1], 0600); e != nil {
		t.Fatal(e)
	}
	if secureSnapshot("", "", out, pass) == nil {
		t.Fatal("incomplete backup")
	}
}
func TestV37BoundOTP(t *testing.T) {
	dir := stationTestDir(t)
	s, e := newStation(dir, nil)
	if e != nil {
		t.Fatal(e)
	}
	owner := testPeer37("owner")
	owner.admin = true
	if msg := s.authorize(owner, instruction{Mode: "register", Secret: "fixture-admin-account", BindAdmin: true}); msg != "" {
		t.Fatal(msg)
	}
	s.disconnect(owner, "fixture")
	path := filepath.Join(dir, "otp")
	if initPrivate(path, true) != nil || s.loadOTP(path) != nil {
		t.Fatal("otp init")
	}
	if msg := s.authorize(testPeer37("visitor"), instruction{}); msg != "" {
		t.Fatal("ordinary user", msg)
	}
	login := instruction{Mode: "login", Secret: "fixture-admin-account"}
	if msg := s.authorize(testPeer37("owner"), login); !strings.Contains(msg, "动态码") {
		t.Fatal("missing second factor")
	}
	code, err := totp.GenerateCode(s.otp, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	login.OTP = code
	p := testPeer37("owner")
	if msg := s.authorize(p, login); msg != "" || !p.admin {
		t.Fatal("bound admin", msg)
	}
	next := testPeer37("owner")
	login.OTP = ""
	login.Handoff = p.handoff
	if msg := s.authorize(next, login); msg != "" || !next.admin {
		t.Fatal("authenticated handoff", msg)
	}
	login.Handoff = ""
	login.Takeover = true
	if msg := s.authorize(testPeer37("owner"), login); !strings.Contains(msg, "动态码") {
		t.Fatal("new device requires OTP")
	}
}

func TestV37LimitsAndEvents(t *testing.T) {
	s, e := newStation(stationTestDir(t), nil)
	if e != nil {
		t.Fatal(e)
	}
	now := time.Now()
	for i := 0; i < 8; i++ {
		s.failed("2001:db8:2::1", "验证失败", now)
	}
	if !s.locked("2001:db8:2::3", now) || s.locked("192.0.2.1", now) || s.locked("2001:db8:2::1", now.Add(181*time.Second)) {
		t.Fatal("limits")
	}
	s.flushEvents(now)
	other := &station{dir: s.dir}
	other.loadEvents()
	if len(other.events) != 2 || other.events[0].Count != 8 {
		t.Fatal("events")
	}
	other.flushEvents(now.AddDate(0, 0, 15))
	if len(other.events) != 0 {
		t.Fatal("retention")
	}
	path := filepath.Join(s.dir, "otp")
	if initPrivate(path, true) != nil || s.loadOTP(path) != nil {
		t.Fatal("otp init")
	}
	code, e := totp.GenerateCode(s.otp, now)
	if e != nil {
		t.Fatal(e)
	}
	if s.checkOTP("", now) || !s.checkOTP(code, now) || s.checkOTP(code, now) {
		t.Fatal("otp validation")
	}
	if diskFree(s.dir) <= 0 {
		t.Fatal("unable to query disk")
	}
}
func TestV37FilesAndHeaders(t *testing.T) {
	for _, n := range []string{"test.exe", "con.txt", "run.ps1", "page.htm", "file.bat.", "evil.lnk", "b.js"} {
		if !unsafeName(n) {
			t.Fatal(n)
		}
	}
	if unsafeName("笔记.txt") || !riskyPayload("photo.jpg", []byte("text")) || !riskyPayload("demo.zip", []byte("MZ123")) || riskyPayload("file.txt", []byte("hello")) {
		t.Fatal("file checks")
	}
	dir := stationTestDir(t)
	os.WriteFile(filepath.Join(dir, "index.html"), []byte("<script>test()</script>"), 0600)
	policy := webPolicy(dir)
	if !strings.Contains(policy, "'sha256-") || strings.Contains(policy, "'unsafe-eval'") || !strings.Contains(policy, "frame-ancestors 'none'") {
		t.Fatal("CSP")
	}
}

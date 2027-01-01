package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

const coreBuild = 39
const reserveBytes = 256 << 20

type operations struct {
	admission               nodeLimits
	otp, webVersion         string
	otpStep                 int64
	generation              uint64
	failures                map[string]failureBucket
	events                  []securityEvent
	dirtyEvents, eventError bool
}
type securityEvent struct {
	At    int64  `json:"at"`
	Kind  string `json:"kind"`
	Count int    `json:"count"`
}
type failureBucket struct {
	count   int
	expires time.Time
}

func (s *station) record(kind string, now time.Time) {
	s.dirtyEvents = true
	stamp := now.Unix()
	for i := len(s.events) - 1; i >= 0 && s.events[i].At/60 == stamp/60; i-- {
		if s.events[i].Kind == kind {
			s.events[i].Count++
			return
		}
	}
	s.events = append(s.events, securityEvent{stamp, kind, 1})
	if len(s.events) > 160 {
		s.events = s.events[len(s.events)-160:]
	}
}
func (s *station) loadEvents() {
	if b, e := os.ReadFile(filepath.Join(s.dir, "security.json")); e == nil {
		var events []securityEvent
		if json.Unmarshal(b, &events) == nil && len(events) <= 160 {
			s.events = events
		}
	}
}
func (s *station) flushEvents(now time.Time) {
	before := len(s.events)
	s.events = slices.DeleteFunc(s.events, func(e securityEvent) bool { return e.At < now.AddDate(0, 0, -14).Unix() })
	if before == len(s.events) && !s.dirtyEvents {
		return
	}
	b, _ := json.Marshal(s.events)
	s.eventError = !saveSetting(s.dir, "security.json", b)
	s.dirtyEvents = s.eventError
}
func (s *station) locked(ip string, now time.Time) bool {
	b := s.failures[networkID(ip)]
	return b.count >= 8 && now.Before(b.expires)
}
func (s *station) failed(ip, kind string, now time.Time) {
	s.record(kind, now)
	if s.failures == nil {
		s.failures = map[string]failureBucket{}
	}
	key := networkID(ip)
	b, ok := s.failures[key]
	if !ok && len(s.failures) >= 4096 {
		for id, old := range s.failures {
			if !now.Before(old.expires) {
				delete(s.failures, id)
			}
		}
		if len(s.failures) >= 4096 {
			return
		}
	}
	if !now.Before(b.expires) {
		b = failureBucket{expires: now.Add(2 * time.Minute)}
	}
	b.count++
	if b.count == 8 {
		b.expires = now.Add(3 * time.Minute)
		s.record("触发临时限流", now)
	}
	s.failures[key] = b
}
func (s *station) noteFailure(p *stationClient, kind string) {
	s.Lock()
	defer s.Unlock()
	s.failed(p.ip, kind, time.Now())
}
func (s *station) systemView() frame {
	now := time.Now()
	active := 0
	for _, b := range s.failures {
		if b.count >= 8 && now.Before(b.expires) {
			active++
		}
	}
	sessions := []frame{}
	for _, p := range s.clients {
		sessions = append(sessions, frame{"id": p.memberID, "name": p.name, "device": p.device, "admin": p.admin, "registered": p.registered, "since": p.since.Unix(), "rtt": p.rtt.Load()})
	}
	slices.SortFunc(sessions, func(a, b frame) int { return strings.Compare(a["name"].(string), b["name"].(string)) })
	free := diskFree(s.dir)
	sealed := true
	for _, file := range []string{"admin.key", "password.txt"} {
		b, e := os.ReadFile(filepath.Join(s.dir, file))
		if e != nil || !strings.HasPrefix(string(b), sealedPrefix) {
			sealed = false
		}
	}
	return frame{"version": coreBuild, "web": s.webVersion, "platform": runtime.GOOS + "/" + runtime.GOARCH, "workers": runtime.NumGoroutine(), "free": free, "reserve": reserveBytes, "sealed": sealed, "otp": s.otp != "", "locked": active, "events": s.events, "unsaved": s.eventError, "sessions": sessions, "maintenance": s.db.Maintenance}
}
func (s *station) operate(p *stationClient, c instruction) frame {
	if !p.admin || s.clients[p.name] != p {
		return accountError("管理员连接已失效。")
	}
	next := s.db
	target := "服务器"
	var kick *stationClient
	switch c.Mode {
	case "maintenance":
		next.Maintenance = ""
		if c.Closed {
			text := strings.TrimSpace(c.Text)
			if text == "" {
				text = "服务器维护中，请稍后再试。"
			}
			if utf8.RuneCountInString(text) > 100 || strings.IndexFunc(text, func(r rune) bool { return unicode.IsControl(r) || unicode.Is(unicode.Cf, r) }) >= 0 {
				return accountError("维护提示请用 100 字以内的单行文字。")
			}
			next.Maintenance = text
			target = "开启维护"
		} else {
			target = "结束维护"
		}
	case "signOut":
		kick = s.clients[c.To]
		if kick == nil || kick == p || c.Member == "" || kick.memberID != c.Member {
			return accountError("会话已变更，请刷新。")
		}
		if kick.admin && !sameKey(c.AdminKey, s.admin) {
			return accountError("断开管理员需重新验证密钥。")
		}
		target = kick.name
	case "rotateAdmin":
		if c.AdminKey == "" || !sameKey(c.AdminKey, s.admin) {
			return accountError("请重新验证管理员密钥。")
		}
		key := c.Secret
		if utf8.RuneCountInString(key) < 24 || len(key) > 128 || strings.IndexFunc(key, func(r rune) bool { return unicode.IsSpace(r) || unicode.IsControl(r) || unicode.Is(unicode.Cf, r) }) >= 0 || sameKey(key, s.admin) || sameKey(key, s.pass) || fingerprint(key) == retiredPasswordDigest {
			return accountError("请使用独立的新密钥，至少 24 个字符、最多 128 字节且不含空格。")
		}
		if h := s.coordinator; h != nil {
			h.Lock()
			dup := sameKey(key, h.hostKey) || h.privateMatch(key)
			h.Unlock()
			if dup {
				return accountError("请使用独立的新密钥。")
			}
		}
		if !storeSecret(s.dir, "admin.key", key) {
			return accountError("管理员密钥保存失败。")
		}
		s.admin = key
		s.generation++
		next.Accounts = copyMap(next.Accounts)
		for name, a := range next.Accounts {
			a.Binding = ""
			next.Accounts[name] = a
		}
		next.accountAudit(p.name, c.Mode, target)
		ok := s.save(next)
		if !ok {
			s.db = next
		}
		for _, q := range s.clients {
			if q.admin {
				s.disconnect(q, "管理员密钥已轮换，请重新登录。")
			}
		}
		s.state()
		return frame{"type": "accountResult", "mode": c.Mode, "auditFailed": !ok}
	default:
		return accountError("无效的管理操作。")
	}
	next.accountAudit(p.name, c.Mode, target)
	if !s.save(next) {
		return accountError("操作未保存。")
	}
	if kick != nil {
		s.disconnect(kick, "管理员已结束当前会话，请重新登录。")
		s.state()
	}
	if c.Mode == "maintenance" && next.Maintenance != "" {
		for _, q := range s.clients {
			q.send(frame{"type": "warning", "error": "维护提示 · " + next.Maintenance})
		}
	}
	return frame{"type": "accountResult", "mode": c.Mode}
}

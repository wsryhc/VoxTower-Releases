package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"slices"
	"strings"
	"time"
)

// The account snapshot contains a verifier, never a copy of admin.key.
// Binding is scoped to this server's key and the exact registered account.
func (s *station) binding(name string) string {
	mac := hmac.New(sha256.New, []byte(s.admin))
	mac.Write([]byte("VoxTower/admin/v1\x00" + name))
	return base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}
func (s *station) bound(name string) bool {
	a, ok := s.db.Accounts[name]
	return ok && a.Binding != "" && s.admin != "" && sameKey(a.Binding, s.binding(name))
}
func (s *station) bind(next *archive, name string) {
	a := next.Accounts[name]
	a.Binding = s.binding(name)
	a.Temporary = ""
	a.Expires = 0
	next.Accounts[name] = a
	next.accountAudit(name, "bind", name)
}
func (s *station) clearStaleBindings() bool {
	next := s.db
	changed := false
	for n, a := range s.db.Accounts {
		if a.Binding == "" || s.bound(n) {
			continue
		}
		if !changed {
			next.Accounts = copyMap(next.Accounts)
		}
		changed = true
		a.Binding = ""
		next.Accounts[n] = a
		next.accountAudit("系统", "rotate", n)
	}
	return !changed || s.save(next)
}

type contentPolicy struct {
	FileMiB       int  `json:"fileMiB"`
	MembersUpload bool `json:"membersUpload"`
	Lines         int  `json:"lines"`
	Minutes       int  `json:"minutes"`
	Quota         int  `json:"quota"`
	UploadsOff    bool `json:"uploadsOff"`
}

func (p contentPolicy) valid() bool {
	return slices.Contains([]int{0, 2, 5, 10}, p.FileMiB) && slices.Contains([]int{25, 50, 100, 200}, p.Lines) && slices.Contains([]int{15, 60, 360, 1440}, p.Minutes) && slices.Contains([]int{25, 100, 250}, p.Quota)
}
func (a archive) limits() contentPolicy {
	if a.Content == nil {
		return contentPolicy{FileMiB: 2, Lines: maxHistory, Minutes: 60, Quota: maxStorage >> 20}
	}
	p := *a.Content
	if p.FileMiB == 0 {
		p.FileMiB = 2
	}
	return p
}
func (s *station) summary() frame {
	voice, speakers, guests, active, archived, posts := 0, 0, 0, 0, 0, 0
	admins := []string{}
	for n := range s.db.Accounts {
		if s.bound(n) {
			admins = append(admins, n)
		}
	}
	slices.Sort(admins)
	for _, q := range s.clients {
		if !q.registered {
			guests++
		}
		if q.voice != "" {
			voice++
		}
		if q.publish {
			speakers++
		}
	}
	for _, g := range s.db.Gates {
		if g.Archived {
			archived++
		}
	}
	for _, list := range s.db.History {
		posts += len(list)
	}
	now := time.Now().Unix()
	for _, b := range s.db.Bans {
		if b.Until == 0 || b.Until > now {
			active++
		}
	}
	var coordination frame
	if s.coordinator != nil {
		coordination = s.coordinator.summary()
	}
	return frame{"system": s.systemView(), "coordination": coordination, "health": s.health(), "online": len(s.clients), "voice": voice, "publish": speakers, "guests": guests, "bans": active, "archived": archived, "posts": posts, "admins": admins, "bytes": s.sweep(), "limits": s.db.limits()}
}

// Called with the station mutex held after confirming the session is current.
func (s *station) management(p *stationClient, c instruction) frame {
	if !p.admin {
		return accountError("需要管理员权限。")
	}
	next := s.db
	target := c.To
	var kick *stationClient
	switch c.Mode {
	case "unbind":
		if !sameKey(s.admin, c.AdminKey) || c.AdminKey == "" {
			return accountError("请重新验证管理员密钥。")
		}
		if !s.bound(target) {
			return accountError("该账号未绑定管理员。")
		}
		a := next.Accounts[target]
		a.Binding = ""
		next.Accounts = copyMap(next.Accounts)
		next.Accounts[target] = a
		kick = s.clients[target]
	case "archive", "restore":
		kind, name, _ := strings.Cut(target, ":")
		if !(kind == "text" && slices.Index(next.Text, name) > 0 || kind == "voice" && slices.Index(next.Voice, name) > 0 && !next.VoiceRules[name].Temporary) {
			return accountError("只可归档非默认的常驻频道。")
		}
		g := next.Gates[target]
		if g.Archived == (c.Mode == "archive") {
			return accountError("频道状态已变化，请刷新。")
		}
		g.Archived = c.Mode == "archive"
		next.Gates = copyMap(next.Gates)
		next.Gates[target] = g
	case "bandwidth":
		if s.coordinator == nil || c.BandwidthKbps == nil {
			return accountError("缺少带宽设置。")
		}
		n := *c.BandwidthKbps
		if n != 0 && (n < 500 || n > 1000000) {
			return accountError("请输入 0.5～1000 Mbps。")
		}
		next.BandwidthKbps = n
		target = "出口带宽保护"
	case "content":
		if c.Limits == nil || !c.Limits.valid() {
			return accountError("保留策略无效。")
		}
		limit := *c.Limits
		if limit.FileMiB == 0 {
			limit.FileMiB = next.limits().FileMiB
			limit.MembersUpload = next.limits().MembersUpload
		}
		next.Content = &limit
		next.History = copyMap(next.History)
		for k, list := range next.History {
			if len(list) > limit.Lines {
				next.History[k] = slices.Clone(list[len(list)-limit.Lines:])
			}
		}
		target = "聊天与附件"
	default:
		return accountError("不支持的管理操作。")
	}
	next.accountAudit(p.name, c.Mode, target)
	if !s.save(next) {
		return accountError("未能保存管理设置。")
	}
	if c.Mode == "bandwidth" {
		s.coordinator.guard.configure(next.BandwidthKbps)
		a := &s.sample.egress
		a.active, a.low, a.high = false, 0, 0
	}
	if c.Mode == "content" {
		for _, q := range s.clients {
			q.indexed = nil
			q.abortUpload()
		}
		for name := range s.paused {
			s.dropPending(name)
		}
	}
	if kick != nil {
		s.disconnect(kick, "管理员绑定已解除，请重新登录。")
	}
	s.state()
	if c.Mode == "content" {
		s.sweep()
		for _, q := range s.clients {
			s.history(q)
		}
	}
	return frame{"type": "accountResult", "mode": c.Mode}
}

package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

const sponsorOrigin = "https://voice.wsryhc.top"
const retiredPasswordDigest = "0d13b42cc3d82308f2ac017b3e3f62a0132341670676e659afeffef543892f64"
const maxCommunity = 16

type nodeConfig struct {
	Enabled bool   `json:"enabled"`
	Private string `json:"private,omitempty"`
}

func fingerprint(value string) string {
	sum := sha256.Sum256([]byte(value))
	return hex.EncodeToString(sum[:])
}
func (h *hub) configure(s *station) error {
	h.config.Enabled = h.public == sponsorOrigin
	if s == nil {
		return nil
	}
	s.coordinator = h
	if n := s.db.BandwidthKbps; n != 0 && (n < 500 || n > 1000000) {
		return errors.New("invalid station bandwidth")
	}
	h.guard.configure(s.db.BandwidthKbps)
	raw, e := os.ReadFile(filepath.Join(s.dir, "coordinator.json"))
	if e == nil {
		var cfg nodeConfig
		if json.Unmarshal(raw, &cfg) != nil {
			return errors.New("invalid coordinator settings")
		}
		if cfg.Private != "" {
			b, err := hex.DecodeString(cfg.Private)
			if err != nil || len(b) != 32 {
				return errors.New("invalid host fingerprint")
			}
		}
		h.config = cfg
	} else if !errors.Is(e, os.ErrNotExist) {
		return e
	}
	if h.public != sponsorOrigin {
		h.config.Enabled = false
	}
	for _, key := range []string{h.hostKey, s.admin, s.pass} {
		if fingerprint(key) == retiredPasswordDigest || h.config.Private == retiredPasswordDigest {
			return errors.New("public pass must never be a private key or password")
		}
	}
	return nil
}

func (h *hub) privateMatch(key string) bool {
	if h.config.Private != "" {
		return sameKey(h.config.Private, fingerprint(key))
	}
	return h.hostKey != "" && sameKey(h.hostKey, key)
}
func (h *hub) hostAdmission(p *peer, c command, now time.Time) string {
	if c.Community && h.public == "" {
		return "community_off"
	}
	if h.public == "" {
		return ""
	}
	if p.ip != "" && !h.limits.allow(p.ip, false, now) {
		return "rate_limit"
	}
	if c.Community {
		if h.public != sponsorOrigin || !h.config.Enabled {
			return "community_off"
		}
		if p.ip == "" {
			return "proxy_ip"
		}
		if c.HostKey != "" {
			return "community_key"
		}
		if reason := verifySponsorPass(c.Pass, now); reason != "" {
			return reason
		}
		total, owned := 0, 0
		for _, r := range h.rooms {
			if r.community {
				total++
				if r.ownerIP == p.ip {
					owned++
				}
			}
		}
		if total >= maxCommunity {
			return "community_full"
		}
		if owned >= 2 || !h.limits.allow(p.ip, true, now) {
			return "rate_limit"
		}
	} else if c.Pass != "" || !h.privateMatch(c.HostKey) {
		return "host_key"
	}
	if len(h.rooms) >= 24 {
		return "room_limit"
	}
	return ""
}
func (h *hub) sweepCommunity(now time.Time) {
	h.Lock()
	defer h.Unlock()
	for _, r := range h.rooms {
		if !r.community {
			continue
		}
		for _, m := range r.members {
			if !m.admitted && now.Sub(m.arrived) > 2*time.Minute {
				m.fail("invite")
				h.removePeer(m)
			}
		}
		if now.Sub(r.created) >= 8*time.Hour || (!r.alone.IsZero() && now.Sub(r.alone) >= 20*time.Minute) {
			for _, m := range r.members {
				if !m.closed {
					m.fail("community_timeout")
				}
			}
			h.removePeer(r.host)
		}
	}
}
func (h *hub) summary() frame {
	h.Lock()
	defer h.Unlock()
	count, people, publicPeople := 0, 0, 0
	for _, r := range h.rooms {
		if r.community {
			count++
		}
		for _, p := range r.members {
			if p.admitted && !p.closed {
				people++
				if r.community {
					publicPeople++
				}
			}
		}
	}
	return frame{"available": h.public == sponsorOrigin, "public": h.public != "", "enabled": h.config.Enabled, "community": count, "rooms": len(h.rooms), "cap": maxCommunity, "private": len(h.rooms) - count, "communityClients": publicPeople, "privateClients": people - publicPeople, "privateCreated": h.privateCreated, "clients": people, "connections": h.meter.online.Load(), "total": h.meter.read()}
}
func saveSetting(dir, name string, raw []byte) bool {
	f, e := os.CreateTemp(dir, ".change-")
	if e != nil {
		return false
	}
	defer os.Remove(f.Name())
	_, e = f.Write(raw)
	if e == nil {
		e = f.Sync()
	}
	if f.Close() != nil || e != nil {
		return false
	}
	return os.Rename(f.Name(), filepath.Join(dir, name)) == nil
}

// Called with station lock, then hub lock. Never copy a secret into the control frame or audit.
func (s *station) changeNode(p *stationClient, c instruction) frame {
	if !p.admin || c.AdminKey == "" || !sameKey(c.AdminKey, s.admin) || s.coordinator == nil {
		return accountError("需要管理员权限并重新输入管理员密钥。")
	}
	h := s.coordinator
	h.Lock()
	defer h.Unlock()
	cfg := h.config
	key := c.Secret
	if c.Mode != "community" {
		if !utf8.ValidString(key) || len(key) > 128 || utf8.RuneCountInString(key) < 12 || strings.IndexFunc(key, unicode.IsControl) >= 0 || strings.TrimSpace(key) != key {
			return accountError("请使用至少 12 个字符、最多 128 字节的单行密码，首尾不要留空。")
		}
		if sameKey(key, s.admin) || sameKey(key, s.pass) || sameKey(key, h.hostKey) || h.privateMatch(key) || fingerprint(key) == retiredPasswordDigest {
			return accountError("请使用独立的新密码或密钥。")
		}
	}
	switch c.Mode {
	case "serverPassword":
		if !storeSecret(s.dir, "password.txt", key) {
			return accountError("密码保存失败。")
		}
		s.pass = key
		s.generation++
	case "hostSecret":
		if h.public == "" || strings.IndexFunc(key, unicode.IsSpace) >= 0 || utf8.RuneCountInString(key) < 20 {
			return accountError("仅限公网站点，私人开房密钥至少 20 个字符，不能有空格。")
		}
		cfg.Private = fingerprint(key)
	case "community":
		if h.public != sponsorOrigin {
			return accountError("仅赞助站点支持该公益凭据。")
		}
		cfg.Enabled = !c.Closed
	default:
		return accountError("操作无效。")
	}
	if c.Mode != "serverPassword" {
		raw, _ := json.Marshal(cfg)
		if !saveSetting(s.dir, "coordinator.json", raw) {
			return accountError("协调站设置保存失败。")
		}
		h.config = cfg
	}
	next := s.db
	next.accountAudit(p.name, c.Mode, "服务器设置")
	if !s.save(next) {
		return frame{"type": "accountResult", "mode": c.Mode, "auditFailed": true}
	}
	return frame{"type": "accountResult", "mode": c.Mode}
}

package main

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"slices"
	"strings"
	"time"
	"unicode/utf8"
)

func guestPolicy(v string) bool { return v == "" || v == "limited" || v == "listen" || v == "members" }
func (s *station) permits(p *stationClient) []string {
	if p.admin {
		return nil
	}
	if p.registered {
		return s.db.Groups[s.group(p)]
	}
	switch s.db.Guests {
	case "listen":
		return []string{"readOnly", "listenOnly", "noFiles", "noPoke"}
	case "limited":
		return []string{"noFiles", "noPoke"}
	}
	return nil
}

func validPersonal(value string) bool {
	return len(value) <= 128 && utf8.RuneCountInString(value) >= 8 && strings.TrimSpace(value) != ""
}
func codeDigest(code string) string {
	sum := sha256.Sum256([]byte(code))
	return base64.RawURLEncoding.EncodeToString(sum[:])
}
func (a account) accepts(code string) bool {
	if len(code) != 32 {
		return false
	}
	hash := codeDigest(code)
	return sameKey(a.Recovery, hash) || (a.Expires > time.Now().Unix() && sameKey(a.Temporary, hash))
}
func (db *archive) accountAudit(actor, action, target string) {
	db.Log = append(slices.Clone(db.Log), auditEntry{At: time.Now().Unix(), Actor: actor, Event: action, Target: target})
	if len(db.Log) > 200 {
		db.Log = db.Log[len(db.Log)-200:]
	}
}
func (s *station) disconnect(p *stationClient, reason string) {
	p.abortUpload()
	s.clearVoice(p)
	delete(s.clients, p.name)
	final, _ := json.Marshal(frame{"type": "denied", "error": reason})
	p.terminal <- final
}

// A reset is a separate pre-login exchange. The server checks the site
// password first and never turns the code itself into an authenticated session.
func (s *station) recoverAccount(p *stationClient, c instruction) string {
	const denied = "恢复码无效、已使用或已过期，请核对账号。"
	if !validPersonal(c.Secret) {
		return "新密码至少 8 个字符，最多 128 字节。"
	}
	code := strings.TrimSpace(c.Code)
	s.Lock()
	a := s.db.Accounts[p.name]
	ok := a.accepts(code) && !s.blocked(p.name, p.ip)
	s.Unlock()
	if !ok {
		s.noteFailure(p, "恢复验证失败")
		time.Sleep(700 * time.Millisecond)
		return denied
	}
	if sameKey(code, c.Secret) {
		return "请勿使用恢复码作为密码。"
	}
	hash, ok := derivePassword(c.Secret, "")
	if !ok {
		return "服务器繁忙，请稍后重试。"
	}
	s.Lock()
	defer s.Unlock()
	current := s.db.Accounts[p.name]
	if p.generation != s.generation || current.Hash != a.Hash || !current.accepts(code) || s.blocked(p.name, p.ip) {
		return denied
	}
	next := s.db
	next.Accounts = copyMap(next.Accounts)
	next.Accounts[p.name] = account{Hash: hash, Group: current.Group}
	if s.bound(p.name) {
		next.accountAudit(p.name, "resetBinding", p.name)
	}
	next.accountAudit(p.name, "recover", p.name)
	if !s.save(next) {
		return "账号保存失败，恢复码未消耗。"
	}
	if old := s.clients[p.name]; old != nil {
		s.disconnect(old, "账号密码已重置，请重新登录。")
		s.state()
	}
	return ""
}

func accountError(msg string) frame { return frame{"type": "accountResult", "error": msg} }

// One WebSocket reader per client. Password derivation must not hold the
// station lock, and any state used for verification is checked again on commit.
func (s *station) accountCommand(p *stationClient, c instruction) frame {
	target := p.name
	switch c.Mode {
	case "rotateAdmin", "serverPassword", "hostSecret", "community", "unbind", "signOut", "change", "backup":
		s.Lock()
		if s.clients[p.name] != p {
			s.Unlock()
			return accountError("连接已失效。")
		}
		if s.locked(p.ip, time.Now()) {
			s.Unlock()
			return accountError("验证过于频繁，请稍后再试。")
		}
		if p.admin && c.AdminKey != "" && !sameKey(c.AdminKey, s.admin) {
			s.failed(p.ip, "管理员密钥复核失败", time.Now())
			s.Unlock()
			return accountError("请重新验证管理员密钥。")
		}
		s.Unlock()
	}
	switch c.Mode {
	case "rotateAdmin", "signOut", "maintenance":
		s.Lock()
		defer s.Unlock()
		return s.operate(p, c)
	case "serverPassword", "hostSecret", "community":
		s.Lock()
		defer s.Unlock()
		if s.clients[p.name] != p {
			return accountError("连接已失效。")
		}
		return s.changeNode(p, c)
	case "unbind", "archive", "restore", "content", "bandwidth":
		s.Lock()
		defer s.Unlock()
		if s.clients[p.name] != p {
			return accountError("连接已失效。")
		}
		return s.management(p, c)
	case "upgrade", "change", "backup":
	case "issue", "revoke":
		if !p.admin {
			return accountError("需要管理员密钥。")
		}
		target = c.To
	case "policy":
		if !p.admin || !guestPolicy(c.Guests) {
			return accountError("没有权限或选项无效。")
		}
	default:
		return accountError("不支持的账号操作。")
	}
	s.Lock()
	if s.clients[p.name] != p {
		s.Unlock()
		return accountError("连接已失效。")
	}
	a, exists := s.db.Accounts[target]
	registered := p.registered
	closed := s.db.Closed && !p.admin
	s.Unlock()
	var hash, code string
	var ok bool
	if c.Mode == "upgrade" {
		if closed || exists || registered {
			return accountError("注册已关闭或此昵称已被注册。")
		}
	}
	if c.Mode == "change" || c.Mode == "backup" {
		if !exists || !registered {
			return accountError("请先注册账号。")
		}
		if _, ok := derivePassword(c.Current, a.Hash); !ok {
			s.noteFailure(p, "个人密码复核失败")
			time.Sleep(700 * time.Millisecond)
			return accountError("当前密码不正确，或服务繁忙。")
		}
	}
	if c.Mode == "upgrade" || c.Mode == "change" {
		if !validPersonal(c.Secret) {
			return accountError("密码至少 8 个字符，最多 128 字节。")
		}
		if c.Mode == "change" && sameKey(c.Current, c.Secret) {
			return accountError("新密码不能与旧密码相同。")
		}
		hash, ok = derivePassword(c.Secret, "")
		if !ok {
			return accountError("服务器繁忙，请稍后重试。")
		}
	}
	s.Lock()
	defer s.Unlock()
	if s.clients[p.name] != p || a != s.db.Accounts[target] {
		return accountError("账号状态已变化，请重试。")
	}
	next := s.db
	next.Accounts = copyMap(next.Accounts)
	result := frame{"type": "accountResult", "mode": c.Mode}
	switch c.Mode {
	case "upgrade":
		if (!p.admin && next.Closed) || s.accountName(target) != "" || len(next.Accounts) >= 512 {
			return accountError("注册已关闭、昵称已占用或账号已满。")
		}
		a.Hash = hash
	case "change":
		a = account{Hash: hash, Group: a.Group, Binding: a.Binding}
	case "backup":
		code = token()
		a.Recovery = codeDigest(code)
		a.Temporary = ""
		a.Expires = 0
	case "issue", "revoke":
		if !exists {
			return accountError("账号不存在。")
		}
		a.Temporary = ""
		a.Expires = 0
		if c.Mode == "issue" {
			if s.bound(target) {
				return accountError("请先解除此账号的管理员绑定，再签发临时码。")
			}
			code = token()
			a.Temporary = codeDigest(code)
			a.Expires = time.Now().Add(15 * time.Minute).Unix()
		}
	case "policy":
		next.Guests = c.Guests
		next.Closed = c.Closed
	}
	if c.Mode != "policy" {
		next.Accounts[target] = a
		if c.Mode == "upgrade" && p.admin && c.BindAdmin {
			s.bind(&next, target)
			result["bound"] = true
		}
		next.accountAudit(p.name, c.Mode, target)
	} else {
		next.accountAudit(p.name, c.Mode, "游客与注册")
	}
	if !s.save(next) {
		return accountError("无法保存账号设置。")
	}
	if code != "" {
		result["code"] = code
	}
	if c.Mode == "upgrade" {
		p.registered = true
	}
	if c.Mode == "policy" && next.Guests == "members" {
		for _, q := range s.clients {
			if !q.admin && !q.registered {
				s.disconnect(q, "服务器已切换为仅账号登录。")
			}
		}
	}
	if c.Mode == "upgrade" || c.Mode == "policy" {
		s.state()
	}
	return result
}

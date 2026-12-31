package main

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/base64"
	"encoding/json"
	"maps"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"golang.org/x/crypto/argon2"
)

type account struct {
	Binding   string `json:"binding,omitempty"`
	Hash      string
	Group     string
	Recovery  string `json:"recovery,omitempty"`
	Temporary string `json:"temporary,omitempty"`
	Expires   int64  `json:"expires,omitempty"`
}
type gate struct {
	Managers []string `json:",omitempty"`
	Archived bool
	Category string
	Members  bool
	Private  bool
	Groups   []string
	Hash     string
}
type ban struct {
	ID     string `json:"id"`
	Name   string `json:"name"`
	IP     string `json:"ip,omitempty"`
	Reason string `json:"reason"`
	Until  int64  `json:"until"`
}
type auditEntry struct {
	At     int64  `json:"at"`
	Actor  string `json:"actor"`
	Event  string `json:"event"`
	Target string `json:"target"`
}
type control struct {
	Content  *contentPolicy      `json:"content,omitempty"`
	Guests   string              `json:"guests,omitempty"`
	Closed   bool                `json:"closed,omitempty"`
	Accounts map[string]account  `json:"accounts,omitempty"`
	Groups   map[string][]string `json:"groups,omitempty"`
	Gates    map[string]gate     `json:"gates,omitempty"`
	Bans     []ban               `json:"bans,omitempty"`
	Log      []auditEntry        `json:"audit,omitempty"`
}

var permissions = []string{"moderate", "chat", "broadcast", "listenOnly", "readOnly", "noFiles", "noPoke"}

func copyMap[T any](m map[string]T) map[string]T {
	if m == nil {
		return make(map[string]T)
	}
	return maps.Clone(m)
}
func (s *station) accountName(n string) string {
	for k := range s.db.Accounts {
		if strings.EqualFold(k, n) {
			return k
		}
	}
	return ""
}
func (s *station) group(p *stationClient) string {
	if !p.registered {
		return ""
	}
	return s.db.Accounts[p.name].Group
}
func (s *station) flag(p *stationClient, flag string) bool {
	return !p.admin && slices.Contains(s.permits(p), flag)
}
func (s *station) canTalk(p *stationClient, room string) bool {
	return !p.quiet && !p.localQuiet && !s.flag(p, "listenOnly") && (!s.db.VoiceRules[room].Broadcast || p.admin || s.flag(p, "broadcast"))
}
func (s *station) manages(p *stationClient, key string) bool {
	g := s.db.Gates[key]
	return p.registered && !g.Archived && s.group(p) != "" && slices.Contains(g.Managers, s.group(p)) && s.allowed(p, key)
}
func (s *station) visible(p *stationClient, k string) bool {
	g := s.db.Gates[k]
	if g.Archived && !p.admin {
		return false
	}
	return p.admin || !g.Private || (p.registered && (g.Members || (s.group(p) != "" && slices.Contains(g.Groups, s.group(p)))))
}
func (s *station) allowed(p *stationClient, k string) bool {
	g := s.db.Gates[k]
	return s.visible(p, k) && (p.admin || g.Hash == "" || p.unlocked[k] == g.Hash)
}
func (s *station) blocked(name, ip string) bool {
	for _, b := range s.db.Bans {
		if (b.Until == 0 || b.Until > time.Now().Unix()) && (strings.EqualFold(b.Name, name) || (b.IP != "" && b.IP == ip)) {
			return true
		}
	}
	return false
}

// Slow password derivation runs outside the station mutex. Bound both
// parallelism and memory, and recheck the snapshot before using the result.
var derivations = make(chan struct{}, 2)

func derivePassword(secret, stored string) (string, bool) {
	if len(secret) == 0 || len(secret) > 128 {
		return "", false
	}
	select {
	case derivations <- struct{}{}:
		defer func() { <-derivations }()
	default:
		return "", false
	}
	salt := make([]byte, 16)
	var expected []byte
	if stored == "" {
		if _, e := rand.Read(salt); e != nil {
			return "", false
		}
	} else {
		raw, e := base64.RawStdEncoding.DecodeString(stored)
		if e != nil || len(raw) != 48 {
			return "", false
		}
		salt = raw[:16:16]
		expected = raw[16:]
	}
	key := argon2.IDKey([]byte(secret), salt, 2, 19*1024, 1, 32)
	if expected != nil && subtle.ConstantTimeCompare(key, expected) != 1 {
		return "", false
	}
	return base64.RawStdEncoding.EncodeToString(append(salt, key...)), true
}
func (s *station) authorize(p *stationClient, c instruction) string {
	if c.Mode == "" {
		c.Mode = "guest"
	}
	if c.Mode != "guest" && c.Mode != "login" && c.Mode != "register" {
		return "登录方式无效。"
	}
	s.Lock()
	if !p.admin && s.blocked(p.name, p.ip) {
		s.Unlock()
		return "账号、昵称或 IP 已被封禁。"
	}
	if !p.admin && c.Mode == "register" && s.db.Closed {
		s.Unlock()
		return "服务器已关闭自助注册。"
	}
	name := s.accountName(p.name)
	old := s.db.Accounts[name].Hash
	s.Unlock()
	var hash string
	if c.Mode == "register" {
		if utf8.RuneCountInString(c.Secret) < 8 || len(c.Secret) > 128 || strings.TrimSpace(c.Secret) == "" {
			return "个人密码至少 8 个字符，最多 128 字节。"
		}
		if name != "" {
			return "用户名已注册，请使用账号登录。"
		}
		var ok bool
		hash, ok = derivePassword(c.Secret, "")
		if !ok {
			return "服务器繁忙，请稍后重试。"
		}
	} else if c.Mode == "login" {
		_, ok := derivePassword(c.Secret, old)
		if old == "" || !ok {
			s.noteFailure(p, "账号验证失败")
			time.Sleep(700 * time.Millisecond)
			return "账号或个人密码不正确，或服务繁忙。"
		}
	}
	s.Lock()
	defer s.Unlock()
	if !p.admin && s.blocked(p.name, p.ip) {
		return "账号、昵称或 IP 已被封禁。"
	}
	var previous *stationClient
	continued := false
	for k, q := range s.clients {
		if strings.EqualFold(k, p.name) {
			// A stale socket may still answer pings after the default network
			// changes. Only the same in-memory session may replace it silently.
			if k == p.name && q.handoff != "" && sameKey(q.handoff, c.Handoff) &&
				((c.Mode == "login" && q.registered) || (c.Mode == "guest" && !q.registered)) {
				previous, continued = q, true
			} else if c.Handoff != "" {
				return "该昵称已在另一个会话中使用，请重新登录。"
			} else if c.Mode == "login" && c.Takeover && k == p.name && q.registered {
				previous = q
			} else if c.Mode == "login" {
				return "昵称已在线。请先退出旧设备，或勾选在此设备接替登录。"
			} else {
				return "昵称已在线，请换一个昵称或稍后重试。"
			}
		}
	}
	if len(s.clients) >= 20 && previous == nil {
		return "服务器在线人数已达 20 人。"
	}
	existing := s.accountName(p.name)
	if s.generation != p.generation {
		return "服务器凭据已变更，请重新登录。"
	}
	privileged := p.admin || (c.Mode == "login" && existing == p.name && s.db.Accounts[existing].Hash == old && s.bound(p.name))
	if s.db.Maintenance != "" && !privileged && !continued {
		return "维护中 · " + s.db.Maintenance
	}
	if privileged && !(continued && previous.admin) && !s.checkOTP(c.OTP, time.Now()) {
		s.failed(p.ip, "管理员动态码验证失败", time.Now())
		return "管理员需要有效的 6 位动态码，请使用验证器的新验证码。"
	}
	switch c.Mode {
	case "register":
		if !p.admin && s.db.Closed {
			return "服务器已关闭自助注册。"
		}
		if existing != "" || len(s.db.Accounts) >= 512 {
			return "用户名已注册或账号数量已达上限。"
		}
		next := s.db
		next.Accounts = copyMap(next.Accounts)
		next.Accounts[p.name] = account{Hash: hash}
		if p.admin && c.BindAdmin {
			s.bind(&next, p.name)
		}
		if !s.save(next) {
			return "无法保存账号。"
		}
		p.registered = true
	case "login":
		if existing == "" || s.db.Accounts[existing].Hash != old {
			return "账号已变化，请重新登录。"
		}
		if existing != p.name {
			return "请使用注册时的用户名大小写。"
		}
		if p.admin && c.BindAdmin && !s.bound(p.name) {
			next := s.db
			next.Accounts = copyMap(next.Accounts)
			s.bind(&next, p.name)
			if !s.save(next) {
				return "管理员绑定保存失败。"
			}
		}
		p.registered = true
		p.admin = p.admin || s.bound(p.name)
	case "guest":
		if !p.admin && s.db.Guests == "members" {
			return "服务器仅限注册账号，请登录或联系管理员。"
		}
		if existing != "" {
			return "此昵称已注册，请切换到账号登录。"
		}
	}
	p.unlocked = make(map[string]string)
	p.text = s.db.Text[0]
	p.handoff = token()
	if continued {
		// Credentials and bans were checked again. Preserve the logical
		// membership, not the old IP, WebRTC tracks or administrator flag.
		p.memberID, p.since, p.handoff = previous.memberID, previous.since, previous.handoff
		p.text, p.unlocked = previous.text, previous.unlocked
		p.quiet, p.lastPoke, p.receivedPoke = previous.quiet, previous.lastPoke, previous.receivedPoke
		voice, quiet, publish := previous.voice, previous.localQuiet, previous.publish
		s.park(previous)
		s.disconnect(previous, "本次连接已在新网络恢复。")
		if voice != "" {
			s.joinVoice(p, voice, publish)
			p.localQuiet = quiet
		}
	} else if previous != nil {
		s.disconnect(previous, "账号已在另一台设备接替登录，本次连接已结束。")
	}
	s.clients[p.name] = p
	if p.admin && !continued {
		s.record("管理员登录", time.Now())
	}
	p.send(frame{"type": "welcome", "handoff": p.handoff, "continued": continued, "channelTools": true, "resumeTools": true, "partTools": true, "readTools": p.syncRead && p.chat, "managementTools": true, "bound": p.registered && s.bound(p.name), "admin": p.admin, "memberTools": true, "voiceTools": true, "layoutTools": true, "chatTools": true, "accessTools": true, "accountTools": true, "hasRecovery": p.registered && s.db.Accounts[p.name].Recovery != "", "registered": p.registered, "name": p.name, "self": p.memberID})
	s.state()
	s.history(p)
	return ""
}

func (s *station) prepareSecret(p *stationClient, c *instruction) {
	if c.Secret == "" || len(c.Secret) > 128 {
		return
	}
	if c.Type == "access" && p.admin && !c.Reset {
		if utf8.RuneCountInString(c.Secret) >= 6 && strings.TrimSpace(c.Secret) != "" {
			c.proof, _ = derivePassword(c.Secret, "")
		}
		return
	}
	if c.Type != "voice" && c.Type != "text" {
		return
	}
	k := c.Type + ":" + strings.TrimSpace(c.Channel)
	s.Lock()
	hash := s.db.Gates[k].Hash
	permitted := s.visible(p, k)
	s.Unlock()
	if permitted && hash != "" {
		c.proof, _ = derivePassword(c.Secret, hash)
	}
}
func (s *station) enter(p *stationClient, c instruction, name string) string {
	k := c.Type + ":" + name
	if !s.visible(p, k) {
		return "频道不存在或无权访问。"
	}
	if s.allowed(p, k) {
		return ""
	}
	if c.proof == "" || c.proof != s.db.Gates[k].Hash {
		return "频道需要正确的密码。"
	}
	if p.unlocked == nil {
		p.unlocked = map[string]string{}
	}
	p.unlocked[k] = c.proof
	return ""
}
func (s *station) controlView(p *stationClient) {
	if !p.admin {
		return
	}
	accounts := map[string]string{}
	for name, a := range s.db.Accounts {
		accounts[name] = a.Group
	}
	access := map[string]frame{}
	for k, v := range s.db.Gates {
		access[k] = frame{"archived": v.Archived, "private": v.Private, "members": v.Members, "groups": v.Groups, "managers": v.Managers, "category": v.Category, "password": v.Hash != ""}
	}
	p.send(frame{"type": "control", "overview": s.summary(), "guests": s.db.Guests, "closed": s.db.Closed, "groups": s.db.Groups, "accounts": accounts, "bans": s.db.Bans, "audit": s.db.Log, "access": access})
}

func (s *station) adminAction(p *stationClient, c instruction) string {
	if !p.admin {
		return "需要管理员权限。"
	}
	if c.Type == "control" {
		s.controlView(p)
		return ""
	}
	next := s.db
	name := strings.TrimSpace(c.Name)
	var kick *stationClient
	switch c.Type {
	case "group":
		if !validLabel(name) || name == "管理员" || name == "普通成员" || name == "已注册" || len(c.Permit) > len(permissions) {
			return "身份组名称或权限无效。"
		}
		for _, v := range c.Permit {
			if !slices.Contains(permissions, v) {
				return "未知权限。"
			}
		}
		if slices.Contains(c.Permit, "listenOnly") && slices.Contains(c.Permit, "broadcast") {
			return "仅收听和广播发言不能同时选择。"
		}
		next.Groups = copyMap(next.Groups)
		next.Groups[name] = slices.Clone(c.Permit)
		if len(next.Groups) > 32 {
			return "最多 32 个身份组。"
		}
	case "dropGroup":
		if _, ok := next.Groups[name]; !ok {
			return "身份组不存在。"
		}
		for _, a := range next.Accounts {
			if a.Group == name {
				return "请先移除成员的身份组。"
			}
		}
		for _, g := range next.Gates {
			if slices.Contains(g.Groups, name) || slices.Contains(g.Managers, name) {
				return "请先移除频道对该身份组的引用。"
			}
		}
		next.Groups = copyMap(next.Groups)
		delete(next.Groups, name)
	case "assign":
		a, ok := next.Accounts[c.To]
		if !ok {
			return "请先注册账号。"
		}
		if _, ok := next.Groups[c.Group]; c.Group != "" && !ok {
			return "身份组不存在。"
		}
		next.Accounts = copyMap(next.Accounts)
		a.Group = c.Group
		next.Accounts[c.To] = a
	case "access":
		text := c.Kind == "text"
		if (!text && c.Kind != "voice") || (text && !slices.Contains(next.Text, c.Channel)) || (!text && !slices.Contains(next.Voice, c.Channel)) {
			return "频道已不存在。"
		}
		if c.Category != "" && !validLabel(c.Category) {
			return "分类限 24 个可见字符。"
		}
		if len(c.Allowed) > 32 || len(c.Managers) > 32 {
			return "身份组过多。"
		}
		for _, group := range slices.Concat(c.Allowed, c.Managers) {
			if _, ok := next.Groups[group]; !ok {
				return "身份组不存在。"
			}
		}
		key := c.Kind + ":" + c.Channel
		g := next.Gates[key]
		if c.Managers != nil {
			g.Managers = slices.Clone(c.Managers)
		}
		g.Category = c.Category
		g.Private = c.Private
		g.Members = c.Private && c.Members
		g.Groups = nil
		if g.Private {
			g.Groups = slices.Clone(c.Allowed)
		}
		if c.Reset {
			g.Hash = ""
		} else if c.Secret != "" {
			if c.proof == "" {
				return "频道密码至少 6 个字符，最多 128 字节。请稍后重试。"
			}
			g.Hash = c.proof
		}
		if text && next.Text[0] == c.Channel && (g.Private || g.Hash != "") {
			return "默认文字频道必须允许所有人进入。"
		}
		next.Gates = copyMap(next.Gates)
		next.Gates[key] = g
	case "ban":
		target := strings.TrimSpace(c.To)
		if s.bound(s.accountName(target)) {
			return "不能封禁已绑定的管理员，请先解除绑定。"
		}
		if !validLabel(target) || !validTopic(c.Reason) || c.Hours < 0 || c.Hours > 8760 {
			return "封禁目标、时长或理由无效。"
		}
		for n, q := range s.clients {
			if strings.EqualFold(n, target) {
				kick = q
			}
		}
		if kick != nil && (kick.admin || c.Member != kick.memberID) {
			return "不能封禁管理员，或目标连接已变化。"
		}
		if c.Member != "" && kick == nil {
			return "成员已离开，请刷新。"
		}
		b := ban{ID: token(), Name: target, Reason: c.Reason}
		if c.BlockIP {
			if kick == nil || kick.ip == "" {
				return "需要在线成员和可用来源 IP。"
			}
			b.IP = kick.ip
		}
		now := time.Now().Unix()
		if c.Hours > 0 {
			b.Until = now + int64(c.Hours)*3600
		}
		next.Bans = slices.DeleteFunc(slices.Clone(next.Bans), func(x ban) bool { return x.Until != 0 && x.Until <= now })
		for _, old := range next.Bans {
			if strings.EqualFold(old.Name, target) {
				return "该目标已封禁，请先解封。"
			}
		}
		if len(next.Bans) >= 512 {
			return "封禁列表已满。"
		}
		next.Bans = append(next.Bans, b)
	case "unban":
		next.Bans = slices.DeleteFunc(slices.Clone(next.Bans), func(b ban) bool { return b.ID == c.ID })
		if len(next.Bans) == len(s.db.Bans) {
			return "封禁记录不存在。"
		}
	default:
		return "不支持的管理操作。"
	}
	if !s.save(next) {
		return "无法保存权限设置。"
	}
	if c.Type == "ban" {
		for _, q := range s.clients {
			if !q.admin && s.blocked(q.name, q.ip) {
				s.clearVoice(q)
				delete(s.clients, q.name)
				data, _ := json.Marshal(frame{"type": "denied", "error": "账号、昵称或 IP 已被封禁。"})
				q.terminal <- data
			}
		}
	}
	s.state()
	return ""
}
func (a archive) validControl() bool {
	if !guestPolicy(a.Guests) || (a.Content != nil && !a.Content.valid()) {
		return false
	}
	validHash := func(h string) bool {
		b, err := base64.RawStdEncoding.DecodeString(h)
		return err == nil && len(b) == 48
	}
	for name, flags := range a.Groups {
		if !validLabel(name) {
			return false
		}
		for _, flag := range flags {
			if !slices.Contains(permissions, flag) {
				return false
			}
		}
	}
	for name, u := range a.Accounts {
		if !validLabel(name) || !validHash(u.Hash) {
			return false
		}
		if _, ok := a.Groups[u.Group]; u.Group != "" && !ok {
			return false
		}
	}
	for key, g := range a.Gates {
		kind, name, _ := strings.Cut(key, ":")
		if !(kind == "text" && slices.Contains(a.Text, name) || kind == "voice" && slices.Contains(a.Voice, name)) {
			return false
		}
		if g.Archived && (key == "text:"+a.Text[0] || key == "voice:"+a.Voice[0]) {
			return false
		}
		if key == "text:"+a.Text[0] && (g.Private || g.Hash != "") {
			return false
		}
		if g.Hash != "" && !validHash(g.Hash) {
			return false
		}
		for _, group := range slices.Concat(g.Groups, g.Managers) {
			if _, ok := a.Groups[group]; !ok {
				return false
			}
		}
	}
	return true
}

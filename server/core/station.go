package main

import (
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"net/netip"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/gorilla/websocket"
	"github.com/pion/webrtc/v4"
)

const (
	maxAttachment = 2 << 20
	maxStorage    = 100 << 20
	maxHistory    = 100
)

type stationMessage struct {
	Digest     string `json:"digest,omitempty"`
	Size       int    `json:"size,omitempty"`
	Seq        int64  `json:"seq,omitempty"`
	Registered bool   `json:"registered,omitempty"`
	ID         string `json:"id,omitempty"`
	Owner      string `json:"owner,omitempty"`
	Reply      string `json:"reply,omitempty"`
	Sent       int64  `json:"sent,omitempty"`
	Edited     bool   `json:"edited,omitempty"`
	Removed    bool   `json:"removed,omitempty"`
	Pinned     bool   `json:"pinned,omitempty"`
	Author     string `json:"author"`
	Text       string `json:"text"`
	File       string `json:"file,omitempty"`
	Expires    int64  `json:"expires,omitempty"`
}
type archive struct {
	Maintenance   string                      `json:"maintenance,omitempty"`
	BandwidthKbps int                         `json:"bandwidthKbps,omitempty"`
	Cursors       map[string]map[string]int64 `json:"cursors,omitempty"`
	control
	Topics      map[string]string `json:"topics,omitempty"`
	LinkedText  map[string]string `json:"linkedText,omitempty"`
	Text, Voice []string
	History     map[string][]stationMessage
	VoiceRules  map[string]voiceRule `json:"voiceRules,omitempty"`
}
type station struct {
	operations
	coordinator *hub
	days        []usageDay
	paused      map[string]*pendingUpload
	sample      healthSample
	readDirty   bool
	sync.Mutex
	dir, pass, admin string
	router           *audioRouter
	db               archive
	clients          map[string]*stationClient
	slots            chan struct{}
}
type stationClient struct {
	generation                    uint64
	device                        string
	guard                         *egressGuard
	handoff                       string
	localQuiet                    bool
	staging                       *pendingUpload
	syncRead                      bool
	indexed                       map[string]bool
	registered                    bool
	unlocked                      map[string]string
	chat                          bool
	ip, memberID                  string
	since, lastPoke, receivedPoke time.Time
	rtt, ping                     atomic.Int64
	conn                          *websocket.Conn
	out                           chan []byte
	terminal                      chan []byte
	name, voice, text, seat       string
	admin, quiet, publish         bool
	track                         *webrtc.TrackLocalStaticRTP
	links                         map[string]*webrtc.PeerConnection
}
type instruction struct {
	BandwidthKbps                                                                                  *int
	Device, OTP                                                                                    string
	Handoff                                                                                        string
	Resume                                                                                         string
	Managers                                                                                       []string
	Offset, Size                                                                                   int
	Digest                                                                                         string
	Takeover                                                                                       bool
	SyncRead                                                                                       bool
	Read                                                                                           map[string]string
	BindAdmin                                                                                      bool
	Limits                                                                                         *contentPolicy
	Current, Code, Guests                                                                          string
	Closed, Members                                                                                bool
	Mode, Secret, Group, Category, Reason                                                          string
	proof                                                                                          string
	Hours                                                                                          int
	Allowed, Permit                                                                                []string
	Private, Reset, BlockIP                                                                        bool
	Position                                                                                       int
	Chat                                                                                           bool
	ID, Reply                                                                                      string
	Rule                                                                                           *voiceRule
	Type, Name, Password, AdminKey, Channel, Kind, To, Seat, Source, SDP, Text, Data, File, Member string
	Publish                                                                                        bool
}
type frame map[string]any

func readSecret(path string) (string, error) {
	if _, err := os.Stat(path); errors.Is(err, os.ErrNotExist) {
		if os.Getenv("VOX_MASTER_FILE") != "" {
			return "", errors.New("missing station credential in protected deployment")
		}
		if err = initHostKey(path); err != nil {
			return "", err
		}
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	key, err := decodeSecret(filepath.Base(path), data)
	if err != nil {
		return "", err
	}
	if len(key) < 12 || len(key) > 128 || strings.ContainsAny(key, "\r\n") {
		return "", errors.New("station secrets must be 12-128 bytes on a single line")
	}
	return key, nil
}
func newStation(dir string, r *audioRouter) (*station, error) {
	if err := os.MkdirAll(filepath.Join(dir, "files"), 0700); err != nil {
		return nil, err
	}
	pass, err := readSecret(filepath.Join(dir, "password.txt"))
	if err != nil {
		return nil, err
	}
	key, err := readSecret(filepath.Join(dir, "admin.key"))
	if err != nil {
		return nil, err
	}
	if key == pass {
		return nil, errors.New("use a separate admin key")
	}
	s := &station{sample: healthSample{start: time.Now(), last: time.Now()}, dir: dir, pass: pass, admin: key, router: r, clients: map[string]*stationClient{}, slots: make(chan struct{}, 48)}
	data, err := os.ReadFile(filepath.Join(dir, "channels.json"))
	if errors.Is(err, os.ErrNotExist) {
		s.db = archive{Text: []string{"综合", "组队"}, Voice: []string{"大厅", "游戏", "闲聊"}, History: map[string][]stationMessage{}}
		if !s.save(s.db) {
			return nil, errors.New("cannot initialize channels")
		}
	} else if err != nil {
		return nil, err
	} else if json.Unmarshal(data, &s.db) != nil || len(s.db.Text) == 0 || len(s.db.Voice) == 0 || s.db.History == nil {
		return nil, errors.New("invalid channels.json")
	}
	for name, rule := range s.db.VoiceRules {
		if !slices.Contains(s.db.Voice, name) || rule.Temporary || !rule.valid() {
			return nil, errors.New("invalid voiceRules in channels.json")
		}
	}
	if !s.db.validLayout() || !s.db.validControl() {
		return nil, errors.New("invalid channel layout or access rules in channels.json")
	}
	// Older snapshots have no authenticated author identity. Preserve the
	// original text but never assign edit rights from a matching nickname.
	for _, list := range s.db.History {
		for i := range list {
			if list[i].Seq == 0 {
				list[i].Seq = int64(i + 1)
			}
			if list[i].ID == "" {
				list[i].ID = token()
			}
		}
	}
	if !s.clearStaleBindings() {
		return nil, errors.New("cannot invalidate stale administrator bindings")
	}
	s.loadTraffic()
	s.cleanParts()
	s.sweep()
	return s, nil
}

// Publish the new snapshot only after the durable write succeeds.
func (s *station) save(next archive) bool {
	path := filepath.Join(s.dir, "channels.json")
	data, err := json.Marshal(next.persistent())
	if err != nil {
		return false
	}
	f, err := os.CreateTemp(s.dir, "snapshot-")
	if err != nil {
		return false
	}
	defer os.Remove(f.Name())
	_, err = f.Write(data)
	if err == nil {
		err = f.Sync()
	}
	if f.Close() != nil || err != nil || os.Rename(f.Name(), path) != nil {
		return false
	}
	s.db = next
	s.readDirty = false
	return true
}
func (s *station) sweep() int64 {
	live := map[string]bool{}
	now := time.Now().Unix()
	for _, list := range s.db.History {
		for _, m := range list {
			if m.Expires > now {
				live[m.File] = true
			}
		}
	}
	dir := filepath.Join(s.dir, "files")
	entries, err := os.ReadDir(dir)
	if err != nil {
		return int64(s.db.limits().Quota) << 20
	}
	var used int64
	for _, e := range entries {
		if e.IsDir() || !strings.HasSuffix(e.Name(), ".blob") {
			continue
		}
		if !live[strings.TrimSuffix(e.Name(), ".blob")] && os.Remove(filepath.Join(dir, e.Name())) == nil {
			continue
		}
		if info, err := e.Info(); err == nil {
			used += info.Size()
		}
	}
	return used
}
func validLabel(name string) bool {
	return len(name) > 0 && utf8.RuneCountInString(name) <= 24 && strings.IndexFunc(name, func(r rune) bool { return unicode.IsControl(r) || unicode.Is(unicode.Cf, r) }) < 0
}
func sameKey(a, b string) bool {
	x, y := sha256.Sum256([]byte(a)), sha256.Sum256([]byte(b))
	return subtle.ConstantTimeCompare(x[:], y[:]) == 1
}
func (p *stationClient) send(msg frame) {
	data, _ := json.Marshal(msg)
	select {
	case p.out <- data:
	default:
		_ = p.conn.Close()
	}
}
func (p *stationClient) write() {
	defer p.conn.Close()
	timer := time.NewTicker(12 * time.Second)
	ping := func() error {
		p.ping.Store(time.Now().UnixMilli())
		return p.conn.WriteControl(websocket.PingMessage, nil, time.Now().Add(5*time.Second))
	}
	if ping() != nil {
		return
	}
	defer timer.Stop()
	for {
		select {
		case final := <-p.terminal:
			p.conn.SetWriteDeadline(time.Now().Add(3 * time.Second))
			_ = p.conn.WriteMessage(websocket.TextMessage, final)
			return
		case buf, ok := <-p.out:
			if !ok {
				return
			}
			p.conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if p.conn.WriteMessage(websocket.TextMessage, buf) != nil {
				return
			}
			if p.guard != nil {
				p.guard.sockets.Add(int64(len(buf)))
			}
		case <-timer.C:
			if ping() != nil {
				return
			}
		}
	}
}

// Only a local reverse proxy may supply the address. Never broadcast it.
func stationAddress(r *http.Request) string {
	src, err := netip.ParseAddrPort(r.RemoteAddr)
	if err != nil {
		return ""
	}
	ip := src.Addr().Unmap()
	if ip.IsLoopback() {
		forwarded, err := netip.ParseAddr(r.Header.Get("X-Real-IP"))
		if err != nil {
			return ""
		}
		ip = forwarded.Unmap()
	}
	return ip.String()
}

func (s *station) serve(origin string) http.HandlerFunc {
	up := websocket.Upgrader{CheckOrigin: func(r *http.Request) bool {
		o := r.Header.Get("Origin")
		return o == "" || o == origin || (origin == "" && o == "http://"+r.Host)
	}}
	return func(w http.ResponseWriter, r *http.Request) {
		select {
		case s.slots <- struct{}{}:
			defer func() { <-s.slots }()
		default:
			http.Error(w, "busy", 503)
			return
		}
		ip := stationAddress(r)
		network := networkID(ip)
		if network != "" {
			if !s.admission.start(network, time.Now()) {
				http.Error(w, "busy", http.StatusTooManyRequests)
				return
			}
			defer s.admission.done(network)
		}
		ws, err := up.Upgrade(w, r, nil)
		if err != nil {
			return
		}
		p := &stationClient{conn: ws, out: make(chan []byte, 48), terminal: make(chan []byte, 1), links: map[string]*webrtc.PeerConnection{}}
		if s.coordinator != nil {
			p.guard = &s.coordinator.guard
		}
		defer ws.Close()
		ws.SetReadLimit(2048)
		ws.SetReadDeadline(time.Now().Add(10 * time.Second))
		var c instruction
		if ws.ReadJSON(&c) != nil {
			return
		}
		reject := func(reason string) {
			ws.SetWriteDeadline(time.Now().Add(4 * time.Second))
			_ = ws.WriteJSON(frame{"type": "denied", "error": reason})
		}
		p.ip = ip
		s.Lock()
		now := time.Now()
		if s.locked(p.ip, now) {
			s.record("拦截登录", now)
			s.Unlock()
			reject("多次验证失败，暂时限制登录，请 3 分钟后重试。")
			return
		}
		p.generation = s.generation
		valid := c.Type == "login" && sameKey(c.Password, s.pass) && (c.AdminKey == "" || sameKey(c.AdminKey, s.admin))
		if !valid {
			s.failed(p.ip, "站点凭据验证失败", now)
		}
		s.Unlock()
		if !valid {
			time.Sleep(700 * time.Millisecond)
			reject("服务器密码或管理员密钥不正确。")
			return
		}
		p.memberID, p.since = token(), time.Now()
		switch c.Device {
		case "Windows", "Android", "Web":
			p.device = c.Device
		default:
			p.device = "未知"
		}
		p.name = strings.TrimSpace(c.Name)
		p.admin = c.AdminKey != ""
		p.chat = c.Chat
		p.syncRead = c.SyncRead
		if !validLabel(p.name) {
			reject("昵称应为 1～24 个可见字符。")
			return
		}
		if c.Mode == "recover" {
			if msg := s.recoverAccount(p, c); msg != "" {
				reject(msg)
				return
			}
			ws.SetWriteDeadline(time.Now().Add(4 * time.Second))
			_ = ws.WriteJSON(frame{"type": "recovered"})
			return
		}
		if msg := s.authorize(p, c); msg != "" {
			reject(msg)
			return
		}
		c = instruction{}
		go p.write()
		defer func() {
			s.Lock()
			defer s.Unlock()
			if s.clients[p.name] == p {
				s.clearVoice(p)
				delete(s.clients, p.name)
				s.park(p)
				s.state()
			}
			if s.readEnabled(p) {
				s.flushRead()
			}
			p.abortUpload()
			close(p.out)
		}()
		refresh := func() { ws.SetReadDeadline(time.Now().Add(36 * time.Second)) }
		ws.SetPongHandler(func(string) error {
			if t := p.ping.Swap(0); t > 0 {
				p.rtt.Store(max(1, time.Now().UnixMilli()-t))
			}
			refresh()
			return nil
		})
		ws.SetReadLimit(3 << 20)
		refresh()
		start := time.Now()
		n := 0
		large := 0
		for {
			var cmd instruction
			if ws.ReadJSON(&cmd) != nil {
				return
			}
			refresh()
			if time.Since(start) > time.Second {
				start = time.Now()
				n = 0
				large = 0
			}
			n++
			if (cmd.Type == "upload" || cmd.Type == "download") && cmd.Mode != "part" {
				large++
			}
			if n > 64 || large > 3 {
				return
			}
			if cmd.Type == "download" && p.guard != nil && p.guard.limit.Load() > 0 {
				// V26+ peers request one 48 KiB block at a time. Pace before
				// the station mutex; the socket writer can keep sending control frames.
				if cmd.Mode != "part" {
					p.send(frame{"type": "warning", "error": "带宽保护已开启，请使用支持分块下载的新版客户端。"})
					continue
				}
				delay, ok := p.guard.reserve(time.Now(), blockSize*4/3+256, 4*time.Second)
				if !ok {
					p.send(frame{"type": "part", "id": shortID(cmd.ID), "error": "当前带宽优先用于语音，请稍后重试下载。"})
					continue
				}
				if delay > 0 {
					time.Sleep(delay)
				}
			}
			if cmd.Type == "account" {
				result := s.accountCommand(p, cmd)
				p.send(result)
				continue
			}
			if cmd.Secret != "" {
				s.prepareSecret(p, &cmd)
			}
			if cmd.Type == "offer" {
				s.negotiate(p, cmd)
				continue
			}
			s.Lock()
			if s.clients[p.name] != p {
				s.Unlock()
				return
			}
			if msg := s.action(p, cmd); msg != "" {
				if cmd.Mode == "part" && (cmd.Type == "upload" || cmd.Type == "download") {
					if cmd.Type == "upload" {
						p.abortUpload()
					}
					p.send(frame{"type": "part", "id": shortID(cmd.ID), "error": msg})
					s.Unlock()
					continue
				}
				p.send(frame{"type": "warning", "error": msg})
			}
			s.Unlock()
		}
	}
}

func (s *station) history(p *stationClient) {
	if !s.allowed(p, "text:"+p.text) {
		return
	}
	f := frame{"type": "history", "channel": p.text, "items": s.db.History[p.text]}
	if s.readEnabled(p) {
		f["inbox"] = s.pending(p, p.text)
	}
	p.send(f)
}
func (s *station) clearVoice(p *stationClient) {
	for _, other := range s.clients {
		for id, pc := range other.links {
			if other == p || id == p.seat {
				delete(other.links, id)
				go pc.Close()
			}
		}
	}
	p.localQuiet = false
	p.voice = ""
	p.seat = ""
	p.publish = false
	p.track = nil
}
func (s *station) joinVoice(p *stationClient, channel string, publish bool) {
	muted := p.voice == channel && p.localQuiet
	s.clearVoice(p)
	p.localQuiet = muted
	if channel == "" {
		return
	}
	p.voice = channel
	p.seat = token()
	p.publish = publish && s.canTalk(p, channel)
	if p.publish {
		p.track, _ = webrtc.NewTrackLocalStaticRTP(opus(), "voice", p.seat)
	}
}

func (s *station) negotiate(p *stationClient, c instruction) {
	s.Lock()
	var track *webrtc.TrackLocalStaticRTP
	for _, q := range s.clients {
		if q.seat == c.Source && q.voice == p.voice {
			track = q.track
			break
		}
	}
	if s.clients[p.name] != p || p.seat != c.Seat || track == nil || p.links[c.Source] != nil {
		s.Unlock()
		return
	}
	s.Unlock()
	pc, answer, err := s.router.answer(track, c.Seat == c.Source, c.SDP)
	s.Lock()
	defer s.Unlock()
	if s.clients[p.name] == p && p.seat == c.Seat {
		for _, q := range s.clients {
			if q.track == track && q.voice == p.voice {
				if err != nil {
					p.send(frame{"type": "warning", "error": "语音协商失败，请重新加入语音频道。"})
					return
				}
				p.links[c.Source] = pc
				p.send(frame{"type": "answer", "source": c.Source, "seat": c.Seat, "sdp": answer})
				return
			}
		}
	}
	if pc != nil {
		go pc.Close()
	}
}

func (s *station) dispatch(p *stationClient, c instruction) string {
	channel := strings.TrimSpace(c.Channel)
	switch c.Type {
	case "cancelUpload":
		if u := s.paused[p.name]; u != nil && u.receipt == c.Resume && u.account == p.registered {
			s.dropPending(p.name)
		}
		if p.staging != nil && c.ID == p.staging.id {
			p.abortUpload()
		}
	case "pulse":
		p.send(frame{"type": "alive"})
	case "info", "poke":
		q := s.clients[c.To]
		if q == nil || q.memberID != c.Member {
			return "对方已离开或重新连接。"
		}
		if c.Type == "info" {
			details := frame{"type": "info", "member": q.memberID, "rtt": q.rtt.Load(), "seconds": int(time.Since(q.since).Seconds())}
			if p == q || p.admin {
				details["ip"] = q.ip
			}
			p.send(details)
			return ""
		}
		body := strings.TrimSpace(c.Text)
		if p == q || p.quiet || len(body) == 0 || utf8.RuneCountInString(body) > 160 || strings.IndexFunc(body, unicode.IsControl) >= 0 {
			return "请发送 1～160 字的单行提醒，禁言时不可发送。"
		}
		if time.Since(p.lastPoke) < 5*time.Second || time.Since(q.receivedPoke) < 3*time.Second {
			return "提醒太频繁，请稍后重试。"
		}
		p.lastPoke = time.Now()
		q.receivedPoke = p.lastPoke
		q.send(frame{"type": "poke", "name": p.name, "text": body})
	case "layout":
		return s.setLayout(p, c, channel)
	case "createVoice", "configureVoice":
		return s.configureVoice(p, c, channel)
	case "voice":
		if msg := s.checkEntry(p, channel); channel != "" && msg != "" {
			return msg
		}
		s.joinVoice(p, channel, c.Publish)
		s.state()
	case "text":
		if !slices.Contains(s.db.Text, channel) {
			return "文字频道已删除。"
		}
		if p.text != channel {
			p.abortUpload()
		}
		p.text = channel
		s.history(p)
	case "edit", "recall", "pin", "unpin":
		return s.modifyMessage(p, c, channel)
	case "message", "upload":
		if channel != p.text {
			return "频道已切换，请重试。"
		}
		msg := stationMessage{Seq: lastSeq(s.db.History[channel]) + 1, Registered: p.registered, ID: token(), Owner: p.memberID, Sent: time.Now().Unix(), Author: p.name, Text: strings.TrimSpace(c.Text)}
		if c.Reply != "" {
			i := findLine(s.db.History[channel], c.Reply)
			if i < 0 || s.db.History[channel][i].Removed {
				return "引用的消息已失效。"
			}
			msg.Reply = c.Reply
		}
		if msg.Text == "" || utf8.RuneCountInString(msg.Text) > 1000 {
			return "请输入 1～1000 字。"
		}
		if c.Type == "upload" {
			if unsafeName(msg.Text) {
				return "请勿上传程序、脚本、快捷方式、活动网页或系统保留文件名。"
			}
			if strings.ContainsAny(msg.Text, "/\\:") || msg.Text == "." || msg.Text == ".." || len(msg.Text) > 180 || strings.IndexFunc(msg.Text, func(r rune) bool { return unicode.IsControl(r) || unicode.Is(unicode.Cf, r) }) >= 0 {
				return "请更换文件名。"
			}
			if c.Mode == "part" {
				done, err := s.putPart(p, c, &msg)
				if !done || err != "" {
					return err
				}
			} else {
				data, err := base64.StdEncoding.DecodeString(c.Data)
				if err != nil || len(data) == 0 || len(data) > maxAttachment {
					return "仅支持 1 字节至 2 MiB 的文件。"
				}
				if riskyPayload(msg.Text, data) {
					return "不允许的文件类型，或图片格式与后缀不一致。"
				}
				if s.diskLow(len(data)) {
					return "磁盘空间不足，已暂停上传。"
				}
				limits := s.db.limits()
				if limits.UploadsOff {
					return "服务器已暂停上传附件。"
				}
				if s.sweep()+s.reserved(nil)+int64(len(data)) > int64(limits.Quota)<<20 {
					return "临时文件空间已满。"
				}
				msg.Size = len(data)
				msg.Digest = digestBytes(data)
				msg.File = token()
				msg.Expires = time.Now().Add(time.Duration(limits.Minutes) * time.Minute).Unix()
				if os.WriteFile(filepath.Join(s.dir, "files", msg.File+".blob"), data, 0600) != nil {
					return "存储附件失败。"
				}
			}
		}
		next := s.db
		next.History = map[string][]stationMessage{}
		for k, v := range s.db.History {
			next.History[k] = v
		}
		list := append(slices.Clone(next.History[channel]), msg)
		if keep := next.limits().Lines; len(list) > keep {
			list = list[len(list)-keep:]
		}
		next.History[channel] = list
		if !s.save(next) {
			if msg.File != "" {
				s.sweep()
			}
			return "保存聊天记录失败。"
		}
		s.notifyMessage(channel, msg, "message")
		if c.Type == "upload" && c.Mode == "part" {
			p.send(frame{"type": "part", "id": c.ID, "offset": msg.Size, "done": true})
		}
	case "download":
		for _, m := range s.db.History[p.text] {
			if c.File != "" && m.File == c.File && m.Expires > time.Now().Unix() {
				if c.Mode == "part" {
					return s.getPart(p, c, m)
				}
				if m.Size > maxAttachment {
					return "大附件需要 V26 客户端。"
				}
				b, err := os.ReadFile(filepath.Join(s.dir, "files", m.File+".blob"))
				if err != nil {
					return "文件已清理。"
				}
				p.send(frame{"type": "download", "file": m.File, "name": m.Text, "data": b})
				return ""
			}
		}
		return "文件已过期或不属于此频道。"
	case "add", "remove":
		if !p.admin {
			return "需要管理员权限。"
		}
		if !validLabel(channel) {
			return "请填写 1～24 个字符的频道名。"
		}
		next := s.db
		rooms := &next.Text
		if c.Kind == "voice" {
			rooms = &next.Voice
		} else if c.Kind != "text" {
			return "频道类型无效。"
		}
		i := slices.Index(*rooms, channel)
		if c.Type == "add" {
			if i >= 0 || len(*rooms) >= 12 {
				return "频道重名或数量已达上限。"
			}
			*rooms = append(slices.Clone(*rooms), channel)
		} else {
			if i <= 0 {
				return "默认频道或不存在的频道无法删除。"
			}
			*rooms = slices.Delete(slices.Clone(*rooms), i, i+1)
			next.removeDetails(c.Kind, channel)
			next.Gates = copyMap(next.Gates)
			delete(next.Gates, c.Kind+":"+channel)
			if c.Kind == "text" {
				for name, u := range s.paused {
					if u.room == channel {
						s.dropPending(name)
					}
				}
			}
			if c.Kind == "voice" {
				next.setRule(channel, voiceRule{})
			}
			if c.Kind == "text" {
				next.Cursors = copyMap(next.Cursors)
				delete(next.Cursors, channel)
				next.History = map[string][]stationMessage{}
				for k, v := range s.db.History {
					if k != channel {
						next.History[k] = v
					}
				}
			}
		}
		if !s.save(next) {
			return "频道保存失败。"
		}
		for _, q := range s.clients {
			if !slices.Contains(s.db.Text, q.text) {
				q.abortUpload()
				q.text = s.db.Text[0]
				s.history(q)
			}
			if !slices.Contains(s.db.Voice, q.voice) && q.voice != "" {
				s.clearVoice(q)
			}
		}
		s.state()
	case "kick", "quiet", "move", "eject":
		q := s.clients[c.To]
		if q == nil || q.admin || (c.Member != "" && q.memberID != c.Member) {
			return "没有权限或成员已离开。"
		}
		scoped := !p.admin && !s.flag(p, "moderate")
		if scoped {
			key := "voice:" + q.voice
			if q.voice == "" || c.Seat != q.seat || !s.manages(p, key) || s.manages(q, key) || (c.Type != "quiet" && c.Type != "eject") || (c.Type == "quiet" && q.quiet) {
				return "没有该频道的管理权限。"
			}
		}
		if !p.admin && (c.Member == "" || q == p || s.flag(q, "moderate")) {
			return "没有权限或成员已离开。"
		}
		switch c.Type {
		case "eject":
			if q.voice == "" || c.Member != q.memberID || c.Seat != q.seat {
				return "成员已切换或离开频道。"
			}
			s.clearVoice(q)
			q.send(frame{"type": "warning", "error": "管理员已将你移出语音频道，仍可继续文字聊天。"})
		case "kick":
			s.clearVoice(q)
			delete(s.clients, q.name)
			final, _ := json.Marshal(frame{"type": "denied", "error": "你已被管理员移出服务器。"})
			q.terminal <- final
		case "quiet":
			if scoped {
				q.localQuiet = !q.localQuiet
			} else if q.localQuiet {
				q.localQuiet = false
			} else {
				q.quiet = !q.quiet
			}
			s.joinVoice(q, q.voice, false)
		case "move":
			if !s.allowed(p, "voice:"+channel) || !s.allowed(q, "voice:"+channel) {
				return "目标成员或操作者无权进入该频道。"
			}
			if msg := s.checkEntry(q, channel); msg != "" {
				return msg
			}
			s.joinVoice(q, channel, false)
		}
		s.state()
	default:
		return "不支持的操作。"
	}
	return ""
}

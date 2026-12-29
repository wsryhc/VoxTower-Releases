package main

import (
	"slices"
	"strings"
	"time"
)

// Build a separate projection for every viewer. A hidden channel must not
// reappear through a member seat, a linked text channel or an unread event.
func (s *station) state() {
	var moved []*stationClient
	for _, p := range s.clients {
		if p.text != "" && !s.allowed(p, "text:"+p.text) {
			p.abortUpload()
			p.text = s.db.Text[0]
			moved = append(moved, p)
		}
		if p.staging != nil && (s.flag(p, "noFiles") || s.flag(p, "readOnly") || s.db.Gates["text:"+p.text].Archived) {
			p.abortUpload()
		}
		if p.voice != "" {
			if s.db.Gates["voice:"+p.voice].Archived || !s.allowed(p, "voice:"+p.voice) {
				s.clearVoice(p)
			} else if p.publish && !s.canTalk(p, p.voice) {
				s.joinVoice(p, p.voice, false)
			}
		}
		for key, hash := range p.unlocked {
			if !s.visible(p, key) || s.db.Gates[key].Hash != hash {
				delete(p.unlocked, key)
			}
		}
	}
	s.removeVacant()
	names := make([]string, 0, len(s.clients))
	for name := range s.clients {
		names = append(names, name)
	}
	slices.Sort(names)
	for _, p := range s.clients {
		texts, voices := []string{}, []string{}
		topics, links, categories := map[string]string{}, map[string]string{}, map[string]string{}
		rules := map[string]voiceRule{}
		managed := []string{}
		locked := []string{}
		private := []string{}
		archived := []string{}
		for _, kind := range []string{"text", "voice"} {
			list := s.db.Text
			if kind == "voice" {
				list = s.db.Voice
			}
			for _, name := range list {
				key := kind + ":" + name
				if !s.visible(p, key) {
					continue
				}
				g := s.db.Gates[key]
				if s.manages(p, key) {
					managed = append(managed, key)
				}
				if g.Archived {
					archived = append(archived, key)
				}
				if g.Category != "" {
					categories[key] = g.Category
				}
				if g.Private {
					private = append(private, key)
				}
				if !s.allowed(p, key) {
					locked = append(locked, key)
				}
				if kind == "voice" {
					voices = append(voices, name)
					if r, ok := s.db.VoiceRules[name]; ok {
						rules[name] = r
					}
					if t := s.db.LinkedText[name]; t != "" && s.visible(p, "text:"+t) && s.allowed(p, key) {
						links[name] = t
					}
				} else {
					texts = append(texts, name)
					if topic := s.db.Topics[name]; topic != "" && s.allowed(p, key) {
						topics[name] = topic
					}
				}
			}
		}
		members := make([]frame, 0, len(names))
		for _, name := range names {
			q := s.clients[name]
			visible := q.voice != "" && s.allowed(p, "voice:"+q.voice)
			m := frame{"name": name, "member": q.memberID, "admin": q.admin, "quiet": q.quiet, "voice": "", "seat": "", "publish": false, "registered": q.registered, "group": s.group(q)}
			if visible {
				m["voice"] = q.voice
				m["quiet"] = q.quiet || q.localQuiet
				m["localQuiet"] = q.localQuiet
				m["delegated"] = !q.admin && !s.flag(q, "moderate") && !s.manages(q, "voice:"+q.voice) && s.manages(p, "voice:"+q.voice)
				m["seat"] = q.seat
				m["publish"] = q.publish
			}
			members = append(members, m)
		}
		p.send(frame{"type": "state", "managed": managed, "inbox": s.syncIndex(p, texts), "archived": archived, "limits": s.db.limits(), "texts": texts, "voices": voices, "members": members, "voiceRules": rules, "topics": topics, "linkedText": links, "categories": categories, "locked": locked, "private": private, "permit": s.permits(p), "closed": s.db.Closed, "guests": s.db.Guests, "group": s.group(p)})
	}
	for _, q := range moved {
		s.history(q)
	}
}

func (s *station) action(p *stationClient, c instruction) (err string) {
	switch c.Type {
	case "read":
		return s.markRead(p, c.Read)
	case "message", "upload", "edit", "recall", "pin", "unpin", "download":
		if c.Type == "upload" && s.db.limits().MembersUpload && !p.registered && !p.admin {
			return "仅注册账号可上传附件。"
		}
		if c.Type != "download" && s.db.Gates["text:"+p.text].Archived {
			return "归档频道仅可阅读，请先恢复频道。"
		}
		if !s.allowed(p, "text:"+p.text) {
			return "没有频道权限。"
		}
		if (c.Type == "message" || c.Type == "edit" || c.Type == "upload") && s.flag(p, "readOnly") {
			return "身份组仅可阅读。"
		}
		if (c.Type == "upload" || c.Type == "download") && s.flag(p, "noFiles") {
			return "身份组不可传输附件。"
		}
	case "poke":
		if s.flag(p, "noPoke") {
			return "身份组不可发送戳一戳。"
		}
	}
	// Explicitly allowlist audit fields. Never log SDP, message bodies, keys
	// or arbitrary request fields as a generic serialized object.
	var target string
	switch c.Type {
	case "add", "remove", "layout", "createVoice", "configureVoice", "access":
		target = strings.TrimSpace(c.Channel)
	case "group", "dropGroup":
		target = strings.TrimSpace(c.Name)
	case "assign":
		target = c.To + " → " + c.Group
	case "unban":
		for _, b := range s.db.Bans {
			if b.ID == c.ID {
				target = b.Name
			}
		}
	case "ban", "kick", "eject", "quiet", "move":
		target = strings.TrimSpace(c.To)
	case "pin", "unpin", "recall":
		target = strings.TrimSpace(c.Channel)
	}
	localAudit := c.Type == "pin" || c.Type == "unpin" || c.Type == "recall"
	delegated := localAudit && s.manages(p, "text:"+p.text)
	if q := s.clients[c.To]; q != nil && (c.Type == "eject" || c.Type == "quiet") && s.manages(p, "voice:"+q.voice) {
		delegated = true
		target = q.voice + " · " + q.name
	}
	if target != "" && (delegated || p.admin || s.flag(p, "moderate") || s.flag(p, "chat")) {
		defer func() {
			if err != "" {
				return
			}
			next := s.db
			next.Log = append(slices.Clone(next.Log), auditEntry{At: time.Now().Unix(), Actor: p.name, Event: c.Type, Target: target})
			if len(next.Log) > 200 {
				next.Log = next.Log[len(next.Log)-200:]
			}
			if !s.save(next) {
				p.send(frame{"type": "warning", "error": "操作成功，但操作日志写入失败。"})
			}

		}()
	}
	switch c.Type {
	case "control", "group", "dropGroup", "assign", "access", "ban", "unban":

		return s.adminAction(p, c)
	case "text", "voice":
		name := strings.TrimSpace(c.Channel)
		if c.Type == "voice" && c.Seat != "" && (c.Seat != p.seat || name != p.voice) {
			return "语音位置已变化，已取消旧连接的重试。"
		}
		if name != "" {
			wasLocked := !s.allowed(p, c.Type+":"+name)
			if msg := s.enter(p, c, name); msg != "" {
				return msg
			}
			if wasLocked && c.Type == "text" {
				s.state()
			}
		}
	}
	return s.dispatch(p, c)
}

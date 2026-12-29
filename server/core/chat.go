package main

import (
	"maps"
	"slices"
	"strings"
	"unicode/utf8"
)

func findLine(list []stationMessage, id string) int {
	if id == "" {
		return -1
	}
	return slices.IndexFunc(list, func(m stationMessage) bool { return m.ID == id })
}

func mentions(text, name string) bool {
	if name == "" {
		return false
	}
	for _, suffix := range strings.Split(text, "@"+name)[1:] {
		if suffix == "" {
			return true
		}
		r, _ := utf8.DecodeRuneInString(suffix)
		if strings.ContainsRune(" \t\r\n，。！？、,.!?:：;；", r) {
			return true
		}
	}
	return false
}

// No message body or attachment key is fanned out to other text channels.
func (s *station) notifyMessage(channel string, m stationMessage, kind string) {
	for _, q := range s.clients {
		if !s.allowed(q, "text:"+channel) {
			continue
		}
		if q.text == channel {
			if kind == "update" && !q.chat {
				s.history(q)
				continue
			}
			q.send(frame{"type": kind, "channel": channel, "item": m})
		} else if q.chat {
			q.send(frame{"type": "activity", "channel": channel, "id": m.ID, "new": kind == "message", "removed": m.Removed, "mention": s.highlighted(q, channel, m)})
		}
	}
}

// Caller holds station lock. Authorship is the current login, never a nickname.
func (s *station) modifyMessage(p *stationClient, c instruction, channel string) string {
	if channel == "" || p.text != channel {
		return "频道已切换，请重试。"
	}
	list := s.db.History[channel]
	pos := findLine(list, c.ID)
	if pos < 0 || list[pos].Removed {
		return "消息已撤回或超出保留范围。"
	}
	m := list[pos]
	own := p.memberID != "" && m.Owner == p.memberID
	switch c.Type {
	case "edit":
		if !own || m.File != "" {
			return "只能编辑本次登录发送的文字。"
		}
		body := strings.TrimSpace(c.Text)
		if body == "" || utf8.RuneCountInString(body) > 1000 {
			return "请输入 1～1000 字。"
		}
		m.Text = body
		m.Edited = true
	case "recall":
		if !own && !p.admin && !s.flag(p, "chat") && !s.manages(p, "text:"+channel) {
			return "无权撤回该消息。"
		}
		m = stationMessage{Seq: m.Seq, Registered: m.Registered, ID: m.ID, Owner: m.Owner, Author: m.Author, Sent: m.Sent, Text: "消息已撤回", Removed: true}
	case "pin", "unpin":
		if !p.admin && !s.flag(p, "chat") && !s.manages(p, "text:"+channel) {
			return "仅管理员可以置顶。"
		}
		m.Pinned = c.Type == "pin"
	default:
		return "不支持此操作。"
	}
	next := s.db
	next.History = maps.Clone(next.History)
	next.History[channel] = slices.Clone(list)
	next.History[channel][pos] = m
	if !s.save(next) {
		return "保存消息变更失败。"
	}
	if m.Removed && list[pos].File != "" {
		s.sweep()
	}
	s.notifyMessage(channel, m, "update")
	return ""
}

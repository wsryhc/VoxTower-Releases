package main

import (
	"maps"
	"slices"
)

// Zero capacity uses the station limit. A broadcast channel has admin speakers.
type voiceRule struct {
	Capacity  int  `json:"capacity"`
	Broadcast bool `json:"broadcast"`
	Temporary bool `json:"temporary"`
}

func (r voiceRule) valid() bool { return r.Capacity >= 0 && r.Capacity <= 20 }

func (a *archive) setRule(name string, rule voiceRule) {
	a.VoiceRules = maps.Clone(a.VoiceRules)
	if rule == (voiceRule{}) {
		delete(a.VoiceRules, name)
		return
	}
	if a.VoiceRules == nil {
		a.VoiceRules = make(map[string]voiceRule)
	}
	a.VoiceRules[name] = rule
}

// Chat and attachment writes also snapshot the channel list. Never include
// temporary rooms in any of those snapshots.
func (a archive) persistent() archive {
	a.VoiceRules = maps.Clone(a.VoiceRules)
	a.LinkedText = maps.Clone(a.LinkedText)
	a.Gates = maps.Clone(a.Gates)
	a.Voice = slices.DeleteFunc(slices.Clone(a.Voice), func(name string) bool {
		if !a.VoiceRules[name].Temporary {
			return false
		}
		delete(a.VoiceRules, name)
		delete(a.LinkedText, name)
		delete(a.Gates, "voice:"+name)
		return true
	})
	return a
}

// All methods below run under the station mutex.
func (s *station) occupants(name string) int {
	n := 0
	for _, p := range s.clients {
		if p.voice == name {
			n++
		}
	}
	return n
}

func (s *station) checkEntry(p *stationClient, name string) string {
	if s.db.Gates["voice:"+name].Archived {
		return "该语音频道已归档。"
	}
	if !slices.Contains(s.db.Voice, name) {
		return "语音频道已删除。"
	}
	capacity := s.db.VoiceRules[name].Capacity
	if p.voice != name && capacity > 0 && s.occupants(name) >= capacity {
		return "语音频道已满，请选择其他频道。"
	}
	return ""
}

// Inspect final occupancy, not the transient empty seat during renegotiation.
func (s *station) removeVacant() {
	s.db.Voice = slices.DeleteFunc(s.db.Voice, func(name string) bool {
		if !s.db.VoiceRules[name].Temporary || s.occupants(name) > 0 {
			return false
		}
		delete(s.db.VoiceRules, name)
		delete(s.db.LinkedText, name)
		delete(s.db.Gates, "voice:"+name)
		return true
	})
}

func (s *station) configureVoice(p *stationClient, c instruction, name string) string {
	if !p.admin {
		return "需要管理员权限。"
	}
	if !validLabel(name) {
		return "请填写 1～24 个字符的频道名。"
	}
	if c.Rule == nil || !c.Rule.valid() {
		return "人数上限应为 1～20，0 表示跟随服务器。"
	}
	rule := *c.Rule
	next := s.db
	create := c.Type == "createVoice"
	exists := slices.Contains(next.Voice, name)
	old := next.VoiceRules[name]
	if create {
		if exists || len(next.Voice) >= 12 {
			return "频道重名或数量已达上限。"
		}
		next.Voice = append(slices.Clone(next.Voice), name)
	} else {
		if !exists || rule.Temporary != old.Temporary {
			return "频道已变更，请重新打开频道设置。"
		}
		if rule.Capacity > 0 && rule.Capacity < s.occupants(name) {
			return "人数上限不能低于频道当前人数。"
		}
	}
	next.setRule(name, rule)
	if rule.Temporary {
		s.db = next
		if create {
			s.joinVoice(p, name, c.Publish)
		}
	} else if !s.save(next) {
		return "频道保存失败。"
	}
	if !old.Broadcast && rule.Broadcast {
		for _, q := range s.clients {
			if q.voice == name && q.publish && !s.canTalk(q, name) {
				s.joinVoice(q, name, false)
			}
		}
	}
	s.state()
	return ""
}

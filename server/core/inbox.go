package main

import "slices"

// A cursor belongs to a registered account and a text channel. Sequence
// numbers survive edits, recall and trimming, but never grant access by ID.
func lastSeq(list []stationMessage) int64 {
	if len(list) == 0 {
		return 0
	}
	return list[len(list)-1].Seq
}

func (s *station) readEnabled(p *stationClient) bool {
	return p.syncRead && p.registered && p.chat
}
func (s *station) setRead(channel, name string, seq int64) {
	if s.db.Cursors == nil {
		s.db.Cursors = map[string]map[string]int64{}
	}
	if s.db.Cursors[channel] == nil {
		s.db.Cursors[channel] = map[string]int64{}
	}
	s.db.Cursors[channel][name] = seq
	s.readDirty = true
}
func (s *station) flushRead() bool {
	return !s.readDirty || s.save(s.db)
}

// Replies match an authenticated author, not a reusable guest nickname.
// The per-login owner token remains the only basis for editing a message.
func (s *station) highlighted(p *stationClient, channel string, m stationMessage) bool {
	if m.Removed {
		return false
	}
	if m.File == "" && mentions(m.Text, p.name) {
		return true
	}
	if m.Reply == "" {
		return false
	}
	list := s.db.History[channel]
	i := findLine(list, m.Reply)
	if i < 0 {
		return false
	}
	parent := list[i]
	return (p.memberID != "" && parent.Owner == p.memberID) || (p.registered && parent.Registered && parent.Author == p.name)
}

// Only opaque IDs and mention flags go to unselected channels.
func (s *station) pending(p *stationClient, channel string) frame {
	list := s.db.History[channel]
	latest := ""
	if len(list) > 0 {
		latest = list[len(list)-1].ID
	}
	pos, known := s.db.Cursors[channel][p.name]
	if !known {
		// Do not turn a whole pre-existing archive into unread messages.
		pos = lastSeq(list)
		s.setRead(channel, p.name, pos)
	}
	gap := len(list) > 0 && pos+1 < list[0].Seq
	entries := []frame{}
	for _, m := range list {
		if m.Seq <= pos || m.Removed || (m.Registered && m.Author == p.name) {
			continue
		}
		entries = append(entries, frame{"id": m.ID, "mention": s.highlighted(p, channel, m)})
	}
	return frame{"latest": latest, "gap": gap, "items": entries}
}

// Rebuild only on login, unlock or gaining access. A change of voice seat
// must not cause all participants' histories to be scanned again.
func (s *station) syncIndex(p *stationClient, channels []string) map[string]frame {
	if !s.readEnabled(p) {
		return nil
	}
	if p.indexed == nil {
		p.indexed = map[string]bool{}
	}
	for channel := range p.indexed {
		if !slices.Contains(channels, channel) || !s.allowed(p, "text:"+channel) {
			delete(p.indexed, channel)
		}
	}
	var updates map[string]frame
	for _, channel := range channels {
		if p.indexed[channel] || !s.allowed(p, "text:"+channel) {
			continue
		}
		if updates == nil {
			updates = map[string]frame{}
		}
		updates[channel] = s.pending(p, channel)
		p.indexed[channel] = true
	}
	return updates
}
func (s *station) markRead(p *stationClient, marks map[string]string) string {
	if !s.readEnabled(p) || len(marks) == 0 || len(marks) > 12 {
		return "需要支持已读同步的注册账号。"
	}
	for key, id := range marks {
		if !p.indexed[key] || !s.allowed(p, "text:"+key) || !slices.Contains(s.db.Text, key) {
			continue
		}
		list := s.db.History[key]
		i := findLine(list, id)
		if i < 0 {
			continue
		}
		seq := list[i].Seq
		if seq > s.db.Cursors[key][p.name] {
			s.setRead(key, p.name, seq)
		}
	}
	return ""
}

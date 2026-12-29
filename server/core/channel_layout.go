package main

import (
	"maps"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

func validTopic(value string) bool {
	return utf8.RuneCountInString(value) <= 96 && strings.IndexFunc(value, func(r rune) bool { return unicode.IsControl(r) || unicode.Is(unicode.Cf, r) }) < 0
}

func (a archive) validLayout() bool {
	for k, v := range a.Topics {
		if !slices.Contains(a.Text, k) || !validTopic(v) {
			return false
		}
	}
	for k, v := range a.LinkedText {
		if !slices.Contains(a.Voice, k) || !slices.Contains(a.Text, v) {
			return false
		}
	}
	return true
}

func (a *archive) removeDetails(kind, name string) {
	a.LinkedText = maps.Clone(a.LinkedText)
	if kind == "voice" {
		delete(a.LinkedText, name)
	} else {
		a.Topics = maps.Clone(a.Topics)
		delete(a.Topics, name)
		maps.DeleteFunc(a.LinkedText, func(_, v string) bool { return v == name })
	}
}

// The first entry is the server default. A link is a navigation shortcut,
// never a change to text subscriptions or voice membership.
func (s *station) setLayout(p *stationClient, c instruction, name string) string {
	if !p.admin {
		return "需要管理员权限。"
	}
	next := s.db
	rooms, values := &next.Text, &next.Topics
	value := strings.TrimSpace(c.Text)
	switch c.Kind {
	case "text":
		if !validTopic(value) {
			return "频道说明限 96 个可见字符。"
		}
	case "voice":
		rooms, values = &next.Voice, &next.LinkedText
		if value != "" && !slices.Contains(next.Text, value) {
			return "关联文字频道不存在。"
		}
	default:
		return "频道类型无效。"
	}
	from, to := slices.Index(*rooms, name), c.Position
	if from < 0 || to < 0 || to >= len(*rooms) || (from == 0) != (to == 0) {
		return "默认频道固定在首位，请刷新频道列表。"
	}
	if from != to {
		list := slices.Delete(slices.Clone(*rooms), from, from+1)
		*rooms = slices.Insert(list, to, name)
	}
	*values = maps.Clone(*values)
	if value == "" {
		delete(*values, name)
	} else {
		if *values == nil {
			*values = make(map[string]string)
		}
		(*values)[name] = value
	}
	if !s.save(next) {
		return "频道设置未能保存。"
	}
	s.state()
	return ""
}

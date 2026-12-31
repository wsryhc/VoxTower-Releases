package main

import (
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"strings"
	"sync"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/gorilla/websocket"
)

const capacity = 5

type command struct {
	Pass      string          `json:"pass,omitempty"`
	Community bool            `json:"community,omitempty"`
	Recover   bool            `json:"recover"`
	Resume    string          `json:"resume"`
	Link      string          `json:"link"`
	HostKey   string          `json:"hostKey"`
	Type      string          `json:"type"`
	Name      string          `json:"name"`
	Invite    string          `json:"invite"`
	To        string          `json:"to"`
	Data      json.RawMessage `json:"data"`
}

type event struct {
	Community bool            `json:"community,omitempty"`
	Occupied  int             `json:"occupied,omitempty"`
	Capacity  int             `json:"capacity,omitempty"`
	Resume    string          `json:"resume,omitempty"`
	Link      string          `json:"link,omitempty"`
	Remaining *int64          `json:"remaining,omitempty"`
	Origin    string          `json:"origin,omitempty"`
	Type      string          `json:"type"`
	ID        string          `json:"id,omitempty"`
	Name      string          `json:"name,omitempty"`
	Invite    string          `json:"invite,omitempty"`
	Code      string          `json:"code,omitempty"`
	Stun      string          `json:"stun,omitempty"`
	Data      json.RawMessage `json:"data,omitempty"`
}

type peer struct {
	arrived          time.Time
	ip               string
	meter            *nodeMeter
	recoverable      bool
	resume           string
	detachedUntil    time.Time
	lastRetry        time.Time
	links            map[string]string
	id, name         string
	room             *room
	admitted, closed bool
	ws               *websocket.Conn
	out              chan event
}

type room struct {
	community      bool
	ownerIP        string
	created, alone time.Time
	host           *peer
	invite         string
	expires        time.Time
	members        map[string]*peer
}

type hub struct {
	privateCreated int64
	guard          egressGuard
	publicBudget   negotiationBudget
	negotiation    negotiationBudget
	config         nodeConfig
	meter          nodeMeter
	limits         nodeLimits
	sync.Mutex     // Serializes admission, routing and teardown, never network writes.
	rooms          map[string]*room
	stun           string
	public         string
	hostKey        string
}

func newHub(stun string) *hub { return &hub{rooms: make(map[string]*room), stun: stun} }

func token() string {
	var b [24]byte
	if _, err := rand.Read(b[:]); err != nil {
		panic(err)
	}
	return base64.RawURLEncoding.EncodeToString(b[:])
}

// All queue operations run under the hub lock. A stalled client must not
// hold up delivery to everyone else.
func (p *peer) send(e event) {
	if p.closed {
		return
	}
	select {
	case p.out <- e:
	default:
		p.ws.Close()
	}
}
func (p *peer) finish(e event) {
	if p.closed {
		return
	}
	p.send(e)
	p.closed = true
	close(p.out)
}
func (p *peer) fail(code string) bool {
	p.finish(event{Type: "error", Code: code})
	return false
}
func (h *hub) handle(p *peer, c command, browser bool) bool {
	h.Lock()
	defer h.Unlock()
	if p.closed {
		return false
	}
	r := p.room
	if r == nil {
		if c.Type == "preview" {
			r := h.rooms[c.Invite]
			if r == nil || !time.Now().Before(r.expires) {
				return p.fail("invite")
			}
			if r.host.closed {
				return p.fail("recovering")
			}
			p.finish(event{Type: "preview", Community: r.community, Name: r.host.name, Occupied: len(r.members), Capacity: capacity, Remaining: r.remaining()})
			return false
		}
		if c.Type == "resume" {
			return h.resumePeer(p, c.Resume, browser)
		}
		p.recoverable = c.Recover
		if c.Type == "probe" && h.public != "" {
			p.finish(event{Type: "ready", Community: h.config.Enabled, Origin: h.public, Stun: h.stun})
			return false
		}
		p.name = strings.TrimSpace(c.Name)
		if p.name == "" || utf8.RuneCountInString(p.name) > 24 || strings.IndexFunc(p.name, unicode.IsControl) >= 0 {
			return p.fail("name")
		}
		switch c.Type {
		case "create":
			if browser {
				return p.fail("desktop_only")
			}
			now := time.Now()
			if reason := h.hostAdmission(p, c, now); reason != "" {
				h.meter.blocked.Add(1)
				return p.fail(reason)
			}
			if c.Community {
				h.meter.created.Add(1)
			} else {
				h.privateCreated++
			}
			r = &room{community: c.Community, ownerIP: p.ip, created: now, alone: now, host: p, invite: token(), expires: time.Now().Add(15 * time.Minute), members: map[string]*peer{p.id: p}}
			h.rooms[r.invite] = r
			p.room = r
			p.admitted = true
			h.welcome(p, "created")
		case "join":
			r = h.rooms[c.Invite]
			if r == nil || !time.Now().Before(r.expires) {
				return p.fail("invite")
			}
			if len(r.members) >= capacity {
				p.finish(event{Type: "error", Code: "full", Capacity: capacity})
				return false
			}
			for _, m := range r.members {
				if strings.EqualFold(m.name, p.name) {
					return p.fail("duplicate")
				}
			}
			p.room = r
			p.arrived = time.Now()
			r.members[p.id] = p
			p.send(event{Type: "waiting", ID: p.id})
			r.host.send(event{Type: "request", ID: p.id, Name: p.name})
		default:
			return p.fail("protocol")
		}
		return true
	}
	if c.Type == "leave" {
		p.resume = ""
		return false
	}
	target := r.members[c.To]
	switch c.Type {
	case "accept", "reject":
		if r.host != p {
			return p.fail("forbidden")
		}
		if target == nil || target.admitted || target.closed {
			return true
		}
		if c.Type == "reject" {
			delete(r.members, target.id)
			target.room = nil
			target.fail("rejected")
			return true
		}
		r.alone = time.Time{}
		target.admitted = true
		h.welcome(target, "joined")
		for _, m := range r.members {
			if m != target && m.admitted && !m.closed {
				pair(m, target, false)
			}
		}
	case "retry":
		if !p.admitted || p.resume == "" {
			return p.fail("forbidden")
		}
		if target != nil && target != p && !target.closed && target.admitted && c.Link != "" && c.Link == p.links[c.To] && time.Since(p.lastRetry) > 2*time.Second {
			p.lastRetry = time.Now()
			pair(target, p, true)
		}
	case "renew":
		if r.host != p {
			return p.fail("forbidden")
		}
		delete(h.rooms, r.invite)
		r.invite = token()
		r.expires = time.Now().Add(15 * time.Minute)
		h.rooms[r.invite] = r
		p.send(event{Type: "renewed", Invite: r.invite, Remaining: r.remaining()})
	case "offer", "answer", "ice":
		if !p.admitted {
			return p.fail("forbidden")
		}
		if target == nil || !target.admitted || target == p || len(c.Data) == 0 {
			return true
		}
		if !target.closed && c.Link == p.links[c.To] {
			if h.public == sponsorOrigin && (len(c.Data) > 24*1024 || (c.Type == "ice" && len(c.Data) > 4096) || (r.community && !h.publicBudget.grantAt(len(c.Data)+128, time.Now(), 32*1024)) || !h.negotiation.grant(len(c.Data)+128, time.Now())) {
				h.meter.blocked.Add(1)
				return p.fail("busy")
			}
			target.send(event{Type: c.Type, ID: p.id, Data: c.Data, Link: c.Link})
		}
	default:
		return p.fail("protocol")
	}
	return true
}

func (h *hub) disconnect(p *peer) {
	h.Lock()
	defer h.Unlock()
	if p.room != nil && p.admitted && p.resume != "" && !p.closed {
		p.closed = true
		close(p.out)
		p.detachedUntil = time.Now().Add(reconnectWindow)
		time.AfterFunc(reconnectWindow, func() { h.expirePeer(p) })
		return
	}
	h.removePeer(p)
}

func (h *hub) removePeer(p *peer) {
	r := p.room
	if r != nil {
		delete(r.members, p.id)
		if r.community && r.alone.IsZero() {
			alone := true
			for _, m := range r.members {
				if m != r.host && m.admitted {
					alone = false
				}
			}
			if alone {
				r.alone = time.Now()
			}
		}
		p.room = nil
		if r.host == p {
			delete(h.rooms, r.invite)
			for _, other := range r.members {
				other.room = nil
				other.finish(event{Type: "ended"})
			}
		} else {
			for _, other := range r.members {
				delete(other.links, p.id)
				if other == r.host || p.admitted && other.admitted {
					other.send(event{Type: "left", ID: p.id})
				}
			}
		}
	}
	if !p.closed {
		p.closed = true
		close(p.out)
	}
}

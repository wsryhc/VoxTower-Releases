package main

import "time"

const reconnectWindow = 20 * time.Second

// Only the owner receives the current invite and its remaining lifetime.
// A pointer distinguishes an expired invite from a legacy server.
func (r *room) remaining() *int64 {
	ms := time.Until(r.expires).Milliseconds()
	if ms < 0 {
		ms = 0
	}
	return &ms
}

func (h *hub) welcome(p *peer, kind string) {
	if p.recoverable {
		p.resume = token()
	}
	msg := event{Type: kind, Capacity: capacity, Community: p.room.community, ID: p.id, Stun: h.stun, Resume: p.resume}
	if p == p.room.host {
		msg.Invite = p.room.invite
		msg.Remaining = p.room.remaining()
	}
	p.send(msg)
}

// Always assign exactly one offerer. Ignore candidates from previous links.
// A legacy client needs a left event to release its previous connection.
func pair(offerer, guest *peer, replacing bool) {
	tag := ""
	if offerer.recoverable && guest.recoverable {
		tag = token()
	}
	for _, p := range []*peer{offerer, guest} {
		if p.links == nil {
			p.links = make(map[string]string)
		}
	}
	if replacing && !offerer.recoverable {
		offerer.send(event{Type: "left", ID: guest.id})
	}
	offerer.links[guest.id] = tag
	guest.links[offerer.id] = tag
	guest.send(event{Type: "peer", ID: offerer.id, Name: offerer.name, Link: tag})
	offerer.send(event{Type: "offerTo", ID: guest.id, Name: guest.name, Link: tag})
}

func (h *hub) expirePeer(p *peer) {
	h.Lock()
	defer h.Unlock()
	if p.room != nil && p.closed && !p.detachedUntil.IsZero() && !time.Now().Before(p.detachedUntil) {
		h.removePeer(p)
	}
}

// Called with the hub lock. The secret is scoped to this in-memory seat,
// rotated on every handover and never accepted as an invitation.
func (h *hub) resumePeer(p *peer, key string, browser bool) bool {
	if len(key) != 32 {
		return p.fail("expired")
	}
	for _, r := range h.rooms {
		for _, old := range r.members {
			if old.resume != key || !old.admitted {
				continue
			}
			host := r.host == old
			if host && browser {
				return p.fail("expired")
			}
			if old.closed && (old.detachedUntil.IsZero() || !time.Now().Before(old.detachedUntil)) {
				return p.fail("expired")
			}
			// A network change can leave the old TCP socket half-open.
			old.room = nil
			old.resume = ""
			if !old.closed {
				old.finish(event{Type: "replaced"})
			}
			p.id, p.name, p.room = old.id, old.name, r
			p.admitted, p.recoverable = true, true
			p.lastRetry = old.lastRetry
			r.members[p.id] = p
			if host {
				r.host = p
			}
			h.welcome(p, "resumed")
			for _, m := range r.members {
				if m == p || m.closed {
					continue
				}
				if m.admitted {
					pair(m, p, true)
				} else if host {
					p.send(event{Type: "request", ID: m.id, Name: m.name})
				}
			}
			return true
		}
	}
	return p.fail("expired")
}

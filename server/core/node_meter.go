package main

import (
	"net/netip"
	"sync"
	"sync/atomic"
	"time"
)

type nodeMeter struct {
	rx, tx, stunIn, stunOut, created, blocked, stunBlocked, online, pages atomic.Int64
}

// Global budget for forwarded WebRTC negotiation, independent of static files.
// Called only under the hub mutex. Allow short bursts from simultaneous joins.
type negotiationBudget struct {
	last      time.Time
	remaining float64
}

func (b *negotiationBudget) grant(n int, now time.Time) bool {
	return b.grantAt(n, now, 48*1024)
}
func (b *negotiationBudget) grantAt(n int, now time.Time, rate float64) bool {
	burst := rate * 2
	if b.last.IsZero() {
		b.remaining = burst
	} else {
		b.remaining = min(burst, b.remaining+now.Sub(b.last).Seconds()*rate)
	}
	b.last = now
	if n <= 0 || float64(n) > b.remaining {
		return false
	}
	b.remaining -= float64(n)
	return true
}

type nodeTotals struct {
	Pages       int64 `json:"pages,omitempty"`
	SignalIn    int64 `json:"signalIn,omitempty"`
	SignalOut   int64 `json:"signalOut,omitempty"`
	StunIn      int64 `json:"stunIn,omitempty"`
	StunOut     int64 `json:"stunOut,omitempty"`
	Created     int64 `json:"created,omitempty"`
	Blocked     int64 `json:"blocked,omitempty"`
	StunBlocked int64 `json:"stunBlocked,omitempty"`
}

func (m *nodeMeter) read() nodeTotals {
	return nodeTotals{m.pages.Load(), m.rx.Load(), m.tx.Load(), m.stunIn.Load(), m.stunOut.Load(), m.created.Load(), m.blocked.Load(), m.stunBlocked.Load()}
}
func (d *nodeTotals) accumulate(n, old nodeTotals) {
	d.Pages += n.Pages - old.Pages
	d.SignalIn += n.SignalIn - old.SignalIn
	d.SignalOut += n.SignalOut - old.SignalOut
	d.StunIn += n.StunIn - old.StunIn
	d.StunOut += n.StunOut - old.StunOut
	d.Created += n.Created - old.Created
	d.Blocked += n.Blocked - old.Blocked
	d.StunBlocked += n.StunBlocked - old.StunBlocked
}

// Only use the normalized address overwritten by the local proxy.
// Group IPv6 clients by /64 to bound address rotation. No IPs on disk.
func networkID(ip string) string {
	a, e := netip.ParseAddr(ip)
	if e != nil || a.IsUnspecified() || a.IsMulticast() {
		return ""
	}
	a = a.Unmap().WithZone("")
	if a.Is6() {
		return netip.PrefixFrom(a, 64).Masked().String()
	}
	return a.String()
}

type ipActivity struct {
	busy            int
	next            time.Time
	starts          int
	attempts, rooms []time.Time
}
type nodeLimits struct {
	sync.Mutex
	byIP map[string]*ipActivity
}

func (l *nodeLimits) lookup(ip string, now time.Time) *ipActivity {
	if l.byIP == nil {
		l.byIP = map[string]*ipActivity{}
	}
	if b := l.byIP[ip]; b != nil {
		return b
	}
	if len(l.byIP) >= 4096 {
		for k, b := range l.byIP {
			if b.busy == 0 && now.After(b.next.Add(10*time.Minute)) {
				delete(l.byIP, k)
			}
		}
		if len(l.byIP) >= 4096 {
			return nil
		}
	}
	b := &ipActivity{}
	l.byIP[ip] = b
	return b
}
func (l *nodeLimits) start(ip string, now time.Time) bool {
	l.Lock()
	defer l.Unlock()
	b := l.lookup(ip, now)
	if b == nil {
		return false
	}
	if !now.Before(b.next) {
		b.starts = 0
		b.next = now.Add(time.Minute)
	}
	if b.busy >= 16 || b.starts >= 60 {
		return false
	}
	b.busy++
	b.starts++
	return true
}
func (l *nodeLimits) done(ip string) {
	l.Lock()
	defer l.Unlock()
	if b := l.byIP[ip]; b != nil && b.busy > 0 {
		b.busy--
	}
}
func (l *nodeLimits) allow(ip string, create bool, now time.Time) bool {
	l.Lock()
	defer l.Unlock()
	b := l.lookup(ip, now)
	if b == nil {
		return false
	}
	events, span, n := &b.attempts, time.Minute, 12
	if create {
		events, span, n = &b.rooms, 10*time.Minute, 6
	}
	for len(*events) > 0 && !now.Before((*events)[0].Add(span)) {
		*events = (*events)[1:]
	}
	if len(*events) >= n {
		return false
	}
	*events = append(*events, now)
	return true
}

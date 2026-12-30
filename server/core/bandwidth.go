package main

import (
	"log"
	"sync"
	"sync/atomic"
	"time"
)

// Shared by Web downloads and station attachments. No locks or waits in RTP,
// STUN, signalling or the station's critical sections.
type egressGuard struct {
	sockets atomic.Int64
	limit   atomic.Int64 // bits/s, zero disables pacing
	fixed   atomic.Int64
	mu      sync.Mutex
	next    time.Time
}

func (g *egressGuard) configure(kbps int) {
	g.mu.Lock()
	g.limit.Store(int64(kbps) * 1000)
	g.next = time.Time{}
	g.mu.Unlock()
}

func (g *egressGuard) allowance() int64 {
	limit := g.limit.Load()
	if limit == 0 {
		return 0
	}
	// Leave room for transport overhead, the proxy and occasional bursts.
	return max(16000, (limit*8/10-g.fixed.Load())/8)
}

func (g *egressGuard) reserve(now time.Time, n int, maxWait time.Duration) (time.Duration, bool) {
	if g.limit.Load() == 0 {
		return 0, true
	}
	g.mu.Lock()
	defer g.mu.Unlock()
	rate := g.allowance()
	if rate == 0 {
		return 0, true
	}
	delay := max(time.Duration(0), g.next.Sub(now))
	if delay > maxWait {
		return 0, false
	}
	g.next = now.Add(delay + time.Second*time.Duration(n)/time.Duration(rate))
	return delay, true
}

type egressSample struct {
	socketBytes, socketBps, pageBps, bridgeBps, total, peak int64
	high, low                                               int
	active                                                  bool
	last                                                    time.Time
}

// Called from the existing two-second sampler under the station lock.
func (s *station) measureEgress(now time.Time, elapsed int64, previous, node nodeTotals) {
	g := &s.coordinator.guard
	a := &s.sample.egress
	bytes := g.sockets.Load()
	a.socketBps = (bytes - a.socketBytes) * 8000 / elapsed
	a.socketBytes = bytes
	a.pageBps = (node.Pages - previous.Pages) * 8000 / elapsed
	a.bridgeBps = (node.SignalOut + node.StunOut - previous.SignalOut - previous.StunOut) * 8000 / elapsed
	a.total = s.sample.up + a.socketBps + a.pageBps + a.bridgeBps
	a.peak = max(a.peak, a.total)
	g.fixed.Store(s.sample.up + a.bridgeBps)
	cap := g.limit.Load()
	if cap == 0 {
		return
	}
	if a.total >= cap*8/10 {
		a.high++
		a.low = 0
	} else {
		a.high = 0
		if a.total < cap*65/100 {
			a.low++
		} else {
			a.low = 0
		}
	}
	if a.low >= 3 {
		a.active = false
	}
	if a.high < 3 || a.active {
		return
	}
	a.active = true
	if now.Sub(a.last) < time.Minute {
		return
	}
	a.last = now
	log.Printf("VoxTower egress high: %d / %d kbps (voice %d, coordination %d, web %d, station WS %d)", a.total/1000, cap/1000, s.sample.up/1000, a.bridgeBps/1000, a.pageBps/1000, a.socketBps/1000)
	for _, p := range s.clients {
		if p.admin {
			p.send(frame{"type": "bandwidthAlert", "kbps": a.total / 1000, "limit": cap / 1000})
		}
	}
}

func (s *station) bandwidthStatus() frame {
	if s.coordinator == nil {
		return nil
	}
	a := s.sample.egress
	g := &s.coordinator.guard
	return frame{"kbps": g.limit.Load() / 1000, "total": a.total, "peak": a.peak, "page": a.pageBps, "bridge": a.bridgeBps, "socket": a.socketBps, "budget": g.allowance() * 8, "high": a.active}
}

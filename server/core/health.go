package main

import (
	"encoding/json"
	"net"
	"os"
	"path/filepath"
	"sync/atomic"
	"time"
)

// Count bytes only at the station media socket. Includes ICE and DTLS,
// excludes IP/UDP headers, HTTPS traffic and direct rooms.
type trafficConn struct {
	net.PacketConn
	rx, tx atomic.Int64
}

func (c *trafficConn) ReadFrom(b []byte) (int, net.Addr, error) {
	n, a, e := c.PacketConn.ReadFrom(b)
	c.rx.Add(int64(n))
	return n, a, e
}
func (c *trafficConn) WriteTo(b []byte, a net.Addr) (int, error) {
	n, e := c.PacketConn.WriteTo(b, a)
	c.tx.Add(int64(n))
	return n, e
}

type usageDay struct {
	nodeTotals
	Day string `json:"day"`
	Rx  int64  `json:"rx"`
	Tx  int64  `json:"tx"`
}

func (s *station) loadTraffic() {
	data, err := os.ReadFile(filepath.Join(s.dir, "traffic.json"))
	if err == nil {
		var days []usageDay
		if json.Unmarshal(data, &days) == nil && len(days) <= 30 {
			s.days = days
		}
	}
}
func (s *station) saveTraffic() {
	if len(s.days) == 0 {
		return
	}
	path := filepath.Join(s.dir, "traffic.json")
	data, err := json.Marshal(s.days)
	if err == nil {
		err = os.WriteFile(path+".tmp", data, 0600)
	}
	if err == nil {
		err = os.Rename(path+".tmp", path)
	}
	s.sample.unsaved = err != nil
}

type healthSample struct {
	egress           egressSample
	coordinator      nodeTotals
	unsaved          bool
	start, last      time.Time
	rx, tx, down, up int64
}

func (s *station) sampleTraffic(now time.Time) {
	if s.router == nil || s.router.traffic == nil {
		return
	}
	h := &s.sample
	elapsed := now.Sub(h.last).Milliseconds()
	if elapsed < 1000 {
		return
	}
	rx, tx := s.router.traffic.rx.Load(), s.router.traffic.tx.Load()
	h.down, h.up = (rx-h.rx)*8000/elapsed, (tx-h.tx)*8000/elapsed
	day := now.UTC().Format("2006-01-02")
	if len(s.days) == 0 || s.days[len(s.days)-1].Day != day {
		s.days = append(s.days, usageDay{Day: day})
		if len(s.days) > 30 {
			s.days = s.days[len(s.days)-30:]
		}
	}
	d := &s.days[len(s.days)-1]
	if s.coordinator != nil {
		next := s.coordinator.meter.read()
		s.measureEgress(now, elapsed, h.coordinator, next)
		d.nodeTotals.accumulate(next, h.coordinator)
		h.coordinator = next
	}
	d.Rx += rx - h.rx
	d.Tx += tx - h.tx
	h.rx, h.tx, h.last = rx, tx, now
}
func (s *station) health() frame {
	h := s.sample
	slow := 0
	for _, q := range s.clients {
		if q.rtt.Load() >= 250 {
			slow++
		}
	}
	return frame{"bandwidth": s.bandwidthStatus(), "days": s.days, "unsaved": h.unsaved, "seconds": int(time.Since(h.start).Seconds()), "rx": h.rx, "tx": h.tx, "inBps": h.down, "outBps": h.up, "slow": slow, "reserved": s.reserved(nil)}
}

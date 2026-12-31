package main

import (
	"errors"
	"fmt"
	"log"
	"net"
	"net/netip"
	"net/url"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/pion/stun/v3"
)

func initHostKey(path string) error {
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return err
	}
	_, err = fmt.Fprintln(f, token())
	closeErr := f.Close()
	if err != nil {
		return err
	}
	return closeErr
}

// Public mode terminates HTTPS at a reverse proxy on this machine. Only the
// STUN socket is exposed directly. Credentials never enter the web directory.
func (h *hub) enablePublic(origin, listen, keyFile, webDir string, port int) error {
	u, err := url.Parse(origin)
	if err != nil || u.Scheme != "https" || u.Hostname() == "" || u.User != nil || u.Opaque != "" || origin != "https://"+u.Host || strings.ContainsAny(u.Host, " \\/?#%") {
		return errors.New("-public must be an HTTPS origin, without path or trailing slash")
	}
	if u.Port() != "" {
		p, e := strconv.Atoi(u.Port())
		if e != nil || p < 1 || p > 65535 {
			return errors.New("invalid HTTPS port")
		}
	}
	host, _, err := net.SplitHostPort(listen)
	if err != nil || !net.ParseIP(host).IsLoopback() {
		return errors.New("public mode requires a loopback HTTP listener behind HTTPS")
	}
	secret, err := os.ReadFile(keyFile)
	if err != nil {
		return fmt.Errorf("host key unavailable (run -init-key first): %w", err)
	}
	h.hostKey, err = decodeSecret(filepath.Base(keyFile), secret)
	if err != nil {
		return err
	}
	if len(h.hostKey) < 32 || len(h.hostKey) > 128 || strings.ContainsAny(h.hostKey, " \n\t\r") {
		return errors.New("expected a 32 to 128 character room creation key")
	}
	if webDir == "" {
		return errors.New("public mode requires -web")
	}
	for _, name := range []string{"index.html", "voxtower.js"} {
		info, e := os.Stat(webDir + "/" + name)
		if e != nil || !info.Mode().IsRegular() {
			return fmt.Errorf("missing web asset: %s", name)
		}
	}
	h.public = origin
	if h.stun != "" {
		if _, err := stun.ParseURI(h.stun); err != nil {
			return errors.New("invalid external STUN address")
		}
		return nil
	}
	if port < 1 || port > 65535 {
		return errors.New("invalid STUN port")
	}
	// Keep local HTTPS integration tests entirely on the loopback interface.
	bind := net.ParseIP(u.Hostname())
	if !bind.IsLoopback() {
		bind = nil
	}
	conn, err := net.ListenUDP("udp", &net.UDPAddr{IP: bind, Port: port})
	if err != nil {
		return fmt.Errorf("STUN: %w", err)
	}
	h.stun = "stun:" + net.JoinHostPort(u.Hostname(), strconv.Itoa(port))
	log.Printf("Binding-only STUN active: %s", h.stun)
	go func() {
		if err := serveSTUN(conn, &h.meter); err != nil && !errors.Is(err, net.ErrClosed) {
			log.Fatal(err)
		}
	}()
	return nil
}

// Fixed one-second budgets also bound the size of the source map, even for
// spoofed addresses. This small private node does not offer TURN allocations.
type stunBudget struct {
	second int64
	total  int
	byAddr map[netip.Addr]int
}

func (b *stunBudget) allow(ip netip.Addr, now int64) bool {
	if b.byAddr == nil || b.second != now {
		b.second = now
		b.total = 0
		b.byAddr = make(map[netip.Addr]int)
	}
	ip = ip.Unmap()
	if b.total >= 180 || b.byAddr[ip] >= 60 {
		return false
	}
	b.total++
	b.byAddr[ip]++
	return true
}

func bindingResponse(packet []byte, from netip.AddrPort) []byte {
	if len(packet) < 20 || len(packet) > 1024 || !stun.IsMessage(packet) {
		return nil
	}
	var request stun.Message
	if stun.Decode(packet, &request) != nil || int(request.Length)+20 != len(packet) || request.Type != stun.BindingRequest {
		return nil
	}
	if request.Contains(stun.AttrFingerprint) && stun.Fingerprint.Check(&request) != nil {
		return nil
	}
	addr := stun.XORMappedAddress{IP: from.Addr().Unmap().AsSlice(), Port: int(from.Port())}
	response, err := stun.Build(&request, stun.BindingSuccess, &addr, stun.Fingerprint)
	if err != nil {
		return nil
	}
	return response.Raw
}

func serveSTUN(conn *net.UDPConn, meters ...*nodeMeter) error {
	m := &nodeMeter{}
	if len(meters) > 0 {
		m = meters[0]
	}
	var buf [1025]byte
	var budget stunBudget
	for {
		n, source, err := conn.ReadFromUDPAddrPort(buf[:])
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return err
			}
			// An oversized datagram or an ICMP unreachable can be a read error on Windows.
			if n != 0 || (runtime.GOOS == "windows" && (errors.Is(err, syscall.Errno(10054)) || errors.Is(err, syscall.Errno(10040)))) {
				continue
			}
			return err
		}
		m.stunIn.Add(int64(n))
		if !stun.IsMessage(buf[:n]) {
			continue
		}
		if !budget.allow(source.Addr(), time.Now().Unix()) {
			m.stunBlocked.Add(1)
			continue
		}
		if reply := bindingResponse(buf[:n], source); reply != nil {
			sent, _ := conn.WriteToUDPAddrPort(reply, source)
			m.stunOut.Add(int64(sent))
		}
	}
}

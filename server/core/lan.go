package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"os"
	"time"
)

// Each desktop room has its own in-memory certificate. The invite carries
// its fingerprint in the URL fragment, never in a server request or log.
func roomCertificate(ip net.IP) (tls.Certificate, string, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return tls.Certificate{}, "", err
	}
	now := time.Now()
	tmpl := &x509.Certificate{
		SerialNumber: big.NewInt(now.UnixNano()), IPAddresses: []net.IP{ip},
		NotBefore: now.Add(-time.Minute), NotAfter: now.Add(7 * 24 * time.Hour),
		KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &key.PublicKey, key)
	if err != nil {
		return tls.Certificate{}, "", err
	}
	hash := sha256.Sum256(der)
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, base64.RawURLEncoding.EncodeToString(hash[:]), nil
}

func privateSubnet(ip net.IP) (*net.IPNet, error) {
	if ip.To4() == nil || !ip.IsPrivate() {
		return nil, errors.New("private IPv4 required")
	}
	addrs, err := net.InterfaceAddrs()
	if err != nil {
		return nil, err
	}
	for _, addr := range addrs {
		n, ok := addr.(*net.IPNet)
		if ok && n.IP.Equal(ip) {
			return n, nil
		}
	}
	return nil, errors.New("interface unavailable")
}

func serveLAN(address, webDir string) error {
	ip := net.ParseIP(address)
	subnet, err := privateSubnet(ip)
	if err != nil {
		return err
	}
	cert, pin, err := roomCertificate(ip)
	if err != nil {
		return err
	}
	// No wildcard bind. Only loopback serves web assets and permits the host.
	local, err := net.Listen("tcp4", "127.0.0.1:8788")
	if err != nil {
		return err
	}
	defer local.Close()
	lan, err := net.Listen("tcp4", net.JoinHostPort(ip.String(), "8788"))
	if err != nil {
		return err
	}
	defer lan.Close()
	h := newHub("")
	mux := http.NewServeMux()
	mux.HandleFunc("GET /v1/events", h.serve(""))
	if webDir != "" {
		mux.Handle("GET /", http.FileServer(http.Dir(webDir)))
	}
	policy := webPolicy(webDir)
	localServer := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != local.Addr().String() {
			http.Error(w, "invalid host", 403)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Content-Security-Policy", policy)
		w.Header().Set("Referrer-Policy", "no-referrer")
		mux.ServeHTTP(w, r)
	}), ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 60 * time.Second}
	guests := h.serveEndpoint("", true)
	remoteServer := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		host, _, _ := net.SplitHostPort(r.RemoteAddr)
		if !subnet.Contains(net.ParseIP(host)) || r.Method != "GET" || r.URL.Path != "/v1/events" || r.Header.Get("Origin") != "" {
			http.NotFound(w, r)
			return
		}
		guests(w, r)
	}), ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 30 * time.Second, MaxHeaderBytes: 16384}
	secure := tls.NewListener(lan, &tls.Config{MinVersion: tls.VersionTLS12, Certificates: []tls.Certificate{cert}})
	done := make(chan error, 3)
	go func() { done <- localServer.Serve(local) }()
	go func() { done <- remoteServer.Serve(secure) }()
	// A closed parent pipe also tears down the server if the app crashes.
	go func() { _, err := io.Copy(io.Discard, os.Stdin); done <- err }()
	if err = json.NewEncoder(os.Stdout).Encode(map[string]string{"pin": pin, "site": fmt.Sprintf("https://%s", lan.Addr())}); err != nil {
		return err
	}
	return <-done
}

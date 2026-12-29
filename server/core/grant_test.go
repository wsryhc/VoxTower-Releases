package main

import (
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"strings"
	"testing"
	"time"
)

func TestRoomPassVerification(t *testing.T) {
	pub, priv, e := ed25519.GenerateKey(rand.Reader)
	if e != nil {
		t.Fatal(e)
	}
	now := time.Unix(1800000000, 0)
	makePass := func(g roomGrant, context string) string {
		body, _ := json.Marshal(g)
		sig := ed25519.Sign(priv, append([]byte(context), body...))
		doc, _ := json.Marshal(map[string]string{"format": "vox-room-pass-1", "payload": base64.StdEncoding.EncodeToString(body), "signature": base64.StdEncoding.EncodeToString(sig)})
		return string(doc)
	}
	good := roomGrant{sponsorOrigin, "temporary:create", now.Unix(), now.Add(time.Hour).Unix()}
	raw := makePass(good, passContext)
	if validatePass(raw, sponsorOrigin, now, pub) != "" {
		t.Fatal("valid")
	}
	if validatePass(raw, sponsorOrigin, now.Add(time.Hour), pub) != "community_expired" {
		t.Fatal("expired")
	}
	if validatePass(raw, "https://another.example", now, pub) == "" || verifySponsorPass(raw, now) == "" {
		t.Fatal("issuer/site")
	}
	for _, input := range []string{"", "old-public-code", strings.Repeat("X", 4097), makePass(good, "VoxTower/pack/1\x00"), strings.Replace(raw, "payload\":\"", "payload\":\"Z", 1)} {
		if validatePass(input, sponsorOrigin, now, pub) == "" {
			t.Fatal("invalid pass accepted")
		}
	}
	for _, change := range []func(*roomGrant){
		func(g *roomGrant) { g.Scope = "admin" },
		func(g *roomGrant) { g.Expires = g.Issued + 181*86400 },
		func(g *roomGrant) { g.Issued += 301 },
		func(g *roomGrant) { g.Origin = "https://another.example" },
	} {
		g := good
		change(&g)
		if validatePass(makePass(g, passContext), sponsorOrigin, now, pub) == "" {
			t.Fatal("invalid claims")
		}
	}
	h := newHub("")
	h.public = sponsorOrigin
	h.hostKey = token()
	_ = h.configure(nil)
	if h.hostAdmission(&peer{ip: "192.0.2.4"}, command{Community: true, HostKey: token()}, now) != "community_key" {
		t.Fatal("hostKey bypass")
	}
}

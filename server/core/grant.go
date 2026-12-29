package main

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"time"
)

// Distribution key only. Never provision the publisher private key on a station.
const publisherPublic = "sHHamWVPAoVet+X9WoCOqQwcyuhgaRvmax3LZfXWskc="
const passContext = "VoxTower/room-pass/1\x00"

type roomGrant struct {
	Origin  string `json:"origin"`
	Scope   string `json:"scope"`
	Issued  int64  `json:"issued"`
	Expires int64  `json:"expires"`
}

func validatePass(raw string, origin string, now time.Time, key ed25519.PublicKey) string {
	const invalid = "community_key"
	if len(raw) == 0 || len(raw) > 4096 || len(key) != ed25519.PublicKeySize {
		return invalid
	}
	var doc map[string]string
	if json.Unmarshal([]byte(raw), &doc) != nil || len(doc) != 3 || doc["format"] != "vox-room-pass-1" {
		return invalid
	}
	payload, err := base64.StdEncoding.Strict().DecodeString(doc["payload"])
	if err != nil || len(payload) > 1024 {
		return invalid
	}
	sig, err := base64.StdEncoding.Strict().DecodeString(doc["signature"])
	if err != nil || !ed25519.Verify(key, append([]byte(passContext), payload...), sig) {
		return invalid
	}
	var grant roomGrant
	if json.Unmarshal(payload, &grant) != nil || grant.Origin != origin || grant.Scope != "temporary:create" || grant.Issued <= 0 || grant.Issued > now.Unix()+300 || grant.Expires <= grant.Issued || grant.Expires-grant.Issued > 180*86400 {
		return invalid
	}
	if now.Unix() >= grant.Expires {
		return "community_expired"
	}
	return ""
}
func verifySponsorPass(raw string, now time.Time) string {
	pub, _ := base64.StdEncoding.DecodeString(publisherPublic)
	return validatePass(raw, sponsorOrigin, now, pub)
}

package main

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"encoding/base32"
	"encoding/base64"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/pquerna/otp/totp"
)

// The master key is read from a separate private file, never from station backups.
const sealedPrefix = "VOX-SEALED-1:"

func master() (cipher.AEAD, error) {
	b, err := os.ReadFile(os.Getenv("VOX_MASTER_FILE"))
	if err != nil {
		return nil, errors.New("missing VOX_MASTER_FILE")
	}
	key, e := base64.StdEncoding.DecodeString(strings.TrimSpace(string(b)))
	if e != nil || len(key) != 32 {
		return nil, errors.New("invalid master key file")
	}
	block, e := aes.NewCipher(key)
	if e != nil {
		return nil, e
	}
	return cipher.NewGCMWithRandomNonce(block)
}
func encodeSecret(name, value string) ([]byte, error) {
	if os.Getenv("VOX_MASTER_FILE") == "" {
		return []byte(value + "\n"), nil
	}
	a, e := master()
	if e != nil {
		return nil, e
	}
	return []byte(sealedPrefix + base64.StdEncoding.EncodeToString(a.Seal(nil, nil, []byte(value), []byte(name))) + "\n"), nil
}
func decodeSecret(name string, raw []byte) (string, error) {
	text := strings.TrimSpace(string(raw))
	if !strings.HasPrefix(text, sealedPrefix) {
		return text, nil
	}
	a, e := master()
	if e != nil {
		return "", e
	}
	b, e := base64.StdEncoding.DecodeString(strings.TrimPrefix(text, sealedPrefix))
	if e == nil {
		v, err := a.Open(nil, nil, b, []byte(name))
		if err == nil {
			return string(v), nil
		}
	}
	return "", errors.New("cannot decrypt credential, check VOX_MASTER_FILE")
}
func storeSecret(dir, name, value string) bool {
	b, e := encodeSecret(name, value)
	return e == nil && saveSetting(dir, name, b)
}
func protectSecrets(dir, host string) error {
	if _, e := master(); e != nil {
		return e
	}
	files := []string{}
	if dir != "" {
		files = append(files, filepath.Join(dir, "password.txt"), filepath.Join(dir, "admin.key"))
	}
	if host != "" {
		files = append(files, host)
	}
	if len(files) == 0 {
		return errors.New("provide existing station-dir or host-key-file")
	}
	values := map[string]string{}
	for _, path := range files {
		info, e := os.Lstat(path)
		if e != nil || !info.Mode().IsRegular() {
			return fmt.Errorf("expected regular file: %s", path)
		}
		b, e := os.ReadFile(path)
		if e != nil {
			return e
		}
		value, e := decodeSecret(filepath.Base(path), b)
		if e != nil || len(value) < 12 || len(value) > 128 || strings.ContainsAny(value, "\r\n") {
			return errors.New("invalid credential or master key")
		}
		values[path] = value
	}
	for _, path := range files {
		if !storeSecret(filepath.Dir(path), filepath.Base(path), values[path]) {
			return errors.New("could not protect credential")
		}
	}
	return nil
}
func initPrivate(path string, otp bool) error {
	b := make([]byte, 32)
	if _, e := rand.Read(b); e != nil {
		return e
	}
	text := base64.StdEncoding.EncodeToString(b)
	if otp {
		text = base32.StdEncoding.EncodeToString(b[:20])
	}
	f, e := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if e != nil {
		return e
	}
	_, e = fmt.Fprintln(f, text)
	if err := f.Close(); e == nil {
		e = err
	}
	return e
}
func (s *station) loadOTP(path string) error {
	if path == "" {
		return nil
	}
	b, e := os.ReadFile(path)
	if e != nil {
		return e
	}
	v := strings.TrimSpace(string(b))
	if raw, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(v); err != nil || len(raw) < 20 {
		return errors.New("invalid VOX_ADMIN_TOTP_FILE")
	}
	s.otp = v
	return nil
}

// One optional station-wide second factor. A live, authenticated handoff may
// keep its existing privilege. A new device always needs a fresh code.
func (s *station) checkOTP(code string, now time.Time) bool {
	if s.otp == "" {
		return true
	}
	for _, shift := range []int64{0, -1, 1} {
		step := now.Unix()/30 + shift
		if step <= s.otpStep {
			continue
		}
		expected, e := totp.GenerateCode(s.otp, time.Unix(step*30, 0))
		if e == nil && sameKey(code, expected) {
			s.otpStep = step
			return true
		}
	}
	return false
}

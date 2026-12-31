package main

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"hash"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const blockSize = 48 << 10

type pendingUpload struct {
	owner, receipt               string
	account                      bool
	id, name, room, digest, path string
	size, offset                 int
	h                            hash.Hash
	updated                      time.Time
}

func shortID(id string) string {
	if len(id) > 48 {
		return ""
	}
	return id
}
func digestBytes(b []byte) string {
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:])
}

func (p *stationClient) abortUpload() {
	if u := p.staging; u != nil {
		os.Remove(u.path)
		p.staging = nil
	}
}
func (s *station) cleanParts() {
	dir := filepath.Join(s.dir, "files")
	entries, _ := os.ReadDir(dir)
	for _, e := range entries {
		if !e.IsDir() && strings.HasPrefix(e.Name(), ".vox-") && strings.HasSuffix(e.Name(), ".part") {
			os.Remove(filepath.Join(dir, e.Name()))
		}
	}
}

const resumeTTL = 5 * time.Minute

func (s *station) park(p *stationClient) {
	u := p.staging
	if u == nil {
		return
	}
	if s.paused == nil {
		s.paused = make(map[string]*pendingUpload)
	}
	s.dropPending(p.name)
	s.paused[p.name] = u
	p.staging = nil
}
func (s *station) dropPending(name string) {
	if u := s.paused[name]; u != nil {
		os.Remove(u.path)
		delete(s.paused, name)
	}
}
func (s *station) expireParts() {
	for name, u := range s.paused {
		if time.Since(u.updated) > resumeTTL {
			s.dropPending(name)
		}
	}
	for _, p := range s.clients {
		if p.staging != nil && time.Since(p.staging.updated) > resumeTTL {
			p.abortUpload()
		}
	}
}

// Count full reservations so concurrent uploads can't consume the same space.
func (s *station) reserved(except *stationClient) int64 {
	var n int64
	for _, u := range s.paused {
		n += int64(u.size)
	}
	for _, q := range s.clients {
		if q != except && q.staging != nil {
			n += int64(q.staging.size)
		}
	}
	return n
}

// Called only after the same channel, role and filename checks as a legacy upload.
func (s *station) putPart(p *stationClient, c instruction, m *stationMessage) (bool, string) {
	limits := s.db.limits()
	if limits.UploadsOff {
		return false, "服务器已暂停上传附件。"
	}
	if shortID(c.ID) == "" || c.Size < 1 || c.Size > limits.FileMiB<<20 || c.Offset < 0 || c.Offset >= c.Size || len(c.Digest) != 64 || len(c.Data) > base64.StdEncoding.EncodedLen(blockSize) {
		return false, "分块大小或传输标识无效。"
	}
	if c.Resume != "" {
		u := s.paused[p.name]
		if u == nil || u.receipt != c.Resume || u.owner != p.name || u.account != p.registered || u.room != p.text || u.name != m.Text || u.digest != c.Digest || u.size != c.Size || u.id != c.ID || time.Since(u.updated) > resumeTTL || p.staging != nil {
			return false, "上传断点已失效，请检查聊天记录后重新选择文件。"
		}
		p.staging = u
		delete(s.paused, p.name)
		u.updated = time.Now()
		p.send(frame{"type": "part", "id": c.ID, "offset": u.offset, "resumed": true})
		return false, ""
	}
	data, e := base64.StdEncoding.DecodeString(c.Data)
	if e != nil || len(data) != min(blockSize, c.Size-c.Offset) {
		return false, "附件分块不完整。"
	}
	dir := filepath.Join(s.dir, "files")
	if s.diskLow(c.Size - c.Offset) {
		return false, "磁盘空间不足，已暂停上传。"
	}
	if c.Offset == 0 {
		if riskyPayload(m.Text, data) {
			return false, "不允许的文件类型，或图片格式与后缀不一致。"
		}
		s.dropPending(p.name)
		p.abortUpload()
		if s.sweep()+s.reserved(p)+int64(c.Size) > int64(limits.Quota)<<20 {
			return false, "临时文件空间已满。"
		}
		f, err := os.CreateTemp(dir, ".vox-*.part")
		if err != nil {
			return false, "无法暂存附件。"
		}
		f.Close()
		p.staging = &pendingUpload{owner: p.name, account: p.registered, receipt: token(), id: c.ID, room: p.text, name: m.Text, size: c.Size, digest: c.Digest, path: f.Name(), h: sha256.New()}
	}
	u := p.staging
	if u == nil || u.id != c.ID || u.name != m.Text || u.room != p.text || u.offset != c.Offset || u.digest != c.Digest || u.size != c.Size {
		return false, "传输已中断，请重新上传。"
	}
	f, err := os.OpenFile(u.path, os.O_WRONLY|os.O_APPEND, 0600)
	if err != nil {
		return false, "无法写入附件。"
	}
	_, err = f.Write(data)
	if f.Close() != nil || err != nil {
		return false, "附件写入失败。"
	}
	u.updated = time.Now()
	u.h.Write(data)
	u.offset += len(data)
	if u.offset < u.size {
		p.send(frame{"type": "part", "id": u.id, "offset": u.offset, "receipt": u.receipt})
		return false, ""
	}
	if hex.EncodeToString(u.h.Sum(nil)) != u.digest {
		return false, "附件校验失败，请重新上传。"
	}
	m.Size, m.Digest, m.File = u.size, u.digest, token()
	m.Expires = time.Now().Add(time.Duration(limits.Minutes) * time.Minute).Unix()
	if os.Rename(u.path, filepath.Join(dir, m.File+".blob")) != nil {
		return false, "保存附件失败。"
	}
	p.staging = nil
	return true, ""
}

func (s *station) getPart(p *stationClient, c instruction, m stationMessage) string {
	if shortID(c.ID) == "" || c.Channel != p.text || c.Offset < 0 || c.Offset%blockSize != 0 {
		return "无效的附件读取请求。"
	}
	f, err := os.Open(filepath.Join(s.dir, "files", m.File+".blob"))
	if err != nil {
		return "文件已清理。"
	}
	defer f.Close()
	st, err := f.Stat()
	if err != nil || st.Size() <= int64(c.Offset) || st.Size() > 10<<20 || (m.Size != 0 && st.Size() != int64(m.Size)) {
		return "附件大小不符。"
	}
	size := int(st.Size())
	// Pre-V26 attachments are at most 2 MiB and have no recorded digest.
	if c.Offset == 0 && m.Digest == "" {
		h := sha256.New()
		if size > maxAttachment {
			return "文件过大。"
		}
		if _, err := io.Copy(h, f); err != nil {
			return "读取失败。"
		}
		m.Digest = hex.EncodeToString(h.Sum(nil))
	}
	buf := make([]byte, min(blockSize, size-c.Offset))
	if _, err = f.ReadAt(buf, int64(c.Offset)); err != nil {
		return "附件读取失败。"
	}
	p.send(frame{"type": "part", "id": c.ID, "offset": c.Offset, "file": m.File, "size": size, "digest": m.Digest, "data": buf})
	return ""
}

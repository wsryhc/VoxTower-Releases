package main

import (
	"testing"
	"time"
)

func TestRecoveryAndLinkReplacement(t *testing.T) {
	h, dial := start(t)
	const web = "https://voice.example"
	host := dial("")
	host.send(command{Type: "create", Name: "A", Recover: true})
	created := host.want("created")
	if created.Remaining == nil || *created.Remaining <= 0 || created.Resume == created.Invite || len(created.Resume) != 32 {
		t.Fatal("missing credentials")
	}
	guest := dial(web)
	guest.send(command{Type: "join", Name: "B", Invite: created.Invite, Recover: true})
	wait := guest.want("waiting")
	if wait.Resume != "" {
		t.Fatal("pending seat got credential")
	}
	host.send(command{Type: "accept", To: host.want("request").ID})
	admitted := guest.want("joined")
	first := guest.want("peer")
	if first.Link == "" || host.want("offerTo").Link != first.Link || admitted.Resume == "" || first.Resume != "" {
		t.Fatal("bad link")
	}
	guest.send(command{Type: "retry", To: created.ID, Link: first.Link})
	next := guest.want("peer")
	if next.Link == first.Link || host.want("offerTo").Link != next.Link {
		t.Fatal("link not rotated")
	}
	for _, tag := range []string{first.Link, next.Link} {
		guest.send(command{Type: "ice", To: created.ID, Link: tag, Data: []byte("{}")})
	}
	if host.want("ice").Link != next.Link {
		t.Fatal("stale signal")
	}
	bad := func(key string) {
		c := dial(web)
		c.send(command{Type: "resume", Resume: key})
		if c.want("error").Code != "expired" {
			t.Fatal("invalid credential accepted")
		}
	}
	bad(created.Resume)
	bad(created.Invite)
	host.send(command{Type: "renew"})
	fresh := host.want("renewed")
	guest.Close()
	again := dial(web)
	again.send(command{Type: "resume", Resume: admitted.Resume})
	newSeat := again.want("resumed")
	if newSeat.ID != wait.ID || newSeat.Invite != "" || newSeat.Resume == admitted.Resume {
		t.Fatal("bad guest handover")
	}
	again.want("peer")
	host.want("offerTo")
	bad(admitted.Resume)
	pending := dial(web)
	pending.send(command{Type: "join", Name: "C", Invite: fresh.Invite})
	pending.want("waiting")
	host.want("request")
	host.Close()
	resumed := dial("")
	resumed.send(command{Type: "resume", Resume: created.Resume})
	owner := resumed.want("resumed")
	if owner.ID != created.ID || owner.Invite != fresh.Invite || owner.Remaining == nil {
		t.Fatal("owner state lost")
	}
	seen := map[string]bool{}
	for i := 0; i < 2; i++ {
		var e event
		if err := resumed.ReadJSON(&e); err != nil {
			t.Fatal(err)
		}
		seen[e.Type] = true
	}
	if !seen["request"] || !seen["peer"] {
		t.Fatal("pending or active members lost")
	}
	again.want("offerTo")
	resumed.send(command{Type: "leave"})
	again.want("ended")
	pending.want("ended")
	bad(newSeat.Resume)
	h.Lock()
	defer h.Unlock()
	if len(h.rooms) != 0 {
		t.Fatal("room survived explicit exit")
	}
}

func TestInvitationPreview(t *testing.T) {
	h, dial := start(t)
	host := dial("")
	host.send(command{Type: "create", Name: "Owner"})
	created := host.want("created")
	preview := func(key, kind string) event {
		v := dial("https://voice.example")
		v.send(command{Type: "preview", Invite: key})
		return v.want(kind)
	}
	p := preview(created.Invite, "preview")
	if p.Occupied != 1 || p.Name != "Owner" || p.Capacity != capacity || p.ID != "" || p.Resume != "" || p.Invite != "" || p.Remaining == nil {
		t.Fatal("unsafe or incomplete preview")
	}
	host.send(command{Type: "renew"})
	next := host.want("renewed")
	if preview(created.Invite, "error").Code != "invite" {
		t.Fatal("stale invite")
	}
	h.Lock()
	h.rooms[next.Invite].expires = time.Now().Add(-time.Second)
	h.Unlock()
	if preview(next.Invite, "error").Code != "invite" {
		t.Fatal("expired invite")
	}
}

func TestRecoveryWindowEnds(t *testing.T) {
	h := newHub("")
	p := &peer{id: "host", out: make(chan event, 4)}
	h.handle(p, command{Type: "create", Name: "A", Recover: true}, false)
	welcome := <-p.out
	h.disconnect(p)
	if p.room == nil || !p.closed {
		t.Fatal("not reserved")
	}
	h.Lock()
	p.detachedUntil = time.Now().Add(-time.Second)
	h.Unlock()
	q := &peer{out: make(chan event, 4)}
	if h.handle(q, command{Type: "resume", Resume: welcome.Resume}, false) {
		t.Fatal("expired room resumed")
	}
	h.expirePeer(p)
	if len(h.rooms) != 0 {
		t.Fatal("leaked room")
	}
}

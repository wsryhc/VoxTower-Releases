package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

type client struct {
	*websocket.Conn
	t *testing.T
}

func (c client) send(msg command) {
	c.t.Helper()
	if err := c.WriteJSON(msg); err != nil {
		c.t.Fatal(err)
	}
}
func (c client) want(typ string) event {
	c.t.Helper()
	var msg event
	c.SetReadDeadline(time.Now().Add(2 * time.Second))
	if err := c.ReadJSON(&msg); err != nil {
		c.t.Fatalf("%s: %v", typ, err)
	}
	if msg.Type != typ {
		c.t.Fatalf("want %s, got %s %s", typ, msg.Type, msg.Code)
	}
	return msg
}
func start(t *testing.T) (*hub, func(string) client) {
	h := newHub("")
	s := httptest.NewServer(http.HandlerFunc(h.serve("https://voice.example")))
	t.Cleanup(s.Close)
	return h, func(origin string) client {
		hdr := http.Header{}
		if origin != "" {
			hdr.Set("Origin", origin)
		}
		c, res, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(s.URL, "http"), hdr)
		if origin == "https://wrong.example" {
			if err == nil || res.StatusCode != 403 {
				t.Fatal("unexpected origin admitted")
			}
			res.Body.Close()
			return client{}
		}
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { c.Close() })
		return client{c, t}
	}
}
func TestRoomLifecycle(t *testing.T) {
	_, dial := start(t)
	a := dial("")
	a.send(command{Type: "create", Name: "A"})
	room := a.want("created")
	if room.Invite == "" {
		t.Fatal("empty invite")
	}
	join := func(name string) (client, event) {
		c := dial("https://voice.example")
		c.send(command{Type: "join", Name: name, Invite: room.Invite})
		waiting := c.want("waiting")
		if a.want("request").ID != waiting.ID {
			t.Fatal("request mismatch")
		}
		return c, waiting
	}
	b, bID := join("B")
	a.send(command{Type: "accept", To: bID.ID})
	b.want("joined")
	b.want("peer")
	a.want("offerTo")
	c, cID := join("C")
	a.send(command{Type: "accept", To: cID.ID})
	a.want("offerTo")
	b.want("offerTo")
	c.want("joined")
	c.want("peer")
	c.want("peer")
	b.send(command{Type: "offer", To: cID.ID, Data: []byte(`{"sdp":"example"}`)})
	msg := c.want("offer")
	if msg.ID != bID.ID || string(msg.Data) != `{"sdp":"example"}` {
		t.Fatal("bad route")
	}
	c.send(command{Type: "leave"})
	a.want("left")
	b.want("left")
	a.send(command{Type: "leave"})
	b.want("ended")
	d := dial("")
	d.send(command{Type: "join", Name: "D", Invite: room.Invite})
	if d.want("error").Code != "invite" {
		t.Fatal("room still active")
	}
}

func TestLANCannotCreate(t *testing.T) {
	srv := httptest.NewServer(newHub("").serveEndpoint("", true))
	defer srv.Close()
	ws, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(srv.URL, "http"), nil)
	if err != nil {
		t.Fatal(err)
	}
	defer ws.Close()
	guest := client{ws, t}
	guest.send(command{Type: "create", Name: "Guest"})
	if guest.want("error").Code != "desktop_only" {
		t.Fatal("LAN guest allowed to create")
	}
}

func TestFiveSeatMesh(t *testing.T) {
	_, dial := start(t)
	host := dial("")
	host.send(command{Type: "create", Name: "Host"})
	created := host.want("created")
	if created.Capacity != 5 {
		t.Fatal("host capacity")
	}
	members := []client{host}
	for _, name := range []string{"A", "B", "C", "D"} {
		c := dial("https://voice.example")
		c.send(command{Type: "join", Name: name, Invite: created.Invite})
		id := c.want("waiting").ID
		if host.want("request").ID != id {
			t.Fatal("wrong request")
		}
		host.send(command{Type: "accept", To: id})
		if c.want("joined").Capacity != 5 {
			t.Fatal("guest capacity")
		}
		for _, peer := range members {
			if peer.want("offerTo").ID != id {
				t.Fatal("missing pair")
			}
			c.want("peer")
		}
		members = append(members, c)
	}
	preview := dial("")
	preview.send(command{Type: "preview", Invite: created.Invite})
	if r := preview.want("preview"); r.Capacity != 5 || r.Occupied != 5 {
		t.Fatal("full preview")
	}
	extra := dial("")
	extra.send(command{Type: "join", Name: "Six", Invite: created.Invite})
	if r := extra.want("error"); r.Code != "full" || r.Capacity != 5 {
		t.Fatal("sixth seat")
	}
	members[4].send(command{Type: "leave"})
	host.want("left")
	next := dial("")
	next.send(command{Type: "join", Name: "Next", Invite: created.Invite})
	next.want("waiting")
	host.want("request")
}

func TestAdmission(t *testing.T) {
	h, dial := start(t)
	dial("https://wrong.example")
	web := dial("https://voice.example")
	web.send(command{Type: "create", Name: "A"})
	if web.want("error").Code != "desktop_only" {
		t.Fatal("browser host")
	}
	a := dial("")
	a.send(command{Type: "create", Name: "A"})
	old := a.want("created")
	a.send(command{Type: "renew"})
	renewed := a.want("renewed")
	join := func(name, key string) client {
		c := dial("")
		c.send(command{Type: "join", Name: name, Invite: key})
		return c
	}
	if join("B", old.Invite).want("error").Code != "invite" {
		t.Fatal("still valid")
	}
	b := join("B", renewed.Invite)
	b.want("waiting")
	a.want("request")
	b.send(command{Type: "offer", To: old.ID, Data: []byte("{}")})
	if b.want("error").Code != "forbidden" {
		t.Fatal("pending sender")
	}
	a.want("left")
	c := join("C", renewed.Invite)
	c.want("waiting")
	request := a.want("request")
	a.send(command{Type: "reject", To: request.ID})
	if c.want("error").Code != "rejected" {
		t.Fatal("missing rejection")
	}
	for _, n := range []string{"D", "E", "F", "Fifth"} {
		join(n, renewed.Invite).want("waiting")
		a.want("request")
	}
	if join("G", renewed.Invite).want("error").Code != "full" {
		t.Fatal("exceeded capacity")
	}
	h.Lock()
	h.rooms[renewed.Invite].expires = time.Now().Add(-time.Second)
	h.Unlock()
	if join("H", renewed.Invite).want("error").Code != "invite" {
		t.Fatal("expired")
	}
}

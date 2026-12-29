package main

import (
	"github.com/pion/rtp"
	"github.com/pion/webrtc/v4"
	"testing"
	"time"
)

func TestStationOpusForwarding(t *testing.T) {
	router, err := newAudioRouter("127.0.0.1", 0)
	if err != nil {
		t.Fatal(err)
	}
	defer router.stop()
	relay, _ := webrtc.NewTrackLocalStaticRTP(opus(), "station", "channel")
	uplink, _ := webrtc.NewTrackLocalStaticRTP(opus(), "mic", "publisher")
	received := make(chan bool, 1)
	for _, publishing := range []bool{false, true} {
		var settings webrtc.SettingEngine
		settings.SetIncludeLoopbackCandidate(true)
		client, err := webrtc.NewAPI(webrtc.WithSettingEngine(settings)).NewPeerConnection(webrtc.Configuration{})
		if err != nil {
			t.Fatal(err)
		}
		defer client.Close()
		if publishing {
			if _, err = client.AddTrack(uplink); err != nil {
				t.Fatal(err)
			}
		} else {
			client.OnTrack(func(track *webrtc.TrackRemote, _ *webrtc.RTPReceiver) {
				pkt, _, err := track.ReadRTP()
				if err == nil && string(pkt.Payload) == "\xf8\xff\xfe" {
					received <- true
				}
			})
			if _, err = client.AddTransceiverFromKind(webrtc.RTPCodecTypeAudio, webrtc.RTPTransceiverInit{Direction: webrtc.RTPTransceiverDirectionRecvonly}); err != nil {
				t.Fatal(err)
			}
		}
		offer, err := client.CreateOffer(nil)
		if err != nil {
			t.Fatal(err)
		}
		if err = client.SetLocalDescription(offer); err != nil {
			t.Fatal(err)
		}
		server, answer, err := router.answer(relay, publishing, offer.SDP)
		if err != nil {
			t.Fatal(err)
		}
		defer server.Close()
		if err = client.SetRemoteDescription(webrtc.SessionDescription{Type: webrtc.SDPTypeAnswer, SDP: answer}); err != nil {
			t.Fatal(err)
		}
	}
	for i := 1; i <= 350; i++ {
		_ = uplink.WriteRTP(&rtp.Packet{Header: rtp.Header{Version: 2, PayloadType: 111, Timestamp: uint32(i * 960), SequenceNumber: uint16(i), SSRC: 42}, Payload: []byte{0xf8, 0xff, 0xfe}})
		select {
		case <-received:
			return
		case <-time.After(20 * time.Millisecond):
		}
	}
	t.Fatal("no forwarded Opus RTP")
}

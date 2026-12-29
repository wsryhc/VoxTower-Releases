package main

import (
	"errors"
	"fmt"
	"github.com/pion/webrtc/v4"
	"net"
	"strings"
	"time"
)

// One Opus uplink per speaker. Each listener subscribes to an independent
// receive-only transport per speaker; joining never renegotiates other links.
type audioRouter struct {
	traffic *trafficConn
	api     *webrtc.API
	stop    func() error
}

func newAudioRouter(address string, port int) (*audioRouter, error) {
	ip := net.ParseIP(address).To4()
	if ip == nil || ip.IsUnspecified() || ip.IsMulticast() {
		return nil, errors.New("media-ip must be an IPv4 address")
	}
	var engine webrtc.SettingEngine
	engine.SetLite(true)
	engine.SetNetworkTypes([]webrtc.NetworkType{webrtc.NetworkTypeUDP4})
	var bind net.IP
	if ip.IsLoopback() {
		bind = ip
		engine.SetIncludeLoopbackCandidate(true)
		engine.SetIPFilter(func(local net.IP) bool { return local.Equal(ip) })
	} else if ip.IsPrivate() {
		bind = ip
		engine.SetIPFilter(func(local net.IP) bool { return local.Equal(ip) })
	} else {
		if err := engine.SetICEAddressRewriteRules(webrtc.ICEAddressRewriteRule{External: []string{ip.String()}, AsCandidateType: webrtc.ICECandidateTypeHost}); err != nil {
			return nil, err
		}
	}
	udp, err := net.ListenUDP("udp4", &net.UDPAddr{IP: bind, Port: port})
	if err != nil {
		return nil, err
	}
	traffic := &trafficConn{PacketConn: udp}
	mux := webrtc.NewICEUDPMux(nil, traffic)
	engine.SetICEUDPMux(mux)
	media := new(webrtc.MediaEngine)
	if err = media.RegisterCodec(webrtc.RTPCodecParameters{RTPCodecCapability: opus(), PayloadType: 111}, webrtc.RTPCodecTypeAudio); err != nil {
		mux.Close()
		return nil, err
	}
	api := webrtc.NewAPI(webrtc.WithSettingEngine(engine), webrtc.WithMediaEngine(media))
	return &audioRouter{traffic: traffic, api: api, stop: mux.Close}, nil
}
func opus() webrtc.RTPCodecCapability {
	return webrtc.RTPCodecCapability{MimeType: webrtc.MimeTypeOpus, ClockRate: 48000, Channels: 2, SDPFmtpLine: "minptime=10;useinbandfec=1"}
}
func (r *audioRouter) answer(track *webrtc.TrackLocalStaticRTP, publish bool, sdp string) (*webrtc.PeerConnection, string, error) {
	if len(sdp) > 32768 || strings.Count(sdp, "\nm=") != 1 || !strings.Contains(sdp, "\nm=audio ") {
		return nil, "", errors.New("audio only")
	}
	pc, err := r.api.NewPeerConnection(webrtc.Configuration{})
	if err != nil {
		return nil, "", err
	}
	success := false
	defer func() {
		if !success {
			pc.Close()
		}
	}()
	if publish {
		pc.OnTrack(func(t *webrtc.TrackRemote, _ *webrtc.RTPReceiver) {
			if !strings.EqualFold(t.Codec().MimeType, webrtc.MimeTypeOpus) {
				return
			}
			start := time.Now()
			packets, bytes := 0, 0
			for {
				pkt, _, err := t.ReadRTP()
				if err != nil {
					return
				}
				if time.Since(start) >= time.Second {
					start = time.Now()
					packets = 0
					bytes = 0
				}
				packets++
				bytes += len(pkt.Payload)
				if packets > 150 || bytes > 48000 || len(pkt.Payload) > 1500 {
					continue
				}
				// Transport extensions belong to the publisher's leg.
				pkt.Extension = false
				pkt.Extensions = nil
				pkt.CSRC = nil
				_ = track.WriteRTP(pkt)
			}
		})
	} else {
		sender, e := pc.AddTrack(track)
		if e != nil {
			return nil, "", e
		}
		go func() {
			for {
				if _, _, err := sender.ReadRTCP(); err != nil {
					return
				}
			}
		}()
	}
	if err = pc.SetRemoteDescription(webrtc.SessionDescription{Type: webrtc.SDPTypeOffer, SDP: sdp}); err != nil {
		return nil, "", err
	}
	answer, err := pc.CreateAnswer(nil)
	if err != nil {
		return nil, "", err
	}
	gathered := webrtc.GatheringCompletePromise(pc)
	if err = pc.SetLocalDescription(answer); err != nil {
		return nil, "", err
	}
	select {
	case <-gathered:
	case <-time.After(4 * time.Second):
		return nil, "", fmt.Errorf("candidate timeout")
	}
	text := pc.LocalDescription().SDP
	if !strings.Contains(text, "a=candidate:") {
		return nil, "", errors.New("missing media address")
	}
	success = true
	return pc, text, nil
}

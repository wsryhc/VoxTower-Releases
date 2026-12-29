import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'audio_mix.dart';
import 'dart:js_interop';
import 'package:dart_webrtc/dart_webrtc.dart';
// dart_webrtc 1.9.1 returns before the browser's replaceTrack promise settles.
// Await the underlying promise so a failed device change can be rolled back.
// ignore: implementation_imports
import 'package:dart_webrtc/src/rtc_rtp_sender_impl.dart' show RTCRtpSenderWeb;
import 'package:web/web.dart' as web;

export 'package:dart_webrtc/dart_webrtc.dart';

part 'web_playback.dart';

const desktopHost = false;

Future<RTCSessionDescription> stationOffer(
  RTCPeerConnection pc,
  bool receiving,
) => pc.createOffer();

Future<bool> applyVoiceCap(RTCRtpSender sender, int cap) async {
  final js = (sender as RTCRtpSenderWeb).jsRtpSender;
  final p = js.getParameters();
  final layers = p.encodings.toDart;
  if (layers.isEmpty) return false;
  layers.first.maxBitrate = cap;
  await js.setParameters(p).toDart;
  return true;
}

Future<void> swapTrack(RTCRtpSender sender, MediaStreamTrack track) async {
  await (sender as RTCRtpSenderWeb).jsRtpSender
      .replaceTrack((track as MediaStreamTrackWeb).jsTrack)
      .toDart;
}

void Function() attachAudio(RTCPeerConnection pc, double Function() gain) {
  final audio = web.HTMLAudioElement();
  final retry = web.HTMLButtonElement()
    ..textContent = '点击恢复语音播放'
    ..type = 'button'
    ..hidden = true.toJS;
  final output =
      web.document.getElementById('audio-output') ?? web.document.body!;
  output.appendChild(audio);
  output.appendChild(retry);
  var disposed = false;

  Future<void> play() async {
    try {
      await audio.play().toDart;
      retry.hidden = true.toJS;
    } catch (_) {
      if (!disposed) retry.hidden = false.toJS;
    }
  }

  retry.onclick = ((web.Event e) {
    if (!disposed) play();
  }).toJS;
  pc.onTrack = (event) {
    if (disposed || event.track.kind != 'audio') return;
    if (event.streams.isNotEmpty) {
      audio.srcObject = (event.streams.first as MediaStreamWeb).jsStream;
    } else {
      final stream = web.MediaStream();
      stream.addTrack((event.track as MediaStreamTrackWeb).jsTrack);
      audio.srcObject = stream;
    }
    playback._levels[pc] = gain();
    playback.attach(audio, pc);
    unawaited(
      playback.routeNewTrack(audio).then((_) {
        if (!disposed) return play();
      }),
    );
  };
  return () {
    disposed = true;
    pc.onTrack = null;
    playback.detach(audio);
    audio.pause();
    audio.srcObject = null;
    audio.remove();
    retry.remove();
  };
}

Future<void> adjustPeer(RTCPeerConnection pc, double level) async =>
    playback.adjustPeer(pc, level);

void reportLevel(RTCPeerConnection pc, double level) {
  if (playback._tracks.containsValue(pc)) playback._meterLevels[pc] = level;
}

class VoiceMeter {
  Future<bool> attach(RTCPeerConnection pc) async => false;
  double read() => 0;
  Future<void> close() async {}
}

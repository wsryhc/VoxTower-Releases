import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
// Only the native track exposes its owning peer ID. The public setVolume
// API on Windows looks up a global track ID, which may collide across peers.
// ignore: implementation_imports
import 'package:flutter_webrtc/src/native/media_stream_track_impl.dart'
    show MediaStreamTrackNative;
import 'desktop_playback.dart';

export 'package:flutter_webrtc/flutter_webrtc.dart';

bool get desktopHost => defaultTargetPlatform == TargetPlatform.windows;

// flutter_webrtc defaults to requesting both audio and video. The station
// accepts a single audio section per link, including listen-only guests.
Future<RTCSessionDescription> stationOffer(
  RTCPeerConnection pc,
  bool receiving,
) => pc.createOffer({
  'mandatory': {'OfferToReceiveAudio': receiving, 'OfferToReceiveVideo': false},
  'optional': <dynamic>[],
});

final _listening = <RTCPeerConnection, MediaStreamTrack?>{};

Future<void> _applyTrack(
  RTCPeerConnection pc,
  MediaStreamTrack track,
  double level,
) async {
  if (!_listening.containsKey(pc)) return;
  _listening[pc] = track;
  if (!desktopHost) return Helper.setVolume(level, track);
  final id = (track as MediaStreamTrackNative).peerConnectionId;
  await desktopPlayback.bind(id, level);
}

// libwebrtc plays incoming tracks through the platform audio device.
void Function() attachAudio(RTCPeerConnection pc, double Function() gain) {
  _listening[pc] = null;
  pc.onTrack = (event) async {
    if (event.track.kind != 'audio') return;
    try {
      await _applyTrack(pc, event.track, gain());
    } catch (_) {
      /* Retry when the connection is established. */
    }
  };
  return () {
    pc.onTrack = null;
    final track = _listening.remove(pc);
    if (track != null && desktopHost) {
      desktopPlayback.remove(
        (track as MediaStreamTrackNative).peerConnectionId,
      );
    }
  };
}

Future<bool> applyVoiceCap(RTCRtpSender sender, int cap) async {
  final params = sender.parameters;
  final enc = params.encodings?.firstOrNull;
  if (enc == null) return false;
  enc.maxBitrate = cap;
  return sender.setParameters(params);
}

Future<void> swapTrack(RTCRtpSender sender, MediaStreamTrack track) =>
    sender.replaceTrack(track);

Future<void> adjustPeer(RTCPeerConnection pc, double level) async {
  final known = _listening[pc];
  if (known != null) return _applyTrack(pc, known, level);
  final receivers = await pc.getReceivers();
  final track = receivers
      .map((r) => r.track)
      .whereType<MediaStreamTrack>()
      .firstWhere((t) => t.kind == 'audio');
  await _applyTrack(pc, track, level);
}

void reportLevel(RTCPeerConnection pc, double level) {}

class VoiceMeter {
  static const _channel = MethodChannel('voxtower/audio');
  static final _read =
      DynamicLibrary.open(
        '${File(Platform.resolvedExecutable).parent.path}/flutter_webrtc_plugin.dll',
      ).lookupFunction<Int32 Function(Int32), int Function(int)>(
        'VoxReadEnergy',
        isLeaf: true,
      );
  int? slot;
  bool disposed = false;
  Future<bool> attach(RTCPeerConnection pc) async {
    if (!Platform.isWindows) return false;
    try {
      final receivers = await pc.getReceivers();
      final id = receivers
          .map((r) => r.track)
          .whereType<MediaStreamTrack>()
          .where((t) => t.kind == 'audio')
          .firstOrNull
          ?.id;
      if (id == null || disposed) return false;
      slot = await _channel.invokeMethod<int>('attachMeter', id);
      if (disposed) {
        await close();
        return false;
      }
      return slot != null;
    } catch (_) {
      return false;
    }
  }

  double read() => math.sqrt(math.max(0, _read(slot!))) / 32768;
  Future<void> close() async {
    disposed = true;
    final saved = slot;
    slot = null;
    if (saved != null) {
      try {
        await _channel.invokeMethod<void>('detachMeter', saved);
      } catch (_) {}
    }
  }
}

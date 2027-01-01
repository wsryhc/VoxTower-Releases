// Standalone release-entrypoint test. Never loads saved logins or opens devices.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:voxtower/native_mix.dart';
import 'package:voxtower/rtc_native.dart';

// Negotiate a source-free audio transceiver locally. No ICE exchange, mic,
// playback samples or external signaling are required to check receiver state.
Future<void> checkPlayback() async {
  final mix = NativeMix();
  await mix.start();
  if (!mix.available) throw StateError('audio initialization');
  await mix.muteOutput(true);
  final config = {'sdpSemantics': 'unified-plan', 'iceServers': <dynamic>[]};
  final sender = await createPeerConnection(config);
  final listener = await createPeerConnection(config);
  final detach = attachAudio(listener, () => 1);
  Future<void> check(bool expected) async {
    final track = (await listener.getReceivers())
        .firstWhere((r) => r.track?.kind == 'audio')
        .track!;
    if (track.enabled != expected) {
      throw StateError('Expected enabled=$expected');
    }
  }

  try {
    await sender.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendOnly),
    );
    final offer = await sender.createOffer();
    await listener.setRemoteDescription(offer);
    await adjustPeer(listener, 1);
    await check(false);
    await mix.muteOutput(false);
    await check(true);
    await mix.muteOutput(true);
    await check(false);
    await adjustPeer(listener, 0);
    await mix.muteOutput(false);
    await check(false);
    await adjustPeer(listener, 0.4);
    await check(true);
  } finally {
    detach();
    await listener.dispose();
    await sender.dispose();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await rootBundle.load('FontManifest.json');
  runApp(
    const Center(
      child: Text('VoxTower 启动测试', textDirection: TextDirection.ltr),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  final report = File(Platform.environment['VOX_PATH_REPORT']!);
  report.writeAsStringSync('ready');
  if (Platform.environment['VOX_VERIFY_RECEIVER'] == '1') {
    try {
      await checkPlayback().timeout(const Duration(seconds: 12));
      report.writeAsStringSync('receiver passed');
    } catch (e, stack) {
      report.writeAsStringSync('$e\n$stack');
      exit(1);
    }
  }
  exit(0);
}

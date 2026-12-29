import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show RTCPeerConnection;
import 'package:voxtower/media.dart';

class _Connection implements RTCPeerConnection {
  final calls = <String>[];
  bool failDispose = false;

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    if (failDispose) throw StateError('already disposed');
  }

  @override
  Future<void> close() async {
    calls.add('close');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Windows detaches observers before removing the connection', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final pc = _Connection();
    await releasePeerConnection(pc);
    expect(pc.calls, ['dispose', 'close']);
  });

  test('Windows still closes after a failed dispose', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final pc = _Connection()..failDispose = true;
    await releasePeerConnection(pc);
    expect(pc.calls, ['dispose', 'close']);
  });

  test('Android keeps close before dispose', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final pc = _Connection();
    await releasePeerConnection(pc);
    expect(pc.calls, ['close', 'dispose']);
  });
}

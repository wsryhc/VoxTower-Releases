// Compiled separately from the application. Only synthetic audio is used.
import 'dart:async';
import 'dart:js_interop';
import 'package:dart_webrtc/dart_webrtc.dart' show MediaStreamWeb;
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;
import 'package:voxtower/media.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String result = 'ok';
  try {
    await check().timeout(const Duration(seconds: 26));
  } catch (e, st) {
    result = '$e\n$st';
  }
  await web.window
      .fetch('/result'.toJS, web.RequestInit(method: 'POST', body: result.toJS))
      .toDart;
}

Future<void> check() async {
  final audio = web.AudioContext();
  await audio.resume().toDart;
  final source = audio.createOscillator();
  final output = audio.createMediaStreamDestination();
  source.connect(output);
  final silent = audio.createGain();
  silent.gain.value = 0;
  source.connect(silent);
  silent.connect(audio.destination);
  source.start();
  final stream = MediaStreamWeb(output.stream, 'local');
  final messages = <String>[];
  final signals = StreamController<Future<void> Function()>();
  final processing = signals.stream.asyncMap((event) => event()).drain<void>();
  late PeerLink a, b;
  a = PeerLink(
    'B',
    (type, data) => signals.add(() => b.receive(type, data)),
    messages.add,
    () {},
  );
  b = PeerLink(
    'A',
    (type, data) => signals.add(() => a.receive(type, data)),
    messages.add,
    () {},
  );
  try {
    await b.open(stream, null, false);
    await a.open(stream, null, true);
    for (int i = 0; i < 100 && !(a.writable && b.writable); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!await a.sendText('你好') || !await b.sendText('收到')) {
      throw StateError('data channel not open: ${a.status} / ${b.status}');
    }
    for (int i = 0; i < 120; i++) {
      if (messages.contains('收到') &&
          messages.contains('你好') &&
          await a.receivedAudioPackets() > 5 &&
          await b.receivedAudioPackets() > 5) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError(
      'messages $messages, audio packets ${await a.receivedAudioPackets()} / ${await b.receivedAudioPackets()}',
    );
  } finally {
    await a.close();
    await b.close();
    await signals.close();
    await processing;
    source.stop();
    await audio.close().toDart;
  }
}

// Dedicated loopback-only integration target. Never package this entry point.
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:voxtower/session.dart';
import 'package:voxtower/native_mix.dart';
import 'package:voxtower/station_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = Platform.environment['VOX_FILE_TEST']!;
  final s = Session(Uri.parse('http://127.0.0.1:18566'), 'Windows');
  final result = File('$dir/status');
  var shared = false, requested = false, received = false;
  try {
    final file = File('$dir/stations.json');
    const site = 'https://voice.invalid';
    await file.writeAsString('["https://voice.invalid"]');
    final first = Bookmarks(storage: file);
    await first.load();
    if (!first.items.containsKey(site)) exit(71);
    if (!await first.update(
      site,
      nick: '测试',
      password: 'fixture-password-only',
    )) {
      exit(72);
    }
    if ((await file.readAsString()).contains('fixture-password-only')) exit(73);
    final second = Bookmarks(storage: file);
    await second.load();
    if (await second.read(site) != 'fixture-password-only') exit(74);
    if (!await second.update(site, remove: true) ||
        await file.readAsString() != '[]') {
      exit(75);
    }
    const keys = MethodChannel('voxtower/shortcuts');
    const codes = [6 * 256 + 117, 6 * 256 + 118, 6 * 256 + 119];
    if (await keys.invokeMethod<int>('bind', codes) != 0) exit(76);
    if (await keys.invokeMethod<int>('bind', [0, 0, 0]) != 0) exit(77);
    if (await keys.invokeMethod<int>('bind', codes) != 0) exit(78);
    await keys.invokeMethod<int>('bind', [0, 0, 0]);
    final mix = NativeMix();
    await mix.start();
    await mix.noise(1);
    if (mix.activeNoise != 1) exit(79);
    await mix.setGate(true);
    await mix.reset();
    s.onFile = (name, data, mime) {
      File('$dir/received').writeAsBytesSync(data);
      received = true;
    };
    await s.connect(false);
    for (int i = 0; i < 400 && !s.ended; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (s.invitation != null && !File('$dir/url').existsSync()) {
        File('$dir/url').writeAsStringSync(s.invitation!);
      }
      for (final id in s.pending.keys.toList()) {
        s.decide(id, true);
      }
      if (s.canAttach && !shared) {
        if (!s.peers.values.first.connected) continue;
        if (!await s.peers.values.first.setVolume(45)) exit(76);
        shared = true;
        s.prepareUpload()(
          'from-windows.bin',
          Uint8List.fromList(List.generate(150001, (i) => i % 256)),
        );
      }
      for (final line in s.history.toList()) {
        if (line.text.startsWith('from-web.bin') &&
            line.file != null &&
            !requested) {
          requested = true;
          s.files.request(line.file!, false);
        }
        if (line.text == 'done' && received) {
          s.leave();
          exit(0);
        }
      }
      if (i % 10 == 0) {
        result.writeAsStringSync(
          'connected=${s.writable} files=${s.canAttach} requested=$requested received=$received ${s.fileWarning ?? ""}',
        );
      }
    }
  } catch (e) {
    result.writeAsStringSync('failure ${e.runtimeType}');
  }
  s.leave();
  exit(1);
}

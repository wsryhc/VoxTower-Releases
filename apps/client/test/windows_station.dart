// A release runner fixture for a local test server. No physical mic access.
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/native_mix.dart';
import 'package:voxtower/output_route.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = Platform.environment['VOX_STATION_FIXTURE']!;
  final log = File('$dir/result.txt');
  void report(String text) =>
      log.writeAsStringSync('$text\n', mode: FileMode.append);
  final node = Station(File('$dir/password.txt').readAsStringSync().trim(), '');
  final s = Session(
    Uri.parse('http://127.0.0.1:18565'),
    'Desktop',
    station: node,
  );
  final mix = NativeMix();
  try {
    await mix.start();
    await OutputRoute(windows: true).prepare();
    await s.connect(false);
    var entered = false;
    for (var i = 0; i < 100 && !s.ended; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!entered && s.writable) {
        entered = true;
        report('native login');
        node.command('voice', channel: node.voices.first);
        await s.send('hello');
      }
      if (i % 12 == 0) {
        report(
          'links=${s.peers.length} status=${s.peers.values.map((p) => p.status)} errors=${node.warning ?? "none"}',
        );
      }
      if (s.peers.isNotEmpty && s.history.any((line) => line.text == 'reply')) {
        final count = await s.peers.values.first.receivedAudioPackets();
        if (count > 10) {
          report('native inbound RTP, chat OK');
          await s.send('verified');
          await Future<void>.delayed(const Duration(milliseconds: 500));
          s.dispose();
          exit(0);
        }
      }
    }
    report('${node.summary}, ${s.phase}, messages=${s.history.length}');
  } catch (e) {
    report(e.runtimeType.toString());
  }
  s.dispose();
  exit(1);
}

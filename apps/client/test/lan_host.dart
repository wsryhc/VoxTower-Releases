// Windows integration fixture. Run from a dedicated test build, never ship.
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:voxtower/lan_native.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/native_mix.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final root = Directory(Platform.environment['VOX_FIXTURE']!);
  final file = File('${root.path}/invite.txt');
  final state = File('${root.path}/result.txt');
  void report(String value) =>
      state.writeAsStringSync('$value\n', mode: FileMode.append);
  final mix = NativeMix();
  LanHost? lan;
  Session? session;
  var ok = false;
  try {
    await mix.start();
    final ip = Platform.environment['VOX_TEST_IP']!;
    final networks = await lanInterfaces();
    if (!networks.containsKey(ip)) throw StateError('no interface');
    report(
      'networks ${networks.length} preferred ${networks.keys.first} mix ${mix.available}',
    );
    final server = await LanHost.start(
      ip,
      core: '${root.parent.path}/dist/voxtower-core.exe',
      web: '${root.parent.path}/apps/client/build/site',
    );
    lan = server;
    final s = Session(
      Uri.parse('http://127.0.0.1:8788'),
      'Windows',
      lanSite: server.site,
      pin: server.pin,
    );
    session = s;
    await s.connect(false);
    var sent = false;
    final deadline = DateTime.now().add(const Duration(minutes: 4));
    while (!s.ended && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (s.invitation != null && !file.existsSync()) {
        file.writeAsStringSync(s.invitation!);
        report('created');
      }
      for (final guest in s.pending.entries.toList()) {
        final approved = guest.value == 'DroidTest';
        report('request approved=$approved');
        s.decide(guest.key, approved);
      }
      if (s.peers.isNotEmpty && s.peers.values.first.writable) {
        final peer = s.peers.values.first;
        if (!sent) {
          sent = true;
          await s.send('Windows to Android');
          report('data channel open');
        }
        if (s.history.any((msg) => msg.text == 'AndroidOK')) {
          final count = await peer.receivedAudioPackets();
          report('reply received, inbound RTP $count');
          if (count > 0 || File('${root.path}/finish').existsSync()) {
            ok = true;
            break;
          }
        }
      }
      if (File('${root.path}/finish').existsSync()) break;
    }
    report('ended ${s.reason ?? s.phase}');
  } catch (e) {
    report('error ${e.runtimeType}');
  } finally {
    session?.dispose();
    await mix.reset();
    await lan?.close();
    if (file.existsSync()) file.deleteSync();
    report('shutdown');
  }
  exit(ok ? 0 : 1);
}

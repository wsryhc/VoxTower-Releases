// Standalone Windows runner smoke test. Does not open a microphone.
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:voxtower/native_mix.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/output_route.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final mix = NativeMix();
  try {
    await mix.start();
    if (!mix.available) exit(11);
    final devices = await navigator.mediaDevices.enumerateDevices();
    final outputs = devices.where((d) => d.kind == 'audiooutput').toList();
    final id = await NativeMix.channel.invokeMethod<String>('defaultOutput');
    final matches = outputs.where(
      (d) => d.deviceId.toLowerCase() == id?.toLowerCase(),
    );
    if (outputs.isNotEmpty) {
      await Helper.selectAudioOutput(
        (matches.firstOrNull ?? outputs.first).deviceId,
      );
    }
    final status = await NativeMix.channel.invokeMethod<String>(
      'outputStatus',
      id ?? '',
    );
    if (status == null || status == 'unknown') exit(14);
    final report = Platform.environment['VOX_BRIDGE_REPORT'];
    if (report != null) {
      File(report).writeAsStringSync(
        'outputs=${outputs.length} matched=${matches.length} status=$status',
      );
    }
    mix.mic = 400;
    mix.volume = 150;
    await mix.apply();
    final levels = await NativeMix.channel.invokeListMethod<double>('levels');
    if (levels == null || levels.length != 2) exit(12);
    final fixture = Platform.environment['VOX_OUTPUT_FIXTURE'];
    if (fixture != null) {
      final output = OutputRoute(windows: true);
      await output.prepare();
      final session = Session(Uri.parse('http://127.0.0.1:18563'), 'Windows');
      final invite = File('$fixture/invite.txt');
      var verified = false;
      try {
        await session.connect(false);
        for (var i = 0; i < 90 && !session.ended; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          if (session.invitation != null && !invite.existsSync()) {
            invite.writeAsStringSync(session.invitation!);
          }
          for (final guest in session.pending.entries.toList()) {
            session.decide(guest.key, guest.value == 'PlayoutTest');
          }
          final peer = session.peers.values.firstOrNull;
          if (peer == null ||
              !peer.writable ||
              await peer.receivedAudioPackets() < 20) {
            continue;
          }
          final state = await NativeMix.channel.invokeMethod<String>(
            'outputStatus',
            output.target,
          );
          if (report != null) {
            File(report).writeAsStringSync(
              ' inbound=true state=$state',
              mode: FileMode.append,
            );
          }
          if (state == 'inactive') continue;
          if (![
                'app-left',
                'app-right',
                'device-left',
                'device-right',
              ].contains(state) &&
              state != 'playing' &&
              state != 'appMuted' &&
              state != 'deviceMuted') {
            throw StateError('route');
          }
          final original = output.target;
          for (final alternate in [
            ...output.devices.keys.where((id) => id != original).take(2),
            original,
          ]) {
            await output.select(alternate);
            await Future<void>.delayed(const Duration(milliseconds: 2200));
            final switched = await NativeMix.channel.invokeMethod<String>(
              'outputStatus',
              alternate,
            );
            if (report != null) {
              File(
                report,
              ).writeAsStringSync(' switched=$switched', mode: FileMode.append);
            }
            if (output.choice != alternate ||
                ![
                  'playing',
                  'appMuted',
                  'deviceMuted',
                  'app-left',
                  'app-right',
                  'device-left',
                  'device-right',
                ].contains(switched)) {
              throw StateError('switch');
            }
          }
          verified = true;
          await session.send('verified');
          await Future<void>.delayed(const Duration(milliseconds: 500));
          break;
        }
        if (!verified) throw StateError('timed out');
      } finally {
        session.dispose();
        if (invite.existsSync()) invite.deleteSync();
      }
    }
    await mix.reset();
    exit(0);
  } catch (e) {
    stderr.writeln(e);
    exit(13);
  }
}

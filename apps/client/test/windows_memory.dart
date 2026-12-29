// Local-only release profiling target. Never ship this entry point.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:voxtower/main.dart' as app;
import 'package:voxtower/packs.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/native_mix.dart';
import 'package:voxtower/output_route.dart';
import 'package:voxtower/room.dart';

Future<void> main() async {
  final dir = Platform.environment['VOX_MEMORY_TEST']!;
  void phase(String label) => File('$dir/phase').writeAsStringSync(label);
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  WidgetsFlutterBinding.ensureInitialized();
  phase('engine');
  await wait(1800);
  await app.main([]);
  await wait(1500);
  phase('lobby');
  await wait(3800);
  final exerciseChannels = Platform.environment['VOX_TEST_CHANNELS'] == '1';
  final node = Station(
    File('$dir/password.txt').readAsStringSync().trim(),
    exerciseChannels ? File('$dir/admin.key').readAsStringSync().trim() : '',
  );
  final s = Session(Uri.parse('http://127.0.0.1:18569'), '桌面测试', station: node);
  phase('enter');
  final nav = packs.nav.currentState!;
  unawaited(
    nav.push<String>(
      roomRoute(
        (_) => RoomScreen(
          session: s,
          output: OutputRoute(windows: true),
          microphone: false,
        ),
      ),
    ),
  );
  for (int i = 0; i < 60 && !s.writable; i++) {
    await wait(100);
  }
  if (!s.writable) exit(3);
  await NativeMix.channel.invokeMethod<void>('mix', [100, 0]);
  if (exerciseChannels) {
    if (!node.voiceTools || !node.admin) exit(21);
    const name = '测试队伍';
    Future<void> expectState(bool Function() ok) async {
      for (int i = 0; i < 60 && !ok(); i++) {
        await wait(80);
      }
      if (!ok() || node.warning != null) exit(22);
    }

    node.configure(
      name,
      const VoiceRule(capacity: 2, temporary: true),
      create: true,
    );
    await expectState(
      () => node.voice == name && node.rule(name).capacity == 2,
    );
    node.configure(
      name,
      const VoiceRule(capacity: 1, temporary: true, broadcast: true),
      create: false,
    );
    await expectState(() => node.rule(name).broadcast && node.full(name));
    node.command('voice', channel: '');
    await expectState(() => node.voice.isEmpty && !node.voices.contains(name));
    File('$dir/channels-ok').writeAsStringSync('OK');
  }
  node.command('voice', channel: node.voices.first);
  for (
    int i = 0;
    i < 80 && (s.peers.isEmpty || !s.peers.values.first.connected);
    i++
  ) {
    await wait(100);
  }
  if (s.peers.isEmpty || !s.peers.values.first.connected) exit(4);
  await wait(1600);
  phase('voice');
  int talking = 0;
  final item = s.peers.values.first;
  final sub = item.activity.listen((v) {
    if (v) talking++;
  });
  if (item.speaking) talking++;
  final seconds =
      int.tryParse(Platform.environment['VOX_MEMORY_SECONDS'] ?? '') ?? 12;
  await wait(seconds.clamp(10, 300) * 1000);
  final count = await s.peers.values.first.receivedAudioPackets();
  File('$dir/rtp').writeAsStringSync('$count');
  File(
    '$dir/meter',
  ).writeAsStringSync('native=${item.hasNativeMeter} speaking=$talking');
  await sub.cancel();
  if (!item.hasNativeMeter || talking == 0) exit(6);
  if (Platform.environment['VOX_MEMORY_BACKGROUND'] == '1') {
    Future<void> window(String state) async {
      phase(state);
      for (int i = 0; i < 100; i++) {
        if (File('$dir/$state').existsSync()) return;
        await wait(100);
      }
      exit(9);
    }

    await window('minimize');
    await wait(3500);
    phase('background');
    final minimized = await const MethodChannel(
      'voxtower/shortcuts',
    ).invokeMethod<bool>('minimized');
    File('$dir/sampling').writeAsStringSync(
      'paused=${item.samplingPaused} minimized=$minimized lifecycle=${WidgetsBinding.instance.lifecycleState}',
    );
    if (!item.samplingPaused) exit(12);
    await wait(22000);
    final received = await item.receivedAudioPackets();
    if (received - count < 300) exit(10);
    File('$dir/backgroundPackets').writeAsStringSync('${received - count}');
    await window('restore');
    await wait(2500);
    if (!item.speaking || item.samplingPaused) exit(11);
    phase('restored');
    await wait(4000);
  }
  phase('exit');
  Future<String> activeTrack() async {
    final ids = await NativeMix.channel.invokeListMethod<String>('meterTracks');
    if (ids == null || ids.length != 1) exit(13);
    return ids.single;
  }

  Future<void> checkReleased(String id) async {
    for (int i = 0; i < 30; i++) {
      final ids = await NativeMix.channel.invokeListMethod<String>(
        'meterTracks',
      );
      final registered = await NativeMix.channel.invokeMethod<bool>(
        'trackRegistered',
        id,
      );
      if (ids != null && ids.isEmpty && registered == false) return;
      await wait(50);
    }
    exit(14);
  }

  if (Platform.environment['VOX_MEMORY_REJOIN'] == '1') {
    final cycles =
        (int.tryParse(Platform.environment['VOX_MEMORY_CYCLES'] ?? '') ?? 4)
            .clamp(1, 40);
    phase('rejoining');
    for (int i = 0; i < cycles; i++) {
      final old = await activeTrack();
      node.command('voice', channel: '');
      for (int j = 0; j < 40 && s.peers.isNotEmpty; j++) {
        await wait(100);
      }
      if (s.peers.isNotEmpty) exit(7);
      await checkReleased(old);
      File('$dir/released').writeAsStringSync('${i + 1}');
      node.command('voice', channel: node.voices.first);
      for (
        int j = 0;
        j < 70 && (s.peers.isEmpty || !s.peers.values.first.speaking);
        j++
      ) {
        await wait(100);
      }
      if (s.peers.isEmpty ||
          !s.peers.values.first.hasNativeMeter ||
          !s.peers.values.first.speaking) {
        exit(8);
      }
    }
    File('$dir/rejoined').writeAsStringSync('$cycles');
  }
  final last = await activeTrack();
  s.leave();
  await checkReleased(last);
  await wait(1800);
  phase('returned');
  await wait(Platform.environment['VOX_MEMORY_REJOIN'] == '1' ? 16000 : 3100);
  exit(count > 10 ? 0 : 5);
}

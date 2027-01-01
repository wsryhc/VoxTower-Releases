import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/native_mix.dart';
import 'package:voxtower/output_route.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('compact picker explains both microphones and the speaker risk', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 680);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final route = OutputRoute(windows: false)..initializedMode = 'auto';
    String mode = 'auto';
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, set) =>
                AndroidRoutePicker(route, mode, (v) => set(() => mode = v)),
          ),
        ),
      ),
    );
    expect(find.textContaining('不支持耳机麦克风'), findsOneWidget);
    await t.tap(find.text('自动 · 蓝牙优先媒体模式'));
    await t.pumpAndSettle();
    expect(find.textContaining('不支持蓝牙耳机麦克风'), findsOneWidget);
    expect(find.textContaining('其他应用可能短暂外放'), findsOneWidget);
    await t.tap(find.textContaining('通话模式 · 支持'));
    await t.pumpAndSettle();
    expect(mode, 'call');
    expect(find.textContaining('完全退出'), findsOneWidget);
    expect(find.textContaining('进出语音前暂停'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  group('direct Android communication device', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final events = <String>[];
    late OutputRoute route;
    late Future<bool> Function() ready;
    setUp(() {
      route = OutputRoute(windows: false)
        ..directCall = true
        ..system = 'bluetooth';
      events.clear();
      ready = () async => true;
      messenger.setMockMethodCallHandler(NativeMix.channel, (call) async {
        events.add('${call.method}:${call.arguments ?? ""}');
        if (call.method == 'callDevices') {
          return {'bluetooth': '蓝牙耳机', 'earpiece': '听筒'};
        }
        if (call.method == 'callSelect') return ready();
        return null;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(NativeMix.channel, null));
    test(
      'no switch on text login, no churn on channel change, one release',
      () async {
        await route.prepare();
        expect(events, ['callDevices:']);
        expect(await route.enterVoice(), isTrue);
        expect(await route.enterVoice(), isTrue);
        await route.select('earpiece');
        await route.exitVoice();
        await route.exitVoice();
        expect(events, [
          'callDevices:',
          'callSelect:bluetooth',
          'callSelect:earpiece',
          'callRelease:',
        ]);
        expect(await route.enterVoice(), isTrue);
        expect(events.last, 'callSelect:earpiece');
      },
    );
    test('failed Bluetooth selection does not request speakerphone', () async {
      ready = () async => false;
      await expectLater(route.enterVoice(), throwsStateError);
      expect(events, ['callSelect:bluetooth', 'callRelease:']);
      expect(route.warning, isNotNull);
    });
    test('a late confirmation cannot reopen playback after exit', () async {
      final response = Completer<bool>();
      ready = () => response.future;
      final opening = route.enterVoice();
      await route.exitVoice();
      response.complete(true);
      expect(await opening, isFalse);
      expect(events.last, 'callRelease:');
    });
  });
  test(
    'Bluetooth media mode initializes before WebRTC and skips output switching',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const rtc = MethodChannel('FlutterWebRTC.Method');
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(NativeMix.channel, (call) async {
        calls.add(call);
        return 'media';
      });
      messenger.setMockMethodCallHandler(rtc, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(NativeMix.channel, null);
        messenger.setMockMethodCallHandler(rtc, null);
      });
      final route = OutputRoute(windows: false)..choice = 'speakerphone';
      await route.initializeAndroid('auto');
      await route.prepare();
      await route.initializeAndroid('call');
      expect(route.mediaRoute, isTrue);
      expect(route.initializedMode, 'auto');
      expect(calls.map((c) => c.method), ['mediaRoute', 'initialize']);
      expect(calls.first.arguments, 'auto');
      final config =
          calls.last.arguments['options']['androidAudioConfiguration'];
      expect(config['androidAudioAttributesUsageType'], 'media');
      expect(config['androidAudioMode'], 'normal');
      expect(config['manageAudioFocus'], isFalse);
    },
  );
}

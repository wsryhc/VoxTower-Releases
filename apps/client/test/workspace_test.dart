import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/media.dart';
import 'package:voxtower/native_mix.dart';
import 'package:voxtower/desktop_playback.dart';
import 'package:voxtower/voice_store.dart';
import 'package:voxtower/main.dart' show live;
import 'package:voxtower/output_route.dart';
import 'package:voxtower/room.dart';

class DemoStation extends Station {
  DemoStation() : super('', '');
  @override
  String get summary => '大厅';
}

class DemoRoom extends Session {
  DemoRoom()
    : super(Uri.parse('https://voice.invalid'), '本机', station: DemoStation()) {
    phase = Phase.active;
    station!
      ..online = true
      ..text = '综合'
      ..texts = ['综合', '组队']
      ..voice = '大厅'
      ..voices = ['大厅', '游戏']
      ..members = [
        {
          'admin': false,
          'voice': '大厅',
          'name': '本机',
          'quiet': false,
          'seat': 'self',
        },
      ];
    history.add(ChatLine(author: '伙伴', text: '测试消息', file: null, expires: 0));
  }
  @override
  bool get listenOnly => false;
  @override
  bool get canSpeak => true;
  @override
  Future<void> connect(bool useMic, {Map<String, dynamic>? audio}) async {}
  @override
  void toggleMic() {
    muted = !muted;
    onChanged?.call();
  }
}

void main() {
  testWidgets(
    'both station self rows use restored audio and change color together',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1180, 780);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final messenger = t.binding.defaultBinaryMessenger;
      const rtc = MethodChannel('FlutterWebRTC.Method');
      messenger.setMockMethodCallHandler(rtc, (c) async => null);
      final changes = <Object?>[];
      final receivers = <Object?>[];
      messenger.setMockMethodCallHandler(NativeMix.channel, (c) async {
        if (c.method == 'mix') changes.add(c.arguments);
        if (c.method == 'receiverGain') receivers.add(c.arguments);
        if (c.method == 'levels') return [.08, .01];
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(rtc, null);
        messenger.setMockMethodCallHandler(NativeMix.channel, null);
      });
      final s = DemoRoom();
      final store = VoiceStore();
      store.options
        ..gain = 175
        ..volume = 60
        ..gate = true;
      await t.pumpWidget(
        MaterialApp(
          home: RoomScreen(
            session: s,
            output: OutputRoute(windows: false),
            microphone: true,
            voiceStore: store,
          ),
        ),
      );
      await t.pumpAndSettle();
      if (Platform.isWindows) {
        // Windows render preprocessing is meter-only. The saved 60% master
        // must reach a newly arrived receiver, even at 100% member volume.
        expect(changes.first, [175, 100]);
        await desktopPlayback.bind('guest', 1);
        desktopPlayback.remove('guest');
        expect(receivers.last, ['guest', .6]);
      } else {
        expect(changes.first, [175, 60]);
      }
      final rows = find.text('本机（我）');
      expect(rows, findsNWidgets(2));
      s.toggleMic();
      await t.pump();
      await t.pump(const Duration(milliseconds: 180));
      await t.pump();
      expect(
        t.widgetList<Text>(rows).every((w) => w.style?.color == live),
        isTrue,
      );
      s.toggleMic();
      await t.pump();
      expect(
        t.widgetList<Text>(rows).any((w) => w.style?.color == live),
        isFalse,
      );
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
    },
  );
  testWidgets('local activity shares level reads and stops on mute', (t) async {
    final mix = NativeMix()..available = true;
    int calls = 0;
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(NativeMix.channel, (c) async {
      if (c.method != 'levels') throw StateError(c.method);
      calls++;
      return [.2, .1];
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(NativeMix.channel, null),
    );
    mix.monitor(true);
    await t.pump(const Duration(milliseconds: 1));
    expect(await mix.readLevels(), [
      .2,
      .1,
    ], reason: 'initial sample must be drained and cached');
    expect(calls, 1);
    expect(mix.speaking.value, isFalse);
    await t.pump(const Duration(milliseconds: 170));
    expect(calls, 2);
    expect(await mix.readLevels(), [.2, .1]);
    expect(calls, 2);
    expect(mix.speaking.value, isTrue);
    mix.monitor(false);
    expect(mix.speaking.value, isFalse);
    await t.pump(const Duration(seconds: 1));
    expect(calls, 2);
    mix.disposeMeter();
  });
  testWidgets(
    'Windows minimization keeps PTT and restores peer meters',
    (t) async {
      final s = DemoRoom()..setPushMode(true);
      final p = PeerLink('伙伴', (_, _) {}, (_) {}, () {});
      s.peers['p'] = p;
      const channel = MethodChannel('voxtower/shortcuts');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'minimized' ? false : 0,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> desktop(String name, Object value) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(name, value)),
          (_) {},
        );
        await t.pump();
      }

      await t.pumpWidget(
        MaterialApp(
          home: RoomScreen(
            session: s,
            output: OutputRoute(windows: false),
            microphone: true,
          ),
        ),
      );
      await t.pumpAndSettle();
      await desktop('minimized', true);
      expect(p.samplingPaused, isTrue);
      await desktop('key', 0);
      expect(s.muted, isFalse);
      await desktop('key', 3);
      expect(s.muted, isTrue);
      await desktop('minimized', false);
      expect(p.samplingPaused, isFalse);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  for (final width in [320, 1180]) {
    testWidgets('chat workspace $width and push to talk release', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width.toDouble(), 700);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final s = DemoRoom();
      await t.pumpWidget(
        MaterialApp(
          home: RoomScreen(
            session: s,
            output: OutputRoute(windows: false),
            microphone: true,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('测试消息'), findsOneWidget);
      await t.tap(find.byTooltip('音效板 · 应用声音'));
      await t.pumpAndSettle();
      expect(find.text('导入 WAV'), findsOneWidget);
      expect(s.muted, isTrue);
      await t.tap(find.text('完成'));
      await t.pumpAndSettle();
      expect(find.text('文字频道'), width > 900 ? findsOneWidget : findsNothing);
      await t.tap(find.byIcon(Icons.touch_app_rounded));
      await t.pump();
      expect(s.pushMode, true);
      final finger = await t.startGesture(t.getCenter(find.text('按住说话')));
      await t.pump();
      expect(s.muted, false);
      await finger.cancel();
      await t.pump();
      expect(s.muted, true);
      await t.sendKeyDownEvent(LogicalKeyboardKey.f8);
      await t.pump();
      expect(s.muted, false);
      await t.sendKeyUpEvent(LogicalKeyboardKey.f8);
      await t.pump();
      expect(s.muted, true);
      await t.tap(find.byTooltip('设置'));
      await t.pumpAndSettle();
      expect(find.textContaining('语音感应门限'), findsOneWidget);
      await t.tap(find.text('输出'));
      await t.pumpAndSettle();
      expect(find.text('关闭扬声器'), findsOneWidget);
      await t.tap(find.text('插件'));
      await t.pumpAndSettle();
      expect(find.text('从文件安装'), findsOneWidget);
      await t.tap(find.byIcon(Icons.close).last);
      await t.pumpAndSettle();
      s.activity.peer('new', '小明', incoming: true);
      s.onChanged?.call();
      await t.pumpAndSettle();
      await t.tap(find.text('进出记录'));
      await t.pumpAndSettle();
      expect(find.text('小明 加入了临时房'), findsWidgets);
      await t.tap(find.text('完成'));
      await t.pumpAndSettle();
      if (width < 900) {
        await t.tap(find.byTooltip('在线成员'));
        await t.pumpAndSettle();
        final scaffold = t.state<ScaffoldState>(find.byType(Scaffold).last);
        expect(scaffold.isEndDrawerOpen, isTrue);
        expect(find.textContaining('在线成员'), findsOneWidget);
        scaffold.closeEndDrawer();
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('频道'));
        await t.pumpAndSettle();
        expect(find.text('文字频道'), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
    });
  }
}

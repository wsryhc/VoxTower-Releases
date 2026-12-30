import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:voxtower/invitation.dart';
import 'package:voxtower/main.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/voice_profile.dart';
import 'package:voxtower/native_mix.dart';
import 'package:voxtower/output_route.dart';
import 'package:voxtower/public_node.dart';

// Use a first-launch profile, independent of the developer's filesystem.
class _EmptyProfile extends PathProviderPlatform {
  @override
  Future<String?> getApplicationSupportPath() async => null;
}

void main() {
  test('station origin accepts bare domains and rejects external HTTP', () {
    expect(stationSite('voice.example').origin, 'https://voice.example');
    expect(stationSite('http://127.0.0.1:18564').port, 18564);
    for (final bad in [
      'http://voice.example',
      'https://pass@voice.example',
      'https://voice.example/#invite=bad',
    ]) {
      expect(() => stationSite(bad), throwsFormatException);
    }
    final s = Session(
      Uri.parse('https://voice.example'),
      'a',
      station: Station('test', ''),
    );
    expect(s.host, isFalse);
    expect(s.canSpeak, isFalse);
    s.dispose();
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('station login and address isolation on $platform', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        tester.view.physicalSize = Size(
          platform == TargetPlatform.android ? 360 : 1120,
          780,
        );
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(const VoxTower());
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('常驻服务器'));
        await tester.tap(find.text('常驻服务器'));
        await tester.pumpAndSettle();
        expect(find.text('连接服务器'), findsOneWidget);
        expect(find.text('私人开房密钥'), findsNothing);
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(1), 'voice.example');
        for (final i in [2, 3]) {
          expect(tester.widget<TextField>(fields.at(i)).obscureText, isTrue);
          await tester.enterText(fields.at(i), 'test-only');
        }
        await tester.enterText(fields.at(1), 'different.example');
        for (final i in [2, 3]) {
          expect(
            tester.widget<TextField>(fields.at(i)).controller!.text,
            isEmpty,
          );
        }
        await tester.ensureVisible(find.text('返回临时房'));
        await tester.tap(find.text('返回临时房'));
        await tester.pumpAndSettle();
        expect(
          find.text(platform == TargetPlatform.android ? '申请加入' : '临时开房').last,
          findsOneWidget,
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
  test('Windows output matches by endpoint ID, never list position', () {
    expect(OutputRoute.matchDefault(['HDMI', 'usb'], 'USB'), 'usb');
    expect(OutputRoute.matchDefault(['HDMI', 'usb'], 'gone'), '');
  });
  test('web handoff only supports HTTPS and desktop loopback invitations', () {
    final code = 'a' * 32;
    for (final site in [
      'https://voice.example',
      'http://127.0.0.1:8787',
      'http://localhost:8788',
    ]) {
      expect(Invitation.parse('$site/#invite=$code').browserSafe, isTrue);
    }
    for (final site in [
      'http://voice.example',
      'http://127.0.0.1.other',
      'http://192.168.1.22',
    ]) {
      expect(Invitation.parse('$site/#invite=$code').browserSafe, isFalse);
    }
    expect(
      Invitation.parse(
        'https://10.0.0.1:8788/#invite=$code&pin=${'b' * 43}',
      ).browserSafe,
      isFalse,
    );
  });
  test(
    'public sites require HTTPS and STUN configuration never enables a relay',
    () {
      expect(
        publicSite('https://voice.example/').origin,
        'https://voice.example',
      );
      for (final bad in [
        'http://voice.example',
        'https://127.0.0.1',
        'https://192.168.1.1',
        'https://user@voice.example',
        'https://voice.example/room',
      ]) {
        expect(() => publicSite(bad), throwsFormatException);
      }
      expect(validStun('stun:voice.example:3478'), isTrue);
      expect(validStun('turn:voice.example:3478'), isFalse);
    },
  );
  testWidgets('public hosting separates the credential from the invitation', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.pumpWidget(const VoxTower());
      await tester.pumpAndSettle();
      await tester.tap(find.text('临时开房'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('公网开房'));
      await tester.pumpAndSettle();
      expect(find.text('创建公网房间'), findsOneWidget);
      expect(find.text('检测公网连接'), findsOneWidget);
      final fields = find.byType(TextField);
      expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
      await tester.enterText(fields.at(1), 'https://voice.example');
      await tester.enterText(fields.last, 'sample-credential');
      await tester.enterText(fields.at(1), 'https://other.example');
      expect(tester.widget<TextField>(fields.last).controller!.text, isEmpty);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  test(
    'LAN invites pin a private TLS endpoint and keep the fragment private',
    () {
      final invite = Invitation(
        Uri.parse('https://192.168.3.7:8788'),
        'X' * 32,
        pin: 'A' * 43,
      );
      final parsed = Invitation.parse(invite.toString());
      expect(parsed.pin, invite.pin);
      expect(parsed.key, invite.key);
      expect(
        signalUri(parsed.site).toString(),
        'wss://192.168.3.7:8788/v1/events',
      );
      for (final host in [
        '127.0.0.1',
        '0.0.0.0',
        '192.168.300.6',
        '172.32.0.1',
        'voice.example.com',
        '198.18.0.1',
      ]) {
        expect(
          () => Invitation.parse('$invite'.replaceFirst('192.168.3.7', host)),
          throwsFormatException,
        );
      }
      expect(
        () => Invitation.parse('$invite'.replaceFirst('https', 'http')),
        throwsFormatException,
      );
      expect(() => Invitation.parse('${invite}A'), throwsFormatException);
      expect(Invitation.privateIPv4('172.31.0.1'), isTrue);
      expect(Invitation.privateIPv4('10.5.4.3'), isTrue);
    },
  );
  testWidgets('mic gain is independent of playback and can reset when muted', (
    tester,
  ) async {
    final mix = NativeMix()..available = true;
    final calls = <List>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      NativeMix.channel,
      (call) async {
        if (call.method == 'levels') return [.1, .3];
        calls.add(call.arguments as List);
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 232,
            child: MixPanel(mix, muted: true, listenOnly: false),
          ),
        ),
      ),
    );
    expect(find.text('已静音'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2));
    tester.widget<Slider>(find.byType(Slider).first).onChanged!(400);
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls.last, [400, 100]);
    await tester.tap(find.text('400% · 复位'));
    await tester.pump();
    expect(calls.last, [100, 100]);
    await tester.pumpWidget(const SizedBox());
  });
  test('Windows microphone remains selected across profile changes', () {
    for (final p in VoiceProfile.values) {
      expect(p.windowsInput('usb')['optional'], [
        {'sourceId': 'usb'},
      ]);
      expect(p.windowsInput('usb').containsKey('deviceId'), isFalse);
      expect(p.windowsInput(''), p.constraints());
    }
  });
  test('invite fragment is never sent in the signalling URL', () {
    const link =
        'https://voice.example:9000/#invite=ABCD0123456789__abcd0123456789--';
    final invite = Invitation.parse(' $link ');
    expect(invite.toString(), link);
    expect(
      signalUri(invite.site).toString(),
      'wss://voice.example:9000/v1/events',
    );
    expect(
      signalUri(Invitation.parseSite('http://127.0.0.1:8787')).scheme,
      'ws',
    );
    for (final invalid in [
      'file:///voice',
      'https://alice@example.org',
      'https://example.org/?token=abc',
      'https://example.org/extra',
    ]) {
      expect(() => Invitation.parseSite(invalid), throwsFormatException);
    }
    expect(
      () => Invitation.parse('https://voice.example/#invite=short'),
      throwsFormatException,
    );
  });
  test('only Windows native can host', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      expect(canHost, !kIsWeb && platform == TargetPlatform.windows);
    }
  });
  test('closing a session clears state and is idempotent', () {
    final s = Session(Uri.parse('http://localhost:8787'), 'a');
    s.history.add(
      ChatLine(author: 'a', text: 'sample', file: null, expires: 0),
    );
    s.pending['member'] = 'guest';
    s.leave('done');
    s.leave();
    expect(s.reason, 'done');
    expect(s.pending, isEmpty);
    expect(s.history, isEmpty);
    expect(s.ended, isTrue);
    s.dispose();
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('GitHub updates without a server on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final provider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _EmptyProfile();
      addTearDown(() => PathProviderPlatform.instance = provider);
      tester.view.physicalSize = Size(
        platform == TargetPlatform.android ? 320 : 1120,
        650,
      );
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const VoxTower());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('启动设置与检查更新'));
      await tester.pumpAndSettle();
      expect(find.text('更新源'), findsOneWidget);
      await tester.ensureVisible(find.text('GitHub 官方源'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GitHub 官方源'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GH-Proxy 镜像').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('第三方 gh-proxy.org'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.text('启动 VoxTower 时自动检查更新'), findsOneWidget);
      expect(find.text('自动下载新版'), findsNothing);
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, '自动连接上次服务器'),
            )
            .value,
        isFalse,
      );
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(find.text('还没有连接服务器'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  }
  testWidgets('mobile is join only, invalid link stays in lobby', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const VoxTower());
    expect(find.text('临时开房'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('加入临时房').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '小满');
    final submit = find.text('申请加入');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('请粘贴房主复制'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).last,
      'http://127.0.0.1:8787/#invite=${'a' * 32}',
    );
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.textContaining('请让房主开启'), findsOneWidget);
  });
  testWidgets('desktop exposes join and create modes', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.pumpWidget(const VoxTower());
      expect(find.text('还没有连接服务器'), findsOneWidget);
      await tester.tap(find.text('临时开房'));
      await tester.pumpAndSettle();
      expect(find.text('创建临时房间'), findsOneWidget);
      expect(find.text('局域网开房'), findsOneWidget);
      expect(find.text('声音模式'), findsOneWidget);
      expect(find.text('输入设备'), findsOneWidget);
      expect(find.text('输出设备'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('声音模式'));
      await tester.tap(find.text('环境降噪').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('耳机原声').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('请佩戴耳机'), findsOneWidget);
      await tester.ensureVisible(find.text('加入临时房').last);
      await tester.tap(find.text('加入临时房').last);
      await tester.pumpAndSettle();
      expect(find.text('申请加入'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

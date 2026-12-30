import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/invite_panel.dart';
import 'package:voxtower/invitation.dart';
import 'package:voxtower/main.dart';
import 'package:voxtower/session.dart';

final sample = Invitation(
  Uri.parse("https://192.168.1.17:8788"),
  'A' * 32,
  pin: 'b' * 43,
);

class Host extends Session {
  Host()
    : super(
        Uri.parse('http://127.0.0.1:8788'),
        '本机',
        lanSite: sample.site,
        pin: sample.pin,
      ) {
    invitation = sample.toString();
  }
  int left = 90;
  @override
  int get inviteSeconds => left;
}

void main() {
  testWidgets('LAN QR hides expired invites and disables both copy actions', (
    tester,
  ) async {
    final host = Host()
      ..localInvitation = 'http://127.0.0.1:8788/#invite=${'A' * 32}';
    addTearDown(host.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SizedBox(width: 224, child: InvitePanel(host))),
      ),
    );
    await tester.tap(find.text('扫码邀请'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<InviteCode>(find.byType(InviteCode)).value,
      sample.toString(),
    );
    if (const bool.fromEnvironment('EXPORT_QR')) {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find
            .ancestor(
              of: find.byType(InviteCode),
              matching: find.byType(RepaintBoundary),
            )
            .first,
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          '../../.tools/test-qr16.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    }
    host.left = 0;
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(InviteCode), findsNothing);
    expect(find.textContaining('已过期'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.bySubtype<FilledButton>().first)
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '复制本机网页邀请'))
          .onPressed,
      isNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Android scan only fills the invitation after validation', (
    tester,
  ) async {
    const channel = MethodChannel('voxtower/audio');
    var data = 'https://untrusted.invalid/';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'scanInvite' ? data : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(const VoxTower());
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入临时房').last);
    await tester.pumpAndSettle();
    final scan = find.text('扫码加入');
    await tester.ensureVisible(scan);
    await tester.tap(scan);
    await tester.pumpAndSettle();
    expect(find.textContaining('不是有效的'), findsOneWidget);
    data = sample.toString();
    await tester.tap(scan);
    await tester.pumpAndSettle();
    expect(find.text('查看房间预览'), findsOneWidget);
    expect(find.text('申请加入'), findsOneWidget);
    expect(find.text(sample.toString()), findsOneWidget);
  });
  test(
    'unexpected drop resumes once and never submits the invitation again',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final uri = Uri.parse('http://127.0.0.1:${server.port}');
      final invite = Invitation(uri, 'z' * 32);
      final messages = <Map>[];
      final done = Completer<void>();
      server.transform(WebSocketTransformer()).listen((ws) {
        ws.listen((raw) {
          final msg = jsonDecode(raw) as Map;
          messages.add(msg);
          switch (msg['type']) {
            case 'preview':
              ws.add(
                jsonEncode({
                  'type': 'preview',
                  'occupied': 1,
                  'capacity': messages.length == 1 ? 4 : 5,
                  'name': 'Owner',
                  'remaining': 480000,
                }),
              );
            case 'join':
              ws.add(
                jsonEncode({
                  'type': 'joined',
                  'capacity': 5,
                  'resume': 'x' * 32,
                }),
              );
              ws.close(4001, 'network test');
            case 'resume':
              ws.add(
                jsonEncode({
                  'type': 'resumed',
                  'capacity': 5,
                  'resume': 'y' * 32,
                }),
              );
            case 'leave':
              done.complete();
              ws.close();
          }
        });
      });
      expect(await previewInvitation(invite), contains('1 / 4'));
      expect(await previewInvitation(invite), contains('1 / 5'));
      final session = Session(uri, 'Tester', guestKey: invite.key);
      addTearDown(session.dispose);
      var lost = false;
      session.onChanged = () {
        if (session.recovering) lost = true;
        if (!session.ended && lost && !session.recovering) session.leave();
      };
      await session.connect(false);
      await done.future.timeout(const Duration(seconds: 6));
      expect(messages.map((m) => m['type']), [
        'preview',
        'preview',
        'join',
        'resume',
        'leave',
      ]);
      expect(session.roomCapacity, 5);
      expect(messages[3], {'type': 'resume', 'resume': 'x' * 32});
      expect(session.muted, isTrue);
    },
  );
}

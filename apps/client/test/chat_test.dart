import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/media.dart';
import 'package:voxtower/output_route.dart';
import 'package:voxtower/photo.dart';
import 'package:voxtower/room.dart';
import 'package:voxtower/session.dart';

class DirectRoom extends Session {
  DirectRoom()
    : super(Uri.parse('https://voice.example'), '小橙', guestKey: 'A' * 32) {
    phase = Phase.active;
    chat.self = 'me';
    peers['p'] = PeerLink('伙伴', (_, _) {}, (_) {}, () {});
  }
  @override
  bool get writable => true;
  @override
  Future<void> connect(bool useMic, {Map<String, dynamic>? audio}) async {}
}

void main() {
  test('only the sending data channel may mutate a direct message', () {
    final s = DirectRoom();
    addTearDown(s.dispose);
    final c = s.chat..background = true;
    s.peers['b'] = PeerLink('另一人', (_, _) {}, (_) {}, () {});
    void packet(String id, List<String> items) => c.receive(
      id,
      s.peers[id]!,
      Uint8List.fromList([3, ...utf8.encode(jsonEncode(items))]),
    );
    packet('p', ['send', '1', '@小橙 在吗', '']);
    packet('b', ['edit', '1', '假冒', '']);
    packet('b', ['recall', '1', '', '']);
    expect(c.badge(''), '@ 1');
    expect(s.history.single.text, '@小橙 在吗');
    packet('p', ['send', '1', '重复', '']);
    expect(s.history.length, 1);
    packet('b', ['send', '2', '回复', 'p/1']);
    packet('p', ['edit', '1', '集合', '']);
    expect(c.find(s.history.last.reply)?.text, '集合');
    expect(c.badge(''), '2');
    c.markRead(locate: true);
    expect(c.focus, 'p/1');
    packet('p', ['recall', '1', '', '']);
    expect(c.find('p/1')?.removed, true);
    packet('p', ['edit', '1', '恢复', '']);
    expect(c.find('p/1')?.text, '消息已撤回');
    c.toggleMute();
    packet('p', ['send', '3', '@小橙 新内容', '']);
    expect(c.unread, 0);
    c.filter('新内容');
    expect(c.visible.single.id, 'p/3');
  });
  test('JPEG and PNG metadata removed with compressed content left intact', () {
    final gps = utf8.encode('GPS 31.8');
    final body = [255, 218, 0, 2, 1, 255, 0, 7, 255, 208, 9, 255, 217];
    final jpg = Uint8List.fromList([
      255,
      216,
      255,
      225,
      0,
      gps.length + 2,
      ...gps,
      ...body,
      ...gps,
    ]);
    expect(cleanPhoto('相机.JPG', jpg), [255, 216, ...body]);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
    );
    final tagged = Uint8List.fromList([
      ...png.take(33),
      0,
      0,
      0,
      gps.length,
      ...ascii.encode('eXIf'),
      ...gps,
      0,
      0,
      0,
      0,
      ...png.skip(33),
    ]);
    expect(cleanPhoto('截图.png', tagged), png);
    expect(cleanPhoto('原文件.bin', jpg), same(jpg));
    expect(() => cleanPhoto('损坏.jpg', tagged), throwsFormatException);
  });
  test('draft, search and reply do not retain removed content', () {
    final s = DirectRoom();
    addTearDown(s.dispose);
    final line = ChatLine(id: 'me/1', owner: 'me', text: '原文', author: '我');
    s.chat.add(line);
    expect(s.chat.choose(line, '编辑', '草稿'), '原文');
    expect(s.chat.cancel('修改后'), '草稿');
    s.chat.choose(line, '回复', '');
    s.chat.update(
      ChatLine(
        id: 'me/1',
        owner: 'me',
        text: '消息已撤回',
        author: '我',
        removed: true,
      ),
    );
    expect(s.chat.summary, isNot(contains('原文')));
    expect(s.chat.submit('仍在输入'), '仍在输入');
  });
  for (final width in [320.0, 1120.0]) {
    testWidgets('native chat actions, mention and search $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 760);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = DirectRoom();
      s.chat.add(
        ChatLine(
          author: '伙伴',
          owner: 'p',
          id: 'p/1',
          sent: 1700000000,
          edited: true,
          text: '八点集合',
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          home: RoomScreen(
            session: s,
            output: OutputRoute(windows: false),
            microphone: false,
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('消息操作'));
      await t.pumpAndSettle();
      await t.tap(find.text('回复'));
      await t.pumpAndSettle();
      expect(s.chat.replyTo, 'p/1');
      await t.tap(find.byTooltip('取消回复或编辑'));
      await t.pumpAndSettle();
      expect(s.chat.replyTo, null);
      await t.tap(find.byTooltip('提及成员'));
      await t.pumpAndSettle();
      await t.tap(find.text('伙伴').last);
      await t.pumpAndSettle();
      expect(find.text('@伙伴 '), findsOneWidget);
      await t.tap(find.byTooltip('聊天工具'));
      await t.pumpAndSettle();
      await t.tap(find.text('搜索消息'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), '八点');
      await t.tap(find.text('查找'));
      await t.pumpAndSettle();
      await t.tap(find.text('定位'));
      await t.pumpAndSettle();
      expect(s.chat.focus, 'p/1');
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}

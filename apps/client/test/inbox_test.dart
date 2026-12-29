import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/output_route.dart';
import 'package:voxtower/room.dart';
import 'package:voxtower/session.dart';

Session device({
  String nick = '昵称',
  String site = 'https://chat.example',
  String? saved,
}) {
  final station = Station('secret', '')
    ..chatTools = true
    ..online = true
    ..texts = ['综合', '组队']
    ..text = '综合';
  final session = Session(Uri.parse(site), nick, station: station);
  session.chat.self = 'self';
  if (saved != null) session.chat.inbox.restore(saved);
  session.chat.prune(station.texts);
  return session;
}

ChatLine line(int id, {String? text, bool removed = false}) => ChatLine(
  id: 'm$id',
  owner: 'other',
  author: '对方',
  text: text ?? '私聊内容',
  removed: removed,
);
void history(Session s, List<ChatLine> items) {
  s.history.clear();
  for (final m in items) {
    s.chat.add(m, live: false);
  }
  s.chat.entered();
}

class PreviewRoom extends Session {
  PreviewRoom()
    : super(Uri.parse('https://voice.example'), '甲', guestKey: 'a' * 32) {
    phase = Phase.active;
  }
  @override
  Future<void> connect(bool useMic, {Map<String, dynamic>? audio}) async {}
}

void main() {
  test(
    'registered inbox replaces cached IDs and respects local alert filters',
    () {
      final s = device();
      s.station!
        ..registered = true
        ..readTools = true;
      final box = s.chat.inbox;
      s.chat.activity('组队', 'stale', false);
      box.setMode('组队', AlertMode.mentions);
      final snapshot = {
        'latest': 'm3',
        'items': [
          {'id': 'm2', 'mention': false},
          {'id': 'm3', 'mention': true},
        ],
        'gap': true,
      };
      box.remoteIndex({'组队': snapshot});
      expect(box.count('组队'), 1);
      expect(box.gapIn('组队'), isTrue);
      expect(box.note, contains('账号同步'));
      s.station!.locked.add('text:组队');
      box.remoteIndex({'组队': snapshot});
      expect(box.count('组队'), 0);
      expect(box.gapIn('组队'), isFalse);
      expect(box.mode('组队'), AlertMode.mentions);
      s.station!.locked.clear();
      box.remoteIndex({'组队': snapshot});
      box.remoteIndex({
        '组队': {'latest': 'm3', 'items': []},
      });
      expect(box.total, 0);
    },
  );
  test('guest ignores account index and retains device-local behavior', () {
    final s = device();
    s.station!.readTools = true;
    s.chat.inbox.remoteIndex({
      '组队': {
        'latest': 'm2',
        'items': [
          {'id': 'm2'},
        ],
      },
    });
    expect(s.chat.inbox.total, 0);
    expect(s.chat.inbox.synced, isFalse);
  });
  test(
    'older authenticated replies highlight without granting edit rights',
    () {
      final s = device();
      s.station!
        ..registered = true
        ..readTools = true;
      final original = ChatLine(
        author: s.name,
        text: 'before',
        owner: 'prior-session',
        registered: true,
        id: 'first',
      );
      s.history.add(original);
      expect(s.chat.mine(original), isFalse);
      expect(
        s.chat.highlighted(
          ChatLine(
            author: 'two',
            text: 'reply',
            owner: 'another',
            reply: 'first',
          ),
        ),
        isTrue,
      );
    },
  );
  test(
    'first visit is quiet, next login merges offline and live unread in order',
    () {
      final s = device();
      history(s, [line(1)]);
      expect(s.chat.unread, 0);
      final key = s.chat.inbox.storageKey;
      expect(
        device(site: 'https://other.example').chat.inbox.storageKey,
        isNot(key),
      );
      expect(device(nick: '乙').chat.inbox.storageKey, isNot(key));
      s.chat.background = true;
      s.chat.add(line(2));
      final data = s.chat.inbox.encode();
      for (final text in ['secret', '昵称', '综合', '私聊内容', 'chat.example']) {
        expect(data, isNot(contains(text)));
      }
      final n = device(saved: data);
      history(n, [
        line(1),
        line(2),
        line(3, removed: true),
        line(4, text: '@昵称 请回复'),
      ]);
      expect(n.chat.badge('综合'), '@ 2');
      n.chat.markRead(locate: true);
      expect(n.chat.focus, 'm2');
      final a = device(saved: n.chat.inbox.encode());
      history(a, [line(2), line(3, removed: true), line(4)]);
      expect(a.chat.unread, 0);
    },
  );
  test('retention gap and per channel rules survive reload', () {
    final s = device();
    history(s, [line(1)]);
    final c = s.chat;
    c.inbox.setMode('综合', AlertMode.mentions);
    c.inbox.setMode('组队', AlertMode.off);
    final n = device(saved: c.inbox.encode());
    history(n, [
      for (int i = 10; i < 109; i++) line(i),
      line(109, text: '@昵称 好'),
    ]);
    expect(n.chat.unread, 1);
    expect(n.chat.inbox.gap, true);
    expect(n.chat.inbox.mode('组队'), AlertMode.off);
    n.chat.activity('组队', 'id', true);
    expect(n.chat.others, 0);
    n.chat.inbox.readAll();
    expect(n.chat.unread, 0);
    expect(n.chat.inbox.gap, false);
    n.chat.prune(['综合']);
    expect(n.chat.inbox.mode('组队'), AlertMode.all);
  });
  test(
    'an empty visited channel catches the first post and retractions remove mentions',
    () {
      final s = device();
      history(s, []);
      final next = device(saved: s.chat.inbox.encode());
      history(next, [line(1, text: '@昵称 看到吗')]);
      expect(next.chat.unread, 1);
      next.chat.update(line(1, removed: true));
      expect(next.chat.unread, 0);
      next.chat.activity('组队', 'm4', true);
      next.chat.activity('组队', 'm4', true);
      expect(next.chat.others, 1);
      next.chat.inbox.readAll();
      next.station!.text = '组队';
      history(next, [line(4), line(5)]);
      expect(next.chat.unread, 1);
    },
  );
  for (final width in [320.0, 1120.0]) {
    testWidgets('reminder panel at $width', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 680);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = PreviewRoom();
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
      await t.tap(find.byTooltip('聊天工具'));
      await t.pumpAndSettle();
      await t.tap(find.text('未读与提醒'));
      await t.pumpAndSettle();
      await t.tap(find.text('仅提及和回复'));
      await t.pumpAndSettle();
      expect(s.chat.inbox.mode(''), AlertMode.mentions);
      await t.tap(find.text('完成'));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}

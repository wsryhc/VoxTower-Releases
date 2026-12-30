import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/station_widgets.dart';

class _Server extends Station {
  _Server() : super('', '') {
    online = admin = accessTools = true;
    texts = ['综合', '组队'];
    voices = ['游戏'];
    categories = {'text:组队': '赛事'};
    locked = {'text:组队'};
    members = [
      {'name': 'A', 'member': 'user-session', 'admin': false},
    ];
  }
  @override
  Future<AccessEditor?> editor() async => AccessEditor(this, {
    if (managementTools)
      'overview': {
        'coordination': {
          'available': true,
          'public': true,
          'enabled': true,
          'cap': 16,
          'rooms': 2,
          'community': 1,
          'clients': 3,
          'connections': 3,
          'total': {},
        },
      },
    'groups': {
      '朋友': ['chat'],
    },
    'accounts': {'A': '朋友'},
  });
  Map<String, dynamic>? saved;
  @override
  void manage(Map<String, dynamic> data) {
    saved = data;
  }
}

void main() {
  test('management options, confirmations and content policy', () {
    final node = _Server()
      ..managementTools = true
      ..accountTools = true;
    final m = AccessEditor(node, {
      'overview': {
        'admins': ['owner'],
        'limits': {
          'lines': 100,
          'minutes': 60,
          'quota': 100,
          'uploadsOff': false,
        },
      },
    });
    expect(m.options.containsKey('unbind'), isTrue);
    m.select('unbind');
    expect(m.fields.first.sensitive, isTrue);
    expect(m.submit, throwsFormatException);
    m.fields.first.value = 'temporary-test-key';
    m.fields.last.checked = true;
    expect(m.submit()['to'], 'owner');
    m.select('archive');
    expect(m.targets.containsKey('text:综合'), isFalse);
    expect(m.targets.containsKey('text:组队'), isTrue);
    m.select('content');
    expect(m.submit, throwsFormatException);
    m.fields.last.checked = true;
    expect(m.submit()['limits']['minutes'], 60);
    node.archived = {'text:组队'};
    node.text = '组队';
    expect(node.writable, isFalse);
    m.select('restore');
    expect(m.targets.keys, ['text:组队']);
    node.managementTools = false;
    expect(m.options.containsKey('unbind'), isFalse);
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets(
      'administrator binding and overview $platform',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(
          platform == TargetPlatform.android ? 340 : 1180,
          690,
        );
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final server = _Server()
          ..managementTools = true
          ..registered = true
          ..bound = true
          ..accountTools = true;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [ChannelPanel(server, (_) => const SizedBox())],
              ),
            ),
          ),
        );
        expect(find.textContaining('已绑定管理员'), findsOneWidget);
        await t.tap(find.text('服务器管理'));
        await t.pumpAndSettle();
        expect(find.text('服务器概览'), findsOneWidget);
        await t.tap(find.text('临时协调服务'));
        await t.pumpAndSettle();
        expect(find.textContaining('同一协调站'), findsOneWidget);
        expect(find.text('保存'), findsNothing);
        await t.tap(find.text('临时房间统计'));
        await t.pumpAndSettle();
        await t.tap(find.text('允许公益开房'));
        await t.pumpAndSettle();
        expect(find.textContaining('私人开房和常驻服务器不受影响'), findsOneWidget);
        await t.enterText(find.byType(TextFormField), 'test-only');
        await t.ensureVisible(find.text('流量监控与带宽保护'));
        await t.tap(find.text('流量监控与带宽保护'));
        await t.pumpAndSettle();
        expect(find.text('常驻语音流量日报'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
        await t.tap(find.text('频道与权限'));
        await t.pumpAndSettle();
        expect(find.text('频道分类与访问'), findsOneWidget);
        await t.tap(find.text('常驻服务器设置'));
        await t.pumpAndSettle();
        expect(find.textContaining('附件占用'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }

  test('account actions are scoped and recovery requires reauthentication', () {
    final node = _Server()..accountTools = true;
    final guest = AccessEditor(node, {}, personal: true);
    expect(guest.options.keys, ['upgrade']);
    guest.fields.first.value = 'password';
    expect(guest.submit, throwsFormatException);
    guest.fields.last.value = 'password';
    expect(guest.submit()['mode'], 'upgrade');
    node.registered = true;
    final user = AccessEditor(node, {}, personal: true)..select('backup');
    expect(user.submit, throwsFormatException);
    user.fields.first.value = 'current';
    expect(user.submit(), {
      'type': 'account',
      'mode': 'backup',
      'current': 'current',
    });
    expect(user.options.containsKey('issue'), isFalse);
    final admin = AccessEditor(node, {
      'accounts': {'A': ''},
    })..select('issue');
    expect(admin.submit, throwsFormatException);
    admin.fields.single.checked = true;
    expect(admin.submit()['to'], 'A');
  });
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets(
      'guest registration and password forms $platform',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(
          platform == TargetPlatform.android ? 340 : 1180,
          690,
        );
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final s = _Server()..accountTools = true;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [ChannelPanel(s, (_) => const SizedBox())],
              ),
            ),
          ),
        );
        await t.tap(find.text('注册当前昵称'));
        await t.pumpAndSettle();
        expect(find.byType(TextFormField), findsNWidgets(2));
        for (final field in t.widgetList<TextField>(find.byType(TextField))) {
          expect(field.obscureText, isTrue);
        }
        await t.tap(find.text('关闭'));
        await t.pumpAndSettle();
        s.registered = true;
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [ChannelPanel(s, (_) => const SizedBox())],
              ),
            ),
          ),
        );
        await t.tap(find.text('我的账号'));
        await t.pumpAndSettle();
        expect(find.byType(TextFormField), findsNWidgets(3));
        expect(t.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
  test(
    'account credentials support guest bookmarks and server-specific login',
    () {
      expect(SavedLogin.unpack('old'), ('old', ''));
      expect(SavedLogin.unpack(SavedLogin.pack('s', 'p\n"个人密码')), (
        's',
        'p\n"个人密码',
      ));
    },
  );
  test('permissions, guarded actions and exact channel names', () async {
    final s = _Server();
    final e = (await s.editor())!;
    e.focus('text:组队');
    for (final f in e.fields) {
      if (f.checked != null) {
        f.checked = true;
      }
    }
    expect(e.submit()['allowed'], ['朋友']);
    e.select('ban');
    e.focus('A');
    expect(e.submit, throwsFormatException);
    e.fields.last.checked = true;
    expect(e.submit()['blockIP'], isFalse);
    expect(e.submit()['member'], 'user-session');
    e.select('assign');
    expect(e.submit()['group'], '朋友');
    s.admin = false;
    s.text = '综合';
    s.permit = {'chat', 'noFiles', 'moderate'};
    expect(s.canManageChat && s.moderator && s.writable, isTrue);
    expect(s.canAttach, isFalse);
    s.permit.add('readOnly');
    expect(s.writable, isFalse);
  });
  for (final target in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('channel access on $target', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(
        target == TargetPlatform.android ? 340 : 1180,
        710,
      );
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = _Server();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [ChannelPanel(s, (_) => const SizedBox())],
            ),
          ),
        ),
      );
      expect(find.text('赛事'), findsOneWidget);
      expect(find.text('🔒 组队'), findsOneWidget);
      await t.tap(find.text('服务器管理'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), '大厅');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(s.saved?['category'], '大厅');
      expect(s.saved?['channel'], '综合');
      expect(t.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(target));
  }
}

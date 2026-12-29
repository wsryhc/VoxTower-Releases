import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/station_widgets.dart';

class _Station extends Station {
  _Station() : super('', '') {
    online = admin = voiceTools = true;
    voices = ['大厅', '队伍'];
    members = [
      {'voice': '队伍'},
      {'voice': '队伍'},
    ];
    voiceRules['队伍'] = const VoiceRule(capacity: 2, broadcast: true);
  }
  (String, String, int, String)? arrangement;
  @override
  void arrange(String kind, String name, int position, String value) {
    arrangement = (kind, name, position, value);
  }

  String? saved;
  VoiceRule? chosen;
  @override
  String get summary => '未加入语音';
  @override
  void configure(String channel, VoiceRule settings, {required bool create}) {
    saved = channel;
    chosen = settings;
  }
}

void main() {
  test('voice rule roundtrip and legacy defaults', () {
    final s = _Station();
    expect(s.rule('大厅').capacity, 0);
    expect(s.full('队伍'), isTrue);
    expect(s.voiceInfo('队伍'), '2/2 已满 · 广播');
    const r = VoiceRule(capacity: 5, temporary: true, broadcast: true);
    expect(VoiceRule.fromJson(r.toJson()).toJson(), r.toJson());
  });

  for (final target in [TargetPlatform.windows, TargetPlatform.android]) {
    testWidgets('voice settings on $target', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(
        target == TargetPlatform.windows ? 1180 : 340,
        720,
      );
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final s = _Station()
        ..texts = ['综合', '组队']
        ..layoutTools = true
        ..linkedText['队伍'] = '组队';
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [ChannelPanel(s, (_) => const SizedBox())],
            ),
          ),
        ),
      );
      expect(find.text('# 组队'), findsOneWidget);
      await t.tap(find.text('整理频道'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), '今晚开黑');
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(s.arrangement, ('text', '综合', 0, '今晚开黑'));
      await t.ensureVisible(find.byTooltip('新建频道').last);
      await t.tap(find.byTooltip('新建频道').last);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '小队');
      await t.ensureVisible(find.text('广播频道'));
      await t.tap(find.text('广播频道'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('临时频道'));
      await t.tap(find.text('临时频道'));
      await t.pumpAndSettle();
      await t.tap(find.text('创建并加入'));
      await t.pumpAndSettle();
      expect(s.saved, '小队');
      expect(s.chosen!.temporary && s.chosen!.broadcast, isTrue);
      await t.tap(find.byTooltip('频道设置').last);
      await t.pumpAndSettle();
      expect(find.text('删除频道'), findsOneWidget);
      expect(find.text('临时频道'), findsNothing);
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      expect(s.saved, '队伍');
      expect(s.chosen!.capacity, 2);
      expect(s.chosen!.broadcast, isTrue);
      expect(t.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(target));
  }
}

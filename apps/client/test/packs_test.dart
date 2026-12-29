import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/packs.dart';
import 'package:voxtower/call_options.dart';

void main() {
  test('package examples are local, bounded and supported', () {
    for (final f in ['night', 'language', 'replies', 'chimes', 'board']) {
      final pack = VoxPack.parse(
        File('../../plugins/$f.voxpack').readAsBytesSync(),
      );
      expect(packTypes.containsKey(pack.kind), true);
    }
    final prefs = CallOptions()..noise = 1;
    expect((CallOptions()..read(prefs.encode())).noise, 1);
  });
  test('reject unknown code, remote assets, invalid colors and terms', () {
    for (final item in [
      [
        'theme',
        {'panel': '#FFFFFF'},
      ],
      [
        'theme',
        {'accent': '#000000'},
      ],
      [
        'soundboard',
        {'音效': 'not-a-wav'},
      ],
      [
        'script',
        {'run': 'foo'},
      ],
      [
        'sounds',
        {'poke': 'http://example.org'},
      ],
      [
        'language',
        {'密码': 'other'},
      ],
      [
        'sounds',
        {'poke': 'AAAA'},
      ],
    ]) {
      expect(
        () => VoxPack.parse(
          utf8.encode(
            jsonEncode({
              'api': 1,
              'name': 'demo',
              'kind': item.first,
              'data': item.last,
            }),
          ),
        ),
        throwsFormatException,
      );
    }
  });
  testWidgets(
    'pack file requires confirmation, persists locally and can be removed',
    (t) async {
      final temp = Directory.systemTemp.createTempSync();
      packs.folder = temp;
      addTearDown(() {
        packs.folder = null;
        packs.items.clear();
        temp.deleteSync(recursive: true);
      });
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: packs.nav,
          home: const Scaffold(body: PackPanel()),
        ),
      );
      for (final ok in [false, true]) {
        late Future<void> future;
        await t.runAsync(() async {
          future = packs.install(path: '../../plugins/night.voxpack');
        });
        await t.runAsync(() async {
          for (
            int i = 0;
            i < 50 && packs.nav.currentState?.canPop() != true;
            i++
          ) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await t.pumpAndSettle();
        expect(packs.items, isEmpty);
        await t.tap(find.text(ok ? '确认安装' : '取消'));
        await t.pumpAndSettle();
        await t.runAsync(() async => await future);
        await t.pumpAndSettle();
        expect(packs.items.containsKey('theme'), ok);
      }
      await t.runAsync(() async {
        await packs.load();
        expect(packs.items['theme']?.name, '暮色紫');
        await packs.remove('theme');
      });
      await t.pumpAndSettle();
      expect(packs.items, isEmpty);
    },
  );
}

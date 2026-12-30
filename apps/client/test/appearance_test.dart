import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/packs.dart';

import 'package:flutter/services.dart';
import 'package:voxtower/native_mix.dart';
import 'package:voxtower/output_route.dart';
import 'package:voxtower/room.dart';
import 'package:voxtower/workspace.dart';
import 'package:voxtower/station_widgets.dart';
import 'workspace_test.dart' show DemoRoom;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Finder slot(String key) =>
      find.byWidgetPredicate((w) => w is PackIcon && w.slot == key);
  Finder painted(String key) =>
      find.descendant(of: slot(key), matching: find.byType(Image));
  Future<VoxPack> readIcons(WidgetTester t) async => (await t.runAsync(
    () => VoxPack.loadChecked(
      File('../../plugins/star-icons.voxpack').readAsBytesSync(),
    ),
  ))!;
  for (final phone in [false, true]) {
    testWidgets(
      'navigation icons on ${phone ? "phone" : "desktop"} replace, refresh and fall back',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(phone ? 360 : 1180, 800);
        addTearDown(t.view.reset);
        final book = Bookmarks();
        addTearDown(book.dispose);
        final pack = await readIcons(t);
        expect(pack.iconBytes, hasLength(49));
        final home = ChatHome(
          book: book,
          open: (_, _) {},
          select: (_, _) {},
          remove: (_) {},
          host: !phone,
          nickname: '测试',
        );
        Future<void> render(VoxPack? p) async {
          await t.pumpWidget(
            MaterialApp(
              builder: (_, child) => IconPackScope(pack: p, child: child!),
              home: home,
            ),
          );
          await t.pumpAndSettle();
        }

        await render(pack);
        for (final key in [
          'addServer',
          'joinRoom',
          if (!phone) 'createRoom',
          'appearance',
          'plugins',
          'attach',
          'send',
        ]) {
          expect(
            painted(key),
            phone
                ? findsOneWidget
                : ['addServer', 'joinRoom', 'createRoom'].contains(key)
                ? findsNWidgets(2)
                : findsOneWidget,
            reason: key,
          );
        }
        if (phone) {
          expect(slot('createRoom'), findsNothing);
          await t.tap(slot('menu'));
          await t.pumpAndSettle();
          expect(painted('addServer'), findsNWidgets(2));
          expect(painted('joinRoom'), findsNWidgets(2));
        }
        expect(painted('profile'), findsOneWidget);
        await render(null);
        expect(painted('addServer'), findsNothing);
        expect(find.byIcon(Icons.dns_outlined), findsWidgets);
        expect(find.byIcon(Icons.person_outline), findsOneWidget);
      },
    );
  }
  testWidgets('a legacy channel icon covers text channels but not voice', (
    t,
  ) async {
    final pack = await readIcons(t);
    pack.iconBytes.remove('textChannel');
    pack.iconBytes.remove('voiceChannel');
    await t.pumpWidget(
      MaterialApp(
        home: IconPackScope(
          pack: pack,
          child: const Row(
            children: [PackIcon('textChannel'), PackIcon('voiceChannel')],
          ),
        ),
      ),
    );
    expect(painted('textChannel'), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
  });

  test('expanded palette, icons and presence cues stay declarative', () async {
    final sample = await VoxPack.loadChecked(
      File('../../plugins/starwave.voxpack').readAsBytesSync(),
    );
    expect(
      sample.entries.keys,
      containsAll(['desktop', 'mobile', 'shade', 'speaking']),
    );
    final icons = await VoxPack.loadChecked(
      File('../../plugins/star-icons.voxpack').readAsBytesSync(),
    );
    expect(icons.iconBytes.keys, containsAll(['send', 'settings', 'speaker']));
    final sound = await VoxPack.loadChecked(
      File('../../plugins/arrival.voxpack').readAsBytesSync(),
    );
    expect(sound.entries.keys, containsAll(['join', 'leave']));
  });
  test(
    'remote art, unbounded effects, invalid slots and corrupt assets fail',
    () async {
      for (final entry in [
        ('theme', 'desktop', 'https://example.org/test.png'),
        (
          'theme',
          'mobile',
          base64Encode([137, 80, 78, 71, ...List.filled(40, 0)]),
        ),
        ('theme', 'bubble', '101'),
        ('theme', 'shade', '0'),
        ('theme', 'blur', '17'),
        ('theme', 'speaking', '#101010'),
        ('theme', 'text', '#999999'),
        ('icons', 'admin', 'bad'),
        ('icons', 'send', '<svg/>'),
        ('icons', 'mic', base64Encode(List.filled(33000, 1))),
      ]) {
        await expectLater(
          VoxPack.loadChecked(
            utf8.encode(
              jsonEncode({
                'api': 1,
                'kind': entry.$1,
                'name': 'example',
                'data': {entry.$2: entry.$3},
              }),
            ),
          ),
          throwsA(anything),
        );
      }
    },
  );
  test(
    'photo is local, survives a reload, and can be removed independently',
    () async {
      final dir = Directory.systemTemp.createTempSync();
      packs.folder = dir;
      try {
        await packs.load();
        final sample = await VoxPack.loadChecked(
          File('../../plugins/starwave.voxpack').readAsBytesSync(),
        );
        packs.items['theme'] = sample;
        await packs.setLook(
          {'accent': '#FEDEDC'},
          false,
          false,
          base64Decode(sample.entries['mobile']!),
        );
        final old = File('${dir.path}/${look.local}');
        expect(old.existsSync(), isTrue);
        final restored = Appearance();
        await restored.load();
        expect(restored.local, look.local);
        expect(restored.get('accent'), '#FEDEDC');
        expect(restored.get('shade'), sample.entries['shade']);
        await packs.setLook({}, true, false, null);
        expect(old.existsSync(), isFalse);
        expect(look.wallpaper, isFalse);
        await packs.setLook({}, false, false, null);
        expect(look.wallpaper, isTrue);
      } finally {
        packs.folder = null;
        packs.items.clear();
        dir.deleteSync(recursive: true);
      }
    },
  );
  testWidgets(
    'wallpaper is downscaled once, released while hidden, and restored',
    (t) async {
      final sample = await t.runAsync(
        () => VoxPack.loadChecked(
          File('../../plugins/starwave.voxpack').readAsBytesSync(),
        ),
      );
      Future<void> draw(bool hidden, int shade) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ArtLayer(
                config: {...sample!.entries, 'shade': '$shade', 'blur': '3'},
                hidden: hidden,
              ),
            ),
          ),
        );
        if (!hidden) {
          for (
            int i = 0;
            i < 80 && find.byType(RawImage).evaluate().isEmpty;
            i++
          ) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await t.pump();
          }
        }
      }

      await draw(false, 24);
      final img = t.widget<RawImage>(find.byType(RawImage)).image!;
      expect(img.width, lessThanOrEqualTo(1600));
      await draw(false, 35);
      expect(t.widget<RawImage>(find.byType(RawImage)).image, same(img));
      await draw(true, 35);
      expect(find.byType(RawImage), findsNothing);
      expect(img.debugDisposed, isTrue);
      await draw(false, 35);
      expect(find.byType(RawImage), findsOneWidget);
    },
  );
  testWidgets('small phone preview and color controls fit without overflow', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: AppearanceDialog())),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('强调色'));
    await t.pumpAndSettle();
    expect(find.text('确定'), findsOneWidget);
    await t.tap(find.text('确定'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'themed room uses icon slots, preserves mute and coalesces local cues',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(1180, 770);
      addTearDown(t.view.reset);
      final messenger = t.binding.defaultBinaryMessenger;
      const rtc = MethodChannel('FlutterWebRTC.Method');
      final played = <Object?>[];
      messenger.setMockMethodCallHandler(rtc, (c) async => null);
      messenger.setMockMethodCallHandler(NativeMix.channel, (c) async {
        if (c.method == 'playCue') played.add(c.arguments);
        if (c.method == 'levels') return [.08, .01];
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(rtc, null);
        messenger.setMockMethodCallHandler(NativeMix.channel, null);
        packs.items.clear();
      });
      await t.runAsync(() async {
        for (final file in ['arrival', 'star-icons', 'starwave']) {
          final p = await VoxPack.loadChecked(
            await File('../../plugins/$file.voxpack').readAsBytes(),
          );
          packs.items[p.kind] = p;
        }
      });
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
      expect(find.byType(ArtLayer), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is PackIcon && w.slot == 'send'),
        findsOneWidget,
      );
      expect(painted('voiceChannel'), findsNWidgets(2));
      expect(painted('textChannel'), findsNWidgets(2));
      expect(painted('member'), findsNWidgets(2));
      expect(t.widget<PackIcon>(slot('mic')).off, isTrue);
      s.station!.members.single['quiet'] = true;
      s.onChanged?.call();
      await t.pumpAndSettle();
      expect(painted('mic'), findsNWidgets(3));
      expect(t.widgetList<PackIcon>(slot('mic')).every((w) => w.off), isTrue);
      s.station!.members.single['quiet'] = false;
      s.onChanged?.call();
      s.toggleMic();
      await t.pump();
      await t.pump(const Duration(milliseconds: 220));
      await t.pump();
      expect(painted('speaking'), findsNWidgets(2));
      expect(t.widget<PackIcon>(slot('mic')).off, isFalse);
      s.toggleMic();
      await t.pump();
      s.activity.peer('a', '访客', incoming: true);
      s.onChanged?.call();
      await t.pump();
      s.activity.left('a');
      s.onChanged?.call();
      await t.pump();
      expect(played, hasLength(1));
      expect(
        played.single,
        base64Decode(packs.items['sounds']!.entries['join']!),
      );
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
    },
  );
}

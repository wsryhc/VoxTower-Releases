import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/attachments.dart';
import 'package:voxtower/call_options.dart';
import 'package:voxtower/portable_profile.dart';
import 'package:voxtower/session.dart';
import 'package:voxtower/packs.dart';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:voxtower/local_profile.dart';
import 'package:voxtower/voice_store.dart';
import 'package:voxtower/station_widgets.dart' show Bookmarks;

class _TemporaryProfile extends PathProviderPlatform {
  _TemporaryProfile(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Profile restore point preserves favorites and hardware, and clear removes stored credentials',
    () async {
      final root = await Directory.systemTemp.createTemp('vt-restore-');
      final old = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TemporaryProfile(root.path);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final vault = <Uint8List>[];
      messenger.setMockMethodCallHandler(LocalProfile.platform, (call) async {
        final raw = call.arguments as Uint8List;
        if (call.method == 'seal') {
          vault.add(raw);
          return Uint8List.fromList([vault.length - 1]);
        }
        if (call.method == 'unseal') return vault[raw.single];
        throw UnsupportedError(call.method);
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(LocalProfile.platform, null);
        PathProviderPlatform.instance = old;
        await root.delete(recursive: true);
      });
      final voice = VoiceStore();
      final book = Bookmarks();
      const site = 'https://example.org';
      final profile = LocalProfile(voice, book);
      voice.options
        ..input = 'Local USB'
        ..gain = 155
        ..autoConnect = true;
      await book.replace({
        site: await book.makeRow(site, 'One', 'old-private'),
      });
      final mix = 'mix-${"a" * 64}';
      await profile.writeMix({mix: '{}'});
      expect((await profile.portable(false)).savedCount, 0);
      expect((await profile.portable(true)).savedCount, 1);
      await profile.merge(
        PortableProfile(
          PortableProfile.preferences(CallOptions()..gain = 107),
          [
            {'site': site, 'nick': 'Two', 'password': 'new-private'},
          ],
          {'mix-${"b" * 64}': '{}'},
        ),
      );
      expect(voice.options.input, 'Local USB');
      expect(voice.options.gain, 107);
      expect(voice.options.autoConnect, false);
      expect(await book.read(site), 'new-private');
      expect((await profile.mixes()).length, 2);
      final rebound = Bookmarks();
      await rebound.load();
      rebound.items[site]!['nick'] = 'changed';
      await expectLater(rebound.read(site), throwsFormatException);
      await profile.recover();
      expect(await profile.mixes(), {mix: '{}'});
      expect(await book.read(site), 'old-private');
      expect(voice.options.gain, 155);
      expect(voice.options.autoConnect, false);
      await profile.clearPasswords();
      expect(await (await profile.point).exists(), false);
      final fresh = Bookmarks();
      await fresh.load();
      expect(fresh.items[site]!['nick'], 'One');
      expect(await fresh.read(site), isNull);
      final persisted = VoiceStore();
      await persisted.load();
      expect(persisted.options.input, 'Local USB');
      expect(persisted.options.autoConnect, false);
    },
  );
  if (Platform.environment['VT_WEB_FIXTURE'] case final String file) {
    test('Browser and native encrypted profile compatibility', () async {
      final data = await decryptProfile(
        'test profile passphrase 你好',
        await File(file).readAsBytes(),
      );
      final profile = PortableProfile.parse(data);
      expect(profile.sites.single['password'], 'fixture-secret-38');
      expect(profile.options['gain'], 155);
      final bytes = await encryptProfile(
        'test profile passphrase 你好',
        profile.encode(),
      );
      await File('$file.native').writeAsBytes(bytes);
    });
  }
  test(
    'Portable settings enforce allowlist and never opt into login, hardware or plugins',
    () {
      final source = CallOptions()
        ..microphone = true
        ..input = 'USB'
        ..lastStation = 'https://example.org'
        ..autoConnect = true
        ..gain = 140;
      final profile = PortableProfile(PortableProfile.preferences(source), [
        {'site': 'https://example.org'},
      ], {});
      final dst = CallOptions()
        ..microphone = false
        ..input = 'local'
        ..autoConnect = true;
      final raw = profile.encode();
      expect(raw, isNot(contains('USB')));
      PortableProfile.parse(raw).applyTo(dst);
      expect(dst.input, 'local');
      expect(dst.microphone, false);
      expect(dst.autoConnect, false);
      expect(dst.gain, 140);
      final bad = jsonDecode(raw);
      bad['settings']['autoConnect'] = true;
      expect(
        () => PortableProfile.parse(jsonEncode(bad)),
        throwsFormatException,
      );
      bad['settings'].remove('autoConnect');
      bad['sites'][0]['site'] = 'https://example.org/path#with-secret';
      expect(
        () => PortableProfile.parse(jsonEncode(bad)),
        throwsFormatException,
      );
      bad['sites'] = [];
      bad['mix'] = {'../stations': '{}'};
      expect(
        () => PortableProfile.parse(jsonEncode(bad)),
        throwsFormatException,
      );
    },
  );
  test(
    'Vault round trip and tamper rejection',
    () async {
      const pw = 'fixture test password 長い';
      final row = {
        'site': 'https://server.example',
        'nick': '小鱼',
        'password': SavedLogin.pack('fixture server pass', 'private password'),
      };
      final doc = PortableProfile(PortableProfile.preferences(CallOptions()), [
        row,
      ], {}).encode();
      final bytes = await encryptProfile(pw, doc);
      expect(latin1.decode(bytes), isNot(contains('server.example')));
      expect(await decryptProfile(pw, bytes), doc);
      bytes.last ^= 1;
      await expectLater(decryptProfile(pw, bytes), throwsA(anything));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
  test('Block dangerous attachments in both session types', () {
    final b = utf8.encode('text');
    for (final name in [
      'run.exe',
      'logo.PS1',
      'safe.txt.cmd',
      'nuL .txt',
      'photo.svg',
      'wrong.png',
    ]) {
      expect(blockedAttachment(name, b), isNotNull, reason: name);
    }
    expect(blockedAttachment('readme.txt', b), isNull);
    expect(
      blockedAttachment('doc.bin', Uint8List.fromList([77, 90, 1, 2])),
      isNotNull,
    );
    expect(riskyContainer('music.zip'), isTrue);
  });
  test(
    'Unsigned pack remains on disk in strict mode and can be individually disabled',
    () async {
      final store = PackStore()..folder = Directory.systemTemp.createTempSync();
      addTearDown(() {
        store.folder!.deleteSync(recursive: true);
        store.dispose();
      });
      await File(
        '../../plugins/language.voxpack',
      ).copy(store.file('language').path);
      await File(
        '../../plugins/board-signed.voxpack',
      ).copy(store.file('soundboard').path);
      await store.load();
      expect(store.items.keys, contains('language'));
      await store.setPolicy(strict: true);
      expect(store.items.keys, isNot(contains('language')));
      expect(store.items['soundboard']?.verified, true);
      expect(store.file('language').existsSync(), true);
      await store.setPolicy(strict: false);
      await store.setPolicy(toggle: 'language');
      expect(store.items.keys, isNot(contains('language')));
      await store.setPolicy(toggle: 'language');
      expect(store.items.keys, contains('language'));
    },
  );
}

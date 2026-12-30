import 'dart:convert';
import 'dart:io';
import 'dart:ffi' show Abi;
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/packs.dart';
import 'package:voxtower/verified.dart';
import 'package:voxtower/github_updates.dart';
import 'package:voxtower/call_options.dart';

void main() {
  test('signed release target follows runtime ABI', () {
    expect(updateTarget(Abi.androidArm64), 'arm64-v8a');
    expect(updateTarget(Abi.androidArm), 'armeabi-v7a');
    expect(updateTarget(Abi.androidX64), 'x86_64');
    expect(updateTarget(Abi.androidIA32), 'android');
    expect(updateTarget(Abi.windowsX64), 'windows');
    for (final abi in ['arm64-v8a', 'armeabi-v7a', 'x86_64']) {
      expect(
        releaseUrl(abi, version: 29).path,
        endsWith('/v29/VoxTower-Android-$abi.apk'),
      );
    }
    expect(() => releaseUrl('../x', version: 29), throwsFormatException);
    expect(
      releaseUrl('android', version: 29).path,
      endsWith('/v29/VoxTower-Android.apk'),
    );
  });
  test('mirror is opt-in, pins versions and checks nested redirects', () {
    final options = CallOptions()
      ..read('{"updateMirror":"https://other.example"}');
    expect(options.updateMirror, isFalse);
    options.updateMirror = true;
    final saved = CallOptions()..read(options.encode());
    expect(saved.updateMirror, isTrue);
    expect(saved.githubUpdates, isFalse);
    final uri = releaseUrl('manifest', mirror: true);
    expect(uri.toString(), 'https://gh-proxy.org/${releaseUrl("manifest")}');
    for (final id in releaseAssets.keys) {
      expect(
        releaseUrl(id, version: 35, mirror: true).toString(),
        'https://gh-proxy.org/${releaseUrl(id, version: 35)}',
      );
    }
    const cdn =
        'https://gh-proxy.org/https://release-assets.githubusercontent.com/asset?sig=test';
    expect(githubRedirect(uri, cdn, mirror: true).toString(), cdn);
    expect(
      () => githubRedirect(releaseUrl('manifest'), cdn),
      throwsFormatException,
    );
    for (final url in [
      'https://gh-proxy.org/https://github.com.example.org/file',
      'https://gh-proxy.org/https://github.com@other.example/file',
      'https://gh-proxy.org/http://github.com/file',
      'https://gh-proxy.org/https://127.0.0.1/file',
      'https://gh-proxy.org:8443/https://github.com/file',
      'https://gh-proxy.org/not-a-release',
      'http://gh-proxy.org/https://github.com/file',
    ]) {
      expect(
        () => githubRedirect(uri, url, mirror: true),
        throwsFormatException,
      );
    }
  });
  test(
    'GitHub by default, no inherited server or downloads, limited redirects',
    () {
      final o = CallOptions()
        ..read('{"updateSite":"https://old.example","autoFetch":true}');
      expect(o.githubUpdates, isFalse);
      expect(o.autoFetch, isFalse);
      expect(o.encode(), isNot(contains('old.example')));
      final uri = releaseUrl('manifest');
      expect(
        uri.toString(),
        'https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/release.json',
      );
      expect(
        releaseUrl('android', version: 28).path,
        endsWith('/download/v28/VoxTower-Android.apk'),
      );
      expect(
        githubRedirect(
          uri,
          '/wsryhc/VoxTower-Releases/releases/download/v28/release.json',
        ).host,
        'github.com',
      );
      expect(
        githubRedirect(
          uri,
          'https://release-assets.githubusercontent.com/demo',
        ).scheme,
        'https',
      );
      for (final url in [
        'http://github.com/a',
        'https://github.com.attacker.example/a',
        'https://github.com:8888/a',
        'https://user@github.com',
        'https://127.0.0.1/',
      ]) {
        expect(() => githubRedirect(uri, url), throwsFormatException);
      }
    },
  );
  test(
    'ed25519 envelope rejects modification and wrong purpose, keeps unsigned support',
    () async {
      final signed = File(
        '../../plugins/board-signed.voxpack',
      ).readAsBytesSync();
      final pack = await VoxPack.loadChecked(signed);
      expect(pack.verified, isTrue);
      expect(pack.entries.length, 3);
      expect(
        (await VoxPack.loadChecked(
          File('../../plugins/board.voxpack').readAsBytesSync(),
        )).verified,
        isFalse,
      );
      final obj = jsonDecode(utf8.decode(signed));
      final content = base64Decode(obj['payload']);
      content[19] ^= 1;
      obj['payload'] = base64Encode(content);
      await expectLater(
        pluginPayload(utf8.encode(jsonEncode(obj))),
        throwsFormatException,
      );
      await expectLater(
        unpackEnvelope(signed, 'release'),
        throwsFormatException,
      );
    },
  );
  test('old shortcuts and adaptive preferences coexist with sound keys', () {
    final c = CallOptions()..read('{"keys":[116,117,118]}');
    expect(c.adaptive, isFalse);
    expect(c.keys, [116, 117, 118, 0, 0, 0, 0]);
    expect(c.rebind(4, 117), isFalse);
    expect(c.rebind(4, 122), isTrue);
    c.pads[1] = 'local/test.pcm';
    c.adaptive = true;
    c.githubUpdates = true;
    c.autoFetch = true;
    final next = CallOptions()..read(c.encode());
    expect(next.keys[4], 122);
    expect(next.adaptive, isTrue);
    expect(next.pads[1], c.pads[1]);
    expect(next.githubUpdates, isTrue);
    expect(next.autoFetch, isTrue);
  });
}

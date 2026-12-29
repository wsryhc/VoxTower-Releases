import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/attachments.dart';

Uint8List control(List<Object> fields) =>
    Uint8List.fromList([0, ...utf8.encode(jsonEncode(fields))]);
void main() {
  test('filename and preview limits', () {
    for (final name in [
      '..',
      '../a',
      'con.txt',
      'foo.',
      'foo\\b',
      'a:b',
      'a\u202Ejpg.exe',
      'a\u0000b',
    ]) {
      expect(validFileName(name), false, reason: name);
    }
    expect(validFileName('截图 123.JPG'), true);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    expect(previewType('foo.PNG', png), 'image/png');
    expect(previewType('foo.jpg', png), null);
    expect(previewType('foo.svg', png), null);
    ByteData.sublistView(png).setUint32(16, 999999);
    expect(previewType('huge.png', png), null);
  });

  late DirectFiles a, b;
  late List<SharedFile> sent, offers;
  late List<Uint8List> results, frames;
  late List<String> warnings;
  bool corrupt = false, ignore = false;
  setUp(() {
    sent = [];
    offers = [];
    results = [];
    frames = [];
    warnings = [];
    corrupt = ignore = false;
    a = DirectFiles(
      (peer, data) async {
        if (data.first == 1) {
          frames.add(data);
          if (corrupt) data[9] ^= 1;
          if (ignore) return true;
        }
        b.handle('a', data);
        return true;
      },
      sent.add,
      () {},
      warnings.add,
      (_, _, _) {},
    );
    b = DirectFiles(
      (peer, data) async {
        a.handle('b', data);
        return true;
      },
      offers.add,
      () {},
      warnings.add,
      (_, data, _) => results.add(data),
    );
    a.hello('b');
  });
  tearDown(() {
    a.dispose();
    b.dispose();
  });
  testWidgets(
    'no push, no late join pulls, immediate retry, bounded batch and revocation',
    (tester) async {
      final data = Uint8List.fromList(
        List.generate(DirectFiles.batch * 2 + 7, (i) => i % 256),
      );
      await a.share('a.bin', data, {'b'});
      expect(offers.single.size, data.length);
      a.handle('late', control(['get', sent.single.id, 1, 0]));
      await tester.pump(const Duration(milliseconds: 50));
      expect(frames, isEmpty);
      b.request(offers.single.key, false);
      b.cancel();
      b.request(offers.single.key, false);
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(results.single, orderedEquals(data));
      expect(frames.every((f) => f.length <= DirectFiles.chunk + 9), true);
      expect(warnings, isEmpty);
      a.forget(sent.single.key);
      expect(b.lookup(offers.single.key), isNull);
    },
  );
  testWidgets('discard corrupt payload, timeout and leave cancel', (
    tester,
  ) async {
    await a.share('a.bin', Uint8List(5), {'b'});
    final key = offers.single.key;
    corrupt = true;
    b.request(key, false);
    await tester.pump(const Duration(milliseconds: 50));
    expect(results, isEmpty);
    expect(warnings.last, contains('校验失败'));
    ignore = true;
    b.request(key, false);
    await tester.pump(const Duration(seconds: 21));
    expect(b.busy, false);
    expect(warnings.last, contains('超时'));
    b.request(key, false);
    b.leave('a');
    a.leave('b');
    expect(a.lookup(sent.single.key), isNull);
    await tester.pump(const Duration(milliseconds: 100));
    expect(b.busy, false);
    expect(b.lookup(key), null);
    expect(results, isEmpty);
  });
  testWidgets('bad offers and expiry', (tester) async {
    final digest = 'f' * 64;
    for (final size in [0, -1, directLimit + 1]) {
      b.handle('a', control(['offer', 10, 'bad', size, digest]));
    }
    b.handle('a', control(['offer', 10, '../bad', 1, digest]));
    b.handle('a', Uint8List.fromList([0, 255]));
    expect(offers, isEmpty);
    await a.share('ok', Uint8List(1), {'b'});
    await tester.pump(const Duration(hours: 1));
    expect(a.lookup(sent.single.key), null);
    expect(b.lookup(offers.single.key), null);
  });
}

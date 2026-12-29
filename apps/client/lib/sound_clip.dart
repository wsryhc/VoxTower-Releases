import 'dart:typed_data';
import 'dart:convert';

/// Canonical soundboard format is 48 kHz, mono, signed PCM16 little-endian.
class SoundClip {
  static const rate = 48000;
  static const seconds = 15;
  static const maxBytes = rate * seconds * 2;
  static const maxFile = maxBytes * 2 + 65536;
  static const capacity = 12;
  static const format = '请使用 15 秒内的 16 位 PCM WAV，单声道或双声道，8～48 kHz。';

  // Validate the entire bundle before installing or appending any entry.
  static Map<String, String> bundle(Uint8List bytes) {
    if (bytes.length > 1048576) throw const FormatException();
    final root = jsonDecode(utf8.decode(bytes));
    bool valid(dynamic name) =>
        name is String &&
        name.trim().isNotEmpty &&
        name.runes.length <= 32 &&
        !RegExp(
          r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]',
        ).hasMatch(name);
    if (root is! Map ||
        root.length != 4 ||
        root['api'] != 1 ||
        root['kind'] != 'soundboard' ||
        !valid(root['name'])) {
      throw const FormatException();
    }
    final data = root['data'];
    if (data is! Map || data.isEmpty || data.length > capacity) {
      throw const FormatException();
    }
    final entries = <String, String>{};
    for (final e in data.entries) {
      if (!valid(e.key) || e.value is! String) throw const FormatException();
      read(base64Decode(e.value));
      entries[e.key] = e.value;
    }
    return entries;
  }

  static Uint8List read(Uint8List bytes) {
    Never invalid() => throw const FormatException(format);
    if (bytes.length > maxFile || bytes.length < 44) invalid();
    final data = ByteData.sublistView(bytes);
    int u16(int i) => data.getUint16(i, Endian.little);
    int u32(int i) => data.getUint32(i, Endian.little);
    String id(int i) => String.fromCharCodes(bytes, i, i + 4);
    if (id(0) != 'RIFF' || id(8) != 'WAVE' || u32(4) + 8 != bytes.length) {
      invalid();
    }
    int hz = 0, channels = 0, start = 0, size = 0;
    for (int i = 12; i + 8 <= bytes.length;) {
      final name = id(i), len = u32(i + 4);
      i += 8;
      if (len > bytes.length - i) invalid();
      if (name == 'fmt ') {
        if (hz != 0 || len < 16 || u16(i) != 1 || u16(i + 14) != 16) invalid();
        channels = u16(i + 2);
        hz = u32(i + 4);
        if (channels < 1 ||
            channels > 2 ||
            hz < 8000 ||
            hz > rate ||
            u16(i + 12) != 2 * channels) {
          invalid();
        }
      }
      if (name == 'data') {
        if (start != 0) invalid();
        start = i;
        size = len;
      }
      i += len + len % 2;
    }
    if (hz == 0 || size == 0 || size % (channels * 2) != 0) invalid();
    final frames = size ~/ (channels * 2);
    if (frames > seconds * hz) invalid();
    double input(int frame) {
      final p = start + frame * channels * 2;
      final left = data.getInt16(p, Endian.little);
      return channels == 1
          ? left.toDouble()
          : (left + data.getInt16(p + 2, Endian.little)) / 2;
    }

    final out = ByteData((frames * rate ~/ hz) * 2);
    for (int i = 0; i < out.lengthInBytes ~/ 2; i++) {
      final pos = i * hz / rate;
      final a = pos.floor();
      final b = a + 1 < frames ? a + 1 : a;
      final x = input(a);
      out.setInt16(
        i * 2,
        (x + (input(b) - x) * (pos - a)).round(),
        Endian.little,
      );
    }
    return out.buffer.asUint8List();
  }
}

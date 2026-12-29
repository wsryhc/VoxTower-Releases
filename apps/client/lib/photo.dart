import 'dart:typed_data';

/// Remove metadata locally without decoding or recompressing the pixels.
/// Only the standard JPEG orientation tag is carried across from Exif.
Uint8List cleanPhoto(String name, Uint8List input) {
  if (!RegExp(r'\.(png|jpe?g)$', caseSensitive: false).hasMatch(name)) {
    return input;
  }
  final data = ByteData.sublistView(input);
  final output = BytesBuilder(copy: false);
  Never invalid() => throw const FormatException('图片结构异常，无法清理元数据，已取消发送。');
  final n = input.length;
  if (n < 8) invalid();
  void keep(int start, int stop) =>
      output.add(Uint8List.sublistView(input, start, stop));
  if (name.toLowerCase().endsWith('.png')) {
    if (data.getUint32(0) != 0x89504e47 || data.getUint32(4) != 0x0d0a1a0a) {
      invalid();
    }
    keep(0, 8);
    for (int i = 8; i + 12 <= n;) {
      final end = i + 12 + data.getUint32(i);
      final type = data.getUint32(i + 4);
      if (end > n || i == 8 && type != 0x49484452) invalid();
      // Exif, text, compressed text, international text, time and offsets.
      if (!const {
        0x65584966,
        0x74455874,
        0x7a545874,
        0x69545874,
        0x74494d45,
        0x6f464673,
      }.contains(type)) {
        keep(i, end);
      }
      if (type == 0x49454e44) return output.takeBytes();
      i = end;
    }
    invalid();
  }
  if (data.getUint16(0) != 0xffd8) invalid();
  keep(0, 2);
  bool scan = false, sawImage = false;
  int i = 2;
  while (i < n) {
    if (scan) {
      final start = i;
      while (i < n) {
        if (input[i] == 255) {
          if (i + 1 == n) invalid();
          final next = input[i + 1];
          if (next != 0 && (next < 0xd0 || next > 0xd7)) break;
          i++;
        }
        i++;
      }
      keep(start, i);
      scan = false;
    }
    final start = i;
    if (i >= n || input[i] != 255) invalid();
    while (i < n && input[i] == 255) {
      i++;
    }
    if (i >= n) invalid();
    final marker = input[i++];
    if (marker == 0xd9 && sawImage) {
      keep(start, i);
      return output.takeBytes();
    }
    if (i + 2 > n || marker == 0 || marker == 0xd8) invalid();
    final len = data.getUint16(i);
    final end = i + len;
    if (len < 2 || end > n) invalid();
    if (marker == 0xda) {
      sawImage = scan = true;
    }
    if (marker == 0xe1) {
      final orientation = _orientation(data, i + 2, end);
      if (orientation > 1) {
        output.add(
          Uint8List.fromList([
            255,
            225,
            0,
            34,
            69,
            120,
            105,
            102,
            0,
            0,
            77,
            77,
            0,
            42,
            0,
            0,
            0,
            8,
            0,
            1,
            1,
            18,
            0,
            3,
            0,
            0,
            0,
            1,
            0,
            orientation,
            0,
            0,
            0,
            0,
            0,
            0,
          ]),
        );
      }
    } else if (marker != 0xfe &&
        (marker < 0xe0 ||
            marker > 0xef ||
            marker == 0xee ||
            marker == 0xe0 && len == 16)) {
      keep(start, end);
    }
    i = end;
  }
  invalid();
}

int _orientation(ByteData data, int start, int end) {
  if (end - start < 16 ||
      data.getUint32(start) != 0x45786966 ||
      data.getUint16(start + 4) != 0) {
    return 1;
  }
  final t = start + 6;
  final order = data.getUint16(t) == 0x4949 ? Endian.little : Endian.big;
  if (data.getUint16(t + 2, order) != 42) return 1;
  final ifd = t + data.getUint32(t + 4, order);
  if (ifd + 2 > end) return 1;
  final count = data.getUint16(ifd, order);
  for (int i = 0; i < count; i++) {
    final entry = ifd + 2 + 12 * i;
    if (entry + 12 > end) return 1;
    if (data.getUint16(entry, order) == 274 &&
        data.getUint16(entry + 2, order) == 3 &&
        data.getUint32(entry + 4, order) == 1) {
      final v = data.getUint16(entry + 8, order);
      return v >= 1 && v <= 8 ? v : 1;
    }
  }
  return 1;
}

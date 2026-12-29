import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:voxtower/sound_clip.dart';

Uint8List wav(int frames, {int rate = 48000, int channels = 1}) {
  final bytes = Uint8List(44 + frames * channels * 2);
  final data = ByteData.sublistView(bytes);
  void text(int i, String s) => bytes.setAll(i, s.codeUnits);
  void short(int i, int v) => data.setUint16(i, v, Endian.little);
  void word(int i, int v) => data.setUint32(i, v, Endian.little);
  text(0, 'RIFF');
  word(4, bytes.length - 8);
  text(8, 'WAVEfmt ');
  word(16, 16);
  short(20, 1);
  short(22, channels);
  word(24, rate);
  word(28, rate * channels * 2);
  short(32, channels * 2);
  short(34, 16);
  text(36, 'data');
  word(40, bytes.length - 44);
  return bytes;
}

void main() {
  test('48 kHz PCM preserves signed extrema', () {
    final input = wav(2)..setAll(44, [0, 128, 255, 127]);
    expect(SoundClip.read(input), [0, 128, 255, 127]);
  });
  test('stereo -> mono and linear 24 kHz interpolation', () {
    final input = wav(2, rate: 24000, channels: 2)
      ..setAll(44, [0, 0, 0, 0, 100, 0, 200, 0]);
    expect(SoundClip.read(input), [0, 0, 75, 0, 150, 0, 150, 0]);
  });
  test('reject overlong, truncated and invalid audio', () {
    for (final input in [
      wav(0),
      wav(120001, rate: 8000),
      wav(1, channels: 3),
      wav(1, rate: 96000),
      wav(10)..[40] = 200,
      wav(3)..[34] = 8,
      wav(1)..[20] = 3,
      wav(1)..[0] = 0,
      Uint8List(0),
    ]) {
      expect(() => SoundClip.read(input), throwsFormatException);
    }
  });
}

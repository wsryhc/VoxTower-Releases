import 'dart:math' as math;

/// Percentages refer to amplitude. Levels use full scale as the reference.
class AudioMix {
  static const int maxMic = 1000;
  static const int maxVolume = 300;
  int mic = 100;
  int volume = 100;

  static int decibels(double sample) =>
      sample <= 0 ? -100 : (20 * math.log(sample) / math.ln10).round();
  static String reading(double sample) {
    if (sample < 0) return '等待音频';
    final db = decibels(sample);
    return db < -60 ? '低于 −60 dBFS' : '$db dBFS';
  }
}

/// Activity is local UI state. A short release keeps syllables connected.
class SpeechLight {
  int _hold = 0;
  bool get active => _hold > 0;
  bool sample(double peak) {
    if (peak >= 0.012) {
      _hold = 3;
    } else if (_hold > 0) {
      _hold--;
    }
    return active;
  }

  void clear() {
    _hold = 0;
  }
}

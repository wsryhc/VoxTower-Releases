// One outbound WebRTC transport. Prefer remote feedback over statistics
// from an unrelated speaker. Missing measurements never imply recovery.
class VoiceBudget {
  int level = 0;
  int _good = 0;
  int get cap => const [64000, 24000, 16000][level];
  bool observe({num? rtt, num? loss, num? jitter}) {
    if (rtt == null && loss == null && jitter == null) return false;
    final before = level;
    final severe =
        (rtt ?? 0) >= .55 || (loss ?? 0) >= .12 || (jitter ?? 0) >= .10;
    final busy =
        severe ||
        (rtt ?? 0) >= .28 ||
        (loss ?? 0) >= .045 ||
        (jitter ?? 0) >= .05;
    if (busy) {
      _good = 0;
      if (severe) {
        level = 2;
      } else if (level == 0) {
        level = 1;
      }
    } else if ((rtt ?? 0) < .21 && (loss ?? 0) < .025 && (jitter ?? 0) < .035) {
      if (level != 0 && ++_good >= 3) {
        level--;
        _good = 0;
      }
    } else {
      _good = 0;
    }
    return before != level;
  }
}

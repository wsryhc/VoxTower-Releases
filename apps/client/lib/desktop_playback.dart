import 'package:flutter/services.dart';

// The desktop engine owns one output device. Each incoming peer connection
// has its own gain, including when two senders use the same track ID.
class DesktopPlayback {
  static const _channel = MethodChannel('voxtower/audio');
  final _members = <String, double>{};
  int _master = 100;
  bool _retry = false;

  Future<void> _apply(String id, double member) async {
    try {
      await _channel.invokeMethod<void>('receiverGain', [
        id,
        member * _master / 100,
      ]);
    } on PlatformException {
      // The peer may have left while the platform message was queued.
      if (_members.containsKey(id)) {
        _retry = true;
        rethrow;
      }
    }
  }

  Future<void> bind(String id, double member) {
    _members[id] = member;
    return _apply(id, member);
  }

  void remove(String id) => _members.remove(id);

  Future<void> master(int percent) async {
    if (_master == percent && !_retry) return;
    _retry = false;
    _master = percent;
    await Future.wait([
      for (final entry in _members.entries) _apply(entry.key, entry.value),
    ]);
  }
}

final desktopPlayback = DesktopPlayback();

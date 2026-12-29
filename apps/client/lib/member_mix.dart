part of 'session.dart';

/// A seat and a member id expire when the peer moves or logs in again.
/// Nicknames identify playback preferences only, never privileges.
class MemberMix {
  MemberMix(Uri site, String listener, {required bool station, String? invite})
    : key =
          'mix-${_hash(jsonEncode([station ? 'station' : 'direct', site.origin, listener.trim().toLowerCase(), if (!station) invite]))}',
      persistent = station || invite != null;
  final String key;
  final bool persistent;
  static String _hash(String value) =>
      sha256.convert(utf8.encode(value)).toString();
  String _id(String name) => _hash('$key/${name.trim().toLowerCase()}');
  final _entries = <String, PeerGain>{};
  static const limit = 256;
  PeerGain get(String name) => _entries[_id(name)] ?? const PeerGain();
  bool get empty => _entries.isEmpty;
  bool failed = false;
  void remember(String name, PeerGain gain) {
    final id = _id(name);
    _entries.remove(id);
    if (gain.muted || gain.level != 100) _entries[id] = gain;
    if (_entries.length > limit) _entries.remove(_entries.keys.first);
  }

  String encode() => jsonEncode({
    for (final item in _entries.entries)
      item.key: [item.value.level, item.value.muted],
  });
  void restore(String value) {
    final map = jsonDecode(value);
    if (map is! Map || map.length > limit) return;
    for (final entry in map.entries) {
      final v = entry.value;
      if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(entry.key) ||
          v is! List ||
          v.length != 2 ||
          v.first is! int ||
          v.first < 1 ||
          v.first > 100 ||
          v.last is! bool) {
        continue;
      }
      _entries[entry.key] = PeerGain(level: v.first, muted: v.last);
    }
  }

  Future<void> load() async {
    if (!persistent) return;
    try {
      final data = await local_chat.load(key);
      if (data != null && data.length <= 32000) restore(data);
    } catch (_) {
      failed = true;
    }
  }

  Future<void> save() async {
    if (!persistent) return;
    try {
      await local_chat.write(key, encode());
      failed = false;
    } catch (_) {
      failed = true;
    }
  }
}

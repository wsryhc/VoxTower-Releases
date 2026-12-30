part of 'session.dart';

class PresenceEvent {
  final DateTime at = DateTime.now();
  final String message;
  final bool leaving;
  final Set<String> channels;
  PresenceEvent(this.message, this.leaving, this.channels);
  String get time => at.toString().substring(11, 19);
}

/// Only events witnessed during this session, separate from the chat inbox.
class PresenceLog {
  int sequence = 0;
  final _events = <PresenceEvent>[];
  Iterable<PresenceEvent> get recent => _events.reversed;
  final _peers = <String, String>{};
  Map<String, ({String name, String voice})>? _roster;

  void _add(
    String message, {
    bool leaving = false,
    Set<String> channels = const {},
  }) {
    sequence++;
    if (_events.length == 100) _events.removeAt(0);
    _events.add(PresenceEvent(message, leaving, channels));
  }

  void resetRoster() {
    _peers.clear();
    _roster = null;
  }

  void clear() {
    resetRoster();
    _events.clear();
  }

  void peer(String id, String name, {required bool incoming}) {
    if (incoming && !_peers.containsKey(id)) _add('$name 加入了临时房');
    _peers[id] = name;
  }

  void left(String id) {
    final name = _peers.remove(id);
    if (name != null) _add('$name 离开了临时房', leaving: true);
  }

  void station(
    List<Map<String, dynamic>> members,
    String self,
    List<String> voices,
  ) {
    final visible = voices.toSet();
    _events.removeWhere((e) => !visible.containsAll(e.channels));
    final current = <String, ({String name, String voice})>{};
    for (final m in members) {
      final name = m['name'] as String;
      if (name == self) continue;
      final id = m['member'] as String?;
      final voice = m['voice'] as String? ?? '';
      current[id == null || id.isEmpty ? 'name:$name' : 'id:$id'] = (
        name: name,
        voice: visible.contains(voice) ? voice : '',
      );
    }
    final before = _roster;
    _roster = current;
    if (before == null) return;
    for (final entry in before.entries) {
      if (!current.containsKey(entry.key)) {
        _add('${entry.value.name} 离开了服务器', leaving: true);
      }
    }
    for (final entry in current.entries) {
      final old = before[entry.key];
      final (:name, :voice) = entry.value;
      if (old == null) {
        _add('$name 加入了服务器');
      } else if (old.voice != voice &&
          (old.voice.isEmpty || visible.contains(old.voice))) {
        if (voice.isEmpty) {
          _add(
            '$name 离开了语音频道「${old.voice}」',
            leaving: true,
            channels: {old.voice},
          );
        } else if (old.voice.isEmpty) {
          _add('$name 进入了语音频道「$voice」', channels: {voice});
        } else {
          _add(
            '$name 从「${old.voice}」切换到「$voice」',
            channels: {old.voice, voice},
          );
        }
      }
    }
  }
}

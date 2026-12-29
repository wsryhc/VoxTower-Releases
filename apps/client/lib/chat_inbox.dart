part of 'session.dart';

enum AlertMode {
  all('全部消息'),
  mentions('仅提及和回复'),
  off('静音');

  const AlertMode(this.label);
  final String label;
}

// Alert preferences stay local. A registered account can reconcile the
// retained unread IDs across devices without fetching other message bodies.
class ChatInbox {
  ChatInbox(this.chat);
  final ChatState chat;
  Session get s => chat.s;
  final _mentions = <String>{};
  final _seen = <String, String>{};
  final _latest = <String, String>{};
  final _gaps = <String>{};
  final _hashes = <String, String>{};
  final _labels = <String>{};
  final _clock = Stopwatch();
  Map<String, dynamic>? _saved;
  bool _loaded = false;
  bool alerts = false;
  bool storageFailed = false;
  bool _notified = false;
  bool _lastMention = false;
  bool _dirty = false;
  Timer? _timer;
  String? _key;
  String? _requested;
  String get jumpLabel =>
      gap ? '上次位置已超出保留范围 · 查看现有记录' : '${chat.badge(chat.channel)} 条未读 · 查看首条';
  void open(String key) {
    if (key == chat.channel) {
      if (chat.unread > 0) chat.markRead(locate: true);
    } else if (s.station?.ready == true && s.station!.texts.contains(key)) {
      _requested = key;
      s.station!.command('text', channel: key);
    }
  }

  void afterHistory() {
    final key = _requested;
    _requested = null;
    if (key == chat.channel && chat.unread > 0) chat.markRead(locate: true);
  }

  late final String storageKey = _digest(jsonEncode([s.site.origin, s.name]));
  static String _digest(String text) =>
      sha256.convert(utf8.encode(text)).toString();
  String _hash(String channel) =>
      _hashes.putIfAbsent(channel, () => _digest('$storageKey/$channel'));

  bool get synced => s.station?.readSync == true;
  bool get persistent => s.station?.chatTools == true;
  bool get gap => _gaps.contains(chat.channel);
  bool gapIn(String channel) => _gaps.contains(channel);
  bool get background => chat.background;
  int get total => chat.unread + chat.others;
  List<String> get pending => [
    for (final key in s.station?.texts ?? [chat.channel])
      if (count(key) > 0) key,
  ];
  int count(String key) => chat._unread[key]?.length ?? 0;
  AlertMode mode(String key) => chat.muted.contains(key)
      ? AlertMode.off
      : _mentions.contains(key)
      ? AlertMode.mentions
      : AlertMode.all;
  bool accepts(String key, bool mention) =>
      !chat.muted.contains(key) && (!_mentions.contains(key) || mention);
  String get note => storageFailed
      ? '本机存储不可用，本次设置仅在连接期间生效。'
      : synced
      ? '阅读位置随本站账号同步，提醒设置只保存在本机。离线消息按服务器保留范围补齐。'
      : persistent
      ? '阅读位置和提醒设置只保存在本机，按站点和昵称区分。'
      : '本次连接有效，离开后清空。';
  String get systemNote => '仅在后台且连接中提醒，不显示昵称和正文。';

  Future<void> load() async {
    if (_loaded || !persistent) return;
    _loaded = true;
    _key = storageKey;
    try {
      final data = await local_chat.load(storageKey);
      if (data == null || data.length > 160000 || s.ended) return;
      restore(data);
    } catch (_) {
      storageFailed = true;
    }
  }

  void restore(String encoded) {
    final root = jsonDecode(encoded);
    if (root is! Map<String, dynamic> || root['version'] != 1) return;
    alerts = root['alerts'] == true;
    if (root['channels'] is Map<String, dynamic>) _saved = root['channels'];
  }

  void syncChannels(List<String> keys) {
    if (!persistent) return;
    final saved = _saved;
    _saved = null;
    for (final k in keys) {
      final raw = saved?[_hash(k)];
      if (raw is! Map) continue;
      if (raw['mode'] == 'off') chat.muted.add(k);
      if (raw['mode'] == 'mentions') _mentions.add(k);
      for (final (field, map) in [('seen', _seen), ('latest', _latest)]) {
        final id = raw[field];
        if (id is String && id.length <= 80) map[k] = id;
      }
      if (raw['gap'] == true) _gaps.add(k);
      if (raw['unread'] is Map) {
        final list = <String, bool>{};
        for (final entry in (raw['unread'] as Map).entries.take(200)) {
          final id = entry.key;
          if (id is String &&
              id.isNotEmpty &&
              id.length <= 80 &&
              accepts(k, entry.value == true)) {
            list[id] = entry.value == true;
          }
        }
        if (list.isNotEmpty) chat._unread[k] = list;
      }
    }
    final removed = _labels.difference(keys.toSet());
    _labels
      ..clear()
      ..addAll(keys);
    for (final k in removed) {
      _seen.remove(k);
      _latest.remove(k);
      _mentions.remove(k);
      _gaps.remove(k);
      _hashes.remove(k);
    }
    if (removed.isNotEmpty) save();
  }

  String encode() => jsonEncode({
    'version': 1,
    'alerts': alerts,
    'channels': {
      for (final key in _labels)
        _hash(key): {
          'mode': mode(key).name,
          'seen': ?_seen[key],
          'latest': ?_latest[key],
          if (_gaps.contains(key)) 'gap': true,
          if (count(key) > 0) 'unread': chat._unread[key],
        },
    },
  });

  void save({bool now = false}) {
    if (_key == null || _labels.isEmpty) return;
    _dirty = true;
    if (now) {
      flush();
      return;
    }
    _timer ??= Timer(const Duration(milliseconds: 550), flush);
  }

  void flush() {
    _timer?.cancel();
    _timer = null;
    if (!_dirty || _key == null) return;
    _dirty = false;
    unawaited(
      local_chat.write(_key!, encode()).catchError((Object _) {
        storageFailed = true;
        if (!s.ended) s._refresh();
      }),
    );
  }

  // History is fetched only for the selected channel. Other channels
  // receive small activity events without fetching their bodies.
  void reconcile(String key, Map raw) {
    final node = s.station;
    if (node == null ||
        !synced ||
        !node.texts.contains(key) ||
        node.locked.contains('text:$key')) {
      return;
    }
    final unread = <String, bool>{};
    for (final row in (raw['items'] as List? ?? [])) {
      final mention = row['mention'] == true;
      if (accepts(key, mention)) unread[row['id'] as String] = mention;
    }
    chat._unread[key] = unread;
    _latest[key] = raw['latest'] as String? ?? '';
    if (raw['gap'] == true && unread.isNotEmpty) {
      _gaps.add(key);
    } else {
      _gaps.remove(key);
    }
    if (total == 0) clearAlert();
    save();
  }

  void remoteIndex(dynamic raw) {
    final node = s.station;
    if (node == null) return;
    for (final key in node.texts) {
      if (node.locked.contains('text:$key')) {
        chat._unread.remove(key);
        _latest.remove(key);
        _seen.remove(key);
        _gaps.remove(key);
      }
    }
    if (!synced || raw is! Map) return;
    for (final row in raw.entries) {
      reconcile(row.key as String, row.value as Map);
    }
  }

  void opened({Map? remote}) {
    if (synced && remote != null) {
      reconcile(chat.channel, remote);
      return;
    }
    if (!persistent) return;
    final key = chat.channel;
    final list = s.history;
    final seen = _seen[key];
    final old = chat._unread[key];
    int start = list.length;
    if (seen != null) {
      if (seen.isEmpty) {
        start = 0;
      } else {
        final i = list.indexWhere((line) => line.id == seen);
        start = i + 1;
        if (i < 0 && list.isNotEmpty) _gaps.add(key);
      }
    }
    final next = <String, bool>{};
    for (int i = 0; i < list.length; i++) {
      final m = list[i];
      if (m.removed || m.id.isEmpty || chat.mine(m)) continue;
      if (i < start && old?.containsKey(m.id) != true) continue;
      final mention = chat.highlighted(m);
      if (accepts(key, mention)) next[m.id] = mention;
    }
    chat._unread[key] = next;
    _latest[key] = _seen[key] = list.lastOrNull?.id ?? '';
    if (next.isEmpty) _gaps.remove(key);
    save(now: true);
  }

  void observed(String key, String id, {required bool visible}) {
    if (!persistent || id.isEmpty) return;
    _latest[key] = id;
    if (visible) _seen[key] = id;
    save();
  }

  void clearRead(String key, {bool sync = true}) {
    if (sync && synced && _latest[key]?.isNotEmpty == true) {
      s.station!.acknowledge({key: _latest[key]!});
    }
    chat._unread.remove(key);
    _gaps.remove(key);
    final newest = _latest[key];
    if (newest != null) _seen[key] = newest;
    if (total == 0) clearAlert();
    save(now: true);
  }

  void readAll() {
    final keys = pending;
    if (synced) {
      s.station!.acknowledge({
        for (final k in keys)
          if (_latest[k]?.isNotEmpty == true) k: _latest[k]!,
      });
    }
    for (final key in keys) {
      chat._unread.remove(key);
      _gaps.remove(key);
      final newest = _latest[key];
      if (newest != null) _seen[key] = newest;
    }
    clearAlert();
    save(now: true);
    s._refresh();
  }

  void setMode(String key, AlertMode value) {
    chat.muted.remove(key);
    _mentions.remove(key);
    if (value == AlertMode.off) {
      chat.muted.add(key);
      clearRead(key, sync: false);
    } else if (value == AlertMode.mentions) {
      _mentions.add(key);
      chat._unread[key]?.removeWhere((_, mention) => !mention);
    }
    if (total == 0) clearAlert();
    save(now: true);
    s._refresh();
  }

  Future<bool> enableAlerts(bool enabled) async {
    if (enabled) {
      try {
        if (!await local_chat.allow() || s.ended) return false;
      } catch (_) {
        return false;
      }
    } else {
      clearAlert();
    }
    alerts = enabled;
    save(now: true);
    s._refresh();
    return true;
  }

  void notify(bool mention) {
    if (!alerts || !background || s.ended) return;
    if (_clock.isRunning &&
        _clock.elapsedMilliseconds < 6000 &&
        (!mention || _lastMention)) {
      return;
    }
    _clock
      ..reset()
      ..start();
    _lastMention = mention;
    _notified = true;
    unawaited(
      local_chat.alert(mention).catchError((Object _) {
        alerts = false;
        if (!s.ended) {
          save();
          s._refresh();
        }
      }),
    );
  }

  void clearAlert() {
    if (!_notified) return;
    _notified = false;
    _clock.stop();
    unawaited(local_chat.clear().catchError((Object _) {}));
  }

  void dispose() {
    flush();
    clearAlert();
  }
}

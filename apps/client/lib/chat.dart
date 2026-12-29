part of 'session.dart';

class ChatLine {
  ChatLine({
    required this.author,
    required this.text,
    this.id = '',
    this.owner = '',
    this.registered = false,
    this.reply = '',
    this.sent = 0,
    this.file,
    this.expires = 0,
    this.edited = false,
    this.removed = false,
    this.pinned = false,
    this.audience,
  });
  final String id, owner, author, reply;
  final bool registered;
  final int sent, expires;
  String text;
  String? file;
  bool edited, removed, pinned;
  // Only send subsequent changes to recipients of this P2P message.
  final Set<String>? audience;

  factory ChatLine.station(Map<String, dynamic> item) => ChatLine(
    id: item['id'] ?? '',
    owner: item['owner'] ?? '',
    registered: item['registered'] == true,
    author: item['author'],
    text: item['text'],
    reply: item['reply'] ?? '',
    file: item['file'],
    sent: item['sent'] ?? 0,
    expires: item['expires'] ?? 0,
    removed: item['removed'] == true,
    pinned: item['pinned'] == true,
    edited: item['edited'] == true,
  );

  String get stamp {
    if (sent <= 0) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(sent * 1000);
    final now = DateTime.now();
    final day = t.year == now.year && t.month == now.month && t.day == now.day
        ? ''
        : '${t.month}/${t.day} ';
    return '$day${t.hour.toString().padLeft(2, "0")}:${t.minute.toString().padLeft(2, "0")}';
  }

  String get snippet => removed
      ? '消息已撤回'
      : '$author · ${text.replaceAll(RegExp(r"\s+"), " ").runes.take(64).map(String.fromCharCode).join()}';
  bool mentions(String name) {
    if (removed || file != null || name.isEmpty) return false;
    return text
        .split('@$name')
        .skip(1)
        .any(
          (part) => part.isEmpty || ' \t\r\n，。！？、,.!?:：;；'.contains(part[0]),
        );
  }
}

class ChatState {
  ChatState(this.s);
  final Session s;
  late final inbox = ChatInbox(this);
  String self = '';
  bool _background = false, browsing = false;
  bool get background => _background;
  set background(bool value) {
    if (_background == value) return;
    _background = value;
    if (value) {
      inbox.flush();
    } else {
      inbox.clearAlert();
    }
  }

  String get channel => s.station?.text ?? '';
  final muted = <String>{};
  final drafts = <String, String>{};
  final _unread = <String, Map<String, bool>>{};
  String? replyTo, editing;
  String? _preEdit;
  int _serial = 0;
  String? focus;
  int jump = 0;
  String query = '';
  bool pins = false;
  bool get filtered => query.isNotEmpty || pins;
  bool get silent => muted.contains(channel);
  bool get supports => s.station?.chatTools ?? true;
  bool get composing => editing != null || replyTo != null;
  String get composeLabel => editing != null ? '编辑消息' : '回复';
  String get summary => find(editing ?? replyTo)?.snippet ?? '原消息已不在当前记录中';
  List<String> get members => s.station != null
      ? [
          for (final m in s.station!.members)
            if (m['name'] != s.name) m['name'] as String,
        ]
      : [for (final peer in s.peers.values) peer.name];
  ChatLine? find(String? id) => id == null || id.isEmpty
      ? null
      : s.history.where((m) => m.id == id).firstOrNull;
  bool mine(ChatLine m) => m.owner.isNotEmpty && m.owner == self;
  bool highlighted(ChatLine m) =>
      !m.removed && (m.mentions(s.name) || mineReply(m));
  bool mineReply(ChatLine m) {
    final parent = find(m.reply);
    return parent != null &&
        (mine(parent) ||
            (s.station?.registered == true &&
                parent.registered &&
                parent.author == s.name)) &&
        !mine(m);
  }

  Iterable<String> actions(ChatLine m) sync* {
    if (m.removed) return;
    if (s.station?.archivedText == true) {
      yield '复制';
      return;
    }
    final writable = s.station?.has('readOnly') != true;
    if (writable && m.id.isNotEmpty && supports) yield '回复';
    if (writable && !mine(m) && members.contains(m.author)) yield '@提及';
    yield '复制';
    if (!supports || m.id.isEmpty) return;
    if (writable && mine(m) && m.file == null) yield '编辑';
    if (s.station == null) yield m.pinned ? '取消本机置顶' : '本机置顶';
    if (s.station?.canManageChat == true) yield m.pinned ? '取消置顶' : '置顶';
    if (mine(m) || s.station?.canManageChat == true) yield '撤回';
  }

  List<ChatLine> get visible {
    if (!filtered) return s.history;
    final q = query.trim().toLowerCase();
    return s.history
        .where(
          (m) =>
              !m.removed &&
              (!pins || m.pinned) &&
              (m.author.toLowerCase().contains(q) ||
                  m.text.toLowerCase().contains(q)),
        )
        .toList();
  }

  String badge(String key) {
    final items = _unread[key];
    if (muted.contains(key)) return '静音';
    if (items == null || items.isEmpty) {
      return inbox.mode(key) == AlertMode.mentions ? '仅 @' : '';
    }
    return '${items.containsValue(true) ? "@ " : ""}${items.length}';
  }

  int get unread => _unread[channel]?.length ?? 0;
  int get others => _unread.entries
      .where((e) => e.key != channel && !muted.contains(e.key))
      .fold(0, (v, e) => v + e.value.length);
  void activity(
    String key,
    String id,
    bool mention, {
    bool fresh = true,
    bool removed = false,
  }) {
    if (id.isEmpty) return;
    if (fresh) inbox.observed(key, id, visible: key == channel);
    final ids = _unread.putIfAbsent(key, () => {});
    if (removed || !inbox.accepts(key, mention)) {
      if (ids.remove(id) != null) inbox.save();
      return;
    }
    final notify = fresh && !ids.containsKey(id);
    if (fresh || ids.containsKey(id)) ids[id] = mention;
    if (ids.length > (s.station?.historyLimit ?? 120)) {
      ids.remove(ids.keys.first);
    }
    if (notify) inbox.notify(mention);
    inbox.save();
  }

  void prune(List<String> keys) {
    drafts.removeWhere((k, v) => !keys.contains(k));
    muted.removeWhere((k) => !keys.contains(k));
    _unread.removeWhere((k, v) => !keys.contains(k));
    inbox.syncChannels(keys);
  }

  void entered({Map? remote}) {
    _unread[channel]?.removeWhere((key, _) => find(key) == null);
    inbox.opened(remote: remote);
    replyTo = editing = _preEdit = null;
    query = '';
    pins = browsing = false;
    focus = null;
    jump++;
    inbox.afterHistory();
  }

  void markRead({bool locate = false}) {
    final target = _unread[channel]?.keys.firstOrNull;
    inbox.clearRead(channel);
    if (locate && target != null) {
      go(target);
    } else {
      s._refresh();
    }
  }

  void toggleMute() =>
      inbox.setMode(channel, silent ? AlertMode.all : AlertMode.off);

  void filter(String q, {bool pinned = false}) {
    pins = pinned;
    query = q;
    focus = null;
    jump++;
    _changed();
  }

  void go(String? id) {
    query = '';
    pins = false;
    focus = id;
    jump++;
    browsing = id != null;
    if (id == null && unread > 0) inbox.clearRead(channel);
    _changed();
  }

  void _changed() {
    s.messageCount++;
    s._refresh();
  }

  String insertMention(String draft, String who) =>
      '${draft.isEmpty ? "" : "${draft.trimRight()} "}@$who ';
  String cancel(String draft) {
    final restore = _preEdit ?? draft;
    _preEdit = replyTo = editing = null;
    s._refresh();
    return restore;
  }

  String choose(ChatLine line, String action, String draft) {
    if (!actions(line).contains(action) || !s.history.contains(line)) {
      return draft;
    }
    switch (action) {
      case '回复':
        draft = _preEdit ?? draft;
        _preEdit = editing = null;
        replyTo = line.id;
      case '@提及':
        draft = insertMention(draft, line.author);
      case '编辑':
        _preEdit ??= draft;
        drafts[channel] = _preEdit!;
        replyTo = null;
        editing = line.id;
        draft = line.text;
      case '本机置顶':
      case '取消本机置顶':
        line.pinned = action == '本机置顶';
        s.messageCount++;
      case '撤回':
      case '置顶':
      case '取消置顶':
        unawaited(
          change(
            line,
            action == '撤回'
                ? 'recall'
                : action == '置顶'
                ? 'pin'
                : 'unpin',
            '',
          ),
        );
    }
    s._refresh();
    return draft;
  }

  String submit(String input) {
    final text = input.trim();
    if (!s.writable || text.isEmpty || text.length > 1000) return input;
    final selected = find(editing ?? replyTo);
    if (composing && (selected == null || selected.removed)) {
      s.warnFile('原消息已失效，请先取消回复或编辑。');
      return input;
    }
    final edit = editing != null;
    final reply = replyTo ?? '';
    final next = _preEdit ?? '';
    replyTo = editing = _preEdit = null;
    if (edit) {
      unawaited(change(selected!, 'edit', text));
    } else {
      go(null);
      unawaited(s.send(text, reply: reply));
    }
    return next;
  }

  void add(ChatLine line, {bool live = true}) {
    final list = s.history;
    if (list.length >= (s.station?.historyLimit ?? 120)) {
      final old = list.removeAt(0);
      _unread[channel]?.remove(old.id);
      if (old.file != null && s.station == null) {
        s.files.forget(old.file!, notify: false);
      }
    }
    list.add(line);
    if (live &&
        !mine(line) &&
        (background || browsing || filtered || unread > 0)) {
      activity(channel, line.id, highlighted(line));
    } else if (live) {
      inbox.observed(channel, line.id, visible: true);
      if (inbox.synced &&
          !background &&
          !browsing &&
          !filtered &&
          unread == 0 &&
          line.id.isNotEmpty) {
        s.station!.acknowledge({channel: line.id});
      }
    }
    s.messageCount++;
  }

  void update(ChatLine m) {
    final i = s.history.indexWhere((line) => line.id == m.id);
    if (i < 0 || m.id.isEmpty) return;
    s.history[i] = m;
    activity(channel, m.id, highlighted(m), fresh: false, removed: m.removed);
    s.messageCount++;
  }

  int get _now => DateTime.now().millisecondsSinceEpoch ~/ 1000;
  Uint8List _frame(List<String> items) =>
      Uint8List.fromList([3, ...utf8.encode(jsonEncode(items))]);
  void hello(PeerLink peer) => unawaited(peer.sendBinary(_frame(['chat/1'])));

  void directFile(SharedFile f) {
    final owner = f.peer ?? self;
    add(
      ChatLine(
        author: f.peer == null ? '我' : s.peers[f.peer]?.name ?? '成员',
        text: f.label,
        file: f.key,
        owner: owner,
        id: '$owner/f${f.id}',
        sent: _now,
        audience: f.peer == null ? Set.of(f.recipients) : null,
      ),
    );
    s._refresh();
  }

  void legacy(String id, String author, String body) {
    add(ChatLine(author: author, owner: id, text: body, sent: _now));
    s._refresh();
  }

  void receive(String sender, PeerLink peer, Uint8List data) {
    if (data.length > 7200 || s.peers[sender] != peer) return;
    Object? packet;
    try {
      packet = jsonDecode(utf8.decode(data.sublist(1)));
    } catch (_) {
      return;
    }
    if (packet case ['chat/1']) {
      peer.chatTools = true;
      return;
    }
    if (packet case [String op, String seq, String body, String ref]) {
      if (!RegExp(r'^(f)?[0-9]{1,12}$').hasMatch(seq) ||
          ref.length > 60 ||
          body.length > 1000) {
        return;
      }
      final id = '$sender/$seq';
      final existing = find(id);
      if (op == 'send') {
        if (existing != null || body.trim().isEmpty || seq.startsWith('f')) {
          return;
        }
        add(
          ChatLine(
            id: id,
            owner: sender,
            author: peer.name,
            text: body,
            reply: ref,
            sent: _now,
          ),
        );
      } else {
        if (existing == null || existing.owner != sender || existing.removed) {
          return;
        }
        if (op == 'edit' && existing.file == null && body.trim().isNotEmpty) {
          existing.text = body;
          existing.edited = true;
        } else if (op == 'recall') {
          _remove(existing);
        } else {
          return;
        }
        update(existing);
      }
      s._refresh();
    }
  }

  void _remove(ChatLine m) {
    if (m.file != null) s.files.forget(m.file!);
    m.removed = true;
    m.pinned = false;
    m.text = '消息已撤回';
    m.file = null;
    m.edited = false;
  }

  Future<void> change(ChatLine m, String op, String text) async {
    if (s.ended || m.removed || !s.history.contains(m)) return;
    if (s.station != null) {
      if (s.station!.ready && supports) {
        s.station!.command(op, channel: channel, id: m.id, text: text);
      }
      return;
    }
    if (!mine(m) || m.audience == null) return;
    final frame = _frame([op, m.id.split('/').last, text, '']);
    final results = await Future.wait(
      m.audience!.map((id) async {
        final peer = s.peers[id];
        return peer != null && peer.chatTools && await peer.sendBinary(frame);
      }),
    );
    if (s.ended || !s.history.contains(m)) return;
    if (op == 'recall') {
      _remove(m);
    } else if (op == 'edit') {
      m.text = text;
      m.edited = true;
    }
    update(m);
    if (results.contains(false)) s.warnFile('部分成员已离线或版本过旧，变更未同步到这些设备。');
    s._refresh();
  }

  Future<void> directSend(String text, String reply) async {
    final seq = '${++_serial}';
    final frame = _frame(['send', seq, text, reply]);
    final targets = s.peers.entries.toList();
    final audience = <String>{};
    await Future.wait(
      targets.map((e) async {
        final p = e.value;
        if (await (p.chatTools ? p.sendBinary(frame) : p.sendText(text))) {
          audience.add(e.key);
        }
      }),
    );
    if (s.ended) return;
    final count = audience.length;
    add(
      ChatLine(
        author: count == targets.length && count > 0
            ? '我'
            : '我 · 已发送 $count/${targets.length}',
        text: text,
        id: '$self/$seq',
        owner: self,
        reply: reply,
        sent: _now,
        audience: audience,
      ),
    );
    s._refresh();
  }
}

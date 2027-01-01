part of 'session.dart';

Uri stationSite(String address) {
  final value = address.trim();
  final site = Invitation.parseSite(
    value.contains('://') ? value : 'https://$value',
  );
  if (site.scheme != 'https' &&
      !const {'localhost', '127.0.0.1', '::1'}.contains(site.host)) {
    throw const FormatException('常驻服请使用 HTTPS 域名。');
  }
  return site;
}

class VoiceRule {
  const VoiceRule({
    this.capacity = 0,
    this.broadcast = false,
    this.temporary = false,
  });
  final int capacity;
  final bool broadcast, temporary;
  factory VoiceRule.fromJson(Map value) {
    final n = value['capacity'];
    return VoiceRule(
      capacity: n is int && n >= 0 && n <= 20 ? n : 0,
      broadcast: value['broadcast'] == true,
      temporary: value['temporary'] == true,
    );
  }
  Map<String, dynamic> toJson() => {
    'capacity': capacity,
    'broadcast': broadcast,
    'temporary': temporary,
  };
}

class Station {
  Station(
    this._password,
    this._adminKey, {
    this.mode = 'guest',
    String secret = '',
    this.recoveryCode = '',
    this.otp = '',
    this.device = 'Web',
    this.bindAdmin = true,
    this.takeover = false,
  }) : _secret = mode == 'guest' ? '' : secret;
  String mode, _secret, recoveryCode, otp;
  final String device;
  final bool takeover;
  bool bindAdmin, managementTools = false, bound = false, uploadsOff = false;
  int historyLimit = 100, fileMinutes = 60, fileMiB = 2, _serial = 0;
  bool partTools = false, membersUpload = false;
  _Transfer? _transfer;
  String? get progress => _transfer?.label;
  void pauseTransfer() => _transfer?.toggle();
  bool get transferPaused => _transfer?.paused == true;
  void cancelTransfer() => _transfer?.stop(cancel: true);
  Set<String> archived = {};
  String get fileDuration =>
      fileMinutes % 60 == 0 ? '${fileMinutes ~/ 60} 小时' : '$fileMinutes 分钟';
  bool get archivedText => archived.contains('text:$text');
  bool accountTools = false, hasRecovery = false, registrationClosed = false;
  String guests = '';
  String get accountTitle => registered
      ? '我的账号'
      : registrationClosed && !admin
      ? '游客权限'
      : '注册当前昵称';
  String get accountHint {
    if (registered) {
      return [if (bound) '已绑定管理员', if (!hasRecovery) '尚未生成恢复码'].join(' · ');
    }
    if (admin) return '';
    return switch (guests) {
      'limited' => '游客不能发文件或戳一戳',
      'listen' => '游客仅可阅读和收听',
      _ => '',
    };
  }

  Completer<Map<String, dynamic>>? _account;
  void _cancelAccount() {
    final pending = _account;
    if (pending != null && !pending.isCompleted) {
      pending.complete({'error': '连接中断，请检查账号状态。'});
    }
  }

  Future<String> account(Map<String, dynamic> data) async {
    if (!online || !accountTools || _account != null) {
      throw const FormatException('连接不可用或正在处理，请稍后再试。');
    }
    final pending = Completer<Map<String, dynamic>>();
    _account = pending;
    try {
      _send(data);
      final result = await pending.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          _lost(_socket);
          return {'error': '操作超时，请重新登录确认。'};
        },
      );
      if (result['error'] != null) throw FormatException(result['error']);
      if (result['mode'] != data['mode']) {
        throw const FormatException('操作结果不匹配，请重新登录。');
      }
      if (result['mode'] == 'upgrade' || result['mode'] == 'change') {
        mode = 'login';
        registered = true;
        if (result['bound'] == true) {
          bound = true;
          _adminKey = '';
        }
        hasRecovery = false;
        _secret = data['secret'];
        _s._refresh();
        final saved = await _saveCredentials();
        final status = result['mode'] == 'upgrade'
            ? '注册成功，已保留当前昵称和连接。'
            : '个人密码已修改，原恢复码和临时码已失效。';
        return '$status\n请在「我的账号」生成并保存恢复码。${saved ? "" : "\n收藏更新失败，请重新收藏。"}';
      }
      if (result['mode'] == 'backup') {
        hasRecovery = true;
        _s._refresh();
      }
      if (result['mode'] == 'serverPassword') {
        _password = data['secret'];
        final saved = await _saveCredentials();
        return '服务器进入密码已修改，当前连接保留。请更新其他设备的收藏。 ${saved ? "" : "本机收藏更新失败。"}${result["auditFailed"] == true ? "操作日志写入失败。" : ""}';
      }
      if (result['auditFailed'] == true) return '已生效，但操作日志保存失败。';
      return switch (result['mode']) {
        'community' => data['closed'] == true ? '已暂停新建公益房。' : '已开放公益开房。',
        'maintenance' => data['closed'] == true ? '维护模式已开启。' : '已恢复正常登录。',
        'signOut' => '已断开目标会话。',
        'rotateAdmin' => '管理员密钥已轮换，请重新登录。',
        'hostSecret' => '私人开房密钥已更换，已开房间不受影响。',
        'backup' =>
          '一次性恢复码 · 仅显示一次\n\n${result["code"]}\n\n请单独保管。旧码已失效，使用后需重新生成。',
        'issue' =>
          '${data["to"]} 的临时恢复码 · 15 分钟有效\n\n${result["code"]}\n\n核实身份后私下交给本人，请勿发到频道。',
        'revoke' => '临时恢复码已撤销。',
        'unbind' => '已解除管理员绑定，目标账号需重新登录。',
        'archive' => '频道已归档。管理员可阅读保留的消息。',
        'restore' => '已恢复频道，原有权限仍然有效。',
        'bandwidth' => '带宽设置已生效。',
        'content' => '保留策略已生效。已有附件沿用原到期时间。',
        _ => '游客和注册设置已生效。',
      };
    } finally {
      _account = null;
    }
  }

  Future<bool> _saveCredentials() async {
    final save = onAccepted;
    if (save == null) return true;
    try {
      return await save(SavedLogin.pack(_password, _secret));
    } catch (_) {
      return false;
    }
  }

  bool registered = false,
      accessTools = false,
      channelTools = false,
      resumeTools = false;
  Set<String> managed = {};
  bool mayModerate(Map m) => moderator || m['delegated'] == true;
  bool readTools = false;
  bool get readSync => readTools && registered;
  void acknowledge(Map<String, String> marks) {
    if (!readSync || !online || marks.isEmpty) return;
    _send({'type': 'read', 'read': marks});
  }

  Set<String> permit = {}, locked = {}, privateKeys = {};
  Map<String, String> categories = {};
  String group = '';
  bool has(String flag) => !admin && permit.contains(flag);
  bool get moderator => admin || has('moderate');
  bool get canManageChat =>
      admin || has('chat') || managed.contains('text:$text');
  bool get writable => ready && !archivedText && !has('readOnly');
  bool get canUpload =>
      writable &&
      !uploadsOff &&
      !has('noFiles') &&
      (!membersUpload || admin || registered);
  bool get canAttach => canUpload && _transfer == null;
  Future<String?> Function(String name)? requestPassword;
  bool _prompting = false;
  Future<void> _unlock(String kind, String channel) async {
    if (_prompting || requestPassword == null) return;
    _prompting = true;
    final socket = _socket;
    try {
      final secret = await requestPassword!(channel);
      if (socket == _socket &&
          online &&
          !_s.ended &&
          secret != null &&
          secret.isNotEmpty) {
        command(kind, channel: channel, secret: secret);
      }
    } finally {
      _prompting = false;
    }
  }

  Completer<AccessEditor?>? _control;
  Future<AccessEditor?> editor() async {
    if (!online || !admin || !accessTools || _control != null) return null;
    final pending = Completer<AccessEditor?>();
    _control = pending;
    _send({'type': 'control'});
    try {
      return await pending.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () {
          warn('管理信息读取超时。');
          return null;
        },
      );
    } finally {
      _control = null;
    }
  }

  void manage(Map<String, dynamic> data) {
    if (!online || !admin || !accessTools) return;
    warning = null;
    _send(data);
  }

  Iterable<(String, String)> channels(String kind) sync* {
    final groups = <String, List<String>>{'': []};
    for (final name in kind == 'text' ? texts : voices) {
      (groups[categories['$kind:$name'] ?? ''] ??= []).add(name);
    }
    for (final entry in groups.entries) {
      for (final name in entry.value) {
        yield (entry.value.first == name ? entry.key : '', name);
      }
    }
  }

  String channelLabel(String kind, String name) {
    final key = '$kind:$name';
    if (archived.contains(key)) return '归档 · $name';
    return locked.contains(key)
        ? '🔒 $name'
        : privateKeys.contains(key)
        ? '◇ $name'
        : name;
  }

  String _password, _adminKey;
  bool memberTools = false;
  bool voiceTools = false;
  bool layoutTools = false;
  final topics = <String, String>{}, linkedText = <String, String>{};
  void arrange(String kind, String name, int position, String value) {
    if (!online || !admin || !layoutTools) return;
    warning = null;
    _send({
      'type': 'layout',
      'kind': kind,
      'channel': name,
      'position': position,
      'text': value.trim(),
    });
  }

  void readLayout(Map m) {
    topics.clear();
    linkedText.clear();
    if (!layoutTools) return;
    final hints = m['topics'], links = m['linkedText'];
    if (hints is Map) {
      for (final name in texts) {
        if (hints[name] is String) topics[name] = hints[name];
      }
    }
    if (links is Map) {
      for (final name in voices) {
        if (texts.contains(links[name])) linkedText[name] = links[name];
      }
    }
  }

  final voiceRules = <String, VoiceRule>{};
  VoiceRule rule(String channel) => voiceRules[channel] ?? const VoiceRule();
  int occupants(String channel) =>
      members.where((m) => m['voice'] == channel).length;
  bool full(String channel) {
    final limit = rule(channel).capacity;
    return limit > 0 && occupants(channel) >= limit;
  }

  String voiceInfo(String channel) {
    final r = rule(channel);
    return [
      if (r.capacity > 0)
        '${occupants(channel)}/${r.capacity}${full(channel) ? " 已满" : ""}'
      else
        '${occupants(channel)} 人',
      if (r.broadcast) '广播',
      if (r.temporary) '临时',
    ].join(' · ');
  }

  void configure(String channel, VoiceRule settings, {required bool create}) {
    if (!online || !admin || !voiceTools) return;
    warning = null;
    _send({
      'type': create ? 'createVoice' : 'configureVoice',
      'channel': channel,
      'rule': settings.toJson(),
      if (create && settings.temporary) 'publish': !_s.listenOnly && !quiet,
    });
  }

  final _pendingInfo = <String, Completer<String>>{};
  Future<String> details(String name, String? member) async {
    if (!online || !memberTools || member == null) return '需要 V10 常驻服';
    final pending = _pendingInfo[member];
    if (pending != null) return pending.future;
    final result = Completer<String>();
    _pendingInfo[member] = result;
    command('info', to: name, member: member);
    final timer = Timer(const Duration(seconds: 4), () {
      if (_pendingInfo.remove(member) == result) result.complete('信息暂不可用');
    });
    try {
      return await result.future;
    } finally {
      timer.cancel();
    }
  }

  void _cancelInfo() {
    for (final r in _pendingInfo.values) {
      r.complete('连接已断开');
    }
    _pendingInfo.clear();
  }

  Future<bool> Function(String password)? onAccepted;
  late Session _s;
  WebSocketChannel? _socket;
  Timer? _watch, _pulse, _retry, _repair;
  String? _handoff;
  bool _restoringCall = false;
  bool get keepingCall =>
      voice.isNotEmpty || (_restoringCall && _wantedVoice.isNotEmpty);
  int _repairAttempts = 0;
  bool _publishing = false;

  void checkNetwork({bool changed = false}) {
    if (_s.ended || !_entered) return;
    if (changed) _repairAttempts = 0;
    final socket = _socket;
    if (changed && socket != null && online && _handoff != null) {
      _lost(socket, handover: true);
    }
    if (!online && _socket == null && _retry?.isActive == true) {
      _retry!.cancel();
      unawaited(_connect());
    } else if (online && socket != null) {
      _arm(socket, 7);
      _send({'type': 'pulse'});
      _scheduleRepair();
    }
  }

  // A failed remote track alone should not reset a healthy group call.
  bool get _voiceUnavailable {
    if (!online || voice.isEmpty || _wantedVoice != voice || _s.peers.isEmpty) {
      return false;
    }
    final uplink = _s.peers[_seat];
    bool failed(PeerLink p) =>
        !p.connected && (p.status == '语音连接失败' || p.status == '未能直连');
    return (_publishing && uplink != null && failed(uplink)) ||
        _s.peers.values.every(failed);
  }

  void _scheduleRepair() {
    if (_repair?.isActive == true ||
        _repairAttempts >= 2 ||
        !_voiceUnavailable) {
      return;
    }
    final seat = _seat;
    _repair = Timer(Duration(seconds: _repairAttempts == 0 ? 5 : 12), () {
      if (_s.ended || seat != _seat || !_voiceUnavailable) return;
      _repairAttempts++;
      if (!_s.muted) _s.toggleMic();
      _send({
        'type': 'voice',
        'channel': voice,
        'seat': seat,
        'publish': _publishing && !_s.listenOnly && !quiet,
      });
      warn('语音连接发生中断，麦克风已关闭。');
    });
  }

  void _voiceChanged() {
    if (_s.ended) return;
    if (_s.peers.isNotEmpty &&
        _s.peers.values.every((p) => p.connected) &&
        warning == '语音连接发生中断，麦克风已关闭。') {
      warning = '语音已恢复，请按需开麦。';
    }
    _scheduleRepair();
    _s._refresh();
  }

  int _attempt = 0;
  bool _entered = false, online = false, admin = false, quiet = false;
  String text = '', voice = '', _seat = '', _wantedText = '', _wantedVoice = '';
  List<String> texts = [], voices = [];
  List<Map<String, dynamic>> members = [];
  String? warning;
  ChatLine? _requested;
  Timer? _downloadTimer;
  void _clearDownload() {
    _downloadTimer?.cancel();
    if (_requested != null) {
      _requested = null;
      _s.messageCount++;
    }
  }

  bool _preview = false;
  bool get ready => online && text.isNotEmpty;
  bool get canSpeak =>
      online && voice.isNotEmpty && !quiet && _s.peers.containsKey(_seat);
  String get summary {
    if (!online) return '正在重连…';
    if (voice.isEmpty) return '未加入语音';
    if (_s.peers.values.any(
      (p) => p.status == '语音连接失败' || p.status == '未能直连',
    )) {
      return '$voice · 语音异常，请检查 UDP 并重新加入';
    }
    if (_s.peers.values.any((p) => !p.connected)) return '$voice · 连接中';
    if (quiet) return '$voice · 已禁言';
    if (has('listenOnly')) return '$voice · 身份组仅收听';
    if (rule(voice).broadcast && !admin && !has('broadcast')) {
      return '$voice · 广播，仅授权成员发言';
    }
    if (!canSpeak && !_s.listenOnly) return '$voice · 仅收听，重进频道可发言';
    if (!canSpeak) return '$voice · 仅收听';
    return _s.weakLink ? '$voice · 弱网 · 语音优先' : '$voice · 服务器转发';
  }

  void start(Session session) {
    _s = session;
    _connect();
  }

  void _send(Map<String, dynamic> msg) {
    if (_s.ended) return;
    try {
      _socket?.sink.add(jsonEncode(msg));
    } catch (_) {
      _lost(_socket);
    }
  }

  void command(
    String type, {
    String? channel,
    String? kind,
    String? to,
    String? member,
    String? seat,
    String? text,
    String? reply,
    String? id,
    String? secret,
  }) {
    if (!online) return;
    if ((type == 'voice' || type == 'text') &&
        channel != null &&
        locked.contains('$type:$channel') &&
        secret == null) {
      unawaited(_unlock(type, channel));
      return;
    }
    if (type != 'pulse') warning = null;
    if (type == 'voice') {
      if (archived.contains('voice:$channel')) {
        warn('该语音频道已归档。');
        return;
      }
      if (channel != null &&
          channel.isNotEmpty &&
          channel != voice &&
          full(channel)) {
        warn('语音频道已满，请选择其他频道。');
        return;
      }
      if (!_s.muted) _s.toggleMic();
      _repair?.cancel();
      _repairAttempts = 0;
      _wantedVoice = channel ?? '';
    }
    if (type == 'text') _wantedText = channel ?? '';
    _send({
      'type': type,
      'channel': ?channel,
      'kind': ?kind,
      'to': ?to,
      'member': ?member,
      'seat': ?seat,
      'text': ?text,
      'id': ?id,
      'secret': ?secret,
      'reply': ?reply,
      if (type == 'voice') 'publish': !_s.listenOnly && !quiet,
    });
  }

  void upload(String name, Uint8List bytes) {
    if (!canAttach) return;
    if (bytes.isEmpty || bytes.length > fileMiB * mib) {
      warn('文件大小应为 1 字节至 $fileMiB MiB。');
      return;
    }
    if (partTools) {
      _Transfer(this, name, bytes: bytes).start();
      return;
    }
    _send({
      'type': 'upload',
      'channel': text,
      'text': name,
      'data': base64Encode(bytes),
    });
  }

  void download(ChatLine line, bool preview) {
    if (has('noFiles')) {
      warn('身份组不可传输附件。');
      return;
    }
    if (!ready || line.file == null || _requested != null) return;
    if (_transfer != null) return;
    if (partTools) {
      _Transfer(
        this,
        line.text,
        file: line.file,
        messageID: line.id,
        preview: preview,
      ).start();
      return;
    }
    warning = null;
    _requested = line;
    _preview = preview;
    _downloadTimer = Timer(const Duration(seconds: 30), () {
      _clearDownload();
      warn('读取附件超时，请重试。');
    });
    _s._filesChanged();
    _send({'type': 'download', 'file': line.file});
  }

  void warn(String msg) {
    warning = msg;
    _s._refresh();
  }

  void _arm(WebSocketChannel socket, int seconds) {
    _watch?.cancel();
    _watch = Timer(Duration(seconds: seconds), () => _lost(socket));
  }

  Future<void> _connect() async {
    if (_s.ended || _socket != null) return;
    WebSocketChannel? ws;
    try {
      final uri = signalUri(_s.site).replace(path: '/v1/station');
      final socket = WebSocketChannel.connect(uri);
      ws = socket;
      _socket = socket;
      _arm(socket, 12);
      socket.stream
          .asyncMap((data) async {
            if (socket != _socket || _s.ended) return;
            _arm(socket, 40);
            await _event(jsonDecode(data as String) as Map<String, dynamic>);
          })
          .listen(
            (_) {},
            onError: (Object e) => _lost(socket),
            onDone: () => _lost(socket),
            cancelOnError: true,
          );
      await socket.ready;
      if (_socket != socket || _s.ended) return;
      _send({
        'type': 'login',
        'handoff': ?_handoff,
        'chat': true,
        'syncRead': true,
        'name': _s.name,
        'password': _password,
        'mode': mode,
        if (mode == 'login' && takeover && !_entered) 'takeover': true,
        if (mode != 'guest') 'secret': _secret,
        if (mode == 'recover') 'code': recoveryCode,
        'adminKey': _adminKey,
        'device': device,
        if (otp.isNotEmpty) 'otp': otp,
        'bindAdmin':
            bindAdmin &&
            _adminKey.isNotEmpty &&
            (mode == 'register' || mode == 'login'),
      });
    } catch (_) {
      _lost(ws);
    }
  }

  WebSocketChannel? _departing;
  Timer? _releaseOld;
  void _closeDeparting() {
    _releaseOld?.cancel();
    unawaited(_departing?.sink.close().catchError((_) {}));
    _departing = null;
  }

  void _lost(WebSocketChannel? socket, {bool handover = false}) {
    if (socket != _socket || _s.ended || _retry?.isActive == true) return;
    _socket = null;
    _repair?.cancel();
    _cancelAccount();
    _cancelInfo();
    online = false;
    _restoringCall = voice.isNotEmpty || _restoringCall;
    _pulse?.cancel();
    _watch?.cancel();
    if (handover) {
      _closeDeparting();
      _departing = socket;
      _releaseOld = Timer(const Duration(seconds: 10), _closeDeparting);
    } else {
      unawaited(socket?.sink.close().catchError((_) {}));
    }
    if (!_entered || _attempt >= 12) {
      _s.leave('常驻服连接失败。请检查服务器版本、HTTPS 证书和 /v1/station 转发。');
      return;
    }
    if (!_s.muted) _s.toggleMic();
    _seat = '';
    voice = '';
    text = '';
    members = [];
    _s.activity.resetRoster();
    _transfer?.disconnected();
    _clearDownload();
    for (final link in _s.peers.values) {
      unawaited(link.close());
    }
    _s.peers.clear();
    final delay = [1, 2, 4, 8, 10][_attempt.clamp(0, 4)];
    _attempt++;
    warn('连接中断，$delay 秒后重试。恢复时保持静音。');
    _retry = Timer(Duration(seconds: delay), _connect);
  }

  bool chatTools = false;
  ChatState get chat => _s.chat;
  String badge(String key) => chatTools ? chat.badge(key) : "";

  Future<void> _event(Map<String, dynamic> m) async {
    switch (m['type']) {
      case 'denied':
        if (_entered && (m['error'] as String).startsWith('昵称已在线')) {
          _lost(_socket);
          return;
        }
        _s.leave(m['error'] as String);
        return;
      case 'poke':
        _s.receivePoke(m['name'] as String, m['text'] as String);
        return;
      case 'info':
        final ms = m['rtt'] as int;
        final ip = m['ip'] as String?;
        final seconds = m['seconds'] as int;
        _pendingInfo
            .remove(m['member'])
            ?.complete(
              '到服务器延迟  ${ms > 0 ? "$ms ms" : "测量中"}\n在线时长  ${seconds ~/ 60} 分 ${seconds % 60} 秒\n登录 IP  ${ip == null
                  ? "仅本人或管理员可见"
                  : ip.isEmpty
                  ? "代理未提供"
                  : ip}',
            );
        return;
      case 'recovered':
        if (mode == 'recover') {
          final saved = await _saveCredentials();
          _s.leave(
            '密码已重置，恢复码已失效。请用新密码登录，并重新生成恢复码。${saved ? "" : "收藏更新失败，请重新收藏。"}',
          );
        }
        return;
      case 'accountResult':
        if (_account != null && !_account!.isCompleted) _account!.complete(m);
        return;
      case 'control':
        if (admin && _control != null && !_control!.isCompleted) {
          _control!.complete(AccessEditor(this, m));
        }
        return;
      case 'welcome':
        _closeDeparting();
        final acceptedSocket = _socket;
        _handoff = m['handoff'] as String?;
        channelTools = m['channelTools'] == true;
        resumeTools = m['resumeTools'] == true;
        partTools = m['partTools'] == true;
        if (mode == 'recover') {
          _s.leave('请先升级服务器以使用密码找回。');
          return;
        }
        readTools = m['readTools'] == true;
        managementTools = m['managementTools'] == true;
        bound = m['bound'] == true;
        otp = '';
        if (bound) _adminKey = '';
        accountTools = m['accountTools'] == true;
        hasRecovery = m['hasRecovery'] == true;
        accessTools = m['accessTools'] == true;
        registered = m['registered'] == true;
        if (mode != 'guest' && !registered) {
          _s.leave('此服务器不支持账号登录，请更新服务端。');
          return;
        }
        if (registered) mode = 'login';
        chatTools = m['chatTools'] == true;
        chat.self = m['self'] ?? '';
        await chat.inbox.load();
        if (_s.ended || _socket == null || acceptedSocket != _socket) return;
        memberTools = m['memberTools'] == true;
        voiceTools = m['voiceTools'] == true;
        layoutTools = m['layoutTools'] == true;
        final save = _entered ? null : onAccepted;
        if (save != null) {
          unawaited(
            save(SavedLogin.pack(_password, _secret))
                .then((ok) {
                  if (!ok && !_s.ended) warn('已连接，但本机收藏未能更新。');
                })
                .catchError((Object _) {
                  if (!_s.ended) warn('已连接，但本机收藏未能更新。');
                }),
          );
        }
        _entered = true;
        online = true;
        _attempt = 0;
        warning = null;
        _s.phase = Phase.active;
        admin = m['admin'] == true;
        _pulse = Timer.periodic(
          const Duration(seconds: 14),
          (_) => command('pulse'),
        );
        if (m['continued'] != true) {
          if (_wantedText.isNotEmpty) command('text', channel: _wantedText);
          if (_wantedVoice.isNotEmpty) command('voice', channel: _wantedVoice);
        }
      case 'state':
        archived = Set<String>.from(m['archived'] ?? []);
        final limits = m['limits'];
        historyLimit = limits?['lines'] ?? 100;
        fileMinutes = limits?['minutes'] ?? 60;
        final cap = limits?['fileMiB'];
        fileMiB = partTools && const [2, 5, 10].contains(cap) ? cap : 2;
        membersUpload = limits?['membersUpload'] == true;
        uploadsOff = limits?['uploadsOff'] == true;
        registrationClosed = m['closed'] == true;
        guests = m['guests'] ?? '';
        categories = Map<String, String>.from(m['categories'] ?? {});
        locked = Set<String>.from(m['locked'] ?? []);
        privateKeys = Set<String>.from(m['private'] ?? []);
        managed = Set<String>.from(m['managed'] ?? []);
        permit = Set<String>.from(m['permit'] ?? []);
        group = m['group'] ?? '';
        texts = List<String>.from(m['texts']);
        chat.prune(texts);
        voices = List<String>.from(m['voices']);
        readLayout(m);
        voiceRules.clear();
        final policies = m['voiceRules'];
        if (voiceTools && policies is Map) {
          for (final name in voices) {
            final item = policies[name];
            if (item is Map) voiceRules[name] = VoiceRule.fromJson(item);
          }
        }
        members = List<Map<String, dynamic>>.from(m['members']);
        _s.activity.station(members, _s.name, voices);
        final self = members.firstWhere((q) => q['name'] == _s.name);
        if (readTools) registered = self['registered'] == true;
        chat.inbox.remoteIndex(m['inbox']);
        _publishing = self['publish'] == true;
        final seat = self['seat'] as String;
        quiet = self['quiet'] == true;
        voice = self['voice'] as String;
        if (voice.isNotEmpty ||
            !voices.contains(_wantedVoice) ||
            locked.contains('voice:$_wantedVoice')) {
          _restoringCall = false;
        }
        final moved = _seat != seat;
        if (moved) {
          _repair?.cancel();
          if (!_s.muted) _s.toggleMic();
          _seat = seat;
        }
        if (moved || voice.isNotEmpty || !voices.contains(_wantedVoice)) {
          _wantedVoice = voice;
        }
        final socket = _socket;
        await _s._serializeMedia(() async {
          if (_s.ended || socket != _socket) return;
          final sources = {
            for (final member in members)
              if (voice.isNotEmpty &&
                  member['voice'] == voice &&
                  member['publish'] == true)
                member['seat'] as String: member['name'] as String,
          };
          // Do not overlap a new subscription with the old native receiver
          // for the same track ID, even when we return to the same room.
          final closing = <Future<void>>[];
          for (final key in _s.peers.keys.toList()) {
            if (moved || !sources.containsKey(key)) {
              closing.add(_s.peers.remove(key)!.close());
            }
          }
          if (closing.isNotEmpty) await Future.wait(closing);
          if (sources.isNotEmpty &&
              _s.beforeVoice != null &&
              !await _s.beforeVoice!()) {
            return;
          }
          for (final id in sources.keys) {
            if (_s.ended || socket != _socket) return;
            if (_s.peers.containsKey(id)) continue;
            final link = PeerLink(
              sources[id]!,
              (type, data) {
                if (socket == _socket && seat == _seat && type == 'offer') {
                  _send({
                    'type': 'offer',
                    'source': id,
                    'seat': seat,
                    'sdp': data['sdp'],
                  });
                }
              },
              (_) {},
              _voiceChanged,
            );
            link.adaptive = _s._adaptive;
            if (id != seat) _s._bindMix(link);
            _s.peers[id] = link;
            try {
              await link.openStation(
                id == seat ? (_s._processed ?? _s._mic) : null,
              );
            } catch (_) {
              link.fail();
            }
          }
        });
      case 'answer':
        if (_seat != m['seat']) return;
        final p = _s.peers[m['source']];
        try {
          // V7 uses "voice" for every remote track. Both native plugins
          // look up volume by track ID alone, so scope the remote MSID.
          final sdp = (m['sdp'] as String).replaceAllMapped(
            RegExp(r'(msid:[^\s]+ )voice(?=\r?\n)'),
            (match) => '${match[1]}vox-${m['source']}',
          );
          await p?.receive('answer', {'type': 'answer', 'sdp': sdp});
        } catch (_) {
          p?.fail();
        }
      case 'part':
        _transfer?.accept(m);
        return;
      case 'history':
        if (_transfer?.offline != true && text != m['channel']) {
          _transfer?.stop(cancel: true, refresh: false);
        }
        _clearDownload();
        text = m['channel'] as String;
        locked.remove('text:$text');
        if (_transfer?.offline != true || _transfer?.channel == text) {
          _wantedText = text;
          _transfer?.reconnect();
        }
        _s.history.clear();
        _s.messageCount++;
        for (final item in (m['items'] as List? ?? [])) {
          chat.add(ChatLine.station(item), live: false);
        }
        chat.entered(remote: m['inbox'] as Map?);
      case 'message':
        if (text == m['channel']) chat.add(ChatLine.station(m['item']));
      case 'update':
        if (text == m['channel']) {
          final item = ChatLine.station(m['item']);
          if (item.removed && _transfer?.messageID == item.id) {
            _transfer?.stop(refresh: false);
          }
          if (_requested?.id == item.id && item.removed) _clearDownload();
          chat.update(item);
        }
      case 'activity':
        if (texts.contains(m['channel'])) {
          chat.activity(
            m['channel'],
            m['id'],
            m['mention'] == true,
            fresh: m['new'] == true,
            removed: m['removed'] == true,
          );
        }
      case 'bandwidthAlert':
        warning = '出口持续高负载 · ${m["kbps"]} / ${m["limit"]} kbps，已优先保障语音。';
      case 'warning':
        _restoringCall = false;
        _clearDownload();
        warning = m['error'] as String;
      case 'download':
        if (_requested != null &&
            _requested!.file == m['file'] &&
            _requested!.text == m['name']) {
          _clearDownload();
          final name = m['name'] as String;
          final data = m['data'] as String;
          if (data.length <= 2796204 &&
              !RegExp(r'[\\/:\x00-\x1F]').hasMatch(name)) {
            try {
              _s._receiveFile(name, base64Decode(data), _preview);
            } on FormatException {
              warning = '附件格式无效。';
            }
          }
        }
      case 'alive':
        return;
    }
    _s._refresh();
  }

  void dispose() {
    _repair?.cancel();
    otp = '';
    recoveryCode = '';
    _cancelAccount();
    _cancelInfo();
    onAccepted = null;
    _closeDeparting();
    _handoff = null;
    _secret = '';
    requestPassword = null;
    _password = '';
    _adminKey = '';
    _retry?.cancel();
    _watch?.cancel();
    _pulse?.cancel();
    _transfer?.stop(refresh: false);
    _clearDownload();
    unawaited(_socket?.sink.close().catchError((_) {}));
    _socket = null;
  }
}

import 'package:crypto/crypto.dart' show sha256;
import 'chat_local_native.dart'
    if (dart.library.js_interop) 'chat_local_web.dart'
    as local_chat;
import 'photo.dart';
import 'dart:async';
import 'dart:typed_data';
import 'attachments.dart';
import 'dart:convert';
import 'rtc_native.dart' if (dart.library.js_interop) 'rtc_web.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'invitation.dart';
import 'media.dart';
import 'public_node.dart';
import 'lan_stub.dart' if (dart.library.io) 'lan_native.dart';

part 'station.dart';
part 'presence.dart';
part 'transfer.dart';
part 'access_editor.dart';
part 'member_mix.dart';
part 'chat.dart';
part 'chat_inbox.dart';

bool get canHost => desktopHost;

// Older coordinators only included the four-seat limit in previews.
const temporaryRoomCapacity = 5;
int _roomLimit(Object? value) =>
    value == temporaryRoomCapacity ? temporaryRoomCapacity : 4;

enum Phase { connecting, waiting, active, ended }

/// The visitor explicitly requests a lookup. Do not ask for audio or reserve a seat.
Future<String> previewInvitation(Invitation invitation) async {
  if (!invitation.browserSafe && invitation.pin == null) {
    return '请使用 HTTPS 或带指纹的局域网邀请。';
  }
  WebSocketChannel? socket;
  try {
    final ws = invitation.pin == null
        ? WebSocketChannel.connect(signalUri(invitation.site))
        : pinnedChannel(invitation.site, invitation.pin!);
    socket = ws;
    final responses = await Future.wait<dynamic>([
      ws.stream.first,
      ws.ready.then((_) {
        if (socket == ws) {
          ws.sink.add(
            jsonEncode({'type': 'preview', 'invite': invitation.key}),
          );
        }
      }),
    ], eagerError: true).timeout(const Duration(seconds: 8));
    final msg = jsonDecode(responses.first as String) as Map<String, dynamic>;
    if (msg['type'] != 'preview') {
      return switch (msg['code']) {
        'invite' => '邀请已失效，请房主更新链接。',
        'recovering' => '房主正在重连，请稍后再试。',
        _ => '此协调站暂不支持预览，仍可申请加入。',
      };
    }
    final count = msg['occupied'] as int, limit = msg['capacity'] as int;
    final lifetime = Duration(milliseconds: msg['remaining'] as int);
    final owner = msg['name'] as String;
    if (owner.length > 48 ||
        limit != _roomLimit(limit) ||
        count < 1 ||
        count > limit) {
      throw const FormatException();
    }
    final seconds = lifetime.inSeconds;
    final siteKind = msg['community'] == true ? '公益临时房 · ' : '';
    return '$siteKind房主 $owner · $count / $limit 人（含待审批）${count >= limit ? " · 已满" : ""}\n查询时邀请剩余 ${seconds ~/ 60} 分 ${seconds % 60} 秒。仅直连，成员可能看到彼此的 IP。';
  } catch (_) {
    return '预览失败，请检查网络、站点地址和最新邀请。';
  } finally {
    final ws = socket;
    socket = null;
    unawaited(ws?.sink.close().catchError((_) {}));
  }
}

class Session {
  final activity = PresenceLog();
  // Each session has one owner, either the Flutter room or the browser page.
  void Function()? onChanged;
  Future<bool> Function()? beforeVoice;
  Session(
    this.site,
    this.name, {
    this.guestKey,
    this.lanSite,
    this.pin,
    this.station,
    String? communityPass,
    String? hostKey,
  }) : _hostKey = hostKey,
       _communityPass = communityPass;
  String? _communityPass;
  String? _hostKey;
  final Station? station;
  bool get writable => station?.writable ?? peers.values.any((p) => p.writable);
  bool get canSpeak =>
      !recovering && !listenOnly && (station?.canSpeak ?? true);
  bool get publicRoom => site.scheme == 'https' && pin == null;
  bool get hasStun => _stun != null;
  String get directHint => publicRoom
      ? '已连接协调站，但部分成员未直连。请检查 UDP 或换网重试。本房间不使用中继。'
      : '部分成员未连通，请检查成员列表，尝试换网后重新加入。';
  final Uri? lanSite;
  final String? pin;
  String? localInvitation;
  final Uri site;
  final String name;
  final String? guestKey;
  bool get host => station == null && guestKey == null;
  String? invitation, notice, reason;
  Phase phase = Phase.connecting;
  int roomCapacity = temporaryRoomCapacity;
  final pending = <String, String>{};
  final peers = <String, PeerLink>{};
  bool _adaptive = false;
  set adaptive(bool on) {
    _adaptive = on;
    for (final peer in peers.values) {
      peer.adaptive = on;
    }
  }

  late final chat = ChatState(this);
  final history = <ChatLine>[];
  int messageCount = 0;
  void Function(String, Uint8List, String?)? onFile;
  String? fileWarning;
  late final files = DirectFiles(
    (id, bytes) async => await peers[id]?.sendBinary(bytes) ?? false,
    chat.directFile,
    _filesChanged,
    warnFile,
    _receiveFile,
  )..congested = () => weakLink;
  bool get weakLink => peers.values.any((p) => p.congested);
  int get limitMiB => station?.fileMiB ?? 10;
  String get shareNote => station == null
      ? '文件将直接共享给当前连接的成员，离房或 1 小时后停止共享。JPEG、PNG 会清理常见定位元数据，其他格式请自行检查。'
      : '单份上限 $limitMiB MiB。文件将上传到当前文字频道，最多保留 ${station!.fileDuration}。JPEG、PNG 会清理常见定位元数据，其他格式请自行检查。';
  bool get canAttach => station?.canAttach ?? files.ready;
  String get fileHint => station == null
      ? (files.ready ? '直连发送 · 10 MiB · 在线共享至多 1 小时' : '等待支持附件的成员连接（需 V8）')
      : station!.uploadsOff
      ? '服务器已暂停上传附件'
      : station!.membersUpload && !station!.registered && !station!.admin
      ? '仅注册账号可上传附件'
      : '上传频道 · $limitMiB MiB · 保留至多 ${station!.fileDuration}';
  void _filesChanged() {
    messageCount++;
    _refresh();
  }

  void warnFile(String msg) {
    if (station != null) {
      station!.warn(msg);
      return;
    }
    fileWarning = msg;
    _refresh();
  }

  // Snapshot the channel and peers before opening the system picker.
  void Function(String, Uint8List) prepareUpload() {
    final audience = peers.keys.toSet(), channel = station?.text;
    return (name, bytes) {
      if (ended) return;
      fileWarning = null;
      if (bytes.isEmpty ||
          bytes.length > limitMiB * mib ||
          !validFileName(name)) {
        warnFile('请检查文件名，选择不超过 $limitMiB MiB 的非空文件。');
        return;
      }
      final problem = blockedAttachment(name, bytes);
      if (problem != null) {
        warnFile(problem);
        return;
      }
      try {
        bytes = cleanPhoto(name, bytes);
      } on FormatException catch (e) {
        warnFile(e.message);
        return;
      }
      if (station != null) {
        if (channel != station!.text || !station!.ready) {
          warnFile('频道已切换，请重新选择附件。');
          return;
        }
        station!.upload(name, bytes);
      } else {
        unawaited(files.share(name, bytes, audience));
      }
    };
  }

  void _receiveFile(String name, Uint8List data, bool preview) {
    if (ended) return;
    if (!validFileName(name) || data.isEmpty || data.length > directLimit) {
      warnFile('附件名称或大小无效。');
      return;
    }
    final problem = blockedAttachment(name, data);
    if (problem != null) {
      warnFile(problem);
      return;
    }
    final mime = preview ? previewType(name, data) : null;
    if (preview && mime == null) {
      warnFile('仅可预览 1200 万像素以内的静态 PNG、JPEG 图片。');
      return;
    }
    onFile?.call(name, data, mime);
  }

  Iterable<(String, void Function()?)> fileActions(ChatLine m) sync* {
    final key = m.file!;
    if (station?._requested?.file == key) {
      yield ('读取中…', null);
      return;
    }
    final f = files.lookup(key);
    if (station == null && f == null) {
      yield ('共享已结束', null);
      return;
    }
    if (station != null &&
        m.expires * 1000 <= DateTime.now().millisecondsSinceEpoch) {
      yield ('已过期', null);
      return;
    }
    if (f != null && f.peer == null) {
      yield ('停止共享', () => files.forget(key));
      return;
    }
    final progress = files.progress(key);
    if (progress != null) {
      yield (files.paused ? '继续' : '暂停', files.togglePause);
      yield ('接收 $progress% · 取消', () => files.cancel());
      return;
    }
    void get(bool preview) {
      fileWarning = null;
      if (station == null) {
        files.request(key, preview);
      } else {
        station!.download(m, preview);
      }
    }

    final enabled = station == null
        ? !files.busy
        : station!.ready &&
              station!._requested == null &&
              station!.progress == null;
    if (imageName(f?.name ?? m.text)) {
      yield ('预览', enabled ? () => get(true) : null);
    }
    yield (station == null ? '接收' : '下载', enabled ? () => get(false) : null);
  }

  WebSocketChannel? _socket;
  MediaStream? _mic;
  MediaStream? _processed;
  void Function(MediaStream)? _route;
  MediaStream? get rawInput => _mic;
  MediaStreamTrack? get inputTrack => _mic?.getAudioTracks().firstOrNull;
  Future<void> _mediaQueue = Future.value();

  // A member joining during a device change must get the committed track.
  Future<void> _serializeMedia(Future<void> Function() operation) {
    final result = _mediaQueue.then((_) => operation());
    _mediaQueue = result.catchError((Object _) {});
    return result;
  }

  String? _stun;
  bool muted = true;
  bool get listenOnly => _mic == null;
  bool get ended => phase == Phase.ended;
  Timer? _deadline;

  void _refresh() {
    if (!ended) onChanged?.call();
  }

  void _send(String type, [Map<String, dynamic> body = const {}]) {
    if (!ended) _socket?.sink.add(jsonEncode({'type': type, ...body}));
  }

  Future<void> connect(bool useMic, {Map<String, dynamic>? audio}) async {
    if (_communityPass != null &&
        (!host ||
            site.origin != communitySite ||
            !publicRoom ||
            _hostKey != null ||
            station != null)) {
      leave('公益凭据仅可在指定协调站创建临时房。');
      return;
    }
    if (_hostKey != null && (!host || !publicRoom)) {
      leave('私人开房密钥只能用于 HTTPS 公网站点。');
      return;
    }
    if (host && !canHost) {
      leave('只有 Windows 桌面版可以开房。');
      return;
    }
    await memberMix.load();
    if (ended) return;
    if (useMic) {
      try {
        final stream = await navigator.mediaDevices.getUserMedia({
          'audio':
              audio ??
              {
                'echoCancellation': true,
                'noiseSuppression': true,
                'autoGainControl': true,
              },
          'video': false,
        });
        for (final track in stream.getAudioTracks()) {
          track.enabled = false;
        }
        if (ended || stream.getAudioTracks().isEmpty) {
          await _release(stream);
          if (ended) return;
          throw StateError('no mic');
        }
        _mic = stream;
      } catch (_) {
        notice = '麦克风不可用，已改为仅收听。授权后重新加入可发言。';
      }
    }
    if (ended) return;
    if (station != null) {
      station!.start(this);
      return;
    }
    await _openSocket();
  }

  String? _recoveryKey;
  bool recovering = false;
  Timer? _retryTimer, _recoveryLimit;
  int _attempt = 0;
  final _tags = <String, String>{};
  late final memberMix = MemberMix(
    site,
    name,
    station: station != null,
    invite: guestKey,
  );
  void _bindMix(PeerLink link) {
    if (link.name == name) return;
    link.gain = memberMix.get(link.name);
    link.onGain = (next) async {
      memberMix.remember(link.name, next);
      await memberMix.save();
      if (!ended && memberMix.failed) warnFile('未能保存成员音量，仅本次连接有效。');
    };
    link.onGainError = () {
      if (!ended) warnFile('无法恢复 ${link.name} 的本机音量，请检查音轨。');
    };
  }

  final _inviteAge = Stopwatch();
  int _inviteLifetime = 0;
  int get inviteSeconds =>
      ((_inviteLifetime - _inviteAge.elapsedMilliseconds) / 1000)
          .ceil()
          .clamp(0, 900)
          .toInt();
  bool get canInvite =>
      host && invitation != null && !recovering && inviteSeconds > 0;

  bool canRetry(PeerLink peer) =>
      !recovering &&
      _recoveryKey != null &&
      (peer.status == '未能直连' || peer.status == '连接中断') &&
      peers.entries.any((e) => e.value == peer && _tags[e.key] != null);
  void retryPeer(PeerLink peer) {
    if (!canRetry(peer)) return;
    final id = peers.entries.firstWhere((e) => e.value == peer).key;
    _send('retry', {'to': id, 'link': _tags[id]});
  }

  void checkNetwork({bool changed = false}) {
    if (ended || phase != Phase.active) return;
    if (station != null) {
      station!.checkNetwork(changed: changed);
    } else if (changed &&
        !recovering &&
        _recoveryKey != null &&
        _socket != null) {
      _lost(_socket);
    } else if (recovering && _socket == null && _retryTimer?.isActive == true) {
      _retryTimer!.cancel();
      unawaited(_openSocket());
    }
  }

  Future<void> _openSocket() async {
    if (ended) return;
    final WebSocketChannel ws;
    try {
      ws = !host && pin != null
          ? pinnedChannel(site, pin!)
          : WebSocketChannel.connect(signalUri(site));
    } catch (_) {
      _lost(null);
      return;
    }
    _socket = ws;
    _deadline = Timer(Duration(seconds: recovering ? 4 : 15), () => _lost(ws));
    // One ordered signalling stream per connection. Late events from an
    // abandoned transport must not terminate its replacement.
    ws.stream
        .asyncMap((data) async {
          if (ws == _socket && !ended) await _event(jsonDecode(data as String));
        })
        .listen(
          (_) {},
          onError: (Object _) => _lost(ws),
          onDone: () => _lost(ws),
          cancelOnError: true,
        );
    try {
      await ws.ready;
      if (ended || ws != _socket) return;
      if (recovering) {
        _send('resume', {'resume': _recoveryKey});
      } else {
        _send(host ? 'create' : 'join', {
          'name': name,
          'recover': true,
          if (host && _hostKey != null) 'hostKey': _hostKey,
          if (_communityPass != null) ...{
            'community': true,
            'pass': _communityPass,
          },
          if (!host) 'invite': guestKey,
        });
        _hostKey = null;
        _communityPass = null;
      }
    } catch (_) {
      _lost(ws);
    }
  }

  void _lost(WebSocketChannel? ws) {
    if (ended || _socket != ws) return;
    _socket = null;
    _deadline?.cancel();
    unawaited(ws?.sink.close().catchError((_) {}));
    if (_recoveryKey == null || phase != Phase.active) {
      leave(phase == Phase.connecting ? _connectionError : '协调连接已断开，请重新加入。');
      return;
    }
    if (!recovering) {
      recovering = true;
      if (!muted) toggleMic();
      pending.clear();
      _tags.clear();
      final old = peers.entries.toList();
      peers.clear();
      for (final entry in old) {
        files.leave(entry.key);
        unawaited(entry.value.close());
      }
      _recoveryLimit = Timer(
        const Duration(seconds: 18),
        () => leave('未能恢复连接，请用有效邀请重新加入或重新开房。'),
      );
      _refresh();
    }
    _retryTimer?.cancel();
    final delay = const [300, 800, 1500, 2500][_attempt.clamp(0, 3)];
    _attempt++;
    _retryTimer = Timer(Duration(milliseconds: delay), _openSocket);
  }

  String? get recoveryHint => recovering ? '连接中断，正在自动恢复… 麦克风已关闭。' : null;

  String get _connectionError => pin != null
      ? '局域网连接或证书校验失败。请检查同一 Wi-Fi、电脑防火墙和最新邀请链接。'
      : publicRoom
      ? '公网信令连接失败，请检查域名、HTTPS 证书和 Nginx WebSocket 转发。'
      : '无法连接协调站，请检查地址与服务状态。';

  void _publishInvite(Map<String, dynamic> msg) {
    final key = msg['invite'] as String;
    _inviteLifetime = msg['remaining'] as int? ?? 900000;
    _inviteAge
      ..reset()
      ..start();
    invitation = Invitation(lanSite ?? site, key, pin: pin).toString();
    if (lanSite != null) localInvitation = Invitation(site, key).toString();
  }

  void decide(String id, bool allow) {
    if (!host || pending.remove(id) == null) return;
    _send(allow ? 'accept' : 'reject', {'to': id});
    _refresh();
  }

  void renew() {
    if (host && !recovering) _send('renew');
  }

  Future<void> _event(Map<String, dynamic> msg) async {
    if (ended) return;
    final type = msg['type'] as String;
    final id = msg['id'] as String? ?? '';
    switch (type) {
      case 'replaced':
        leave('本次连接已在其他会话恢复。');
        return;
      case 'error':
        leave(
          {
                'expired': '恢复凭据已失效，房间可能已结束，请重新加入。',
                'invite': '邀请已失效，请房主重新生成。',
                'full': '房间已满，最多 ${_roomLimit(msg['capacity'])} 人（含房主和待审批成员）。',
                'duplicate': '昵称已被使用，请换一个。',
                'name': '昵称长度应为 1～24 个字符。',
                'rejected': '房主未同意此次加入。',
                'desktop_only': '请从 Windows 桌面版开房。',
                'community_off': '协调站未开启公益开房，请联系站长。',
                'community_key': '公益凭据无效，需导入新版签名凭据。',
                'community_expired': '公益凭据已过期，请导入有效的 .voxpass 文件。',
                'community_full': '公益房名额已满，请稍后再试。',
                'community_timeout': '公益临时房已达 8 小时，或独处超过 20 分钟。请重新开房。',
                'rate_limit': '开房太频繁或同一网络已有 2 间公益房，请稍后再试。',
                'proxy_ip': '协调站缺少反向代理真实 IP 设置，请联系站长。',
                'host_key': '私人开房密钥不正确，请确认协调站地址和当前密钥。访客无需密钥。',
                'room_limit': '协调站房间已满，请稍后重试。',
              }[msg['code']] ??
              '操作未被允许。',
        );
        return;
      case 'ended':
        leave('房主已结束本次会话。');
        return;
      case 'waiting':
        phase = Phase.waiting;
        _deadline?.cancel();
        _deadline = Timer(
          const Duration(minutes: 2),
          () => leave('等待批准超时，请重试。'),
        );
      case 'created':
      case 'joined':
      case 'resumed':
        activity.resetRoster();
        roomCapacity = _roomLimit(msg['capacity']);
        _deadline?.cancel();
        _recoveryLimit?.cancel();
        _retryTimer?.cancel();
        _attempt = 0;
        recovering = false;
        _recoveryKey = msg['resume'] as String?;
        if (type == 'resumed') notice = '连接已恢复，正在重新直连。需要发言请重新开麦。';
        if (id.isNotEmpty) chat.self = id;
        phase = Phase.active;
        if (msg['stun'] != null && !validStun(msg['stun'])) {
          leave('协调站下发的 STUN 地址无效。');
          return;
        }
        _stun = msg['stun'];
        if (host) _publishInvite(msg);
      case 'renewed':
        _publishInvite(msg);
      case 'request':
        pending[id] = msg['name'];
      case 'left':
        activity.left(id);
        pending.remove(id);
        _tags.remove(id);
        files.leave(id);
        await peers.remove(id)?.close();
      case 'peer':
      case 'offerTo':
        final remote = msg['name'] as String;
        activity.peer(id, remote, incoming: type == 'offerTo');
        final tag = msg['link'] as String?;
        final old = peers.remove(id);
        if (old != null) {
          files.leave(id);
          await old.close();
          if (ended || recovering) return;
        }
        if (tag != null) {
          _tags[id] = tag;
        } else {
          _tags.remove(id);
        }
        late final PeerLink link;
        link = PeerLink(
          remote,
          (kind, data) {
            if (peers[id] == link) {
              _send(kind, {'to': id, 'data': data, 'link': ?tag});
            }
          },
          (text) => chat.legacy(id, remote, text),
          _refresh,
        );
        link.adaptive = _adaptive;
        _bindMix(link);
        link.onOpen = () {
          files.hello(id);
          chat.hello(link);
        };
        link.onClose = () => files.leave(id);
        link.onBinary = (data) {
          if (peers[id] != link) return;
          if (data.isNotEmpty && data.first == 3) {
            chat.receive(id, link, data);
          } else if (data.isNotEmpty && data.first == 2 && data.length <= 641) {
            receivePoke(
              remote,
              utf8.decode(data.sublist(1), allowMalformed: true),
            );
          } else {
            files.handle(id, data);
          }
        };
        peers[id] = link;
        _refresh();
        try {
          await _serializeMedia(() async {
            if (!ended && peers[id] == link) {
              if (beforeVoice != null && !await beforeVoice!()) return;
              if (ended || peers[id] != link) return;
              await link.open(_processed ?? _mic, _stun, type == 'offerTo');
            }
          });
        } catch (_) {
          link.fail();
        }
      case 'ice':
      case 'offer':
      case 'answer':
        if (_tags[id] != msg['link']) return;
        final link = peers[id];
        try {
          await link?.receive(type, msg['data']);
        } catch (_) {
          link?.fail();
        }
    }
    _refresh();
  }

  Future<void> _swapSenders(
    MediaStreamTrack track,
    MediaStreamTrack original,
  ) async {
    final changed = <PeerLink>[];
    try {
      for (final link in peers.values.toList()) {
        await link.replaceMic(track);
        changed.add(link);
      }
      if (ended) throw StateError('Session closed');
    } catch (_) {
      if (!ended) {
        try {
          for (final link in changed) {
            await link.replaceMic(original);
          }
        } catch (_) {
          leave('麦克风恢复失败，请重新加入。');
        }
      }
      rethrow;
    }
  }

  // Web Audio owns the optional output. Switch all senders as a unit while
  // preserving the raw microphone for device selection and muting.
  Future<void> routeInput(
    MediaStream? output,
    void Function(MediaStream)? route,
  ) => _serializeMedia(() async {
    final raw = _mic;
    if (ended || raw == null) throw StateError('No microphone');
    route?.call(raw);
    final next = (output ?? raw).getAudioTracks().first;
    if (output != null) next.enabled = false;
    await _swapSenders(next, (_processed ?? raw).getAudioTracks().first);
    _processed = output;
    _route = route;
    next.enabled = !muted;
  });

  Future<void> replaceInput(
    Map<String, dynamic> constraints, {
    required bool differentDevice,
  }) async {
    if (ended || listenOnly) throw StateError('No microphone');
    final next = await navigator.mediaDevices.getUserMedia({
      'audio': constraints,
      'video': false,
    });
    try {
      final track = next.getAudioTracks().first;
      track.enabled = false;
      await _serializeMedia(() async {
        final previous = _mic;
        if (ended || previous == null) throw StateError('Session closed');
        if (_processed == null) {
          await _swapSenders(track, previous.getAudioTracks().first);
        } else {
          _route!(next);
        }
        if (differentDevice) muted = true;
        track.enabled = !muted;
        _processed?.getAudioTracks().first.enabled = !muted;
        _mic = next;
        await _release(previous);
        _refresh();
      });
    } finally {
      if (_mic != next) await _release(next);
    }
  }

  void Function(String, String)? onPoke;
  DateTime? _lastPoke;
  void receivePoke(String sender, String message) {
    if (ended ||
        message.trim().isEmpty ||
        message.runes.length > 160 ||
        RegExp(r'[\x00-\x1f]').hasMatch(message)) {
      return;
    }
    final now = DateTime.now();
    if (_lastPoke != null && now.difference(_lastPoke!).inSeconds < 3) return;
    _lastPoke = now;
    onPoke?.call(sender, message);
  }

  Future<void> poke(
    String name,
    PeerLink? peer,
    String message, {
    String? member,
  }) async {
    message = message.trim();
    if (ended || message.isEmpty || message.runes.length > 160) return;
    if (station != null) {
      if (!station!.memberTools || member == null) {
        station!.warn('请升级常驻服到 V10。');
        return;
      }
      station!.command('poke', to: name, member: member, text: message);
    } else if (peer == null ||
        !await peer.sendBinary(
          Uint8List.fromList([2, ...utf8.encode(message)]),
        )) {
      warnFile('未能发送提醒，请检查直连状态。');
    }
  }

  Future<String> connectionInfo(
    PeerLink? peer,
    String name,
    String? member,
  ) async {
    final lines = <String>[];
    if (station != null) {
      lines.add('常驻服  ${site.authority}');
      lines.add(await station!.details(name, member));
    } else {
      lines.add('临时房 · 点对点直连');
    }
    if (peer != null) {
      lines.add(await peer.diagnostics(direct: station == null));
    }
    return lines.join('\n');
  }

  bool blockedMic = false;
  void shortcutMute() {
    if (pushMode) {
      hold(false);
      blockedMic = !blockedMic;
      _refresh();
    } else if (canSpeak || !muted) {
      toggleMic();
    }
  }

  bool pushMode = false;
  void setPushMode(bool next) {
    if (!muted) toggleMic();
    blockedMic = false;
    pushMode = next;
    _refresh();
  }

  void hold(bool down) {
    if (!pushMode || ended || (down && (!canSpeak || blockedMic))) return;
    if (muted == down) toggleMic();
  }

  void toggleMic() {
    if ((!canSpeak && muted) || ended || listenOnly) return;
    muted = !muted;
    _processed?.getAudioTracks().first.enabled = !muted;
    for (final t in _mic!.getAudioTracks()) {
      t.enabled = !muted;
    }
    _refresh();
  }

  Future<void> send(String text, {String reply = ''}) async {
    text = text.trim();
    if (text.isEmpty || text.length > 1000 || ended) return;
    if (station != null) {
      station!.command(
        'message',
        channel: station!.text,
        text: text,
        reply: reply.isEmpty ? null : reply,
      );
    } else {
      await chat.directSend(text, reply);
    }
  }

  Future<void> _release(MediaStream stream) async {
    for (final track in stream.getTracks()) {
      try {
        track.enabled = false;
        await track.stop();
      } catch (_) {}
    }
    try {
      await stream.dispose();
    } catch (_) {}
  }

  void leave([String? message]) {
    if (ended) return;
    if (station == null &&
        !recovering &&
        (phase == Phase.active || phase == Phase.waiting)) {
      try {
        _send('leave');
      } catch (_) {}
    }
    activity.clear();
    chat.inbox.dispose();
    phase = Phase.ended;
    _retryTimer?.cancel();
    _recoveryLimit?.cancel();
    _recoveryKey = null;
    _inviteAge.stop();
    _tags.clear();
    _hostKey = null;
    _communityPass = null;
    reason = message;
    onPoke = null;
    files.dispose();
    onFile = null;
    station?.dispose();
    _deadline?.cancel();
    if (_mic != null) unawaited(_release(_mic!));
    _mic = null;
    _processed?.getAudioTracks().first.enabled = false;
    _processed = null;
    _route = null;
    for (final link in peers.values) {
      unawaited(link.close());
    }
    peers.clear();
    pending.clear();
    history.clear();
    invitation = null;
    localInvitation = null;
    unawaited(_socket?.sink.close().catchError((_) {}));
    onChanged?.call();
  }

  void dispose() {
    onChanged = null;
    leave();
  }
}

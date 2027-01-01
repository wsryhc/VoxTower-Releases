import 'dart:async';
import 'dart:typed_data';
import 'link_quality.dart';
import 'rtc_native.dart' if (dart.library.js_interop) 'rtc_web.dart';

typedef Signal = void Function(String type, Map<String, dynamic> payload);

/// On flutter_webrtc 1.8.0 for Windows, close removes the native connection
/// from its registry. Dispose must run first while it can detach the observer.
/// Other platforms keep their normal close-then-dispose order.
Future<void> releasePeerConnection(RTCPeerConnection pc) async {
  final first = desktopHost ? pc.dispose : pc.close;
  final last = desktopHost ? pc.close : pc.dispose;
  try {
    await first();
  } catch (_) {
    // A failed signaling attempt can already have torn down the channel.
  }
  try {
    await last();
  } catch (_) {
    // The second operation is also best-effort after a remote disconnect.
  }
}

class PeerGain {
  const PeerGain({this.level = 100, this.muted = false})
    : assert(level >= 1 && level <= 100);
  final int level;
  final bool muted;
  int get effective => muted ? 0 : level;
  PeerGain withVolume(int value) => value <= 0
      ? PeerGain(level: level, muted: true)
      : PeerGain(level: value.clamp(1, 100));
}

/// One link per remote member. The server selects exactly one offerer.
class PeerLink {
  PeerLink(this.name, this.signal, this.onText, this.changed);

  final String name;
  final Signal signal;
  final void Function(String) onText;
  final void Function() changed;
  RTCPeerConnection? _pc;
  RTCRtpSender? _sender;
  final _budget = VoiceBudget();
  Timer? _network;
  bool _measuring = false;
  int? _applied;
  bool _adaptive = false, _setting = false;
  set adaptive(bool value) {
    _adaptive = value;
    unawaited(_syncCap());
  }

  Future<void> _syncCap() async {
    if (_setting || _closed || _sender == null) return;
    _setting = true;
    try {
      while (!_closed && _sender != null) {
        final target = _adaptive ? _budget.cap : 64000;
        if (_applied == target || (_applied == null && target == 64000)) return;
        if (!await applyVoiceCap(_sender!, target)) return;
        _applied = target;
      }
    } catch (_) {
      // Leave platform defaults in place if dynamic caps aren't supported.
    } finally {
      _setting = false;
    }
  }

  bool get congested => connected && _budget.level != 0;
  void _watchNetwork(RTCPeerConnection pc) {
    _network ??= Timer.periodic(const Duration(seconds: 5), (_) async {
      final sender = _sender;
      if (_measuring || _closed || !connected || sender == null) return;
      _measuring = true;
      try {
        final stats = await pc.getStats();
        if (_closed || !connected || sender != _sender) return;
        num? rtt, loss, jitter;
        num? sample(dynamic value) {
          final n = value is num ? value : num.tryParse(value.toString());
          return n != null && n.isFinite && n >= 0 ? n : null;
        }

        for (final r in stats) {
          final v = r.values;
          if (r.type == 'remote-inbound-rtp') {
            rtt = sample(v['roundTripTime']) ?? rtt;
            loss = sample(v['fractionLost']);
            jitter = sample(v['jitter']);
          } else if (r.type == 'candidate-pair' &&
              v['state'] == 'succeeded' &&
              (v['nominated'] == true || v['selected'] == true)) {
            rtt ??= sample(v['currentRoundTripTime']);
          }
        }
        final transition = _budget.observe(
          rtt: rtt,
          loss: loss,
          jitter: jitter,
        );
        if (transition) changed();
        await _syncCap();
      } catch (_) {
        // A platform can omit stats or reject dynamic caps. Keep the call.
      } finally {
        _measuring = false;
      }
    });
  }

  RTCDataChannel? _chat;
  void Function(Uint8List)? onBinary;
  void Function()? onOpen, onClose;

  Future<bool> sendBinary(Uint8List data) async {
    if (!writable || _closed) return false;
    try {
      await _chat!.send(RTCDataChannelMessage.fromBinary(data));
      return true;
    } catch (_) {
      return false;
    }
  }

  void Function()? _releaseAudio;
  final _earlyIce = <RTCIceCandidate>[];
  bool _hasRemote = false;
  bool _closed = false;
  bool connected = false;
  bool chatTools = false;
  void Function(bool)? onSpeaking;
  final _activityEvents = StreamController<bool>.broadcast(sync: true);
  Stream<bool> get activity => _activityEvents.stream;
  final _meter = VoiceMeter();
  bool? _meterReady;
  bool get hasNativeMeter => _meterReady == true;
  void _activity(bool value) {
    if (speaking == value) return;
    speaking = value;
    if (onSpeaking != null) {
      onSpeaking!(value);
    } else if (!_activityEvents.isClosed) {
      _activityEvents.add(value);
    }
  }

  bool speaking = false, _sampling = false;
  PeerGain gain = const PeerGain();
  Future<void> Function(PeerGain)? onGain;
  void Function()? onGainError;
  int get volume => gain.effective;
  int _silence = 0;
  Timer? _levels;
  bool _listening = false;
  bool _hidden = false;
  bool _inactive = false;
  bool get samplingPaused => _hidden && _levels == null;

  // Keep ICE, audio, PTT and data channels alive even when no UI is visible.
  void setMeterVisibility({required bool hidden, required bool inactive}) {
    if (_closed || (_hidden == hidden && _inactive == inactive)) return;
    _hidden = hidden;
    _inactive = inactive;
    _levels?.cancel();
    _levels = null;
    final pc = _pc;
    if (!_listening || pc == null) return;
    if (_hidden) {
      _silence = 0;
      speaking = false;
      _lastEnergy = _lastTime = null;
      return;
    }
    // Discard old peaks accumulated before minimization.
    if (_meterReady == true) _meter.read();
    _startMeter(pc);
  }

  double? _lastEnergy, _lastTime;
  // Native playout can start before the first stable decoded frames. Hold the
  // new receiver briefly, then fade once. Never buffer packets or delay speech
  // on subsequent push-to-talk activations.
  static const _native = !bool.fromEnvironment('dart.library.js_interop');
  int _gainGeneration = 0;
  double _openingGain = _native ? 0 : 1;
  Future<void> _restoreGain(RTCPeerConnection pc) async {
    if (!_listening || (!_native && volume == 100)) return;
    final generation = ++_gainGeneration;
    try {
      if (_openingGain < 1) {
        for (final step in [0.2, 0.5, 0.8, 1.0]) {
          await Future<void>.delayed(
            Duration(milliseconds: step == 0.2 ? 80 : 20),
          );
          if (_closed || !connected || generation != _gainGeneration) return;
          _openingGain = step;
          await adjustPeer(pc, volume / 100 * step);
        }
        return;
      }
      await adjustPeer(pc, volume / 100);
    } catch (_) {
      if (_closed || !connected || generation != _gainGeneration) return;
      _openingGain = 1;
      try {
        await adjustPeer(pc, volume / 100);
      } catch (_) {
        if (!_closed && connected) onGainError?.call();
      }
    }
  }

  Future<bool> setVolume(int value) async {
    final pc = _pc;
    if (_closed || pc == null || !connected) return false;
    ++_gainGeneration;
    _openingGain = 1;
    try {
      await adjustPeer(pc, value.clamp(0, 100) / 100);
      if (_closed) return false;
      gain = gain.withVolume(value);
      changed();
      await onGain?.call(gain);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _listen(RTCPeerConnection pc) {
    _releaseAudio = attachAudio(pc, () => volume / 100 * _openingGain);
    _listening = true;
    if (!_hidden) _startMeter(pc);
  }

  void _startMeter(RTCPeerConnection pc) {
    _levels = Timer.periodic(Duration(milliseconds: _inactive ? 900 : 450), (
      timer,
    ) async {
      if (_closed || _sampling || timer != _levels) return;
      if (!connected) {
        _activity(false);
        reportLevel(pc, 0);
        return;
      }
      // The Windows meter does no allocation or platform messaging after setup.
      if (_meterReady == true) {
        _reportActivity(pc, _meter.read());
        return;
      }
      _sampling = true;
      double level = 0;
      try {
        _meterReady ??= await _meter.attach(pc);
        if (_closed || timer != _levels) return;
        if (_meterReady == true) {
          level = _meter.read();
        } else {
          for (final r in await pc.getStats()) {
            if (r.type != 'inbound-rtp') continue;
            final v = r.values;
            final instant = v['audioLevel'];
            if (instant is num) level = instant.toDouble();
            final energy = v['totalAudioEnergy'],
                time = v['totalSamplesDuration'];
            if (energy is num && time is num) {
              if (_lastTime != null &&
                  time > _lastTime! &&
                  (energy - _lastEnergy!) / (time - _lastTime!) > .000225) {
                if (level <= .015) level = .016;
              }
              _lastEnergy = energy.toDouble();
              _lastTime = time.toDouble();
            }
          }
        }
      } catch (_) {
        return;
      } finally {
        _sampling = false;
      }
      if (!_closed && timer == _levels) _reportActivity(pc, level);
    });
  }

  void _reportActivity(RTCPeerConnection pc, double level) {
    _silence = level > .015 ? 0 : _silence + 1;
    final next = _silence == 0 || (speaking && _silence < 2);
    reportLevel(pc, level);
    _activity(next);
  }

  String status = '正在直连';
  Timer? _timeout;

  bool get writable => _chat?.state == RTCDataChannelState.RTCDataChannelOpen;

  // The SFU is ICE-lite and supplies a public candidate with its answer.
  // The client initiates checks. Never exchange candidates with other members.
  Future<void> openStation(MediaStream? input) async {
    final pc = await createPeerConnection({
      'sdpSemantics': 'unified-plan',
      'iceServers': <dynamic>[],
    });
    if (_closed) {
      await releasePeerConnection(pc);
      return;
    }
    _pc = pc;
    status = '连接语音服务器';
    _timeout = Timer(const Duration(seconds: 18), () {
      if (!connected && !_closed) {
        status = '语音连接失败';
        changed();
      }
    });
    pc.onConnectionState = (state) {
      if (_closed) return;
      connected =
          state == RTCPeerConnectionState.RTCPeerConnectionStateConnected;
      if (connected) {
        _timeout?.cancel();
        unawaited(_restoreGain(pc));
        status = '语音已连接';
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        status = '语音连接失败';
      }
      changed();
    };
    if (input != null) {
      _sender = await pc.addTrack(input.getAudioTracks().first, input);
      if (!_closed) _watchNetwork(pc);
    } else {
      _listen(pc);
      await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
    }
    if (!_closed) await _describe(await stationOffer(pc, input == null));
  }

  /// Cumulative inbound RTP audio packet count for connection diagnostics.
  Future<String> diagnostics({required bool direct}) async {
    try {
      final stats = await _pc?.getStats();
      if (stats == null || _closed) return '未连接';
      final reports = {for (final r in stats) r.id: r.values};
      final lines = <String>[
        if (_sender != null)
          congested
              ? '弱网 · 语音优先${_applied == _budget.cap ? " · 码率上限 ${_budget.cap ~/ 1000} kbps" : ""}'
              : '语音带宽 · 自动',
      ];
      final transport = stats.where((r) => r.type == 'transport').firstOrNull;
      final selected = transport?.values['selectedCandidatePairId'];
      final fallback = stats
          .where(
            (r) =>
                r.type == 'candidate-pair' &&
                r.values['state'] == 'succeeded' &&
                (r.values['nominated'] == true || r.values['selected'] == true),
          )
          .firstOrNull;
      final pair = reports[selected] ?? fallback?.values;
      final ms = pair?['currentRoundTripTime'];
      if (ms is num) {
        lines.add('${direct ? "直连延迟" : "本机至语音服务器"}  ${(ms * 1000).round()} ms');
      }
      if (direct) {
        final remote = reports[pair?['remoteCandidateId']];
        final ip = remote?['address'] ?? remote?['ip'];
        lines.add('对端 IP  ${ip is String && ip.isNotEmpty ? ip : "平台未提供"}');
      }
      for (final r in stats.where((r) => r.type == 'inbound-rtp')) {
        final v = r.values;
        final jitter = v['jitter'];
        if (jitter is num) lines.add('接收抖动  ${(jitter * 1000).round()} ms');
        if (v['packetsReceived'] != null) {
          lines.add(
            '收到 ${v["packetsReceived"]} 包 · 丢失 ${v["packetsLost"] ?? "—"} 包',
          );
        }
      }
      return lines.isEmpty ? status : lines.join('\n');
    } catch (_) {
      return '音轨统计暂不可用';
    }
  }

  Future<int> receivedAudioPackets() async {
    final reports = await _pc?.getStats();
    if (reports == null) return 0;
    var packets = 0;
    for (final r in reports) {
      if (r.type == 'inbound-rtp' &&
          (r.values['kind'] ?? r.values['mediaType']) == 'audio') {
        packets += (r.values['packetsReceived'] as num?)?.toInt() ?? 0;
      }
    }
    return packets;
  }

  Future<void> open(MediaStream? mic, String? stun, bool initiator) async {
    _timeout = Timer(Duration(seconds: stun == null ? 12 : 25), () {
      if (!connected && !_closed) fail();
    });
    final pc = await createPeerConnection({
      'sdpSemantics': 'unified-plan',
      'iceServers': [
        if (stun != null) {'urls': stun},
      ],
    });
    if (_closed) {
      await releasePeerConnection(pc);
      return;
    }
    _pc = pc;
    pc.onIceCandidate = (candidate) {
      if (!_closed && candidate.candidate?.isNotEmpty == true) {
        signal('ice', candidate.toMap());
      }
    };
    pc.onConnectionState = (state) {
      if (_closed) return;
      connected =
          state == RTCPeerConnectionState.RTCPeerConnectionStateConnected;
      if (connected) {
        _timeout?.cancel();
        unawaited(_restoreGain(pc));
        status = stun == null ? '已连接' : '已连接 · 直连';
      } else if (state ==
              RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        status = '连接中断';
      }
      changed();
    };
    pc.onDataChannel = _attach;
    _listen(pc);
    if (mic != null) {
      _sender = await pc.addTrack(mic.getAudioTracks().first, mic);
      if (!_closed) _watchNetwork(pc);
    } else if (initiator) {
      await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
    }
    if (initiator && !_closed) {
      _attach(
        await pc.createDataChannel(
          'text',
          RTCDataChannelInit()..ordered = true,
        ),
      );
      await _describe(await pc.createOffer());
    }
  }

  Future<void> replaceMic(MediaStreamTrack track) async {
    final sender = _sender;
    if (!_closed && sender != null) await swapTrack(sender, track);
  }

  void _attach(RTCDataChannel channel) {
    if (_closed || _chat != null || channel.label != 'text') {
      unawaited(channel.close());
      return;
    }
    _chat = channel;
    channel.onDataChannelState = (state) {
      if (_closed) return;
      if (writable) onOpen?.call();
      if (state == RTCDataChannelState.RTCDataChannelClosed) onClose?.call();
      changed();
    };
    channel.onMessage = (msg) {
      if (!_closed && msg.isBinary) onBinary?.call(msg.binary);
      if (!_closed &&
          !msg.isBinary &&
          msg.text.length <= 1000 &&
          msg.text.trim().isNotEmpty) {
        onText(msg.text);
      }
    };
    if (writable) onOpen?.call();
    changed();
  }

  Future<void> _describe(RTCSessionDescription desc) async {
    if (_closed) return;
    await _pc!.setLocalDescription(desc);
    if (!_closed) signal(desc.type!, desc.toMap());
  }

  Future<void> receive(String kind, Map<String, dynamic> data) async {
    final pc = _pc;
    if (pc == null || _closed) return;
    if (kind == 'ice') {
      final ice = RTCIceCandidate(
        data['candidate'],
        data['sdpMid'],
        data['sdpMLineIndex'],
      );
      if (_hasRemote) {
        await pc.addCandidate(ice);
      } else if (_earlyIce.length < 128) {
        _earlyIce.add(ice);
      }
      return;
    }
    if (_hasRemote || data['type'] != kind) return;
    await pc.setRemoteDescription(RTCSessionDescription(data['sdp'], kind));
    _hasRemote = true;
    for (final ice in _earlyIce) {
      await pc.addCandidate(ice);
    }
    _earlyIce.clear();
    if (kind == 'offer' && !_closed) await _describe(await pc.createAnswer());
  }

  Future<bool> sendText(String text) async {
    if (!writable || _closed) return false;
    try {
      await _chat!.send(RTCDataChannelMessage(text));
      return true;
    } catch (_) {
      return false;
    }
  }

  void fail() {
    if (_closed) return;
    status = '未能直连';
    connected = false;
    changed();
  }

  Future<void>? _closing;
  Future<void> close() => _closing ??= _dispose();

  Future<void> _dispose() async {
    _closed = true;
    _network?.cancel();
    _levels?.cancel();
    _levels = null;
    _timeout?.cancel();
    _timeout = null;
    _listening = false;
    _releaseAudio?.call();
    _releaseAudio = null;
    unawaited(_activityEvents.close());
    onSpeaking = null;
    onGain = null;
    onGainError = null;
    onBinary = null;
    onOpen = null;
    onClose = null;
    final pc = _pc;
    if (pc != null) {
      pc.onConnectionState = null;
      pc.onIceCandidate = null;
      pc.onDataChannel = null;
    }
    final channel = _chat;
    try {
      channel?.onDataChannelState = null;
      channel?.onMessage = null;
      await channel?.close();
    } catch (_) {}
    await _meter.close();
    _pc = null;
    _chat = null;
    _sender = null;
    _earlyIce.clear();
    if (pc != null) await releasePeerConnection(pc);
  }
}

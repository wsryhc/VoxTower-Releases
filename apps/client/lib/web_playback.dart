part of 'rtc_web.dart';

final playback = WebPlayback();

// package:web exposes HTMLMediaElement.setSinkId, but not AudioContext's.
extension type _SinkContext(JSObject _) implements JSObject {
  external JSPromise<JSAny?> setSinkId(String id);
}

web.WaveShaperNode peakLimiter(web.AudioContext ctx) {
  final limiter = ctx.createWaveShaper();
  final curve = Float32List(4097);
  for (int i = 0; i < curve.length; i++) {
    final x = i / 2048 - 1;
    final excess = x.abs() - 0.8;
    curve[i] = excess <= 0 ? x : x.sign * (0.8 + excess / (1 + 5 * excess));
  }
  limiter.curve = curve.toJS;
  return limiter;
}

/// Room-local playback. The default path stays on the browser's audio element.
/// Only an explicit boost routes the remote streams through Web Audio.
class WebPlayback {
  final _meterLevels = <RTCPeerConnection, double>{};
  final _levels = <RTCPeerConnection, double>{};
  final _individual = <web.HTMLAudioElement, web.GainNode>{};
  void adjustPeer(RTCPeerConnection pc, double value) {
    final audio = _tracks.keys.firstWhere((e) => _tracks[e] == pc);
    _levels[pc] = value;
    _route(audio);
  }

  final _tracks = <web.HTMLAudioElement, RTCPeerConnection>{};
  final _sources = <web.HTMLAudioElement, web.MediaStreamAudioSourceNode>{};
  web.AudioContext? _context;
  web.GainNode? _gain;
  web.AnalyserNode? _input;
  final _samples = Float32List(4096).toJS;
  double _percent = 100;
  bool deaf = false;
  void muteOutput(bool value) {
    deaf = value;
    _apply(_percent);
  }

  int _request = 0;
  Timer? _meter;
  bool _sampling = false;
  String _sink = '';
  int _generation = 0;
  bool _listed = false;
  web.HTMLSelectElement? get _outputs =>
      _el('output-device') as web.HTMLSelectElement?;

  void _outputWarning(String text) {
    _el('output-warning')
      ?..textContent = text
      ..hidden = text.isEmpty.toJS;
  }

  void Function(String, String)? onOutput;
  void restore(String id, int volume) {
    _sink = id;
    unawaited(setVolume(volume.toDouble()));
  }

  void bindOutput() {
    final select = _outputs;
    if (select == null) return;
    _el('output-row')?.hidden = false.toJS;
    _el('refresh-output')?.onclick = ((web.Event _) => unawaited(
      _listOutputs(),
    )).toJS;
    select.onchange = ((web.Event _) => unawaited(
      _switchOutput(select.value, remember: true),
    )).toJS;
  }

  void listOutputsOnce() {
    if (_listed) return;
    _listed = true;
    unawaited(_listOutputs());
  }

  Future<void> _listOutputs() async {
    final select = _outputs;
    if (select == null || select.disabled) return;
    final generation = _generation;
    try {
      final devices = await web.window.navigator.mediaDevices
          .enumerateDevices()
          .toDart;
      if (generation != _generation || select.disabled) return;
      select.textContent = '';
      void option(String value, String label) => select.appendChild(
        web.HTMLOptionElement()
          ..value = value
          ..textContent = label,
      );
      option('', '系统默认');
      for (final d in devices.toDart) {
        if (d.kind == 'audiooutput' &&
            d.deviceId.isNotEmpty &&
            d.deviceId != 'default') {
          option(
            d.deviceId,
            d.label.isEmpty ? '播放设备 ${select.length}' : d.label,
          );
        }
      }
      select.value = _sink;
      if (select.selectedIndex < 0) {
        await _switchOutput('');
        _outputWarning('原设备不可用，请重新确认输出。');
      } else {
        _outputWarning(select.length <= 1 ? '浏览器仅提供默认输出，可在系统中选择耳机。' : '');
      }
    } catch (_) {
      if (generation == _generation) _outputWarning('无法获取设备，请在系统中选择耳机。');
    }
  }

  Future<void> _switchOutput(String id, {bool remember = false}) async {
    final select = _outputs!;
    final generation = _generation;
    final old = _sink;
    select.disabled = true;
    _sink = id;
    _outputWarning('');
    try {
      for (final audio in _tracks.keys.toList()) {
        await audio.setSinkId(id).toDart;
        if (generation != _generation) return;
      }
      final ctx = _context;
      if (ctx != null && _percent > 100) {
        try {
          await _syncSink(ctx);
        } catch (_) {
          if (generation == _generation) _fallback();
        }
      }
      if (remember && generation == _generation) {
        onOutput?.call(
          id,
          id.isEmpty ? '' : select.selectedOptions.item(0)?.textContent ?? '',
        );
      }
    } catch (_) {
      if (generation != _generation) return;
      _sink = old;
      select.value = old;
      for (final audio in _tracks.keys.toList()) {
        try {
          await audio.setSinkId(old).toDart;
        } catch (_) {}
      }
      if (generation == _generation) _outputWarning('无法切换，请刷新设备或检查浏览器权限。');
    } finally {
      if (generation == _generation) select.disabled = false;
    }
  }

  Future<void> routeNewTrack(web.HTMLAudioElement audio) async {
    if (_sink.isEmpty) return;
    try {
      await audio.setSinkId(_sink).toDart;
    } catch (_) {
      if (_tracks.containsKey(audio)) _outputWarning('新音轨未能使用已选设备，请重新选择输出。');
    }
  }

  web.HTMLElement? _el(String id) =>
      web.document.getElementById(id) as web.HTMLElement?;

  void attach(web.HTMLAudioElement audio, RTCPeerConnection pc) {
    if (_el('playback') == null) return;
    _sources.remove(audio)?.disconnect();
    _tracks[audio] = pc;
    try {
      _route(audio);
    } catch (_) {
      _fallback();
    }
    _meter ??= Timer.periodic(
      const Duration(milliseconds: 300),
      (_) => _measure(),
    );
  }

  void detach(web.HTMLAudioElement audio) {
    _sources.remove(audio)?.disconnect();
    _individual.remove(audio)?.disconnect();
    _meterLevels.remove(_tracks[audio]);
    _levels.remove(_tracks.remove(audio));
    if (_tracks.isEmpty) {
      _meter?.cancel();
      _meter = null;
      _display(null);
    }
  }

  void _route(web.HTMLAudioElement audio) {
    final personal = _levels[_tracks[audio]] ?? 1.0;
    final ctx = _context;
    if (_percent > 100 && ctx != null && ctx.state == 'running') {
      if (!_sources.containsKey(audio)) {
        final node = ctx.createMediaStreamSource(
          audio.srcObject! as web.MediaStream,
        );
        final level = ctx.createGain()..connect(_input!);
        _individual.remove(audio)?.disconnect();
        _individual[audio] = level;
        node.connect(level);
        _sources[audio] = node;
      }
      _individual[audio]!.gain.value = personal;
      // Keep srcObject attached for WebRTC, with only one audible route.
      audio.muted = true;
    } else {
      _sources.remove(audio)?.disconnect();
      _individual.remove(audio)?.disconnect();
      audio.volume = personal * math.min(1.0, _percent / 100);
      audio.muted = deaf || _percent == 0;
    }
  }

  void _apply(double value, {bool failed = false}) {
    _percent = value;
    (_el('volume') as web.HTMLInputElement?)?.value = value.round().toString();
    _el('volume-label')?.textContent = '${value.round()}%';
    final error = _el('volume-error');
    error?.hidden = (!failed).toJS;
    error?.textContent = failed ? '浏览器未能启动音量增强，已恢复到 100%。' : '';
    if (_gain != null) {
      _gain!.gain.setTargetAtTime(
        deaf ? 0 : value / 100,
        _context!.currentTime,
        0.015,
      );
    }
    for (final audio in _tracks.keys) {
      _route(audio);
    }
  }

  void _fallback() {
    ++_request;
    _apply(100, failed: true);
  }

  Future<void>? _moving;

  // A device change temporarily suspends the context. Coalesce slider events
  // while it is moving, so a transient pause cannot reset a later gain choice.
  Future<void> _syncSink(web.AudioContext ctx) async {
    while (ctx == _context && (_moving != null || _contextSink != _sink)) {
      final previous = _moving;
      if (previous != null) {
        await previous;
        continue;
      }
      final id = _sink;
      final change = _moveContext(ctx, id);
      _moving = change;
      try {
        await change;
      } finally {
        if (_moving == change) _moving = null;
      }
    }
  }

  Future<void> _moveContext(web.AudioContext ctx, String id) async {
    await _SinkContext(ctx).setSinkId(id).toDart;
    if (ctx != _context) return;
    _contextSink = id;
    if (ctx.state != 'running') {
      await ctx.resume().toDart.timeout(const Duration(seconds: 2));
    }
  }

  Future<void> setVolume(double value) async {
    final request = ++_request;
    if (value <= 100) {
      _apply(value);
      return;
    }
    try {
      if (_context == null) {
        final ctx = web.AudioContext();
        _context = ctx;
        // Keep quiet signals linear. Round loud peaks without make-up gain.
        final limiter = peakLimiter(ctx);
        limiter.connect(ctx.destination);
        _gain = ctx.createGain()..connect(limiter);
        _input = ctx.createAnalyser()
          ..fftSize = 4096
          ..connect(_gain!);
        ctx.onstatechange = ((web.Event e) {
          if (_context == ctx &&
              _moving == null &&
              _percent > 100 &&
              ctx.state != 'running') {
            _fallback();
          }
        }).toJS;
      }
      final ctx = _context!;
      await ctx.resume().toDart.timeout(const Duration(seconds: 2));
      if (request != _request) return;
      await _syncSink(ctx);
      if (request != _request) return;
      if (ctx.state != 'running') return _fallback();
      _apply(value);
    } catch (_) {
      if (request == _request) _fallback();
    }
  }

  // Chrome can report zero RTP audioLevel on muted media elements.
  // During boost, sample the signal before gain from the live Web Audio graph.
  Future<void> _measure() async {
    if (_sampling || web.document.hidden) return;
    _sampling = true;
    try {
      double? level;
      if (_sources.isNotEmpty && _input != null) {
        _input!.getFloatTimeDomainData(_samples);
        double sum = 0;
        final samples = _samples.toDart;
        for (final sample in samples) {
          sum += sample * sample;
        }
        _display(math.sqrt(sum / samples.length));
        return;
      }
      // Reuse the per-member activity samples.
      for (final v in _meterLevels.values) {
        level = math.max(level ?? 0.0, v);
      }
      if (_tracks.isNotEmpty && _sources.isEmpty) _display(level);
    } finally {
      _sampling = false;
    }
  }

  void _display(double? level) {
    final db = AudioMix.decibels(level ?? 0);
    (_el('level') as web.HTMLProgressElement?)?.value = (db + 60)
        .clamp(0, 60)
        .toDouble();
    _el('level-text')?.textContent = _tracks.isEmpty
        ? '等待声音'
        : level == null
        ? '暂无读数'
        : db < -60
        ? '低于 −60 dBFS'
        : '$db dBFS';
  }

  String _contextSink = '';

  void reset() {
    ++_generation;
    _listed = false;
    _sink = _contextSink = '';
    _moving = null;
    _outputs?.disabled = false;
    _outputs?.value = '';
    _outputWarning('');
    ++_request;
    _meter?.cancel();
    _meter = null;
    for (final audio in _tracks.keys.toList()) {
      audio.pause();
      detach(audio);
    }
    final ctx = _context;
    _context = null;
    _gain = null;
    _input = null;
    if (ctx != null) {
      ctx.onstatechange = null;
      ctx.close();
    }
    deaf = false;
    _apply(100);
    _display(null);
  }
}

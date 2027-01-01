part of 'web_ui.dart';

/// Native WebRTC stays connected directly at 100%. The analysis branch is
/// local only and is never connected to the speakers.
@JS('voxGate')
external JSPromise<web.AudioNode?> _makeGate(
  web.AudioContext ctx,
  JSBoolean gated,
  JSNumber mode,
);

@JS('voxThreshold')
external void _setThreshold(web.AudioNode node, JSNumber db);

@JS('voxPause')
external void _pauseFilter(web.AudioNode node, JSBoolean muted);
@JS('voxDispose')
external void _disposeFilter(web.AudioNode node);

class WebCapture {
  bool? paused;
  void pause(bool muted) {
    if (paused != muted && gate != null) {
      paused = muted;
      _pauseFilter(gate!, muted.toJS);
    }
  }

  int preferred = 0, applied = 0;
  bool gatedNow = false;
  int db = -46;
  void threshold(int value) {
    db = value;
    el('threshold-value').textContent = '$value dBFS';
    if (gate != null) _setThreshold(gate!, value.toJS);
  }

  web.AudioNode? gate;
  final gateButton = field('gate');
  final slider = field('mic-gain');
  // Cover the interval between readings, including short syllables.
  final samples = Float32List(8192).toJS;
  web.AudioContext? ctx;
  web.MediaStreamAudioSourceNode? source;
  web.MediaStreamAudioDestinationNode? dest;
  web.GainNode? gain;
  web.AudioNode? mixBus;
  bool boardActive = false;
  web.AnalyserNode? meter;
  MediaStream? raw;
  Timer? timer;
  int value = 100;
  bool changing = false;
  bool _pendingMode = false;

  void followMode(Session session) {
    if (changing) {
      _pendingMode = true;
    } else if (restored) {
      unawaited(adjust(session, value, gated: owner.options.gate));
    }
  }

  late WebRoom owner;
  bool restored = false;
  final light = SpeechLight();
  void markSelf(web.HTMLElement row) {
    row.classList.add('self-voice');
    row.classList.toggle('talking', light.active);
  }

  void indicate(double? peak) {
    final old = light.active;
    if (peak == null) {
      light.clear();
    } else {
      light.sample(peak);
    }
    if (old == light.active) return;
    final rows = web.document.querySelectorAll('.self-voice');
    for (int i = 0; i < rows.length; i++) {
      (rows.item(i) as web.HTMLElement).classList.toggle(
        'talking',
        light.active,
      );
    }
  }

  void bind(WebRoom room) {
    owner = room;
    gateButton.onchange = ((web.Event _) {
      final s = room.current;
      if (s != null) {
        unawaited(
          adjust(s, value, gated: gateButton.checked, manualGate: true),
        );
      }
    }).toJS;
    slider.max = AudioMix.maxMic.toString();
    slider.oninput = ((web.Event e) {
      el('gain-label').textContent = '${slider.value}%';
    }).toJS;
    slider.onchange = ((web.Event e) {
      final session = room.current;
      if (session != null) unawaited(adjust(session, int.parse(slider.value)));
    }).toJS;
  }

  void attach(MediaStream stream) {
    if (raw == stream) return;
    final node = ctx!.createMediaStreamSource(
      (stream as MediaStreamWeb).jsStream,
    );
    node.connect(gate ?? gain!);
    source?.disconnect();
    source = node;
    raw = stream;
  }

  void prepare(Session session) {
    final stream = session.rawInput;
    if (stream == null || session.ended) return;
    if (ctx == null) {
      final c = web.AudioContext(web.AudioContextOptions(sampleRate: 48000));
      ctx = c;
      gain = c.createGain();
      meter = c.createAnalyser()..fftSize = 8192;
      gain!.connect(meter!);
      timer = Timer.periodic(
        const Duration(milliseconds: 140),
        (_) => showLevel(session),
      );
    }
    attach(stream);
  }

  void sync(Session session) {
    el('mic-controls').hidden = session.listenOnly.toJS;
    pause(session.muted || session.listenOnly);
    if (session.listenOnly || session.muted || !session.canSpeak) {
      indicate(null);
    }
    if (session.listenOnly) return;
    if (!restored) {
      restored = true;
      final prefs = owner.options;
      if (prefs.gain != 100 || prefs.gate) {
        unawaited(adjust(session, prefs.gain, gated: prefs.gate));
      }
    }
    if (!session.muted && !changing && applied != preferred) {
      unawaited(adjust(session, value, noise: preferred));
    }
    if (session.muted) {
      el('send-text').textContent = '已静音';
      (el('send-level') as web.HTMLProgressElement).value = 0;
    } else if (el('send-text').textContent == '已静音') {
      el('send-text').textContent = '等待声音';
    }
    if (!session.muted || ctx != null) {
      try {
        prepare(session);
        if (!session.muted && ctx!.state != 'running') ctx!.resume();
      } catch (_) {
        el('send-text').textContent = '暂无读数';
      }
    }
  }

  void showLevel(Session s) {
    if (s.ended || s.muted || !s.canSpeak || web.document.hidden) {
      indicate(null);
      return;
    }
    if (ctx?.state != 'running') {
      indicate(null);
      el('send-text').textContent = '音频暂停';
      return;
    }
    meter!.getFloatTimeDomainData(samples);
    double peak = 0;
    for (final f in samples.toDart) {
      if (f.abs() > peak) peak = f.abs();
    }
    indicate(peak);
    if (!(el('playback') as web.HTMLDialogElement).open) return;
    (el('send-level') as web.HTMLProgressElement).value =
        (60 + AudioMix.decibels(peak)).clamp(0, 60).toDouble();
    el('send-text').textContent = peak > .85 ? '接近上限' : AudioMix.reading(peak);
  }

  Future<void> adjust(
    Session s,
    int next, {
    bool? gated,
    int? noise,
    bool manualGate = false,
  }) async {
    if (noise != null) preferred = noise;
    final mode = preferred;
    final useGate = gated ?? gatedNow;
    final rebuild = mode != applied || useGate != gatedNow;
    final reroute =
        (boardActive || next != 100 || useGate || mode != 0) != (dest != null);
    if (changing ||
        s.listenOnly ||
        s.ended ||
        (next == value && !rebuild && !reroute)) {
      return;
    }
    (el('noise-mode') as web.HTMLSelectElement).disabled = true;
    gateButton.disabled = true;
    final previous = gate;
    final routed = dest != null;
    changing = slider.disabled = true;
    message('gain-error', null);
    try {
      prepare(s);
      final c = ctx!;
      if (rebuild) {
        final processor = mode == 0 && !useGate
            ? null
            : await _makeGate(c, useGate.toJS, mode.toJS).toDart;
        if (s.ended) return;
        gate = processor;
        paused = null;
        pause(s.muted);
        threshold(db);
        source!.disconnect();
        source!.connect(gate ?? gain!);
        gate?.connect(gain!);
      }
      if (next == 100 && gate == null && !boardActive) {
        await s.routeInput(null, null);
        if (s.ended) return;
        clearDestination();
        gain!.gain.value = 1;
      } else {
        await c.resume().toDart.timeout(const Duration(seconds: 2));
        if (s.ended) return;
        if (c.state != 'running') throw StateError('Audio suspended');
        if (!routed) {
          final output = c.createMediaStreamDestination()..channelCount = 1;
          dest = output;
          final limiter = peakLimiter(c);
          mixBus = limiter;
          gain!.disconnect();
          gain!.connect(limiter);
          limiter.connect(meter!);
          meter!.connect(output);
          gain!.gain.value = next / 100;
          await s.routeInput(MediaStreamWeb(output.stream, 'local'), attach);
        } else {
          gain!.gain.setTargetAtTime(next / 100, c.currentTime, .015);
        }
      }
      if (s.ended) return;
      if (previous != gate && previous != null) _disposeFilter(previous);
      applied = mode;
      gatedNow = useGate;
      value = next;
      if (owner.options.gain != next || manualGate) {
        owner.options.gain = next;
        if (manualGate) owner.options.gate = gatedNow;
        owner.saveOptions();
      }
      if (mode == 0) el('noise-status').textContent = '关闭后沿用原声音模式。';
    } catch (_) {
      if (s.ended) return;
      if (!routed && dest != null) clearDestination();
      if (previous != gate) {
        source?.disconnect();
        if (gate != null) _disposeFilter(gate!);
        gate = previous;
        paused = null;
        pause(s.muted);
        source?.connect(gate ?? gain!);
      }
      gain?.gain.value = value / 100;
      preferred = applied;
      message('gain-error', '调整失败，已保留之前的麦克风设置。');
    } finally {
      if (!s.ended) {
        gateButton.disabled = false;
        (el('noise-mode') as web.HTMLSelectElement)
          ..disabled = false
          ..value = applied.toString();
        gateButton.checked = gatedNow;
        slider.value = value.toString();
        el('gain-label').textContent = '$value%';
        changing = slider.disabled = false;
        if (_pendingMode) {
          _pendingMode = false;
          followMode(s);
        }
      }
    }
  }

  void clearDestination() {
    meter?.disconnect();
    gain?.disconnect();
    if (meter != null) gain?.connect(meter!);
    for (final t
        in dest?.stream.getTracks().toDart ?? <web.MediaStreamTrack>[]) {
      t.stop();
    }
    dest = null;
    mixBus = null;
  }

  void close() {
    restored = false;
    _pendingMode = false;
    indicate(null);
    boardActive = false;
    timer?.cancel();
    if (gate != null) _disposeFilter(gate!);
    gate = null;
    gatedNow = false;
    applied = 0;
    (el('noise-mode') as web.HTMLSelectElement)
      ..disabled = false
      ..value = preferred.toString();
    el('noise-status').textContent = '本机处理，自动模式先测算性能。';
    gateButton.checked = gateButton.disabled = false;
    source?.disconnect();
    clearDestination();
    ctx?.close();
    raw = null;
    ctx = null;
    gain = null;
    meter = null;
    source = null;
    value = 100;
    slider.value = '100';
    changing = slider.disabled = false;
    el('gain-label').textContent = '100%';
    message('gain-error', null);
  }
}

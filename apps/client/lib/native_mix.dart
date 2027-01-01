import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show WebRTC;
import 'audio_mix.dart';
import 'desktop_playback.dart';

class NativeMix extends AudioMix {
  static const channel = MethodChannel('voxtower/audio');
  final speaking = ValueNotifier<bool>(false);
  final _light = SpeechLight();
  Timer? _monitor;
  List<double>? _latest;
  bool _pending = false;
  VoidCallback? onSettings;
  ValueChanged<bool>? onGateChanged;
  Future<List<double>?> readLevels() => _monitor != null
      ? Future.value(_latest)
      : channel.invokeListMethod<double>('levels');

  void monitor(bool enabled) {
    if (!enabled || !available) {
      _monitor?.cancel();
      _monitor = null;
      _light.clear();
      _latest = null;
      speaking.value = false;
      return;
    }
    if (_monitor != null) return;
    // Drain peaks from before unmuting. Both the meter panel and the
    // member row share this single destructive platform read.
    bool drain = true;
    Future<void> sample(Timer source) async {
      if (_pending) return;
      _pending = true;
      try {
        final values = await channel.invokeListMethod<double>('levels');
        if (_monitor != source) return;
        _latest = values;
        if (!drain) speaking.value = _light.sample(values?.firstOrNull ?? 0);
        drain = false;
      } catch (_) {
        if (_monitor == source) monitor(false);
      } finally {
        _pending = false;
      }
    }

    _monitor = Timer.periodic(const Duration(milliseconds: 160), sample);
    unawaited(sample(_monitor!));
  }

  void disposeMeter() {
    monitor(false);
    speaking.dispose();
    onSettings = null;
    onGateChanged = null;
  }

  final windowHidden = ValueNotifier<bool>(false);
  static Timer? _cleanup;
  static void reclaimIdleMemory() {
    _cleanup?.cancel();
    _cleanup = Timer(const Duration(milliseconds: 1300), () async {
      try {
        await channel.invokeMethod<void>('reclaimIdleMemory');
      } on MissingPluginException {
        // Older desktop runner.
      } on PlatformException {
        // Unsupported on this build of Windows.
      }
    });
  }

  bool available = false, gate = false, deaf = false;
  int activeNoise = 0;
  Future<void> noise(int mode) async {
    if ((!available && mode != 0) || activeNoise == mode) return;
    activeNoise = mode;
    try {
      await channel.invokeMethod<void>('noise', mode);
    } catch (_) {
      activeNoise = -1;
    }
  }

  Future<void> threshold(int db) => channel.invokeMethod<void>('threshold', db);
  Future<void> muteOutput(bool value) async {
    final output = value ? 0 : volume;
    if (Platform.isWindows) {
      await desktopPlayback.master(output);
    } else {
      await channel.invokeMethod<void>('mix', [mic, output]);
    }
    deaf = value;
  }

  Future<void> setGate(bool enabled) async {
    await channel.invokeMethod<void>('gate', enabled);
    gate = enabled;
  }

  Future<void> start() async {
    try {
      await WebRTC.initialize();
      await apply();
      available = true;
    } catch (_) {
      available = false;
    }
  }

  Future<void> apply() async {
    final output = deaf ? 0 : volume;
    await channel.invokeMethod<void>('mix', [
      mic,
      Platform.isWindows ? 100 : output,
    ]);
    if (Platform.isWindows) await desktopPlayback.master(output);
  }

  Future<void> reset() async {
    await noise(0);
    if (!available) return;
    try {
      await channel.invokeMethod<void>('mix', [100, 100]);
      await setGate(false);
    } catch (_) {
      // The platform engine can already be closing.
    }
  }
}

class MixPanel extends StatefulWidget {
  const MixPanel(
    this.mix, {
    super.key,
    required this.muted,
    required this.listenOnly,
    this.input,
  });
  final NativeMix mix;
  final bool? input;
  final bool muted, listenOnly;
  @override
  State<MixPanel> createState() => _MixPanelState();
}

class _MixPanelState extends State<MixPanel> with WidgetsBindingObserver {
  Timer? timer;
  NativeMix get mix => widget.mix;
  int state = 0, cost = 0;
  double send = -1, receive = -1;
  bool waiting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    mix.windowHidden.addListener(_windowChanged);
    _windowChanged();
  }

  void _windowChanged() => _updateTimer(WidgetsBinding.instance.lifecycleState);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _updateTimer(state);

  void _updateTimer(AppLifecycleState? lifecycle) {
    if (mix.windowHidden.value ||
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused) {
      timer?.cancel();
      timer = null;
    } else if (mix.available && timer == null) {
      timer = Timer.periodic(const Duration(milliseconds: 250), (_) async {
        if (waiting || !mounted) return;
        waiting = true;
        try {
          final values = await mix.readLevels();
          if (widget.input == true && mix.activeNoise > 0) {
            final status = await NativeMix.channel.invokeListMethod<int>(
              'noiseStatus',
            );
            if (status != null) {
              state = status.first;
              cost = status.last;
            }
          }
          if (mounted && values != null) {
            setState(() {
              send = values[0];
              receive = values[1];
            });
          }
        } catch (_) {
          if (mounted) setState(() => mix.available = false);
          timer?.cancel();
        } finally {
          waiting = false;
        }
      });
    }
  }

  @override
  void dispose() {
    mix.windowHidden.removeListener(_windowChanged);
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  Future<void> adjust(bool isMic, int value) async {
    setState(() {
      if (isMic) {
        mix.mic = value;
      } else {
        mix.volume = value;
      }
    });
    try {
      await mix.apply();
      mix.onSettings?.call();
    } catch (_) {
      if (mounted) setState(() => mix.available = false);
      timer?.cancel();
    }
  }

  Widget control(bool isMic) {
    final value = isMic ? mix.mic : mix.volume;
    final level = isMic ? send : receive;
    final off = isMic && widget.muted;
    final title = isMic ? '麦克风增益' : '收听音量';
    final high = isMic && !off && level > .85;
    return Column(
      children: [
        Row(
          children: [
            Text(title),
            const Spacer(),
            TextButton(
              onPressed: value == 100 ? null : () => adjust(isMic, 100),
              child: Text('$value% · 复位'),
            ),
          ],
        ),
        Slider(
          value: value.toDouble(),
          max: isMic
              ? AudioMix.maxMic.toDouble()
              : AudioMix.maxVolume.toDouble(),
          divisions: isMic ? 40 : 30,
          label: '$value%',
          semanticFormatterCallback: (v) => '$title ${v.round()}%',
          onChanged: (v) => adjust(isMic, v.round()),
        ),
        Row(
          children: [
            Text(isMic ? '发送电平' : '接收电平', style: const TextStyle(fontSize: 12)),
            const Spacer(),
            Text(
              off ? '已静音' : AudioMix.reading(level),
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 5),
        LinearProgressIndicator(
          value: off
              ? 0
              : ((AudioMix.decibels(level) + 60) / 60).clamp(0, 1).toDouble(),
          color: high ? Colors.orange : null,
        ),
        if (high)
          const Text(
            '声音接近上限，请降低增益。',
            style: TextStyle(color: Colors.orange, fontSize: 12),
          ),
        if (!isMic && value == 0)
          const Text(
            '收听音量为零，点击复位恢复声音。',
            style: TextStyle(color: Colors.orange),
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!mix.available) return const Text('音量控制不可用，请检查音频设备或重新入房。');
    return SliderTheme(
      data: SliderTheme.of(
        context,
      ).copyWith(overlayShape: SliderComponentShape.noOverlay),
      child: Column(
        children: [
          if (!widget.listenOnly && widget.input != false) ...[
            if (mix.activeNoise != 0)
              Text(
                mix.activeNoise < 0
                    ? 'AI 模块不可用，沿用原采集'
                    : state == -1
                    ? '已自动回退 · 处理耗时超出预算'
                    : state == -2
                    ? '当前采样格式不支持 AI'
                    : state == 1
                    ? 'RNNoise · 每 10 ms 音频耗时 ${(cost / 1000).toStringAsFixed(2)} ms'
                    : '开麦后检测处理耗时',
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('语音感应'),
              subtitle: const Text('普通开麦默认开启，过滤短促点击。手动更改后会记住选择。'),
              value: mix.gate,
              onChanged: (v) async {
                try {
                  await mix.setGate(v);
                  mix.onGateChanged?.call(v);
                  if (mounted) setState(() {});
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('当前设备不支持噪声门。')),
                    );
                  }
                }
              },
            ),
            control(true),
          ],
          if (widget.input != true) control(false),
        ],
      ),
    );
  }
}

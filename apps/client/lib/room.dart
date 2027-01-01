import 'invite_panel.dart';
import 'choices.dart';
import 'packs.dart';
import 'updates.dart';
import 'dart:async';
import 'voice_store.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show navigator;

import 'call_options.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'media.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'main.dart' show Brand, dark, panel, mint, soft, edge, live, raised;
import 'session.dart';
import 'voice_profile.dart';
import 'native_mix.dart';
import 'sound_board.dart';
import 'output_route.dart';
import 'station_widgets.dart';
part 'room_settings.dart';
part 'room_chat.dart';

class ProfilePicker extends StatelessWidget {
  const ProfilePicker(this.profile, this.changed, {super.key});
  final VoiceProfile profile;
  final ValueChanged<VoiceProfile>? changed;

  @override
  Widget build(BuildContext context) => ChoiceStrip<VoiceProfile>(
    title: '声音模式',
    value: profile,
    caption: profile.description,
    items: const [
      (VoiceProfile.clear, Icons.mic_none_rounded, '清晰人声'),
      (VoiceProfile.headset, Icons.headphones_rounded, '耳机原声'),
      (VoiceProfile.noise, Icons.graphic_eq_rounded, '环境降噪'),
    ],
    onChanged: changed == null
        ? null
        : (v) {
            if (v != profile) changed!(v);
          },
  );
}

// Avoid retaining two full-screen snapshots during desktop navigation.
PageRoute<String> roomRoute(WidgetBuilder builder) {
  if (defaultTargetPlatform != TargetPlatform.windows) {
    return MaterialPageRoute<String>(builder: builder);
  }
  return PageRouteBuilder<String>(
    pageBuilder: (context, _, _) => builder(context),
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    allowSnapshotting: false,
  );
}

class RoomScreen extends StatefulWidget {
  const RoomScreen({
    super.key,
    required this.session,
    required this.output,
    required this.microphone,
    this.initialProfile,
    this.input = '',
    this.inputLabel,
    this.voiceStore,
    this.releases,
    this.onInputChanged,
    this.onProfileChanged,
  });
  final Session session;
  final OutputRoute output;
  final VoiceStore? voiceStore;
  final ReleaseManager? releases;
  final void Function(String, String)? onInputChanged;
  final bool microphone;
  final VoiceProfile? initialProfile;
  final String input;
  final String? inputLabel;
  final ValueChanged<VoiceProfile>? onProfileChanged;
  @override
  State<RoomScreen> createState() => _RoomState();
}

class _RoomState extends State<RoomScreen> with WidgetsBindingObserver {
  late final options = widget.voiceStore?.options ?? CallOptions();
  late final board = SoundBoard(s, mix);
  OutputRoute get settingsOutput => widget.output;
  static const keyChannel = MethodChannel('voxtower/shortcuts');
  final settingsUpdates = ValueNotifier<int>(0);
  late String device = widget.input;
  int failures = 0;
  bool globalHeld = false;
  String lastKeys = '';
  OverlayEntry? toast;
  Timer? dismiss;
  Future<void> saveOptions() async {
    try {
      await widget.voiceStore?.save();
    } catch (_) {
      if (mounted) setState(() => audioNote = '无法保存本机设置。');
    }
  }

  void pushMode(bool enabled) {
    s.setPushMode(enabled);
    options.push = enabled;
    if (mix.available) unawaited(_syncGate());
    unawaited(saveOptions());
  }

  Future<void> _syncGate() async {
    try {
      await mix.setGate(options.gate);
      if (mounted && !leaving) settingsUpdates.value++;
    } catch (_) {
      if (mounted) setState(() => audioNote = '语音感应切换失败，请检查输入设备。');
    }
  }

  Future<void> prepareOptions() async {
    if (!mounted || leaving) return;
    if (defaultTargetPlatform == TargetPlatform.windows) {
      keyChannel.setMethodCallHandler((call) async {
        if (!mounted || s.ended) return;
        if (call.method == 'minimized') {
          _minimized = call.arguments == true;
          _windowState(WidgetsBinding.instance.lifecycleState);
          return;
        }
        if (call.method != 'key') return;
        switch (call.arguments) {
          case 0:
            globalHeld = s.pushMode && s.canSpeak && !s.blockedMic;
            s.hold(true);
          case 4 || 5 || 6 || 7:
            board.playKey(options.pads[(call.arguments as int) - 4]);
          case 3:
            globalHeld = false;
            s.hold(false);
          case 1:
            s.shortcutMute();
          case 2:
            await silence();
        }
      });
      try {
        final value = await keyChannel.invokeMethod<bool>('minimized');
        if (!mounted || leaving || s.ended) return;
        _minimized = value == true;
        _windowState(WidgetsBinding.instance.lifecycleState);
      } on MissingPluginException {
        // Older desktop shells only have Flutter lifecycle events.
      } on PlatformException {
        // Do not let a window query prevent joining.
      }
    }
  }

  Future<void> silence() async {
    try {
      await mix.muteOutput(!mix.deaf);
    } catch (_) {
      if (mounted) setState(() => audioNote = '扬声器切换失败。');
    }
    if (mounted) {
      setState(() {});
      settingsUpdates.value++;
    }
  }

  Future<void> registerKeys() async {
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    final enabled =
        s.phase == Phase.active &&
        (s.station == null || s.station!.voice.isNotEmpty);
    final values = [
      s.pushMode && s.canSpeak ? options.keys[0] : 0,
      s.canSpeak ? options.keys[1] : 0,
      options.keys[2],
      for (int i = 0; i < 4; i++)
        s.canSpeak && options.pads[i].isNotEmpty ? options.keys[i + 3] : 0,
    ];
    if (!enabled) values.fillRange(0, values.length, 0);
    final stamp = values.join(',');
    if (stamp == lastKeys) return;
    lastKeys = stamp;
    try {
      final result = await keyChannel.invokeMethod<int>('bind', values);
      if (!mounted || lastKeys != stamp) return;
      failures = result ?? 7;
    } catch (_) {
      failures = 7;
    }
    if (mounted && !leaving) {
      setState(() {});
      settingsUpdates.value++;
    }
  }

  void showPoke(String from, String body) {
    if (!mounted || leaving) return;
    if (!mix.deaf) unawaited(packs.cue('poke'));
    dismiss?.cancel();
    toast?.remove();
    void close() {
      toast?.remove();
      toast = null;
      dismiss?.cancel();
    }

    toast = OverlayEntry(
      builder: (ctx) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Material(
            color: skin('panel', panel),
            elevation: 24,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.notifications_active_outlined,
                        color: mint,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '$from 戳了你',
                          style: const TextStyle(
                            color: mint,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: close,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Text(
                    body,
                    maxLines: 8,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(toast!);
    dismiss = Timer(const Duration(seconds: 6), close);
  }

  Future<void> settings() async {
    await showDialog<void>(context: context, builder: (_) => _Settings(this));
    if (mounted && !leaving) {
      setState(() {});
      await saveOptions();
    }
  }

  Future<void> memberMenu(
    String name,
    PeerLink? p,
    Map<String, dynamic>? m,
  ) async {
    final node = s.station;
    final self = m != null && name == s.name;
    final admin =
        node != null &&
        !self &&
        m != null &&
        node.mayModerate(m) &&
        m['admin'] != true;
    final which = await showDialog<String>(
      context: context,
      builder: (ctx) {
        Widget choice(String id, IconData icon, String label) => ListTile(
          leading: Icon(icon),
          title: Text(label),
          onTap: () => Navigator.pop(ctx, id),
        );
        return SimpleDialog(
          title: Text(name),
          children: [
            if (p?.connected == true)
              choice('volume', Icons.volume_up_outlined, '音量与静音'),
            if (!self && node?.has('noPoke') != true)
              choice('poke', Icons.waving_hand_outlined, '戳一戳'),
            choice('info', Icons.network_check, '连接信息'),
            if (admin) ...[
              const Divider(),
              if (node.moderator ||
                  m['quiet'] != true ||
                  m['localQuiet'] == true)
                choice(
                  'quiet',
                  Icons.mic_off_outlined,
                  m['quiet'] == true
                      ? '解除禁言'
                      : node.moderator
                      ? '禁言'
                      : '本频道临时禁言',
                ),
              if (node.moderator)
                for (final channel in node.voices)
                  choice(
                    'move:$channel',
                    Icons.subdirectory_arrow_right,
                    '移动到 $channel',
                  ),
              if (m['voice'] != '')
                choice('eject', Icons.voice_over_off, '踢出语音频道'),
              if (node.moderator)
                choice('kick', Icons.person_remove_outlined, '踢出服务器'),
            ],
          ],
        );
      },
    );
    if (which == null || !mounted || s.ended) return;
    if (which == 'volume') {
      await personal(p!);
      return;
    }
    final id = m?['member'] as String?;
    if (which == 'info') {
      final details = s.connectionInfo(p, name, id);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('$name · 连接信息'),
          content: FutureBuilder<String>(
            future: details,
            builder: (_, v) => SelectableText(
              v.data ?? '正在读取…',
              style: const TextStyle(height: 1.8),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      return;
    }
    if (which == 'poke') {
      String text = '';
      final result = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('戳一戳 $name'),
          content: TextField(
            autofocus: true,
            maxLength: 160,
            decoration: const InputDecoration(hintText: '仅对方可见，不进聊天记录'),
            onChanged: (v) => text = v,
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, text),
              child: const Text('发送'),
            ),
          ],
        ),
      );
      if (result != null) await s.poke(name, p, result, member: id);
      return;
    }
    if (!admin) return;
    if (which == 'kick' || which == 'eject') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('将 $name 移出${which == "kick" ? "服务器" : "语音频道"}？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确认移出'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    final move = which.startsWith('move:');
    node.command(
      move ? 'move' : which,
      to: name,
      member: id,
      seat: m['seat'],
      channel: move ? which.substring(5) : null,
    );
  }

  Widget stationMember(Map<String, dynamic> m, {bool compact = false}) {
    final name = m['name'] as String;
    final self = name == s.name;
    final p = self ? null : s.peers[m['seat']];
    if (self) {
      return ValueListenableBuilder<bool>(
        valueListenable: mix.speaking,
        builder: (_, _, _) => _stationRow(m, compact, null),
      );
    }
    if (p == null) return _stationRow(m, compact, null);
    return StreamBuilder<bool>(
      stream: p.activity,
      builder: (_, _) => _stationRow(m, compact, p),
    );
  }

  Widget _stationRow(Map<String, dynamic> m, bool compact, PeerLink? p) {
    final name = m['name'] as String;
    final self = name == s.name;
    final talking = self ? mix.speaking.value : p?.speaking == true;
    void menu() => memberMenu(name, p, m);
    final label = '$name${self ? "（我）" : ""}';
    return GestureDetector(
      onSecondaryTapUp: (_) => menu(),
      child: ListTile(
        contentPadding: EdgeInsets.only(left: compact ? 24 : 0),
        dense: compact,
        visualDensity: compact ? VisualDensity.compact : null,
        leading: PackIcon(
          p?.gain.muted == true
              ? 'speaker'
              : talking
              ? 'speaking'
              : m['quiet'] == true
              ? 'mic'
              : 'member',
          off: p?.gain.muted == true || (!talking && m['quiet'] == true),
          tint: talking,
          fallbackIcon: p?.gain.muted == true
              ? Icons.volume_off_rounded
              : !talking && m['quiet'] == true
              ? Icons.mic_off
              : null,
          size: compact ? 17 : 21,
          color: p?.gain.muted == true
              ? Colors.amber
              : talking
              ? skin('speaking', live)
              : soft,
        ),
        title: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: talking ? skin('speaking', live) : null),
        ),
        subtitle: compact
            ? null
            : Text(
                '${memberTag(m)}${m["voice"] == "" ? "仅文字" : m["voice"]}${p?.gain.muted == true
                    ? " · 本机静音"
                    : p != null
                    ? " · ${p.volume}%"
                    : ""}',
              ),
        onTap: p != null && p.connected ? () => personal(p) : menu,
        onLongPress: menu,
        trailing: compact
            ? null
            : IconButton(
                tooltip: '成员操作',
                icon: PackIcon('more'),
                onPressed: menu,
              ),
      ),
    );
  }

  int _background = 0;
  StreamSubscription<dynamic>? _networks;
  Timer? _networkTimer;
  void _listenNetwork() {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    _networks = const EventChannel('voxtower/callEvents')
        .receiveBroadcastStream()
        .listen((event) {
          if (!mounted || leaving || s.ended) return;
          if (event == 'serviceFailed') {
            _serviceFailed();
            return;
          }
          if (event != 'network') return;
          _networkTimer?.cancel();
          _networkTimer = Timer(const Duration(milliseconds: 650), () {
            if (mounted && !leaving && !s.ended) s.checkNetwork(changed: true);
          });
        }, onError: (Object _) {});
  }

  void _serviceFailed() {
    if (!mounted || leaving || s.ended || _background == 0) return;
    _background = -1;
    setState(() => audioNote = '未能开启后台通话，请保持应用在前台。');
  }

  String? audioNote;
  void foreground(int mode) {
    if (defaultTargetPlatform != TargetPlatform.android ||
        mode == _background ||
        (_background < 0 && mode > 0)) {
      return;
    }
    _background = mode;
    unawaited(
      NativeMix.channel.invokeMethod<void>('voiceService', mode).catchError((
        Object _,
      ) {
        if (mode != 0 && mode == _background) _serviceFailed();
      }),
    );
  }

  bool _hidden = false;
  bool _minimized = false;
  bool _inactive = false;

  void _updateMeters() {
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    for (final peer in s.peers.values) {
      peer.setMeterVisibility(hidden: _hidden, inactive: _inactive);
    }
  }

  void _watchSelf() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    mix.monitor(
      !_hidden &&
          lifecycle != AppLifecycleState.hidden &&
          lifecycle != AppLifecycleState.paused &&
          !leaving &&
          s.phase == Phase.active &&
          s.canSpeak &&
          !s.muted &&
          !s.blockedMic,
    );
  }

  void _windowState(AppLifecycleState? state) {
    if (defaultTargetPlatform != TargetPlatform.windows) {
      s.chat.background = state != null && state != AppLifecycleState.resumed;
      return;
    }
    final wasHidden = _hidden;
    _hidden = _minimized || state == AppLifecycleState.hidden;
    _inactive = state == AppLifecycleState.inactive;
    s.chat.background = _hidden || _inactive;
    _updateMeters();
    if (wasHidden == _hidden) return;
    mix.windowHidden.value = _hidden;
    _watchSelf();
    if (_hidden) {
      if (look.wallpaper && mounted && !leaving) setState(() {});
      PaintingBinding.instance.imageCache.clear();
      NativeMix.reclaimIdleMemory();
    } else if (mounted && !leaving) {
      settingsUpdates.value++;
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _windowState(state);
    if (state == AppLifecycleState.resumed && !leaving && !s.ended) {
      s.checkNetwork();
      if (_background < 0) {
        _background = 0;
        _sync();
      }
    }
    _watchSelf();
    if (state != AppLifecycleState.resumed && !globalHeld) s.hold(false);
  }

  bool _key(KeyEvent key) {
    if (defaultTargetPlatform == TargetPlatform.windows) return false;
    final label = key.logicalKey.keyLabel.toUpperCase();
    final fn = label.startsWith('F') ? int.tryParse(label.substring(1)) : null;
    final code = fn != null && fn >= 1 && fn <= 11
        ? 111 + fn
        : label.length == 1
        ? label.codeUnitAt(0)
        : 0;
    if (key is KeyUpEvent) {
      if (s.pushMode &&
          ((options.keys[0] & 255) == code ||
              label.contains('SHIFT') ||
              label.contains('CONTROL') ||
              label.contains('ALT'))) {
        s.hold(false);
      }
      return false;
    }
    if (code == 0 ||
        key is! KeyDownEvent ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final kb = HardwareKeyboard.instance;
    final index = options.keys.indexOf(
      code +
          256 *
              ((kb.isAltPressed ? 1 : 0) +
                  (kb.isControlPressed ? 2 : 0) +
                  (kb.isShiftPressed ? 4 : 0)),
    );
    if (index < 0 || index == 0 && !s.pushMode) return false;
    if (index == 0) {
      s.hold(true);
    } else if (index == 1) {
      s.shortcutMute();
    } else if (index == 2) {
      unawaited(silence());
    } else {
      board.playKey(options.pads[index - 3]);
    }
    return true;
  }

  Future<void> personal(PeerLink p) async {
    double level = p.volume.toDouble();
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(p.name),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('本机收听音量  ${level.round()}%'),
              Slider(
                value: level,
                min: 0,
                max: 100,
                divisions: 20,
                onChanged: (v) => update(() => level = v),
              ),
              if (p.gain.muted)
                Text(
                  '本机已静音 · 解除后恢复至 ${p.gain.level}%',
                  style: const TextStyle(color: Colors.amber),
                ),
              Text(
                s.station != null ? '按服务器和昵称保存在本机，复位可清除。' : '仅对当前临时房生效。',
                style: const TextStyle(color: soft),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.pop(ctx, p.gain.muted ? p.gain.level : 0),
              child: Text(p.gain.muted ? '恢复声音' : '静音'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 100),
              child: const Text('复位'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, level.round()),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    if (!await p.setVolume(result) && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('音轨不可用，请稍后重试。')));
    }
  }

  Widget micControl() {
    final push = s.pushMode;
    if (push && s.blockedMic) {
      return OutlinedButton(
        onPressed: s.shortcutMute,
        child: const Text('解除静音'),
      );
    }
    final text = !s.canSpeak
        ? tr('仅收听')
        : push
        ? (s.muted ? tr('按住说话') : tr('松开静音'))
        : s.muted
        ? tr('开麦')
        : tr('静音');
    return Listener(
      onPointerDown: (_) => s.hold(true),
      onPointerUp: (_) => s.hold(false),
      onPointerCancel: (_) => s.hold(false),
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 13),
          backgroundColor: skin('speaking', live),
          foregroundColor: dark,
        ),
        onPressed: !s.canSpeak
            ? null
            : push
            ? () {}
            : s.toggleMic,
        icon: s.muted
            ? PackIcon('mic', off: true, fallbackIcon: Icons.mic_off, size: 19)
            : PackIcon('mic', size: 19, tint: true),
        label: Text(text),
      ),
    );
  }

  Session get s => widget.session;
  late final releases = widget.releases ?? ReleaseManager(options, saveOptions);
  final draft = TextEditingController();
  final _typing = FocusNode();
  String? _draftChannel;
  bool _wasEditing = false;
  bool leaving = false;
  late VoiceProfile? profile = widget.initialProfile;
  bool switching = false;
  final mix = NativeMix();

  Future<void> changeMode(
    VoiceProfile next, [
    String? source,
    String? label,
  ]) async {
    if (switching || leaving) return;
    setState(() => switching = true);
    try {
      await s.replaceInput(
        next.windowsInput(source ?? device),
        differentDevice: source != null,
      );
      if (!mounted || leaving) return;
      device = source ?? device;
      profile = next;
      if (source != null) widget.onInputChanged?.call(source, label ?? '');
      widget.onProfileChanged?.call(next);
    } catch (_) {
      if (mounted && !leaving) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('切换失败，已保留原声音模式。')));
      }
    } finally {
      if (mounted) setState(() => switching = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listenNetwork();
    _windowState(WidgetsBinding.instance.lifecycleState);
    HardwareKeyboard.instance.addHandler(_key);
    s.station?.requestPassword = (name) => askChannelPassword(context, name);
    s.onChanged = _sync;
    if (widget.output.directCall) {
      s.beforeVoice = () async {
        try {
          return await widget.output.enterVoice();
        } catch (_) {
          if (!s.ended && mounted) {
            final reason = widget.output.warning ?? '通话设备未就绪。';
            final station = s.station;
            if (station == null) {
              s.leave(reason);
            } else {
              station.command('voice', channel: '');
              station.warn(reason);
            }
          }
          return false;
        }
      };
    }
    s.onPoke = showPoke;
    s.onFile = (name, data, mime) =>
        receiveAttachment(context, s, name, data, mime);
    unawaited(_connect());
  }

  Future<void> _connect() async {
    await prepareOptions();
    if (!mounted || leaving) return;
    s.adaptive = options.adaptive;
    if (options.pads.any((v) => v.isNotEmpty)) {
      unawaited(board.run(board.refresh));
    }
    if (widget.voiceStore != null) s.pushMode = options.push;
    mix
      ..mic = options.gain
      ..volume = options.volume;
    mix.onSettings = () {
      options
        ..gain = mix.mic
        ..volume = mix.volume;
      unawaited(saveOptions());
    };
    mix.onGateChanged = (enabled) {
      options.gate = enabled;
      unawaited(saveOptions());
    };
    board
      ..volume = options.padVolume
      ..onVolume = (v) {
        options.padVolume = v;
        unawaited(saveOptions());
      };
    await mix.start();
    if (mix.available) {
      try {
        await mix.threshold(options.threshold);
        await mix.setGate(options.gate);
      } catch (_) {
        audioNote = '无法恢复语音感应设置，请重新检查输入设备。';
      }
    }
    if (!mounted || leaving || s.ended) return;
    // Bind playout before negotiating the first peer, including listen-only.
    if (widget.output.windows) await widget.output.prepare();
    if (!mounted || leaving || s.ended) return;
    await s.connect(
      widget.microphone,
      audio: profile?.windowsInput(widget.input),
    );
    if (!widget.output.windows && mounted && !leaving && !s.ended) {
      await widget.output.prepare();
      _sync();
    }
  }

  int lastPresence = 0;
  bool lastMuted = true;
  String _previousVoice = '';
  void _sync() {
    if (!mounted || leaving) return;
    board.sync();
    final event = s.activity.recent.firstOrNull;
    if (s.activity.sequence != lastPresence) {
      lastPresence = s.activity.sequence;
      if (event != null && !mix.deaf && !s.ended && s.phase == Phase.active) {
        unawaited(packs.cue(event.leaving ? 'leave' : 'join'));
      }
    }

    _watchSelf();
    _updateMeters();
    if (defaultTargetPlatform == TargetPlatform.windows && s.station != null) {
      final current = s.station!.voice;
      if (current != _previousVoice) {
        if (_previousVoice.isNotEmpty) NativeMix.reclaimIdleMemory();
        _previousVoice = current;
      }
    }
    if (lastMuted != s.muted) {
      lastMuted = s.muted;
      if (!mix.deaf && !s.ended && !s.pushMode) {
        unawaited(packs.cue(s.muted ? 'mute' : 'unmute'));
      }
    }
    unawaited(registerKeys());
    unawaited(
      mix.noise(s.canSpeak && !s.muted && !s.ended ? options.noise : 0),
    );
    if (!_hidden) settingsUpdates.value++;
    final inVoice =
        !s.ended &&
        s.phase == Phase.active &&
        (s.station == null || s.station!.keepingCall);
    if (!inVoice && widget.output.directCall) {
      unawaited(widget.output.exitVoice());
    }
    foreground(inVoice ? (s.listenOnly ? 1 : 2) : 0);
    if (s.ended) {
      leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final roomRoute = ModalRoute.of(context);
        final nav = Navigator.of(context);
        nav.popUntil((route) => route == roomRoute || route.isFirst);
        if (roomRoute?.isCurrent == true) {
          if (roomRoute!.willHandlePopInternally) nav.pop();
          nav.pop(s.reason);
        }
      });
    }
    _syncDraft();
    if (!_hidden || leaving) setState(() {});
  }

  @override
  void dispose() {
    dismiss?.cancel();
    toast?.remove();
    toast = null;
    if (defaultTargetPlatform == TargetPlatform.windows) {
      PaintingBinding.instance.imageCache.clear();
      NativeMix.reclaimIdleMemory();
      keyChannel.setMethodCallHandler(null);
      unawaited(
        keyChannel.invokeMethod<int>('bind', [0, 0, 0]).catchError((_) => 0),
      );
    }
    mix.disposeMeter();
    board.dispose();
    if (widget.releases == null) releases.dispose();
    settingsUpdates.dispose();
    _networkTimer?.cancel();
    unawaited(_networks?.cancel());
    foreground(0);
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_key);
    _typing.dispose();
    draft.dispose();
    unawaited(mix.reset());
    s.beforeVoice = null;
    s.dispose();
    unawaited(widget.output.exitVoice());
    super.dispose();
  }

  Future<void> _exit() async {
    if (s.host && s.phase == Phase.active) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('结束整个房间？'),
          content: const Text('所有人将断开连接，临时消息也会清空。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('结束房间'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    s.leave();
  }

  List<Widget> _members() => [
    const Divider(height: 36),
    Text(
      s.station != null
          ? '${tr('在线成员')}  ·  ${s.station!.members.length}'
          : '${tr('房间成员')}  ·  ${s.peers.length + 1}',
      style: const TextStyle(color: soft),
    ),
    if (s.station != null)
      for (final m in s.station!.members) stationMember(m)
    else ...[
      ValueListenableBuilder<bool>(
        valueListenable: mix.speaking,
        builder: (_, talking, _) => _member(
          '${s.name}（我）',
          s.listenOnly
              ? tr('仅收听')
              : s.muted
              ? '已静音'
              : talking
              ? '正在说话'
              : '已开麦',
          true,
        ),
      ),
      for (final p in s.peers.values)
        StreamBuilder<bool>(
          stream: p.activity,
          builder: (_, _) => _member(
            p.name,
            p.gain.muted
                ? "本机静音"
                : p.speaking
                ? "正在说话"
                : "${p.status} · ${p.volume}%",
            p.connected,
            p,
          ),
        ),
    ],
  ];
  bool get split => MediaQuery.sizeOf(context).width >= 1020;
  Widget _member(String name, String state, bool ok, [PeerLink? peer]) {
    final talking = peer?.speaking ?? mix.speaking.value;
    return GestureDetector(
      onSecondaryTapUp: peer == null
          ? null
          : (_) => memberMenu(name, peer, null),
      child: ListTile(
        onLongPress: peer == null ? null : () => memberMenu(name, peer, null),
        onTap: peer == null || !peer.connected ? null : () => personal(peer),
        trailing: peer != null && s.canRetry(peer)
            ? IconButton(
                tooltip: "重新直连",
                icon: PackIcon('retry'),
                onPressed: () => s.retryPeer(peer),
              )
            : peer == null || !peer.connected
            ? null
            : PackIcon(
                'speaker',
                off: peer.gain.muted,
                fallbackIcon: peer.gain.muted ? Icons.volume_off_rounded : null,
                size: 18,
              ),
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          backgroundColor: talking
              ? skin('speaking', live).withAlpha(65)
              : ok
              ? mint.withAlpha(40)
              : edge,
          child: PackIcon(
            talking ? 'speaking' : 'member',
            tint: talking,
            color: talking ? skin('speaking', live) : soft,
          ),
        ),
        title: Text(
          name,
          style: TextStyle(color: talking ? skin('speaking', live) : null),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(state, style: TextStyle(color: ok ? mint : soft)),
      ),
    );
  }

  Widget _side() => ColoredBox(
    color: MediaQuery.sizeOf(context).width < 740
        ? skin('panel', panel)
        : look.pane('sidebar', panel),
    child: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Brand(),
        const SizedBox(height: 18),
        if (s.station != null)
          ChannelPanel(s.station!, (m) => stationMember(m, compact: true))
        else
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: PackIcon('tempRoom', color: mint),
            title: const Text('临时语音房'),
            subtitle: Text('仅直连 · ${s.peers.length + 1} / ${s.roomCapacity} 人'),
          ),
        if (s.station == null && s.publicRoom)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              '公网 · ${s.site.host}\n${s.hasStun ? "已配置 STUN · 仅直连" : "未配置 STUN · 仅直连"}',
              style: const TextStyle(color: mint),
            ),
          ),
        if (s.host) ...[
          if (s.lanSite != null)
            Text(
              '局域网 · ${s.lanSite!.host}:8788',
              style: const TextStyle(color: mint),
            ),
          InvitePanel(s),
        ],
        for (final e in s.pending.entries) ...[
          const Divider(),
          Text('${e.value} 申请加入', style: const TextStyle(color: mint)),
          Wrap(
            children: [
              TextButton(
                onPressed: () => s.decide(e.key, true),
                child: const Text('批准'),
              ),
              TextButton(
                onPressed: () => s.decide(e.key, false),
                child: const Text('拒绝'),
              ),
            ],
          ),
        ],
      ],
    ),
  );

  void _send() {
    if (s.writable) _replaceDraft(s.chat.submit(draft.text));
  }

  final _drawers = GlobalKey<ScaffoldState>();

  Widget _activityBar() {
    final event = s.activity.recent.first;
    return Material(
      color: skin('panel', panel),
      child: InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('进出记录'),
            contentPadding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '仅本次连接，最近 100 条 · 离开后清空',
                    style: TextStyle(fontSize: 13, color: soft),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final item in s.activity.recent)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.time,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: item.leaving ? soft : mint,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    item.message,
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('完成'),
              ),
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              PackIcon(
                event.leaving ? 'departure' : 'arrival',
                size: 16,
                color: event.leaving ? soft : mint,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  event.message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              Text(
                event.time,
                style: const TextStyle(color: soft, fontSize: 12),
              ),
              const SizedBox(width: 8),
              const Text('进出记录', style: TextStyle(fontSize: 12, color: mint)),
              PackIcon(
                'next',
                fallbackIcon: Icons.chevron_right,
                size: 16,
                color: mint,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chat(bool wide) {
    final replies = packs.items['quick-replies']?.quick ?? options.pack;
    final alerts = s.pending.isNotEmpty ? s.pending.length : s.chat.others;
    final writable = s.writable;
    final station = s.station;
    return Column(
      children: [
        Padding(
          padding: wide
              ? const EdgeInsets.fromLTRB(16, 12, 12, 12)
              : const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            children: [
              if (!wide)
                IconButton(
                  tooltip: station == null ? '房间与邀请' : '频道',
                  onPressed: () => _drawers.currentState?.openDrawer(),
                  icon: Badge.count(
                    count: alerts,
                    isLabelVisible: alerts > 0,
                    child: PackIcon('menu'),
                  ),
                )
              else ...[
                PackIcon('channel', color: soft),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: InkWell(
                  onTap: wide
                      ? null
                      : () => _drawers.currentState?.openDrawer(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      station?.text ?? tr('房间聊天'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
              _chatTools(),
              if (replies != null)
                PopupMenuButton<String>(
                  tooltip: replies.name,
                  icon: PackIcon('quick', color: mint),
                  onSelected: (text) {
                    draft.text = text;
                    draft.selection = TextSelection.collapsed(
                      offset: text.length,
                    );
                  },
                  itemBuilder: (_) => [
                    for (final item in replies.replies)
                      PopupMenuItem(value: item, child: Text(item)),
                  ],
                ),
              IconButton(
                tooltip: tr('设置'),
                onPressed: settings,
                icon: PackIcon('settings'),
              ),
              if (!split)
                IconButton(
                  tooltip: station == null ? tr('房间成员') : tr('在线成员'),
                  onPressed: () => _drawers.currentState?.openEndDrawer(),
                  icon: PackIcon('members'),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        if (s.activity.recent.isNotEmpty) _activityBar(),
        if (station == null && s.weakLink)
          const Text('弱网 · 语音优先，附件已降速', style: TextStyle(color: Colors.amber)),
        if (s.fileWarning != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              s.fileWarning!,
              style: const TextStyle(color: Colors.amber),
            ),
          ),
        if (failures != 0)
          const Text(
            '部分快捷键已被占用，请在设置中更换。',
            style: TextStyle(color: Colors.amber),
          ),
        if (audioNote != null) Text(audioNote!),
        if (s.recoveryHint != null || s.notice != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              s.recoveryHint ?? s.notice!,
              style: const TextStyle(color: soft),
            ),
          ),
        if (station != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Text(
              station.warning ?? station.summary,
              style: TextStyle(
                color: station.warning == null ? mint : Colors.amber,
              ),
            ),
          ),
        if (station == null &&
            s.peers.values.any((p) => p.status == '未能直连' || p.status == '连接中断'))
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              s.directHint,
              style: const TextStyle(color: Colors.amber),
            ),
          ),
        if (s.chat.unread > 0 || s.chat.focus != null || s.chat.filtered)
          TextButton(
            onPressed: () => s.chat.unread > 0
                ? s.chat.markRead(locate: true)
                : s.chat.go(null),
            child: Text(
              s.chat.unread > 0
                  ? s.chat.inbox.jumpLabel
                  : s.chat.filtered
                  ? '找到 ${s.chat.visible.length} 条 · 返回聊天'
                  : '回到最新',
            ),
          ),
        Expanded(
          child: s.history.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PackIcon('chat', color: soft, size: 42),
                        const SizedBox(height: 16),
                        Text(
                          station != null
                              ? '开始频道聊天'
                              : s.peers.isEmpty
                              ? '等待朋友加入'
                              : writable
                              ? '可以开始聊天了'
                              : '正在建立点对点连接',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          station != null
                              ? '消息保存到服务器。选择语音频道后可开麦。'
                              : '文字仅发给已连接的成员，离开后清空。',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: soft),
                        ),
                        if (!wide && s.host)
                          Builder(
                            builder: (ctx) => TextButton(
                              onPressed: () => Scaffold.of(ctx).openDrawer(),
                              child: const Text('邀请朋友或审批申请'),
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              : _timeline(),
        ),
        if (s.station?.progress case final String progress)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Icon(Icons.swap_vert_rounded, color: mint, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(progress, overflow: TextOverflow.ellipsis),
                ),
                if (s.station!.resumeTools)
                  IconButton(
                    tooltip: s.station!.transferPaused ? '继续传输' : '暂停传输',
                    onPressed: s.station!.pauseTransfer,
                    icon: Icon(
                      s.station!.transferPaused
                          ? Icons.play_arrow
                          : Icons.pause,
                    ),
                  ),
                TextButton(
                  onPressed: s.station!.cancelTransfer,
                  child: const Text('取消传输'),
                ),
              ],
            ),
          ),
        if (s.chat.composing)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 14),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              color: mint.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${s.chat.composeLabel} · ${s.chat.summary}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: mint),
                  ),
                ),
                IconButton(
                  tooltip: '取消回复或编辑',
                  onPressed: () => _replaceDraft(s.chat.cancel(draft.text)),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            focusNode: _typing,
            controller: draft,
            enabled: writable,
            maxLength: 1000,
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              fillColor: skin('panel', panel),
              counterText: '',
              hintText: station != null
                  ? tr('发送频道消息')
                  : writable
                  ? tr('发送临时消息')
                  : '等待成员连接',
              prefixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: s.fileHint,
                    icon: PackIcon('attach', size: 20),
                    visualDensity: VisualDensity.compact,
                    onPressed: s.canAttach
                        ? () => pickAttachment(context, s)
                        : null,
                  ),
                  IconButton(
                    tooltip: '提及成员',
                    icon: PackIcon('mention', size: 20),
                    visualDensity: VisualDensity.compact,
                    onPressed: writable && s.chat.members.isNotEmpty
                        ? _mention
                        : null,
                  ),
                ],
              ),
              suffixIcon: IconButton(
                onPressed: writable ? _send : null,
                icon: s.chat.editing == null
                    ? PackIcon('send')
                    : const Icon(Icons.check_rounded),
                tooltip: s.chat.editing == null ? '发送' : '保存',
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: packs, builder: (_, _) => content(context));
  Widget content(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 740;
    final active = s.phase == Phase.active;
    return PopScope(
      canPop: leaving,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || leaving) return;
        final state = _drawers.currentState;
        if (state != null && state.isEndDrawerOpen) {
          state.closeEndDrawer();
        } else if (state != null && state.isDrawerOpen) {
          state.closeDrawer();
        } else {
          _exit();
        }
      },
      child: Scaffold(
        key: _drawers,
        backgroundColor: skin('background', dark),
        endDrawer: active && !split
            ? Drawer(
                backgroundColor: skin('panel', panel),
                child: SafeArea(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: CloseButton(
                          onPressed: () =>
                              _drawers.currentState?.closeEndDrawer(),
                        ),
                      ),
                      ..._members(),
                    ],
                  ),
                ),
              )
            : null,
        drawer: active && !wide
            ? Drawer(child: SafeArea(child: _side()))
            : null,
        body: BackdropBody(
          hidden: _hidden,
          child: SafeArea(
            child: !active
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 20),
                        Text(s.phase == Phase.waiting ? '等待房主批准…' : '正在连接…'),
                        TextButton(
                          onPressed: () => s.leave(),
                          child: const Text('取消'),
                        ),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            if (wide) SizedBox(width: 284, child: _side()),
                            Expanded(child: _chat(wide)),
                            if (split)
                              SizedBox(
                                width: 245,
                                child: ColoredBox(
                                  color: look.pane('members', panel),
                                  child: ListView(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    children: _members(),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        padding: EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: wide ? 12 : 3,
                        ),
                        decoration: BoxDecoration(
                          color: skin('panel', panel),
                          border: const Border(top: BorderSide(color: edge)),
                        ),
                        child: Row(
                          children: [
                            if (wide)
                              Expanded(
                                child: Text(
                                  s.station != null
                                      ? '  ${s.site.host} · ${s.station!.summary}'
                                      : '  直连 ${s.peers.values.where((p) => p.connected).length} / ${s.peers.length}   ·   ${s.site.host}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: soft),
                                ),
                              ),
                            if (!s.listenOnly)
                              ListenableBuilder(
                                listenable: board,
                                builder: (context, _) => IconButton(
                                  tooltip: board.live
                                      ? '停止音效或应用分享'
                                      : '音效板 · 应用声音',
                                  onPressed: board.live
                                      ? () => board.stop()
                                      : () => board.open(context),
                                  icon: board.live
                                      ? const Icon(
                                          Icons.stop_circle,
                                          color: Colors.amber,
                                        )
                                      : PackIcon(
                                          'soundboard',
                                          color: skin('accent', mint),
                                        ),
                                ),
                              ),
                            if (!s.listenOnly)
                              IconButton(
                                tooltip: s.pushMode ? '切回点击开麦' : '启用按住说话',
                                icon: PackIcon(
                                  'pushToTalk',
                                  tint: s.pushMode,
                                  color: s.pushMode ? mint : soft,
                                ),
                                onPressed: () => pushMode(!s.pushMode),
                              ),
                            if (wide && !s.listenOnly)
                              Padding(
                                padding: const EdgeInsets.only(right: 14),
                                child: Text(
                                  s.pushMode
                                      ? (options.keys[0] == 0
                                            ? '按住麦克风按钮说话'
                                            : '按住 ${bindings[options.keys[0]]} 说话')
                                      : '按住说话',
                                  style: TextStyle(
                                    color: s.pushMode ? mint : soft,
                                  ),
                                ),
                              ),
                            IconButton(
                              tooltip: mix.deaf ? '恢复扬声器' : '关闭扬声器',
                              onPressed: silence,
                              icon: mix.deaf
                                  ? PackIcon(
                                      'speaker',
                                      off: true,
                                      fallbackIcon: Icons.volume_off,
                                      color: Colors.amber,
                                    )
                                  : PackIcon('speaker', color: soft),
                            ),
                            Flexible(
                              flex: wide ? 0 : 1,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: micControl(),
                              ),
                            ),
                            if (!wide) const SizedBox(width: 1),
                            const SizedBox(width: 8),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                backgroundColor: const Color(0xff412634),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                foregroundColor: const Color(0xffffa3b2),
                              ),
                              onPressed: _exit,
                              icon: PackIcon('leave'),
                              label: Text(wide && s.host ? '结束房间' : tr('离开')),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

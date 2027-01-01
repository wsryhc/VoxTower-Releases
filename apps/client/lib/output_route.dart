import 'choices.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'native_mix.dart';

/// The desired output is local to this client. Never mutate system defaults.
class OutputRoute {
  OutputRoute({required this.windows});
  final bool windows;
  void Function(String, String)? onSelected;
  Map<String, String> devices = {};
  String choice = '', system = '';
  String? warning;
  bool busy = false;

  // WebRTC creates one Android audio device module per application lifetime.
  // Decide before even enumerating devices, which implicitly initializes it.
  bool mediaRoute = false;
  bool directCall = false;
  bool _inVoice = false;
  String? initializedMode;
  Future<void> initializeAndroid(String mode) async {
    if (initializedMode != null) return;
    final route = await NativeMix.channel.invokeMethod<String>(
      'mediaRoute',
      mode,
    );
    mediaRoute = route == 'media';
    directCall = route == 'direct';
    if (directCall) system = 'bluetooth';
    await WebRTC.initialize(
      options: {
        if (mediaRoute)
          'androidAudioConfiguration': {
            ...AndroidAudioConfiguration.media.toMap(),
            'manageAudioFocus': false,
          },
      },
    );
    initializedMode = mode;
  }

  String get target => choice.isEmpty ? system : choice;

  Future<void> _selectCall(String id) async {
    final ok = await NativeMix.channel.invokeMethod<bool>('callSelect', id);
    if (ok != true) throw StateError('Call device unavailable');
  }

  int _request = 0;
  Future<bool> enterVoice() async {
    if (!directCall || _inVoice) return true;
    final request = ++_request;
    _inVoice = true;
    try {
      await _selectCall(target);
      if (request != _request) return false;
      warning = null;
      return true;
    } catch (_) {
      if (request != _request) return false;
      await exitVoice();
      warning = '通话设备未就绪，请检查蓝牙或选择其他输出设备后重新进语音。';
      rethrow;
    }
  }

  Future<void> exitVoice() async {
    if (!_inVoice) return;
    ++_request;
    _inVoice = false;
    try {
      await NativeMix.channel.invokeMethod<void>('callRelease');
    } catch (_) {
      // The engine may already have released its device during shutdown.
    }
  }

  static String matchDefault(Iterable<String> ids, String device) =>
      ids.where((id) => id.toLowerCase() == device.toLowerCase()).firstOrNull ??
      '';

  Future<void> load(List<MediaDeviceInfo> list) async {
    if (directCall) {
      devices =
          await NativeMix.channel.invokeMapMethod<String, String>(
            'callDevices',
          ) ??
          {};
    } else {
      devices = {
        for (final d in list)
          if (d.kind == 'audiooutput' && d.deviceId.isNotEmpty)
            d.deviceId: d.label.isEmpty ? '播放设备 ${d.deviceId}' : d.label,
      };
    }
    warning = null;
    if (windows) {
      try {
        final id = await NativeMix.channel.invokeMethod<String>(
          'defaultOutput',
        );
        system = matchDefault(devices.keys, id ?? '');
      } catch (_) {
        system = '';
      }
    }
    if (choice.isNotEmpty && !devices.containsKey(choice)) {
      choice = '';
      warning = '原输出设备已断开，请重新选择耳机。';
    }
    if (devices.isEmpty) warning = '未检测到输出设备，连接耳机后请刷新。';
  }

  Future<void> prepare({bool apply = true}) async {
    if (busy || mediaRoute) return;
    busy = true;
    try {
      await load(
        directCall ? [] : await navigator.mediaDevices.enumerateDevices(),
      );
      if (!directCall && apply && target.isNotEmpty) {
        await Helper.selectAudioOutput(target);
      }
    } catch (_) {
      warning = '无法配置播放设备，请刷新后重新选择。';
    } finally {
      busy = false;
    }
  }

  Future<void> select(String id) async {
    if (busy) return;
    busy = true;
    try {
      final output = id.isEmpty ? system : id;
      if (output.isEmpty) {
        warning = '无法确定当前默认设备，请直接选择耳机。';
        return;
      }
      if (directCall) {
        if (_inVoice) await _selectCall(output);
      } else {
        await Helper.selectAudioOutput(output);
      }
      choice = id;
      warning = null;
    } catch (_) {
      warning = '切换失败，请检查耳机连接后刷新。';
    } finally {
      busy = false;
    }
  }

  Future<String> check() async {
    try {
      final status = await NativeMix.channel.invokeMethod<String>(
        'outputStatus',
        target,
      );
      return const {
            'appMuted': 'VoxTower 在 Windows 音量合成器中已静音或音量为零。',
            'deviceMuted': 'Windows 播放设备已静音或音量为零。',
            'app-left': 'VoxTower 播放会话的左声道音量为零，请检查应用音量平衡。',
            'app-right': 'VoxTower 播放会话的右声道音量为零，请检查应用音量平衡。',
            'device-left': '耳机左声道音量为零，请在 Windows 声音设置中检查设备左右平衡。',
            'device-right': '耳机右声道音量为零，请在 Windows 声音设置中检查设备左右平衡。',
            'inactive': '未检测到活跃播放，请让对方开麦后重试，或刷新输出设备。',
            'mismatch': '实际播放设备与选择不一致，请刷新或在 Windows 音量合成器中检查输出。',
            'playing': 'Windows 播放会话正常。听不到时请核对耳机、收听音量和系统音量。',
          }[status] ??
          '无法读取 Windows 播放状态。';
    } catch (_) {
      return '无法读取 Windows 播放状态。';
    }
  }
}

class _RouteLabel extends StatelessWidget {
  const _RouteLabel(this.label, this.detail);
  final String label, detail;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, maxLines: 2),
      const SizedBox(height: 2),
      Text(detail, maxLines: 3, style: const TextStyle(fontSize: 12)),
    ],
  );
}

class AndroidRoutePicker extends StatelessWidget {
  const AndroidRoutePicker(this.route, this.mode, this.save, {super.key});
  final OutputRoute route;
  final String mode;
  final ValueChanged<String> save;
  @override
  Widget build(BuildContext context) {
    final pending =
        route.initializedMode != null && route.initializedMode != mode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        VoxPicker<String>(
          initialValue: mode,
          decoration: const InputDecoration(
            labelText: '蓝牙与媒体声音',
            prefixIcon: Icon(Icons.headphones),
          ),
          items: const [
            DropdownMenuItem(
              value: 'auto',
              child: _RouteLabel('自动 · 蓝牙优先媒体模式', '蓝牙媒体模式下不支持耳机麦克风'),
            ),
            DropdownMenuItem(
              value: 'media',
              child: _RouteLabel('始终跟随系统媒体输出', '使用手机麦克风，不支持蓝牙耳机麦克风'),
            ),
            DropdownMenuItem(
              value: 'call',
              child: _RouteLabel('通话模式 · 支持耳机麦克风', '进出语音时，其他应用可能短暂外放'),
            ),
          ],
          onChanged: (v) {
            if (v != null) save(v);
          },
        ),
        const SizedBox(height: 6),
        Text(switch (mode) {
          'call' => '手机切换蓝牙通话模式时，音乐和游戏的音质可能变化。担心外放时，请在进出语音前暂停播放。',
          'media' => '声音跟随系统媒体设备。更适合边听音乐、玩游戏边聊天。',
          _ => '首次进房时检测蓝牙。连着蓝牙耳机时，用耳机听、用手机说。',
        }),
        if (pending) const Text('完全退出并重新打开应用后生效。'),
        if (route.initializedMode != null)
          Text(route.mediaRoute ? '当前使用系统媒体输出' : '当前使用通话输出'),
        const SizedBox(height: 12),
      ],
    );
  }
}

class OutputPicker extends StatefulWidget {
  const OutputPicker(this.route, {super.key, this.inRoom = false});
  final OutputRoute route;
  final bool inRoom;
  @override
  State<OutputPicker> createState() => _OutputPickerState();
}

class _OutputPickerState extends State<OutputPicker> {
  String? report;
  bool working = false;

  Future<void> update({String? id, bool check = false}) async {
    if (working) return;
    setState(() {
      working = true;
      report = null;
    });
    final route = widget.route;
    if (check) {
      report = await route.check();
    } else if (id == null || id.isEmpty) {
      if (id != null) route.choice = '';
      await route.prepare(apply: widget.inRoom);
    } else if (widget.inRoom) {
      await route.select(id);
    } else {
      route.choice = id;
      route.warning = null;
    }
    if (id != null &&
        route.choice == id &&
        (id.isEmpty || route.warning == null)) {
      route.onSelected?.call(id, route.devices[id] ?? '');
    }
    if (mounted) setState(() => working = false);
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final automatic = route.devices[route.system];
    final disabled = working || route.busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: VoxPicker<String>(
                key: ValueKey('output-${route.choice}-$working'),
                initialValue: route.directCall
                    ? route.target
                    : route.choice.isEmpty && !route.windows
                    ? null
                    : route.choice,
                hint: const Text('系统自动选择'),
                decoration: const InputDecoration(
                  labelText: '输出设备',
                  prefixIcon: Icon(Icons.headphones_rounded, size: 20),
                ),
                items: [
                  if (route.windows)
                    DropdownMenuItem(
                      value: '',
                      child: Text(
                        automatic == null ? '系统默认' : '默认 · $automatic',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  for (final entry in route.devices.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: disabled ? null : (id) => update(id: id),
              ),
            ),
            IconButton(
              tooltip: '刷新输出设备',
              onPressed: disabled ? null : () => update(),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (route.warning != null)
          Text(route.warning!, style: const TextStyle(color: Colors.orange)),
        if (widget.inRoom && route.windows)
          TextButton.icon(
            onPressed: disabled ? null : () => update(check: true),
            icon: const Icon(Icons.hearing, size: 18),
            label: const Text('检查播放状态'),
          ),
        if (report != null) Text(report!, style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 12),
      ],
    );
  }
}

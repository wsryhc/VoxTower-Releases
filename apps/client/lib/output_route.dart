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

  String get target => choice.isEmpty ? system : choice;

  static String matchDefault(Iterable<String> ids, String device) =>
      ids.where((id) => id.toLowerCase() == device.toLowerCase()).firstOrNull ??
      '';

  Future<void> load(List<MediaDeviceInfo> list) async {
    devices = {
      for (final d in list)
        if (d.kind == 'audiooutput' && d.deviceId.isNotEmpty)
          d.deviceId: d.label.isEmpty ? '播放设备 ${d.deviceId}' : d.label,
    };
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
    if (busy) return;
    busy = true;
    try {
      await load(await navigator.mediaDevices.enumerateDevices());
      if (apply && target.isNotEmpty) await Helper.selectAudioOutput(target);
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
      await Helper.selectAudioOutput(output);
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
                initialValue: route.choice.isEmpty && !route.windows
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

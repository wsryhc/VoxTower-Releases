part of 'room.dart';

class _Settings extends StatefulWidget {
  const _Settings(this.room);
  final _RoomState room;
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  _RoomState get r => widget.room;
  CallOptions get options => r.options;

  Map<String, String> inputs = {};
  String? note;
  int tab = 0;
  @override
  void initState() {
    super.initState();
    if (canHost) devices();
    unawaited(
      r.board.run(r.board.refresh).then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  Future<void> devices() async {
    try {
      final list = await navigator.mediaDevices.enumerateDevices();
      if (mounted) {
        setState(
          () => inputs = {
            for (final d in list)
              if (d.kind == 'audioinput' && d.deviceId.isNotEmpty)
                d.deviceId: d.label,
          },
        );
      }
    } catch (_) {
      if (mounted) setState(() => note = '无法读取麦克风列表。');
    }
  }

  Widget keys() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        canHost
            ? 'Windows 通话期间全局生效。音效需先开麦，不会自动打开麦克风。'
            : '外接键盘仅在应用前台有效，音效快捷键需要先开麦。',
        style: const TextStyle(color: soft),
      ),
      for (int i = 0; i < options.keys.length; i++) ...[
        if (i >= 3)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: VoxPicker<String>(
              key: ValueKey(
                'target-$i-${options.pads[i - 3]}-${r.board.targets.length}',
              ),
              initialValue: r.board.targets.containsKey(options.pads[i - 3])
                  ? options.pads[i - 3]
                  : '',
              decoration: InputDecoration(labelText: '音效 ${i - 2} · 播放内容'),
              items: [
                const DropdownMenuItem(value: '', child: Text('未选择')),
                for (final e in r.board.targets.entries)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text(e.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                setState(() => options.pads[i - 3] = v ?? '');
                unawaited(r.saveOptions());
                unawaited(r.registerKeys());
              },
            ),
          ),
        const SizedBox(height: 18),
        VoxPicker<int>(
          key: ValueKey('$i-${options.keys[i]}-$note'),
          initialValue: options.keys[i],
          menuMaxHeight: 300,
          decoration: InputDecoration(
            labelText: bindingNames[i],
            prefixIcon: const PackIcon('keyboard', size: 20),
            errorText: r.failures & (1 << i) != 0 ? '已被其他程序或系统占用' : null,
          ),
          items: [
            for (final e in bindings.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) async {
            if (v == null) return;
            if (!options.rebind(i, v)) {
              setState(() => note = '快捷键不能重复。');
              return;
            }
            setState(() => note = null);
            await r.saveOptions();
            await r.registerKeys();
          },
        ),
      ],
      TextButton(
        onPressed: () {
          setState(() {
            options.keys = [...defaultBindings];
            options.pads = List.filled(4, "");
            note = null;
          });
          unawaited(r.saveOptions());
          r.registerKeys();
        },
        child: const Text('恢复 F8 / F9 / F10'),
      ),
    ],
  );
  Widget extensions() => Column(
    children: [
      const PackPanel(),
      r.releases.panel(),
      if (options.pack != null)
        ListTile(
          title: Text('旧版 · ${options.pack!.name}'),
          trailing: TextButton(
            onPressed: () => setState(() => options.pack = null),
            child: const Text('移除'),
          ),
        ),
    ],
  );
  Widget input() {
    if (r.s.listenOnly) return const Text('当前为仅收听。重新加入时启用麦克风以设置输入。');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('弱网自动降低语音码率'),
          subtitle: const Text('默认关闭。关闭时仍会给附件限速，保持语音优先。'),
          value: options.adaptive,
          onChanged: (v) {
            setState(() => options.adaptive = v);
            r.s.adaptive = v;
            unawaited(r.saveOptions());
          },
        ),
        if (canHost)
          Row(
            children: [
              Expanded(
                child: VoxPicker<String>(
                  key: ValueKey('device-${r.device}-${inputs.length}'),
                  initialValue: inputs.containsKey(r.device) ? r.device : '',
                  decoration: const InputDecoration(
                    labelText: '输入设备',
                    prefixIcon: PackIcon('input', size: 20),
                  ),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('默认麦克风')),
                    for (final d in inputs.entries)
                      DropdownMenuItem(
                        value: d.key,
                        child: Text(d.value, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) async {
                    if (v != null) {
                      await r.changeMode(
                        r.profile ?? VoiceProfile.noise,
                        v,
                        inputs[v],
                      );
                    }
                    if (mounted) setState(() {});
                  },
                ),
              ),
              IconButton(icon: const Icon(Icons.refresh), onPressed: devices),
            ],
          ),
        const SizedBox(height: 12),
        if (r.profile != null)
          ProfilePicker(
            r.profile!,
            r.switching
                ? null
                : (v) async {
                    await r.changeMode(v);
                    if (mounted) setState(() {});
                  },
            key: ValueKey(r.profile),
          ),
        const SizedBox(height: 16),
        ChoiceStrip<int>(
          title: '本地 AI 降噪',
          value: options.noise,
          items: const [
            (0, Icons.power_settings_new_rounded, '关闭'),
            (1, Icons.auto_awesome_outlined, '自动'),
            (2, Icons.graphic_eq_rounded, '开启'),
          ],
          caption: switch (options.noise) {
            0 => '保留当前声音模式，不额外启用 AI 降噪。',
            1 => '按设备性能选择，处理超时会自动回退。静音时暂停。',
            _ => '使用本机 RNNoise 过滤环境噪声。静音时暂停。',
          },
          onChanged: !r.mix.available
              ? null
              : (v) async {
                  options.noise = v;
                  unawaited(r.saveOptions());
                  await r.mix.noise(r.s.canSpeak && !r.s.muted ? v : 0);
                  if (mounted) setState(() {});
                },
        ),
        const SizedBox(height: 12),
        const Divider(),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('按住说话')),
          value: r.s.pushMode,
          onChanged: r.pushMode,
        ),
        MixPanel(r.mix, muted: r.s.muted, listenOnly: false, input: true),
        Text('语音感应门限  ${options.threshold} dBFS'),
        Slider(
          min: -60,
          max: -24,
          divisions: 36,
          value: options.threshold.toDouble(),
          onChanged: (value) {
            setState(() => options.threshold = value.round());
            r.mix.threshold(options.threshold);
            unawaited(r.saveOptions());
          },
        ),
        const Text(
          '数值越高越难触发。先开麦，轻声试说，再调到按键声不会触发的位置。',
          style: TextStyle(color: soft),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = ['输入', '输出', '快捷键', '插件'];
    const icons = ['input', 'output', 'keyboard', 'plugins'];
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    Widget section(int i, bool wide) {
      final selected = i == tab;
      return Semantics(
        selected: selected,
        child: TextButton(
          style: TextButton.styleFrom(
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 14 : 2,
              vertical: 12,
            ),
            alignment: wide ? Alignment.centerLeft : Alignment.center,
            backgroundColor: selected
                ? primary.withValues(alpha: .16)
                : Colors.transparent,
            foregroundColor: selected ? primary : soft,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: () => setState(() {
            tab = i;
            note = null;
          }),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (wide || MediaQuery.sizeOf(context).width >= 380) ...[
                PackIcon(icons[i], size: 18),
                SizedBox(width: wide ? 12 : 5),
              ],
              Flexible(
                child: Text(
                  tr(tabs[i]),
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
      backgroundColor: skin('panel', raised),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 774, maxHeight: 656),
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 630;
            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(wide ? 23 : 16, 10, 10, 10),
                  child: Row(
                    children: [
                      PackIcon(
                        'settings',
                        color: primary,
                        fallbackIcon: Icons.tune_rounded,
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        '设置',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: '关闭',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                if (!wide)
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: theme.scaffoldBackgroundColor,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Row(
                      children: [
                        for (int i = 0; i < tabs.length; i++)
                          Expanded(child: section(i, false)),
                      ],
                    ),
                  ),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide)
                        Container(
                          width: 164,
                          color: theme.scaffoldBackgroundColor,
                          child: ListView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 16,
                            ),
                            children: [
                              for (int i = 0; i < tabs.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 5),
                                  child: section(i, true),
                                ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: ValueListenableBuilder(
                          valueListenable: r.settingsUpdates,
                          builder: (_, _, _) => ListView(
                            key: ValueKey(tab),
                            padding: EdgeInsets.all(wide ? 24 : 16),
                            children: [
                              if (note != null)
                                Text(
                                  note!,
                                  style: const TextStyle(color: Colors.amber),
                                ),
                              if (tab == 0)
                                input()
                              else if (tab == 1) ...[
                                if (defaultTargetPlatform ==
                                    TargetPlatform.android)
                                  AndroidRoutePicker(
                                    r.settingsOutput,
                                    r.options.androidRoute,
                                    (v) {
                                      setState(
                                        () => r.options.androidRoute = v,
                                      );
                                      unawaited(r.saveOptions());
                                    },
                                  ),
                                if (!r.settingsOutput.mediaRoute)
                                  OutputPicker(r.settingsOutput, inRoom: true),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(tr('关闭扬声器')),
                                  value: r.mix.deaf,
                                  onChanged: (_) => r.silence(),
                                ),
                                MixPanel(
                                  r.mix,
                                  muted: r.s.muted,
                                  listenOnly: r.s.listenOnly,
                                  input: false,
                                ),
                              ] else if (tabs[tab] == '快捷键')
                                keys()
                              else
                                extensions(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

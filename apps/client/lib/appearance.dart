part of 'packs.dart';

const _colors = {
  'background': '#171823',
  'panel': '#12131E',
  'accent': '#ACA2FF',
  'text': '#F3F3FC',
  'speaking': '#65DEC0',
};
const _options = {
  'shade': (15, 85, 35),
  'blur': (0, 16, 0),
  'sidebar': (20, 100, 74),
  'members': (20, 100, 66),
  'chat': (0, 100, 15),
  'bubble': (0, 100, 34),
  'position': (0, 100, 50),
};
const _art = {'desktop', 'mobile'};
const _icons = {
  'settings': Icons.settings_outlined,
  'plugins': Icons.extension_outlined,
  'channel': Icons.tag,
  'menu': Icons.menu_rounded,
  'members': Icons.group_outlined,
  'attach': Icons.attach_file,
  'send': Icons.send_rounded,
  'soundboard': Icons.graphic_eq_rounded,
  'speaker': Icons.volume_up_outlined,
  'mic': Icons.mic,
  'leave': Icons.call_end,
  'addServer': Icons.dns_outlined,
  'joinRoom': Icons.link_rounded,
  'createRoom': Icons.add_circle_outline,
  'favorite': Icons.star_rounded,
  'profile': Icons.person_outline,
  'chat': Icons.forum_outlined,
  'appearance': Icons.palette_outlined,
  'next': Icons.chevron_right_rounded,
  'connect': Icons.headphones,
  'voiceChannel': Icons.volume_up_outlined,
  'textChannel': Icons.tag,
  'tempRoom': Icons.spatial_audio_off,
  'account': Icons.manage_accounts_outlined,
  'admin': Icons.admin_panel_settings_outlined,
  'sortChannels': Icons.sort_rounded,
  'newChannel': Icons.add,
  'channelSettings': Icons.tune,
  'deleteChannel': Icons.remove_circle_outline,
  'linkedText': Icons.subdirectory_arrow_right,
  'exitVoice': Icons.headset_off_outlined,
  'member': Icons.person_outline,
  'speaking': Icons.graphic_eq,
  'more': Icons.more_horiz,
  'retry': Icons.refresh_rounded,
  'arrival': Icons.login,
  'departure': Icons.logout,
  'invite': Icons.link,
  'qr': Icons.qr_code_rounded,
  'quick': Icons.bolt,
  'mention': Icons.alternate_email_rounded,
  'search': Icons.manage_search_rounded,
  'pushToTalk': Icons.touch_app_rounded,
  'input': Icons.mic_none_rounded,
  'output': Icons.headphones_rounded,
  'keyboard': Icons.keyboard_outlined,
  'install': Icons.file_open_outlined,
  'file': Icons.insert_drive_file_outlined,
  'pin': Icons.push_pin_rounded,
};
const _eventLabels = {
  'mute': '关麦',
  'unmute': '开麦',
  'poke': '被戳',
  'join': '成员加入',
  'leave': '成员离开',
};
Color _hex(String s) => Color(int.parse('ff${s.substring(1)}', radix: 16));
bool _validOption(String k, String v) {
  if (_colors.containsKey(k)) {
    if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)) return false;
    final l = _hex(v).computeLuminance();
    return switch (k) {
      'panel' || 'background' => l <= .12,
      'text' => l >= .65,
      _ => l >= .35,
    };
  }
  final spec = _options[k], n = int.tryParse(v);
  return spec != null && n != null && n >= spec.$1 && n <= spec.$2;
}

bool _imageHeader(Uint8List b) =>
    b.length >= 12 &&
    ((b[0] == 255 && b[1] == 216 && b[2] == 255) ||
        (b[0] == 137 && String.fromCharCodes(b, 1, 4) == 'PNG') ||
        (String.fromCharCodes(b, 0, 4) == 'RIFF' &&
            String.fromCharCodes(b, 8, 12) == 'WEBP'));
bool _packImage(String s, {bool icon = false}) {
  final b = base64Decode(s);
  return b.length <= (icon ? 32768 : 600 * 1024) &&
      _imageHeader(b) &&
      (!icon || b.first == 137);
}

// Validate before decoding, bypass the shared cache and bake blur only on change.
Future<ui.Image> _decodeArt(
  Uint8List b,
  int limit,
  int blur, {
  bool icon = false,
  bool personal = false,
}) async {
  if (!_imageHeader(b)) throw const FormatException();
  final buffer = await ui.ImmutableBuffer.fromUint8List(b);
  try {
    final d = await ui.ImageDescriptor.encoded(buffer);
    try {
      final maxSide = math.max(d.width, d.height);
      if (maxSide >
              (icon
                  ? 128
                  : personal
                  ? 8192
                  : 4096) ||
          d.width * d.height > (personal ? 24000000 : 8400000)) {
        throw const FormatException();
      }
      final scale = math.min(1.0, limit / maxSide);
      final codec = await d.instantiateCodec(
        targetWidth: math.max(1, (d.width * scale).round()),
        targetHeight: math.max(1, (d.height * scale).round()),
      );
      try {
        if (codec.frameCount != 1) throw const FormatException();
        final img = (await codec.getNextFrame()).image;
        if (blur == 0) return img;
        try {
          final rec = ui.PictureRecorder();
          final sigma = blur * math.max(img.width, img.height) / 1280;
          Canvas(rec).drawImage(
            img,
            Offset.zero,
            Paint()
              ..imageFilter = ui.ImageFilter.blur(
                sigmaX: sigma,
                sigmaY: sigma,
                tileMode: TileMode.clamp,
              ),
          );
          final pic = rec.endRecording();
          try {
            return await pic.toImage(img.width, img.height);
          } finally {
            pic.dispose();
          }
        } finally {
          img.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      d.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

class Appearance {
  final overrides = <String, String>{};
  bool defaults = false;
  String? local;
  Map<String, String> get theme =>
      defaults ? const {} : packs.items['theme']?.entries ?? const {};
  String? get(String k) => overrides[k] ?? theme[k];
  int level(String k) => int.tryParse(get(k) ?? '') ?? _options[k]!.$3;
  bool get wallpaper => local != null || _art.any(theme.containsKey);
  Color pane(String k, Color fallback) =>
      skin('panel', fallback).withValues(alpha: wallpaper ? level(k) / 100 : 1);
  File get _prefs => File('$dir/style.json');
  String get dir => packs.folder!.path;
  String? _loaded;
  Future<bool> load() async {
    final f = _prefs;
    final raw = await f.exists() && await f.length() < 4096
        ? await f.readAsString()
        : '{}';
    if (_loaded == raw) return false;
    final m = jsonDecode(raw) as Map;
    final path = m['file'];
    final next = <String, String>{};
    if (m['values'] is Map) {
      for (final e in (m['values'] as Map).entries) {
        if (e.value is String && _validOption(e.key, e.value)) {
          next[e.key] = e.value;
        }
      }
    }
    local =
        path is String &&
            RegExp(r'^wall-\d+\.img$').hasMatch(path) &&
            await File('$dir/$path').exists()
        ? path
        : null;
    overrides
      ..clear()
      ..addAll(next);
    defaults = m['defaults'] == true;
    _loaded = raw;
    return true;
  }

  Future<void> save(
    Map<String, String> values, {
    required bool useDefaults,
    required bool keepPhoto,
    Uint8List? photo,
  }) async {
    final old = local;
    final name = photo != null
        ? 'wall-${DateTime.now().microsecondsSinceEpoch}.img'
        : keepPhoto
        ? old
        : null;
    final raw = jsonEncode({
      'values': values,
      'defaults': useDefaults,
      'file': name,
    });
    final temp = File('${_prefs.path}.$pid.tmp');
    try {
      if (photo != null) {
        await File('$dir/$name').writeAsBytes(photo, flush: true);
      }
      await temp.writeAsString(raw, flush: true);
      await temp.rename(_prefs.path);
    } catch (_) {
      if (photo != null) {
        try {
          await File('$dir/$name').delete();
        } catch (_) {}
      }
      rethrow;
    }
    overrides
      ..clear()
      ..addAll(values);
    defaults = useDefaults;
    local = name;
    _loaded = raw;
    if (old != null && old != name) {
      try {
        await File('$dir/$old').delete();
      } catch (_) {}
    }
  }
}

final look = Appearance();

// One dependency for the whole navigator, including menus and already open dialogs.
class IconPackScope extends InheritedWidget {
  const IconPackScope({super.key, required this.pack, required super.child});
  final VoxPack? pack;
  @override
  bool updateShouldNotify(IconPackScope oldWidget) => pack != oldWidget.pack;
}

class PackIcon extends StatelessWidget {
  const PackIcon(
    this.slot, {
    super.key,
    this.color,
    this.size,
    this.fallbackIcon,
    this.tint = false,
    this.off = false,
  });
  final String slot;
  final double? size;
  final Color? color;
  final IconData? fallbackIcon;
  final bool tint, off;
  @override
  Widget build(BuildContext context) {
    final pack =
        context.dependOnInheritedWidgetOfExactType<IconPackScope>()?.pack ??
        packs.items['icons'];
    final bytes = pack?.iconBytes;
    final data = bytes == null
        ? null
        : bytes[slot] ?? (slot == 'textChannel' ? bytes['channel'] : null);
    final fallback = Icon(
      fallbackIcon ?? _icons[slot],
      color: color,
      size: size,
    );
    if (data == null) return fallback;
    final style = IconTheme.of(context);
    final d = size ?? style.size ?? 24;
    final ink = color ?? style.color ?? Colors.white;
    return SizedBox.square(
      dimension: d,
      child: CustomPaint(
        foregroundPainter: off ? _MuteMark(ink) : null,
        child: Image.memory(
          data,
          width: d,
          height: d,
          color: tint || off ? ink : null,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, _, _) => fallback,
        ),
      ),
    );
  }
}

// Keep mute/deafen state legible even when the base glyph is user supplied.
class _MuteMark extends CustomPainter {
  const _MuteMark(this.ink);
  final Color ink;
  @override
  void paint(Canvas c, Size size) {
    final w = size.shortestSide;
    final pen = Paint()..strokeCap = StrokeCap.round;
    final a = Offset(w * .12, w * .12), b = Offset(w * .88, w * .88);
    c.drawLine(
      a,
      b,
      pen
        ..strokeWidth = w * .21
        ..color = ink.computeLuminance() > .35
            ? const Color(0xff131527)
            : const Color(0xffdaf5ff),
    );
    c.drawLine(
      a,
      b,
      pen
        ..strokeWidth = w * .105
        ..color = ink,
    );
  }

  @override
  bool shouldRepaint(_MuteMark oldDelegate) => ink != oldDelegate.ink;
}

class ArtLayer extends StatefulWidget {
  const ArtLayer({
    super.key,
    required this.config,
    this.file,
    this.bytes,
    this.preview = false,
    this.hidden = false,
  });
  final Map<String, String> config;
  final String? file;
  final Uint8List? bytes;
  final bool preview, hidden;
  @override
  State<ArtLayer> createState() => _ArtLayerState();
}

class _ArtLayerState extends State<ArtLayer> with WidgetsBindingObserver {
  ui.Image? image;
  Object? source;
  int blur = -1, ticket = 0;
  bool asleep = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    asleep = paused(WidgetsBinding.instance.lifecycleState);
  }

  bool paused(AppLifecycleState? s) =>
      s == AppLifecycleState.paused || s == AppLifecycleState.hidden;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (paused(state) != asleep) {
      asleep = paused(state);
      _refresh();
      if (mounted) setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refresh();
  }

  @override
  void didUpdateWidget(ArtLayer old) {
    super.didUpdateWidget(old);
    _refresh();
  }

  int value(String key) =>
      int.tryParse(widget.config[key] ?? '') ?? _options[key]!.$3;
  void _refresh() {
    final portrait = MediaQuery.sizeOf(context).aspectRatio < 1;
    final a = widget.config;
    final data =
        widget.bytes ??
        widget.file ??
        (portrait ? a['mobile'] ?? a['desktop'] : a['desktop'] ?? a['mobile']);
    final next = asleep || widget.hidden ? null : data;
    if (source == next && blur == value('blur')) return;
    final same = source == next;
    source = next;
    blur = value('blur');
    final id = ++ticket;
    timer?.cancel();
    if (!same || next == null) {
      image?.dispose();
      image = null;
    }
    if (next == null) return;
    Future<void> render() async {
      try {
        Uint8List bytes;
        if (widget.file != null && widget.bytes == null) {
          final f = File('${look.dir}/${widget.file}');
          if (await f.length() > 10 * 1024 * 1024) {
            throw const FormatException();
          }
          bytes = await f.readAsBytes();
        } else {
          bytes = next is Uint8List ? next : base64Decode(next as String);
        }
        if (ticket != id) return;
        final img = await _decodeArt(
          bytes,
          widget.preview
              ? 520
              : Platform.isAndroid
              ? 1280
              : 1600,
          blur,
          personal: widget.bytes != null || widget.file != null,
        );
        if (ticket != id) {
          img.dispose();
          return;
        }
        setState(() {
          image?.dispose();
          image = img;
        });
      } catch (_) {
        if (ticket == id) packs.notice('背景图片读取失败，请重新选择。');
      }
    }

    if (same) {
      timer = Timer(const Duration(milliseconds: 180), render);
    } else {
      unawaited(render());
    }
  }

  @override
  void dispose() {
    ticket++;
    timer?.cancel();
    image?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bg = _hex(widget.config['background'] ?? _colors['background']!);
    if (image == null) return ColoredBox(color: bg);
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: bg),
          RawImage(
            image: image,
            fit: BoxFit.cover,
            alignment: Alignment(value('position') / 50 - 1, 0),
            filterQuality: FilterQuality.low,
          ),
          ColoredBox(
            color: Colors.black.withValues(alpha: value('shade') / 100),
          ),
          ColoredBox(color: bg.withValues(alpha: value('chat') / 100)),
        ],
      ),
    );
  }
}

class BackdropBody extends StatelessWidget {
  const BackdropBody({super.key, required this.child, this.hidden = false});
  final Widget child;
  final bool hidden;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (look.wallpaper)
        ArtLayer(
          config: {...look.theme, ...look.overrides},
          file: look.local,
          hidden: hidden,
        ),
      KeyedSubtree(key: const ValueKey('content'), child: child),
    ],
  );
}

class ArtPreview extends StatelessWidget {
  const ArtPreview(this.config, {super.key, this.file, this.bytes});
  final Map<String, String> config;
  final String? file;
  final Uint8List? bytes;
  @override
  Widget build(BuildContext context) {
    Color color(String k) => _hex(config[k] ?? _colors[k]!);
    Color pane(String k) => color('panel').withValues(
      alpha: (int.tryParse(config[k] ?? '') ?? _options[k]!.$3) / 100,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 142,
        width: 440,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ArtLayer(config: config, preview: true, file: file, bytes: bytes),
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ColoredBox(
                  color: pane('sidebar'),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Icon(Icons.tag, color: color('accent')),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Container(
                      margin: const EdgeInsets.all(8),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: pane('bubble'),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        '晚上好，开麦吗？',
                        style: TextStyle(color: color('text'), fontSize: 13),
                      ),
                    ),
                  ),
                ),
                ColoredBox(
                  color: pane('members'),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.graphic_eq, color: color('speaking')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> editLook(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const AppearanceDialog(),
);

class AppearanceDialog extends StatefulWidget {
  const AppearanceDialog({super.key});
  @override
  State<AppearanceDialog> createState() => _AppearanceDialogState();
}

class _AppearanceDialogState extends State<AppearanceDialog> {
  final draft = {...look.overrides};
  bool defaults = look.defaults, keep = true, busy = false;
  Uint8List? bytes;
  String? error;
  Map<String, String> get config => {
    if (!defaults) ...?packs.items['theme']?.entries,
    ...draft,
  };
  Future<void> pick() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: false,
      );
      if (result == null || !mounted) return;
      final file = File(result.files.single.path!);
      if (await file.length() > 10485760) throw const FormatException();
      final b = await file.readAsBytes();
      (await _decodeArt(b, 96, 0, personal: true)).dispose();
      if (mounted) {
        bytes = b;
        keep = false;
      }
    } catch (_) {
      error = '请选择静态 JPG、PNG 或 WebP，最多 10 MiB、2400 万像素，最长边 8192。';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> save() async {
    setState(() {
      busy = true;
    });
    try {
      await packs.setLook(draft, defaults, keep, bytes);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = '保存失败，请检查本机可用空间。';
        });
      }
    }
  }

  Future<void> color(String k, String label) async {
    var v = config[k] ?? _colors[k]!;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final valid = _validOption(k, v);
          return AlertDialog(
            title: Text(label),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: v,
                  maxLength: 7,
                  onChanged: (s) => update(() => v = s.trim()),
                  decoration: InputDecoration(
                    labelText: '#RRGGBB',
                    errorText: valid ? null : '请输入有效色值，底色需深，文字和强调色需亮',
                  ),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final c in {
                      _colors[k]!,
                      '#15162D',
                      '#241B2C',
                      '#092A32',
                      '#AAE6FF',
                      '#FFB8DA',
                      '#FFE3A9',
                      '#8AF0CF',
                      '#F3F3FC',
                      '#DDD0FF',
                    }.where((c) => _validOption(k, c)))
                      IconButton(
                        tooltip: c,
                        onPressed: () => Navigator.pop(ctx, c),
                        icon: Icon(Icons.circle, color: _hex(c), size: 32),
                      ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(ctx, v) : null,
                child: const Text('确定'),
              ),
            ],
          );
        },
      ),
    );
    if (result != null && mounted) setState(() => draft[k] = result);
  }

  void reset(bool original) => setState(() {
    defaults = original;
    keep = false;
    bytes = null;
    draft.clear();
    error = null;
  });
  @override
  Widget build(BuildContext context) {
    final a = config;
    final path = keep ? look.local : null;
    final hasPhoto = bytes != null || path != null || _art.any(a.containsKey);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      contentPadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
      title: const Text('外观与背景'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ArtPreview(a, file: path, bytes: bytes),
              const SizedBox(height: 10),
              Text(
                bytes != null || path != null
                    ? '个人图片 · 仅保存在此设备'
                    : defaults
                    ? '默认主题'
                    : packs.items['theme']?.name ?? '默认主题',
              ),
              if (error != null)
                Text(error!, style: const TextStyle(color: Colors.amber)),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: busy ? null : pick,
                    icon: const Icon(Icons.photo_outlined),
                    label: const Text('选择图片'),
                  ),
                  if (path != null || bytes != null)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              keep = false;
                              bytes = null;
                            }),
                      child: const Text('移除图片'),
                    ),
                  if (packs.items.containsKey('theme'))
                    TextButton(
                      onPressed: busy ? null : () => reset(false),
                      child: const Text('使用插件原样'),
                    ),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final e in const {
                    'accent': '强调色',
                    'background': '背景',
                    'panel': '面板',
                    'text': '文字',
                    'speaking': '说话',
                  }.entries)
                    ActionChip(
                      avatar: Icon(
                        Icons.circle,
                        color: _hex(a[e.key] ?? _colors[e.key]!),
                        size: 18,
                      ),
                      label: Text(e.value),
                      onPressed: busy ? null : () => color(e.key, e.value),
                    ),
                ],
              ),
              if (hasPhoto) ...[
                const SizedBox(height: 8),
                const Text('背景效果 · 滑动调整，向右增加不透明度'),
                for (final e in const {
                  'position': '左右定位',
                  'shade': '暗色遮罩',
                  'blur': '模糊',
                  'chat': '聊天底色',
                  'sidebar': '频道栏',
                  'members': '成员栏',
                  'bubble': '消息气泡',
                }.entries)
                  Builder(
                    builder: (_) {
                      final spec = _options[e.key]!,
                          n = int.tryParse(a[e.key] ?? '') ?? spec.$3;
                      return Row(
                        children: [
                          SizedBox(width: 68, child: Text(e.value)),
                          Expanded(
                            child: Slider(
                              value: n.toDouble(),
                              min: spec.$1.toDouble(),
                              max: spec.$2.toDouble(),
                              onChanged: (v) => setState(
                                () => draft[e.key] = v.round().toString(),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 38,
                            child: Text('$n${e.key == 'blur' ? '' : '%'}'),
                          ),
                        ],
                      );
                    },
                  ),
              ],
              const Text(
                '恢复默认会清除个人图片和配色，保留已安装的插件。',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => reset(true),
          child: const Text('恢复默认'),
        ),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: busy ? null : save, child: const Text('保存')),
      ],
    );
  }
}

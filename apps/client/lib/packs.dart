import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'call_options.dart';
import 'sound_clip.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'verified.dart';

part 'appearance.dart';

const packTypes = {
  'theme': '主题',
  'icons': '图标包',
  'language': '语言包',
  'sounds': '提示语音包',
  'soundboard': '频道音效包',
  'quick-replies': '快捷回复',
};
const packLimit = 1048576;
const terms = {
  '添加服务器',
  '加入临时房',
  '创建房间',
  '聊天',
  '未连接',
  '设置',
  '插件',
  '输入',
  '输出',
  '快捷键',
  '静音',
  '开麦',
  '按住说话',
  '松开静音',
  '房间聊天',
  '发送频道消息',
  '发送临时消息',
  '在线成员',
  '房间成员',
  '离开',
  '仅收听',
  '语音频道',
  '文字频道',
  '关闭扬声器',
};

class VoxPack {
  VoxPack._(this.kind, this.name, this.entries, this.quick, this.raw);
  final String kind, name, raw;
  bool verified = false;
  static Future<VoxPack> loadChecked(Uint8List bytes) async {
    final decoded = await pluginPayload(bytes);
    final pack = parse(decoded.$1)..verified = decoded.$2;
    if (pack.kind == 'theme' || pack.kind == 'icons') {
      for (final e in pack.entries.entries) {
        final icon = pack.kind == 'icons';
        if (!icon && !_art.contains(e.key)) continue;
        final b = base64Decode(e.value);
        (await _decodeArt(b, 96, 0, icon: icon)).dispose();
        if (icon) pack.iconBytes[e.key] = b;
      }
    }
    return pack;
  }

  final Map<String, String> entries;
  final QuickPack? quick;
  final iconBytes = <String, Uint8List>{};
  static bool _plain(String text, int max) =>
      text.trim().isNotEmpty &&
      text.runes.length <= max &&
      !RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]').hasMatch(text);
  static bool _wav(String data) {
    final b = base64Decode(data);
    if (b.length < 46 || b.length > 160044 || b.length.isOdd) return false;
    final d = ByteData.sublistView(b);
    int word(int n) => d.getUint16(n, Endian.little);
    int size(int n) => d.getUint32(n, Endian.little);
    String tag(int n, int len) => String.fromCharCodes(b, n, n + len);
    return tag(0, 4) == 'RIFF' &&
        size(4) == b.length - 8 &&
        tag(8, 8) == 'WAVEfmt ' &&
        size(16) == 16 &&
        word(20) == 1 &&
        word(22) == 1 &&
        size(24) == 16000 &&
        size(28) == 32000 &&
        word(32) == 2 &&
        word(34) == 16 &&
        tag(36, 4) == 'data' &&
        size(40) == b.length - 44;
  }

  static VoxPack parse(Uint8List bytes) {
    if (bytes.length > packLimit) throw const FormatException();
    final raw = utf8.decode(bytes);
    final m = jsonDecode(raw);
    if (m is! Map ||
        m.length != 4 ||
        m['api'] != 1 ||
        !packTypes.containsKey(m['kind']) ||
        m['name'] is! String ||
        !_plain(m['name'], 32)) {
      throw const FormatException();
    }
    final String kind = m['kind'];
    if (kind == 'soundboard') {
      return VoxPack._(kind, m['name'], SoundClip.bundle(bytes), null, raw);
    }
    if (kind == 'quick-replies') {
      return VoxPack._(kind, m['name'], {}, QuickPack.parse(raw), raw);
    }
    final entries = m['data'];
    if (entries is! Map || entries.isEmpty) throw const FormatException();
    final values = <String, String>{};
    for (final e in entries.entries) {
      final k = e.key, v = e.value;
      if (v is! String) throw const FormatException();
      final ok = switch (kind) {
        'language' => terms.contains(k) && _plain(v, 32),
        'theme' => _art.contains(k) ? _packImage(v) : _validOption(k, v),
        'icons' => _icons.containsKey(k) && _packImage(v, icon: true),
        'sounds' => _eventLabels.containsKey(k) && _wav(v),
        _ => false,
      };
      if (!ok) throw const FormatException();
      values[k] = v;
    }
    return VoxPack._(kind, m['name'], values, null, raw);
  }
}

final packs = PackStore();
String tr(String key) => packs.items['language']?.entries[key] ?? key;
Color skin(String key, Color fallback) {
  final v = look.get(key);
  return v == null
      ? fallback
      : Color(int.parse('ff${v.substring(1)}', radix: 16));
}

class PackStore extends ChangeNotifier with WidgetsBindingObserver {
  final nav = GlobalKey<NavigatorState>();
  static const bridge = MethodChannel('voxtower/audio');
  final items = <String, VoxPack>{};
  Directory? folder;
  bool busy = false;
  bool signedOnly = false;
  final disabled = <String>{};
  final inactive = <String, String>{};
  File get policy => File('${folder!.path}/trust.json');
  static const access = {
    'theme': '仅可改变颜色与背景',
    'icons': '仅可替换界面图标',
    'sounds': '可在本机播放进出提示',
    'soundboard': '可添加手动触发的频道音效',
    'language': '可替换指定的界面用语',
    'quick-replies': '可添加需手动发送的回复',
  };
  Future<void> setPolicy({bool? strict, String? toggle}) async {
    if (busy) return;
    busy = true;
    try {
      if (folder == null) await load();
      final next = {...disabled};
      if (toggle != null && !next.remove(toggle)) next.add(toggle);
      final tmp = File('${policy.path}.$pid.tmp');
      await tmp.writeAsString(
        jsonEncode({'strict': strict ?? signedOnly, 'off': next.toList()}),
        flush: true,
      );
      await tmp.rename(policy.path);
      _stamps.clear();
      await load();
      notifyListeners();
    } catch (_) {
      notice('无法保存插件信任设置。');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  final _stamps = <String, (String, DateTime, int)>{};
  Future<void> setLook(
    Map<String, String> values,
    bool defaults,
    bool keep,
    Uint8List? b,
  ) async {
    if (folder == null) await load();
    await look.save(values, useDefaults: defaults, keepPhoto: keep, photo: b);
    notifyListeners();
  }

  File file(String key) => File('${folder!.path}/$key.voxpack');
  Future<void> load() async {
    try {
      folder ??= await Directory(
        '${(await getApplicationSupportDirectory()).path}/packs',
      ).create(recursive: true);
      final previous = signedOnly;
      final prior = inactive.toString();
      disabled.clear();
      inactive.clear();
      try {
        signedOnly = false;
        if (await policy.exists()) {
          if (await policy.length() > 2048) throw const FormatException();
          final doc = jsonDecode(await policy.readAsString());
          signedOnly = doc['strict'] as bool;
          disabled.addAll(
            List<String>.from(doc['off']).where(packTypes.containsKey),
          );
        }
      } catch (_) {
        signedOnly = true;
        disabled.addAll(packTypes.keys);
      }
      if (previous != signedOnly) _stamps.clear();
      bool changed = false;
      try {
        changed = await look.load();
      } catch (_) {}
      final next = <String, VoxPack>{};
      for (final k in packTypes.keys) {
        final f = file(k);
        if (!await f.exists()) continue;
        if (disabled.contains(k)) {
          inactive[k] = '已停用';
          continue;
        }
        if (await f.length() > packLimit) {
          inactive[k] = '文件过大';
          continue;
        }
        try {
          final stat = await f.stat();
          final stamp = (f.path, stat.modified, stat.size);
          if (_stamps[k] == stamp && items.containsKey(k)) {
            next[k] = items[k]!;
            continue;
          }
          final p = await VoxPack.loadChecked(await f.readAsBytes());
          _stamps[k] = stamp;
          if (p.kind != k) throw const FormatException();
          if (signedOnly && !p.verified) {
            inactive[k] = '未签名，已暂停';
            continue;
          }
          next[k] = p;
        } catch (_) {
          inactive[k] = '文件或签名无效';
        }
      }
      if (prior == inactive.toString() &&
          previous == signedOnly &&
          !changed &&
          next.length == items.length &&
          next.entries.every(
            (e) =>
                items[e.key]?.raw == e.value.raw &&
                items[e.key]?.verified == e.value.verified,
          )) {
        return;
      }
      items
        ..clear()
        ..addAll(next);
      notifyListeners();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (Platform.isWindows && state == AppLifecycleState.resumed && !busy) {
      unawaited(load());
    }
  }

  void start(List<String> args) {
    WidgetsBinding.instance.addObserver(this);
    if (Platform.isAndroid) {
      bridge.setMethodCallHandler((c) async {
        if (c.method == 'packReady') await install();
      });
      unawaited(install());
    } else if (Platform.isWindows &&
        args.isNotEmpty &&
        args.first.toLowerCase().endsWith('.voxpack')) {
      unawaited(install(path: args.first));
    }
  }

  final _presenceClock = Stopwatch()..start();
  int _lastCue = -1000;
  Future<void> cue(String event, {bool preview = false}) async {
    final data = items['sounds']?.entries[event];
    if (data == null) return;
    if (!preview && (event == "join" || event == "leave")) {
      final now = _presenceClock.elapsedMilliseconds;
      if (now - _lastCue < 750) return;
      _lastCue = now;
    }
    try {
      await bridge.invokeMethod<void>('playCue', base64Decode(data));
    } catch (_) {}
  }

  Future<void> remove(String key) async {
    try {
      if (!items.containsKey(key) && !inactive.containsKey(key)) return;
      await file(key).delete();
      inactive.remove(key);
      items.remove(key);
      if (disabled.contains(key)) {
        await setPolicy(toggle: key);
      }
      _stamps.remove(key);
      notifyListeners();
    } catch (_) {
      notice('无法删除插件，请检查文件权限。');
    }
  }

  void notice(String text) {
    final c = nav.currentContext;
    if (c != null) {
      ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> install({String? path, bool pick = false}) async {
    if (busy) return;
    busy = true;
    try {
      Uint8List? bytes;
      if (pick) {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.any,
          withData: false,
        );
        if (result == null) return;
        final selected = result.files.single;
        if (selected.size > packLimit ||
            !selected.name.toLowerCase().endsWith('.voxpack') &&
                !selected.name.toLowerCase().endsWith('.json')) {
          throw const FormatException();
        }
        path = selected.path;
        if (path == null) throw const FormatException();
      }
      if (path != null) {
        final f = File(path);
        if (await f.length() > packLimit) throw const FormatException();
        bytes = await f
            .openRead(0, packLimit + 1)
            .fold<BytesBuilder>(BytesBuilder(), (b, x) => b..add(x))
            .then((b) => b.takeBytes());
      } else {
        bytes = await bridge.invokeMethod<Uint8List>('takePack');
      }
      if (bytes == null) return;
      if (folder == null) await load();
      final p = await VoxPack.loadChecked(bytes);
      if (signedOnly && !p.verified) {
        notice('已阻止未签名插件。请在插件面板检查信任设置。');
        return;
      }
      if (disabled.contains(p.kind)) {
        notice('这类插件已停用，请先重新启用。');
        return;
      }
      if (!p.verified && items[p.kind]?.verified == true) {
        notice('未签名插件不能直接替换已签名版本，请先确认并移除原插件。');
        return;
      }
      final fingerprint = sha256.convert(bytes).toString();
      final context = nav.currentState?.overlay?.context;
      if (context == null || !context.mounted) return;
      final old = items[p.kind];
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('安装${packTypes[p.kind]}？'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (p.kind == 'theme') ArtPreview(p.entries),
                if (p.kind == 'icons')
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final b in p.iconBytes.values)
                        Image.memory(b, width: 26, height: 26),
                    ],
                  ),
                Text(
                  [
                    p.name,
                    '${access[p.kind]}。无网络、账号、文件或麦克风权限。',
                    'SHA-256 · ${fingerprint.substring(0, 16)}…',
                    if (p.kind == 'theme' &&
                        (look.local != null || look.overrides.isNotEmpty))
                      '个人背景和配色优先，可在外观中选择「使用插件原样」。',
                    p.verified ? '已验证本项目发布签名' : '未签名 · 请确认文件来源可信。',
                    if (old != null) '将替换「${old.name}」',
                    if (p.quick != null)
                      '${p.quick!.replies.length} 条快捷回复'
                    else
                      p.entries.keys.join(' · '),
                    if (p.kind == 'soundboard') '音效会出现在音效板，开麦后点击才会发送给频道。',
                    '只在本机使用，不运行脚本。',
                  ].join('\n\n'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('确认安装'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      if (folder == null) await load();
      final dest = file(p.kind);
      final tmp = File('${dest.path}.$pid.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(dest.path);
      _stamps.remove(p.kind);
      inactive.remove(p.kind);
      items[p.kind] = p;
      if (p.kind == 'theme' && look.defaults) {
        await look.save(
          look.overrides.map((k, v) => MapEntry(k, v)),
          useDefaults: false,
          keepPhoto: true,
        );
      }
      notifyListeners();
      notice('已安装 ${p.name}');
    } catch (_) {
      notice('安装失败，签名或格式无效，文件最大 1 MiB。');
    } finally {
      busy = false;
    }
  }
}

class PackPanel extends StatelessWidget {
  const PackPanel({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: packs,
    builder: (_, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '本机插件',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text('打开 .voxpack 文件后确认安装。支持主题、图标、语言、提示语音、频道音效和快捷回复，每类可启用一个。'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('仅启用发布签名已验证的插件'),
          subtitle: const Text('未签名的本地插件会暂停，文件继续保留。'),
          value: packs.signedOnly,
          onChanged: (v) => packs.setPolicy(strict: v),
        ),
        for (final k in packs.inactive.keys)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(packTypes[k]!),
            subtitle: Text(packs.inactive[k]!),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (packs.disabled.contains(k))
                  IconButton(
                    tooltip: '启用',
                    icon: const Icon(Icons.play_arrow),
                    onPressed: () => packs.setPolicy(toggle: k),
                  ),
                IconButton(
                  tooltip: '移除',
                  onPressed: () => packs.remove(k),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: () => editLook(context),
          icon: PackIcon('appearance'),
          label: const Text('外观与背景'),
        ),
        FilledButton.icon(
          onPressed: () => packs.install(pick: true),
          icon: PackIcon('install'),
          label: const Text('从文件安装'),
        ),
        for (final p in packs.items.values)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(p.name),
            subtitle: Text(
              '${packTypes[p.kind]} · ${p.verified ? "发布签名已验证" : "未签名"}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: '停用',
                  icon: const Icon(Icons.pause),
                  onPressed: () => packs.setPolicy(toggle: p.kind),
                ),
                IconButton(
                  tooltip: '移除',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => packs.remove(p.kind),
                ),
              ],
            ),
            onTap: p.kind == 'theme' ? () => editLook(context) : null,
          ),
        if (packs.items['sounds'] case final VoxPack sound)
          Wrap(
            spacing: 5,
            children: [
              for (final key in sound.entries.keys)
                ActionChip(
                  label: Text('试听 · ${_eventLabels[key]!}'),
                  onPressed: () => packs.cue(key, preview: true),
                ),
            ],
          ),
      ],
    ),
  );
}

Future<void> managePacks(BuildContext context) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    content: const SizedBox(
      width: 400,
      child: SingleChildScrollView(child: PackPanel()),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: const Text('关闭')),
    ],
  ),
);

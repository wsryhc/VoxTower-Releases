import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'portable_profile.dart';
import 'voice_store.dart';
import 'station_widgets.dart';
import 'call_options.dart';
import 'verified.dart';

Future<Uint8List> _encrypt(String password, String text) =>
    Isolate.run(() => encryptProfile(password, text));
Future<String> _decrypt(String password, Uint8List raw) =>
    Isolate.run(() => decryptProfile(password, raw));

class LocalProfile {
  LocalProfile(this.voice, this.book);
  final VoiceStore voice;
  final Bookmarks book;
  static const platform = MethodChannel('voxtower/audio');
  Future<Directory> directory() => getApplicationSupportDirectory();
  Future<File> get point async =>
      File('${(await directory()).path}/client-restore.bin');
  Future<Map<String, String>> mixes() async {
    final out = <String, String>{};
    await for (final entry in (await directory()).list(followLinks: false)) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (!name.startsWith('chat-mix-') || !name.endsWith('.json')) continue;
      final k = name.substring(5, name.length - 5);
      if (mixKey.hasMatch(k) && await entry.length() <= 32000) {
        out[k] = await entry.readAsString();
        if (out.length > 128) throw const FormatException();
      }
    }
    return out;
  }

  Future<void> writeMix(Map<String, String> next, {bool exact = false}) async {
    final root = await directory();
    for (final row in next.entries) {
      if (!mixKey.hasMatch(row.key)) {
        throw const FormatException();
      }
      final file = File('${root.path}/chat-${row.key}.json');
      final tmp = File('${file.path}.$pid.tmp');
      await tmp.writeAsString(row.value, flush: true);
      await tmp.rename(file.path);
    }
    if (exact) {
      for (final k in (await mixes()).keys.where((k) => !next.containsKey(k))) {
        await File('${root.path}/chat-$k.json').delete();
      }
    }
  }

  Future<PortableProfile> portable(bool include) async {
    final sites = <SiteRow>[];
    for (final row in book.items.entries) {
      final secret = include ? await book.read(row.key) : null;
      sites.add({
        'site': row.key,
        'nick': row.value['nick'] ?? '',
        'password': ?secret,
      });
    }
    return PortableProfile(
      PortableProfile.preferences(voice.options),
      sites,
      await mixes(),
    );
  }

  Future<String> _state() async => jsonEncode({
    'version': buildNumber,
    'options': voice.options.encode(),
    'rows': book.items,
    'mix': await mixes(),
  });
  Future<void> checkpoint() async {
    if (book.error != null) {
      throw StateError('收藏无法读取');
    }
    await voice.save();
    final raw = utf8.encode(await _state());
    if (raw.length > 3500000) {
      throw const FormatException();
    }
    final data = (await platform.invokeMethod<Uint8List>('seal', raw))!;
    final dest = await point;
    final tmp = File('${dest.path}.$pid.tmp');
    await tmp.writeAsBytes(data, flush: true);
    await tmp.rename(dest.path);
  }

  Future<void> _restore(String data) async {
    final s = jsonDecode(data) as Map;
    final values = Map<String, String>.from(s['mix']);
    final rows = <String, SiteRow>{
      for (final e in (s['rows'] as Map).entries) e.key: SiteRow.from(e.value),
    };
    final options = CallOptions()..read(s['options']);
    await book.replace(rows);
    await writeMix(values, exact: true);
    voice.options.pack = null;
    voice.options.read(options.encode());
    voice.options.autoConnect = false;
    await voice.save();
  }

  Future<void> recover() async {
    final f = await point;
    if (await f.length() > 4 * 1024 * 1024) {
      throw const FormatException();
    }
    final data = await platform.invokeMethod<Uint8List>(
      'unseal',
      await f.readAsBytes(),
    );
    final old = await _state();
    try {
      await _restore(utf8.decode(data!));
    } catch (_) {
      await _restore(old);
      rethrow;
    }
  }

  Future<void> merge(PortableProfile profile) async {
    final rows = {...book.items};
    for (final row in profile.sites) {
      final site = row['site']!;
      if (row['password'] == null && rows.containsKey(site)) continue;
      rows[site] = await book.makeRow(site, row['nick'] ?? '', row['password']);
    }
    await checkpoint();
    try {
      await book.replace(rows);
      await writeMix(profile.mixes);
      profile.applyTo(voice.options);
      await voice.save();
    } catch (_) {
      await recover();
      rethrow;
    }
  }

  Future<void> clearPasswords() async {
    final f = await point;
    if (await f.exists()) await f.delete();
    await book.replace({
      for (final row in book.items.entries)
        row.key: {'site': row.key, 'nick': row.value['nick'] ?? ''},
    });
    voice.options
      ..lastStation = ''
      ..autoConnect = false;
    await voice.save();
  }
}

class SafetyPanel extends StatefulWidget {
  const SafetyPanel(this.profile, {super.key});
  final LocalProfile profile;
  @override
  State<SafetyPanel> createState() => _SafetyPanelState();
}

class _SafetyPanelState extends State<SafetyPanel> {
  final password = TextEditingController(), repeat = TextEditingController();
  bool include = false, busy = false, changed = false;
  String note = '';
  LocalProfile get data => widget.profile;
  @override
  void dispose() {
    password.dispose();
    repeat.dispose();
    super.dispose();
  }

  Future<bool> confirm(String title, String detail) async {
    if (!mounted) return false;
    return (await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(title),
            content: Text(detail),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('确认'),
              ),
            ],
          ),
        )) ==
        true;
  }

  Future<void> run(String op) async {
    if (busy) return;
    final key = password.text;
    if ((op == 'export' || op == 'import') &&
        (key.trim().runes.length < 12 || utf8.encode(key).length > 256)) {
      setState(() => note = '备份口令至少 12 个字符，最多 256 字节。');
      return;
    }
    if (op == 'export' && key != repeat.text) {
      setState(() => note = '请再次输入相同的备份口令。');
      return;
    }
    setState(() {
      busy = true;
      note = '正在处理…';
    });
    String msg = '已取消。';
    try {
      switch (op) {
        case 'export':
          final raw = await _encrypt(
            key,
            (await data.portable(include)).encode(),
          );
          final file = await FilePicker.platform.saveFile(
            dialogTitle: '保存加密备份',
            fileName:
                'VoxTower-${DateTime.now().millisecondsSinceEpoch}.vtbackup',
            bytes: raw,
          );
          if (file != null) msg = '加密备份已保存。请另存口令，丢失后无法恢复。';
        case 'import':
          final pick = await FilePicker.platform.pickFiles(withData: false);
          if (pick == null) return;
          final file = File(pick.files.single.path!);
          if (await file.length() > portableLimit) {
            throw const FormatException();
          }
          final profile = PortableProfile.parse(
            await _decrypt(key, await file.readAsBytes()),
          );
          if (!await confirm(
            '合并加密备份？',
            '${profile.sites.length} 个收藏，其中 ${profile.savedCount} 个含密码。\n将覆盖声音和对应成员音量，含密码的同站收藏将被替换。自动连接将关闭。导入前会更新本机恢复点。',
          )) {
            return;
          }
          await data.merge(profile);
          changed = true;
          msg = '导入完成。原有其他收藏已保留。';
        case 'save':
          if ((await data.point).existsSync() &&
              !await confirm('替换本机恢复点？', '将以当前设置、成员音量和收藏替换上一份。')) {
            return;
          }
          await data.checkpoint();
          msg = '已保存本机恢复点。';
        case 'restore':
          if (!await confirm(
            '恢复本机设置？',
            '会替换当前声音、快捷键、成员音量和收藏，包括保存的密码。自动连接将关闭。',
          )) {
            return;
          }
          await data.recover();
          changed = true;
          msg = '已恢复。设备与快捷键重启后完全生效。';
        case 'clear':
          if (!await confirm(
            '清除本机登录密码？',
            '保留服务器地址和昵称，删除收藏中的密码和本机恢复点，关闭自动连接。已导出的文件不受影响。',
          )) {
            return;
          }
          await data.clearPasswords();
          changed = true;
          msg = '已清除登录密码。';
      }
    } catch (_) {
      msg = '操作失败。请核对备份口令、文件完整性和存储权限。';
    } finally {
      if (mounted) {
        setState(() {
          note = msg;
          busy = false;
          include = false;
          password.clear();
          repeat.clear();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget button(String text, String key) => OutlinedButton(
      onPressed: busy ? null : () => run(key),
      child: Text(text),
    );
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: const Text('安全与备份'),
        content: SizedBox(
          width: 430,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '本机 ${data.book.items.length} 个收藏 · ${data.book.items.values.where((v) => v.containsKey('secret')).length} 个保存了密码',
              ),
              const SizedBox(height: 10),
              const Text(
                '跨设备加密备份',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const Text('迁移声音偏好、成员音量和收藏。不含设备、快捷键、插件、图片、聊天和管理员密钥。只导入自己创建的文件。'),
              for (final c in [password, repeat])
                TextField(
                  controller: c,
                  enabled: !busy,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: c == password
                        ? '独立备份口令 · 至少 12 个字符'
                        : '再次输入口令 · 仅导出需要',
                  ),
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: include,
                onChanged: busy
                    ? null
                    : (v) => setState(() => include = v == true),
                title: const Text('导出时包含收藏中的登录密码'),
              ),
              Wrap(
                spacing: 8,
                children: [
                  button('导出加密备份', 'export'),
                  button('导入备份', 'import'),
                ],
              ),
              const Divider(height: 26),
              const Text(
                '本机恢复点',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const Text('由本机系统保护，包含设备、快捷键和收藏密码。应用内安装更新前自动保存一份。'),
              FutureBuilder<File>(
                future: data.point,
                builder: (_, s) {
                  final file = s.data;
                  return Text(
                    file != null && file.existsSync()
                        ? '最近保存 · ${file.lastModifiedSync().toLocal().toString().substring(0, 16)}'
                        : '暂无恢复点',
                  );
                },
              ),
              Wrap(
                spacing: 8,
                children: [
                  button('保存恢复点', 'save'),
                  button('恢复设置', 'restore'),
                  button('清除登录密码', 'clear'),
                ],
              ),
              if (busy) const LinearProgressIndicator(),
              if (note.isNotEmpty)
                Text(
                  note,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, changed),
            child: const Text('完成'),
          ),
        ],
      ),
    );
  }
}

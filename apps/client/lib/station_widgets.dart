import 'attachments.dart' show previewType, riskyContainer;
import 'choices.dart';
import 'packs.dart';
import 'dart:io';
import 'package:flutter/services.dart' show MethodChannel;
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'session.dart';

part 'access_widgets.dart';

class StationFields {
  String mode = 'guest';
  final personal = TextEditingController(),
      code = TextEditingController(),
      repeat = TextEditingController();
  final site = TextEditingController(),
      password = TextEditingController(),
      admin = TextEditingController(),
      otp = TextEditingController();
  bool remember = false, bindAdmin = true, takeover = false;
  void clearSecrets() {
    personal.clear();
    code.clear();
    repeat.clear();
    mode = 'guest';
    password.clear();
    admin.clear();
    otp.clear();
    bindAdmin = true;
    remember = false;
    takeover = false;
  }

  void dispose() {
    site.dispose();
    personal.dispose();
    code.dispose();
    repeat.dispose();
    password.dispose();
    admin.dispose();
    otp.dispose();
  }
}

class Bookmarks extends ChangeNotifier {
  Bookmarks({this.storage});
  final File? storage;
  static const _channel = MethodChannel('voxtower/audio');
  final items = <String, Map<String, String>>{};
  String? error;
  bool _disposed = false;
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<File> _file() async {
    if (storage != null) return storage!;
    final root = await getApplicationSupportDirectory();
    await root.create(recursive: true);
    return File('${root.path}/stations.json');
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final parsed = jsonDecode(await f.readAsString());
      for (final item in parsed as List) {
        final row = item is String
            ? {'site': item}
            : Map<String, String>.from(item);
        final site = stationSite(row['site']!).origin;
        items[site] = row;
      }
    } catch (_) {
      error = '无法读取本机收藏。';
    }
    if (!_disposed) notifyListeners();
  }

  Future<Uint8List> _transform(String op, Uint8List data) async =>
      (await _channel.invokeMethod<Uint8List>(op, data))!;
  Future<String?> read(String site) async {
    final blob = items[site]?['secret'];
    if (blob == null) return null;
    final raw = await _transform('unseal', base64Decode(blob));
    final data = jsonDecode(utf8.decode(raw));
    if (data['site'] != site ||
        (data.containsKey('nick') && data['nick'] != items[site]?['nick'])) {
      throw const FormatException();
    }
    return data['password'] as String;
  }

  Future<Map<String, String>> makeRow(
    String site,
    String nick,
    String? password,
  ) async {
    final row = {'site': site, 'nick': nick};
    if (password != null) {
      final protected = await _transform(
        'seal',
        utf8.encode(
          jsonEncode({'site': site, 'nick': nick, 'password': password}),
        ),
      );
      row['secret'] = base64Encode(protected);
    }
    return row;
  }

  Future<void> replace(Map<String, Map<String, String>> next) {
    final task = _writes.then((_) => _commit(next));
    _writes = task.catchError((Object _) {});
    return task;
  }

  Future<void> _commit(Map<String, Map<String, String>> next) async {
    for (final e in next.entries) {
      if (stationSite(e.key).origin != e.key || e.value['site'] != e.key) {
        throw const FormatException();
      }
    }
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(next.values.toList()), flush: true);
    await tmp.rename(f.path);
    items
      ..clear()
      ..addAll(next);
    error = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> _writes = Future.value();
  Future<bool> update(
    String site, {
    String? nick,
    String? password,
    bool remove = false,
  }) {
    final task = _writes.then(
      (_) => _store(site, nick: nick, password: password, remove: remove),
    );
    _writes = task.then((_) {});
    return task;
  }

  Future<bool> _store(
    String site, {
    String? nick,
    String? password,
    bool remove = false,
  }) async {
    try {
      final next = {...items};
      if (remove) {
        next.remove(site);
      } else {
        next[site] = await makeRow(site, nick ?? '', password);
      }
      await _commit(next);
    } catch (_) {
      error = '本机收藏更新失败，请检查系统凭据和存储权限。';
    }
    if (!_disposed) notifyListeners();
    return error == null;
  }
}

class StationForm extends StatefulWidget {
  const StationForm(
    this.fields,
    this.bookmarks,
    this.name, {
    super.key,
    required this.submit,
    this.onMode,
  });
  final StationFields fields;
  final Bookmarks bookmarks;
  final TextEditingController name;
  final VoidCallback submit;
  final VoidCallback? onMode;
  @override
  State<StationForm> createState() => _StationFormState();
}

class _StationFormState extends State<StationForm> {
  StationFields get fields => widget.fields;
  String? note;
  String? get origin {
    try {
      return stationSite(fields.site.text).origin;
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final starred = widget.bookmarks.items.containsKey(origin);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: fields.site,
          decoration: InputDecoration(
            labelText: '服务器地址',
            hintText: 'https://voice.example.com',
            suffixIcon: IconButton(
              tooltip: starred ? '取消收藏' : '仅收藏地址',
              icon: starred
                  ? PackIcon('favorite', fallbackIcon: Icons.star)
                  : const Icon(Icons.star_border),
              onPressed: () async {
                final site = origin;
                if (site == null) {
                  setState(() => note = '请先输入正确的服务器地址。');
                  return;
                }
                final ok = await widget.bookmarks.update(
                  site,
                  nick: widget.name.text.trim(),
                  remove: starred,
                );
                if (mounted) {
                  setState(() {
                    if (starred && ok) {
                      fields.clearSecrets();
                      widget.onMode?.call();
                    }
                    note = ok
                        ? (starred ? '收藏和已存密码已删除' : '已收藏地址')
                        : widget.bookmarks.error;
                  });
                }
              },
            ),
          ),
          onChanged: (_) => setState(() {
            fields.clearSecrets();
            widget.onMode?.call();
            note = null;
          }),
        ),
        if (note != null) Text(note!),
        const SizedBox(height: 14),
        VoxPicker<String>(
          initialValue: fields.mode,
          decoration: const InputDecoration(labelText: '登录方式 · 昵称即用户名'),
          items: const [
            DropdownMenuItem(value: 'guest', child: Text('游客昵称')),
            DropdownMenuItem(value: 'login', child: Text('账号登录')),
            DropdownMenuItem(value: 'register', child: Text('注册账号')),
            DropdownMenuItem(value: 'recover', child: Text('找回密码')),
          ],
          onChanged: (v) => setState(() {
            fields.mode = v ?? 'guest';
            fields.takeover = false;
            fields.personal.clear();
            fields.code.clear();
            fields.repeat.clear();
            if (fields.mode == 'recover') fields.admin.clear();
            widget.onMode?.call();
          }),
        ),
        const SizedBox(height: 10),
        for (final field in [
          fields.password,
          if (fields.mode == 'recover') fields.code,
          if (fields.mode != 'guest') fields.personal,
          if (fields.mode == 'recover') fields.repeat else fields.admin,
          if (fields.mode != 'recover') fields.otp,
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TextField(
              controller: field,
              decoration: InputDecoration(
                labelText: field == fields.password
                    ? '服务器密码'
                    : field == fields.personal
                    ? fields.mode == 'recover'
                          ? '新个人密码 · 至少 8 个字符'
                          : '个人密码 · 至少 8 个字符'
                    : field == fields.code
                    ? '恢复码或管理员临时码'
                    : field == fields.repeat
                    ? '确认新密码'
                    : field == fields.otp
                    ? '管理员动态码（仅开启验证时）'
                    : '管理员密钥（可选）',
              ),
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => widget.submit(),
            ),
          ),
        if (fields.mode == 'login')
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: fields.takeover,
            onChanged: (v) => setState(() => fields.takeover = v ?? false),
            title: const Text('在此设备接替登录'),
            subtitle: const Text('断开旧设备的通话，新设备需手动加入语音。仅本次有效。'),
          ),
        if (fields.mode == 'login' || fields.mode == 'register')
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: fields.admin,
            builder: (_, v, child) => v.text.trim().isEmpty
                ? const SizedBox.shrink()
                : CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: fields.bindAdmin,
                    onChanged: (checked) =>
                        setState(() => fields.bindAdmin = checked ?? false),
                    title: const Text('将管理员权限绑定到此账号'),
                    subtitle: const Text('只给自己的账号绑定。此后在其他设备登录也有管理权限。'),
                  ),
          ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: fields.remember,
          onChanged: (v) => setState(() => fields.remember = v ?? false),
          title: Text(fields.mode == 'guest' ? '收藏并记住服务器密码' : '收藏并记住服务器和个人密码'),
          subtitle: const Text('仅保存在本机，管理员密钥不保存'),
        ),
      ],
    );
  }
}

class ChannelPanel extends StatelessWidget {
  const ChannelPanel(this.node, this.member, {super.key});
  final Widget Function(Map<String, dynamic>) member;
  final Station node;
  Future<void> layoutEditor(BuildContext context) async {
    final texts = node.texts.toList(), voices = node.voices.toList();
    final entries = [
      for (final t in texts) ('text', t),
      for (final v in voices) ('voice', v),
    ];
    if (entries.isEmpty) return;
    int index = 0, position = 0;
    String value = '';
    void select(int i) {
      index = i;
      final (kind, name) = entries[i];
      position = (kind == 'text' ? texts : voices).indexOf(name);
      value = (kind == 'text' ? node.topics : node.linkedText)[name] ?? '';
    }

    select(0);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final (kind, name) = entries[index];
          final rooms = kind == 'text' ? texts : voices;
          return AlertDialog(
            title: const Text('整理频道'),
            content: SizedBox(
              width: 380,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    VoxPicker<int>(
                      key: ValueKey('channel-$index'),
                      initialValue: index,
                      decoration: const InputDecoration(labelText: '频道'),
                      items: [
                        for (int i = 0; i < entries.length; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text(
                              '${entries[i].$1 == "text" ? "文字" : "语音"} · ${entries[i].$2}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) update(() => select(v));
                      },
                    ),
                    const SizedBox(height: 16),
                    VoxPicker<int>(
                      key: ValueKey('position-$index-$position'),
                      initialValue: position,
                      decoration: const InputDecoration(labelText: '显示位置'),
                      items: [
                        if (rooms.first == name)
                          const DropdownMenuItem(
                            value: 0,
                            child: Text('默认频道 · 固定首位'),
                          )
                        else
                          for (int i = 1; i < rooms.length; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text('第 ${i + 1} 位'),
                            ),
                      ],
                      onChanged: rooms.first == name
                          ? null
                          : (v) => update(() => position = v ?? position),
                    ),
                    const SizedBox(height: 16),
                    if (kind == 'text')
                      TextFormField(
                        key: ValueKey('topic-$index'),
                        initialValue: value,
                        maxLength: 96,
                        decoration: const InputDecoration(
                          labelText: '文字频道说明',
                          hintText: '显示在频道名称下',
                        ),
                        onChanged: (v) => value = v,
                      )
                    else ...[
                      VoxPicker<String>(
                        key: ValueKey('link-$index-$value'),
                        initialValue: value,
                        decoration: const InputDecoration(labelText: '关联文字频道'),
                        items: [
                          const DropdownMenuItem(value: '', child: Text('不关联')),
                          for (final t in texts)
                            DropdownMenuItem(
                              value: t,
                              child: Text(
                                '# $t',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => update(() => value = v ?? ''),
                      ),
                      const SizedBox(height: 10),
                      const Text('成员可点击语音频道下的快捷入口前往文字频道。'),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    if (ok == true) {
      node.arrange(entries[index].$1, entries[index].$2, position, value);
    }
  }

  Future<void> voiceSettings(BuildContext context, [String? channel]) async {
    final create = channel == null;
    final rule = node.rule(channel ?? '');
    var name = channel ?? '';
    var capacity = rule.capacity;
    var broadcast = rule.broadcast;
    var temporary = rule.temporary;
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: Text(create ? '新建语音频道' : '频道设置'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (create)
                  TextField(
                    autofocus: true,
                    maxLength: 24,
                    decoration: const InputDecoration(labelText: '频道名称'),
                    onChanged: (v) => name = v.trim(),
                  )
                else ...[
                  Text(name, style: Theme.of(ctx).textTheme.titleMedium),
                  Text(node.voiceInfo(name)),
                  const SizedBox(height: 18),
                ],
                VoxPicker<int>(
                  initialValue: capacity,
                  decoration: const InputDecoration(
                    labelText: '人数上限',
                    prefixIcon: Icon(Icons.group_outlined, size: 20),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 0,
                      child: Text('跟随服务器（20 人）'),
                    ),
                    for (int i = 1; i <= 20; i++)
                      DropdownMenuItem(value: i, child: Text('$i 人')),
                  ],
                  onChanged: (v) => update(() {
                    capacity = v ?? 0;
                    error = null;
                  }),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('广播频道'),
                  subtitle: const Text('管理员和获授权的身份组可发言，其他成员只能收听'),
                  value: broadcast,
                  onChanged: (v) => update(() => broadcast = v),
                ),
                if (create)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('临时频道'),
                    subtitle: const Text('创建后静音加入，最后一人离开即删除'),
                    value: temporary,
                    onChanged: (v) => update(() => temporary = v),
                  ),
                if (!create && name != node.voices.first)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(ctx).colorScheme.error,
                    ),
                    onPressed: () => Navigator.pop(ctx, 'delete'),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('删除频道'),
                  ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                if (name.isEmpty || (create && node.voices.contains(name))) {
                  update(() => error = '请填写未使用的频道名称。');
                  return;
                }
                if (!create &&
                    capacity > 0 &&
                    capacity < node.occupants(name)) {
                  update(() => error = '人数上限不能低于频道当前人数。');
                  return;
                }
                Navigator.pop(ctx, 'save');
              },
              child: Text(
                !create
                    ? '保存'
                    : temporary
                    ? '创建并加入'
                    : '创建',
              ),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted || !node.online || !node.admin) return;
    if (result == 'delete') return edit(context, 'voice', name);
    if (result == 'save') {
      node.configure(
        name,
        VoiceRule(
          capacity: capacity,
          broadcast: broadcast,
          temporary: temporary,
        ),
        create: create,
      );
    }
  }

  Future<void> edit(
    BuildContext context,
    String kind, [
    String? existing,
  ]) async {
    String value = '';
    final add = existing == null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(add ? '新建${kind == "voice" ? "语音" : "文字"}频道' : '删除频道？'),
        content: add
            ? TextField(
                autofocus: true,
                maxLength: 24,
                decoration: const InputDecoration(labelText: '频道名称'),
                onChanged: (v) => value = v,
              )
            : Text(
                kind == 'voice'
                    ? '删除「$existing」将使 ${node.occupants(existing)} 人退出语音，文字聊天不受影响。'
                    : '删除「$existing」后，频道记录无法恢复。',
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(add ? '创建' : '删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      node.command(
        add ? 'add' : 'remove',
        kind: kind,
        channel: existing ?? value.trim(),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        node.admin ? '常驻服务器 · 管理员' : '常驻服务器',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (node.accountTools)
        TextButton.icon(
          onPressed: node.online
              ? () => showAccessPanel(context, node, personal: true)
              : null,
          icon: PackIcon('account', size: 18),
          label: Text(node.accountTitle),
        ),
      if (node.accountTools && node.accountHint.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 6),
          child: Text(
            node.accountHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      if (node.admin && node.accessTools)
        TextButton.icon(
          onPressed: node.online ? () => showAccessPanel(context, node) : null,
          icon: PackIcon('admin', size: 18),
          label: const Text('服务器管理'),
        ),
      if (node.admin && node.layoutTools)
        TextButton.icon(
          onPressed: node.online ? () => layoutEditor(context) : null,
          icon: PackIcon('sortChannels', size: 18),
          label: const Text('整理频道'),
        ),
      for (final kind in ['text', 'voice']) ...[
        Row(
          children: [
            Text(tr(kind == 'text' ? '文字频道' : '语音频道')),
            const Spacer(),
            if (node.admin)
              IconButton(
                tooltip: '新建频道',
                icon: PackIcon('newChannel'),
                onPressed: () => kind == 'voice' && node.voiceTools
                    ? voiceSettings(context)
                    : edit(context, kind),
              ),
          ],
        ),
        for (final (category, channel) in node.channels(kind)) ...[
          if (category.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 0, 4),
              child: Text(
                category,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ListTile(
            dense: true,
            selectedTileColor: Theme.of(
              context,
            ).colorScheme.primary.withValues(alpha: .16),
            contentPadding: const EdgeInsets.only(left: 8),
            leading: PackIcon(kind == 'text' ? 'textChannel' : 'voiceChannel'),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    node.channelLabel(kind, channel),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (kind == 'text' && node.badge(channel).isNotEmpty)
                  Text(
                    node.badge(channel),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
            subtitle: kind == 'voice' && node.voiceTools
                ? Text(
                    node.voiceInfo(channel),
                    style: TextStyle(
                      fontSize: 12,
                      color: node.full(channel)
                          ? const Color(0xffffc078)
                          : null,
                    ),
                  )
                : kind == 'text' && node.topics.containsKey(channel)
                ? Text(
                    node.topics[channel]!,
                    style: const TextStyle(fontSize: 12),
                  )
                : null,
            selected: (kind == 'text' ? node.text : node.voice) == channel,
            onTap: node.online
                ? () {
                    node.command(kind, channel: channel);
                    Scaffold.maybeOf(context)?.closeDrawer();
                  }
                : null,
            trailing: node.admin && node.voiceTools && kind == 'voice'
                ? IconButton(
                    icon: PackIcon('channelSettings', size: 19),
                    tooltip: '频道设置',
                    onPressed: () => voiceSettings(context, channel),
                  )
                : node.admin &&
                      channel !=
                          (kind == 'text' ? node.texts : node.voices).first
                ? IconButton(
                    icon: PackIcon('deleteChannel', size: 18),
                    tooltip: '删除频道',
                    onPressed: () => edit(context, kind, channel),
                  )
                : null,
          ),
          if (kind == 'voice' && node.linkedText.containsKey(channel))
            Padding(
              padding: const EdgeInsets.only(left: 20),
              child: TextButton.icon(
                icon: PackIcon('linkedText', size: 16),
                label: Text(
                  '# ${node.linkedText[channel]}',
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: node.online
                    ? () {
                        node.command('text', channel: node.linkedText[channel]);
                        Scaffold.maybeOf(context)?.closeDrawer();
                      }
                    : null,
              ),
            ),
          if (kind == 'voice')
            for (final m in node.members.where((m) => m['voice'] == channel))
              member(m),
        ],
      ],
      if (node.voice.isNotEmpty)
        TextButton.icon(
          icon: PackIcon('exitVoice'),
          label: const Text('退出语音，保留文字'),
          onPressed: () => node.command('voice', channel: ''),
        ),
      Text(node.summary),
      const Divider(),
    ],
  );
}

Future<void> pickAttachment(BuildContext context, Session s) async {
  final upload = s.prepareUpload();
  try {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: false,
      withData: false,
    );
    if (picked == null) return;
    final entry = picked.files.single;
    if (entry.size <= 0 ||
        entry.size > s.limitMiB * 1048576 ||
        entry.path == null) {
      s.warnFile('请选择不超过 ${s.limitMiB} MiB 的非空图片或文件。');
      return;
    }
    final file = File(entry.path!);
    final bytes = await file
        .openRead(0, entry.size)
        .fold<BytesBuilder>(
          BytesBuilder(copy: false),
          (b, part) => b..add(part),
        );
    if (bytes.length != entry.size) {
      s.warnFile('文件读取不完整，请重试。');
      return;
    }
    final data = bytes.takeBytes();
    if (!context.mounted || s.ended) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('发送附件？'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (previewType(entry.name, data) != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Image.memory(
                    data,
                    cacheWidth: 360,
                    height: 140,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Text('图片缩略图不可用'),
                  ),
                ),
              Text('${entry.name}\n\n${s.shareNote}'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('发送'),
          ),
        ],
      ),
    );
    if (ok != true || s.ended) return;
    upload(entry.name, data);
  } catch (_) {
    s.warnFile('无法读取文件，请检查权限。');
  }
}

Future<void> saveAttachment(Session s, String name, Uint8List bytes) async {
  try {
    await FilePicker.platform.saveFile(
      dialogTitle: '保存附件',
      fileName: name,
      bytes: bytes,
    );
  } catch (_) {
    s.warnFile('无法保存附件，请选择可写入的位置。');
  }
}

Future<void> receiveAttachment(
  BuildContext context,
  Session s,
  String name,
  Uint8List data,
  String? mime,
) async {
  if (s.ended || !context.mounted) return;
  if (mime == null) {
    if (riskyContainer(name)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('保存外部文件？'),
          content: Text('$name\n\n压缩包、文档和插件可能包含不安全内容。请核对发送者和来源后再打开。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('仅保存'),
            ),
          ],
        ),
      );
      if (ok != true || s.ended) return;
    }
    await saveAttachment(s, name, data);
    return;
  }
  // Cap the decoded preview at 9 MiB of RGBA. Saving always uses the original bytes.
  final image = ResizeImage(
    MemoryImage(data),
    width: 1536,
    height: 1536,
    policy: ResizeImagePolicy.fit,
  );
  try {
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840, maxHeight: 750),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
              Flexible(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Image(
                    image: image,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('无法显示此图片。'),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.download),
                  label: const Text('保存图片'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (save == true && !s.ended) await saveAttachment(s, name, data);
  } finally {
    await image.evict();
  }
}

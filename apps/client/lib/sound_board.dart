import 'dart:async';
import 'dart:convert';
import 'packs.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'native_mix.dart';
import 'session.dart';
import 'sound_clip.dart';

enum PadMode { idle, play, share, record }

class SoundBoard extends ChangeNotifier {
  SoundBoard(this.s, this.mix);
  final NativeMix mix;
  final Session s;
  static const channel = NativeMix.channel;
  final clips = <File>[];
  Map<String, String> sources = {};
  String? selected;
  String note = '', voice = '', label = '';
  ValueChanged<int>? onVolume;
  int volume = 35, generation = 0, milliseconds = 0;
  double level = 0;
  bool closed = false, busy = false, polling = false;
  Timer? timer;
  PadMode mode = PadMode.idle;
  bool get live => mode != PadMode.idle;
  bool get recording => mode == PadMode.record;
  int quietTicks = 0;
  bool? lastCanSend;
  bool get canSend =>
      mix.available &&
      s.phase == Phase.active &&
      s.canSpeak &&
      !s.muted &&
      !s.blockedMic &&
      s.rawInput != null;
  Map<String, String> get targets => {
    for (final f in clips) 'local/${f.uri.pathSegments.last}': name(f),
    if (packs.items['soundboard'] case final VoxPack pack)
      for (final k in pack.entries.keys)
        'pack/${pack.name.length}/${pack.name}/$k': '${pack.name} · $k',
  };
  void playKey(String key) {
    if (key.isEmpty || closed || busy || live || !canSend) return;
    for (final f in clips) {
      if (key == 'local/${f.uri.pathSegments.last}') {
        unawaited(run(() => start(PadMode.play, f)));
        return;
      }
    }
    final pack = packs.items['soundboard'];
    if (pack != null) {
      for (final e in pack.entries.entries) {
        if (key == 'pack/${pack.name.length}/${pack.name}/${e.key}') {
          unawaited(run(() => start(PadMode.play, null, e)));
          return;
        }
      }
    }
  }

  String get currentVoice => s.station?.voice ?? '';
  void update() {
    if (!closed) notifyListeners();
  }

  String name(File file) => file.uri.pathSegments.last
      .replaceFirst(RegExp(r'^\d+_'), '')
      .replaceFirst(RegExp(r'\.pcm$'), '');
  Future<Directory> dir() async => Directory(
    '${(await getApplicationSupportDirectory()).path}/soundboard',
  ).create(recursive: true);
  Future<void> refresh() async {
    final files = await (await dir())
        .list(followLinks: false)
        .where((f) => f is File && f.path.endsWith('.pcm'))
        .cast<File>()
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    clips
      ..clear()
      ..addAll(files.take(SoundClip.capacity));
    if (Platform.isWindows) {
      sources =
          await channel.invokeMapMethod<String, String>('boardSources') ?? {};
      if (!sources.containsKey(selected)) selected = null;
    }
    update();
  }

  Future<void> run(Future<void> Function() job) async {
    if (busy || closed) return;
    busy = true;
    note = '';
    update();
    try {
      await job();
    } on FormatException catch (e) {
      note = e.message;
    } catch (_) {
      if (live) stop();
      note = '操作失败，请检查文件、目标程序和系统支持。';
    } finally {
      busy = false;
      update();
    }
  }

  Future<void> save(String title, Uint8List bytes) async {
    if (closed) return;
    if (clips.length >= SoundClip.capacity) {
      throw const FormatException('音效板已满，请先移除一个音效。');
    }
    if (bytes.isEmpty ||
        bytes.length > SoundClip.maxBytes ||
        bytes.length.isOdd) {
      throw const FormatException('没有录到可用的声音。');
    }
    final safe = String.fromCharCodes(
      title
          .replaceAll(RegExp(r'[^a-zA-Z0-9\u4e00-\u9fff._ -]'), '_')
          .runes
          .take(48),
    );
    final file = File(
      '${(await dir()).path}/${DateTime.now().microsecondsSinceEpoch}_$safe.pcm',
    );
    await file.writeAsBytes(bytes, flush: true);
    await refresh();
    note = '已保存到本机 · ${(bytes.length / 96000).toStringAsFixed(1)} 秒';
  }

  Future<void> pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['wav'],
      withData: false,
    );
    if (result == null || closed) return;
    final item = result.files.single;
    if (item.path == null || item.size > SoundClip.maxFile) {
      throw const FormatException(SoundClip.format);
    }
    final bytes = await File(item.path!)
        .openRead(0, item.size)
        .fold(BytesBuilder(copy: false), (b, chunk) => b..add(chunk));
    await save(
      item.name.replaceFirst(RegExp(r'\.wav$', caseSensitive: false), ''),
      SoundClip.read(bytes.takeBytes()),
    );
  }

  void sync() {
    if (!closed && !live && lastCanSend != canSend) {
      lastCanSend = canSend;
      update();
    }
    if (live &&
        (s.ended ||
            s.recovering ||
            currentVoice != voice ||
            (!recording && !canSend))) {
      stop('已停止，重新开麦后请手动开始。');
    }
  }

  Future<void> setVolume(int v) async {
    if (volume != v) onVolume?.call(v);
    volume = v;
    update();
    await channel.invokeMethod<void>('boardVolume', v);
  }

  Future<void> start(
    PadMode next, [
    File? file,
    MapEntry<String, String>? item,
  ]) async {
    if (live || closed || (next != PadMode.record && !canSend)) return;
    final ticket = ++generation;
    mode = next;
    voice = currentVoice;
    label = item?.key ?? (file == null ? sources[selected]! : name(file));
    update();
    await setVolume(volume);
    Uint8List? data;
    if (item != null) {
      data = SoundClip.read(base64Decode(item.value));
    }
    if (file != null) {
      if (await file.length() > SoundClip.maxBytes) {
        throw const FormatException('文件太大');
      }
      data = await file.readAsBytes();
    }
    if (ticket != generation || closed) return;
    sync();
    if (!live) return;
    await channel.invokeMethod<void>(
      data != null
          ? 'boardPlay'
          : recording
          ? 'boardRecord'
          : 'boardShare',
      data ?? selected,
    );
    if (ticket != generation || closed) return;
    timer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => poll(ticket),
    );
  }

  Future<void> poll(int ticket) async {
    if (polling || closed) return;
    polling = true;
    try {
      final v = await channel.invokeMethod<Int32List>('boardStatus');
      if (ticket != generation || closed || v == null) return;
      if (v[0] < 0) {
        stop('采集结束。请检查应用是否退出，系统需 Windows Build 20348 或更高。');
      } else if (mode == PadMode.play && v[2] == 0) {
        stop();
      } else if (recording && v[0] == 4) {
        await run(take);
      } else {
        level = v[1] / 32768;
        milliseconds = v[3];
        if (mode != PadMode.play) {
          quietTicks = level > 0 ? 0 : quietTicks + 1;
          note = v[0] == 1
              ? '等待系统授权…'
              : quietTicks < 12
              ? ''
              : v[4] == 0
              ? '未收到音频数据。请确认应用正在播放、进程选择正确，并检查系统或卡巴斯基的录音授权。'
              : '已收到音频数据，但目前是静音。请检查应用音量或换一个进程。';
          update();
        }
      }
    } catch (_) {
      if (ticket == generation) stop('音频状态异常，已停止。');
    } finally {
      polling = false;
    }
  }

  Future<void> take() async {
    if (!recording) return;
    final title = label;
    reset();
    final data = await channel.invokeMethod<Uint8List>('boardTake');
    if (data == null || data.isEmpty) {
      throw const FormatException('未收到音频数据，请核对进程和录音授权。');
    }
    if (!data.any((v) => v != 0)) {
      throw const FormatException('没有录到声音，请先让所选应用播放音频。');
    }
    await save(title, data);
  }

  void reset() {
    generation++;
    timer?.cancel();
    timer = null;
    mode = PadMode.idle;
    level = 0;
    quietTicks = 0;
    milliseconds = 0;
    label = '';
    update();
  }

  void stop([String reason = '']) {
    note = reason;
    reset();
    unawaited(channel.invokeMethod<void>('boardStop').catchError((_) {}));
  }

  @override
  void dispose() {
    closed = true;
    if (live) stop();
    super.dispose();
  }

  Future<void> open(BuildContext context) async {
    unawaited(run(refresh));
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => ListenableBuilder(
          listenable: Listenable.merge([this, packs]),
          builder: (context, _) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.graphic_eq_rounded),
                SizedBox(width: 10),
                Text('音效板'),
              ],
            ),
            content: SizedBox(
              width: 454,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      !mix.available
                          ? '混音模块不可用，请重新加入语音。'
                          : canSend
                          ? '音效和麦克风一起发到当前频道。静音或切换频道会停止。'
                          : '开麦后可发送音效。按住说话模式需持续按住发言键。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Row(
                      children: [
                        const Text('混入音量'),
                        Expanded(
                          child: Slider(
                            value: volume.toDouble(),
                            max: 100,
                            divisions: 100,
                            onChanged: (v) => setVolume(v.round()),
                          ),
                        ),
                        Text('$volume%'),
                      ],
                    ),
                    if (live) ...[
                      Text(
                        '${recording
                            ? "仅本机录制"
                            : mode == PadMode.play
                            ? "正在发送音效"
                            : "正在分享应用声音"} · $label',
                      ),
                      if (mode != PadMode.play)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: LinearProgressIndicator(value: level),
                        ),
                      if (recording)
                        FilledButton.icon(
                          onPressed: busy ? null : () => run(take),
                          icon: const Icon(Icons.save_alt),
                          label: Text(
                            '保存到音效板 · ${(milliseconds / 1000).toStringAsFixed(1)} s',
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => stop(),
                        icon: const Icon(Icons.stop_rounded),
                        label: Text(recording ? '放弃录制' : '停止发送'),
                      ),
                    ] else ...[
                      if (Platform.isWindows) ...[
                        const Divider(),
                        Row(
                          children: [
                            const Expanded(child: Text('指定应用声音')),
                            IconButton(
                              tooltip: '刷新应用',
                              onPressed: busy ? null : () => run(refresh),
                              icon: const Icon(Icons.refresh),
                            ),
                          ],
                        ),
                        DropdownButton<String>(
                          isExpanded: true,
                          value: selected,
                          hint: const Text('选择应用 · 进程号'),
                          items: [
                            for (final e in sources.entries)
                              DropdownMenuItem(
                                value: e.key,
                                child: Text(
                                  e.value,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (id) {
                                  selected = id;
                                  update();
                                },
                        ),
                        const Text(
                          '最长录制 15 秒。包含子进程，浏览器可能包含多个标签页。录制只保存所选应用的声音，不录麦克风。',
                          style: TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            FilledButton.icon(
                              onPressed: busy || !canSend || selected == null
                                  ? null
                                  : () => run(() => start(PadMode.share)),
                              icon: const Icon(Icons.spatial_audio_off),
                              label: const Text('实时分享'),
                            ),
                            OutlinedButton.icon(
                              onPressed:
                                  busy ||
                                      selected == null ||
                                      clips.length >= SoundClip.capacity
                                  ? null
                                  : () => run(() => start(PadMode.record)),
                              icon: const Icon(
                                Icons.fiber_manual_record,
                                size: 16,
                              ),
                              label: const Text('录成音效'),
                            ),
                          ],
                        ),
                      ],
                      const Divider(),
                      Row(
                        children: [
                          Expanded(child: Text('本机音效 · ${clips.length}/12')),
                          TextButton(
                            onPressed:
                                busy || clips.length >= SoundClip.capacity
                                ? null
                                : () => run(pick),
                            child: const Text('导入 WAV'),
                          ),
                        ],
                      ),
                      const Text(
                        '最长 15 秒 · 16 位 PCM · 轻点播放给频道',
                        style: TextStyle(fontSize: 12),
                      ),
                      if (packs.items['soundboard']
                          case final VoxPack pack) ...[
                        const Divider(),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text('频道音效包 · ${pack.name}'),
                        ),
                        for (final entry in pack.entries.entries)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.graphic_eq_rounded),
                            title: Text(
                              entry.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: busy || !canSend || live
                                ? null
                                : () => run(
                                    () => start(PadMode.play, null, entry),
                                  ),
                          ),
                        const Divider(),
                      ],
                      for (final f in clips)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.play_circle_fill),
                          title: Text(
                            name(f),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: busy || !canSend
                              ? null
                              : () => run(() => start(PadMode.play, f)),
                          trailing: IconButton(
                            tooltip: '移除音效',
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: busy
                                ? null
                                : () => run(() async {
                                    final ok = await showDialog<bool>(
                                      context: ctx,
                                      builder: (c) => AlertDialog(
                                        title: const Text('移除本机音效？'),
                                        content: Text(name(f)),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(c),
                                            child: const Text('取消'),
                                          ),
                                          TextButton(
                                            onPressed: () =>
                                                Navigator.pop(c, true),
                                            child: const Text('移除'),
                                          ),
                                        ],
                                      ),
                                    );
                                    if (ok == true) {
                                      await f.delete();
                                      await refresh();
                                    }
                                  }),
                          ),
                        ),
                    ],
                    if (note.isNotEmpty)
                      Text(note, style: const TextStyle(color: Colors.amber)),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  recording
                      ? '取消录制并关闭'
                      : live
                      ? '后台发送'
                      : '完成',
                ),
              ),
            ],
          ),
        ),
      );
    } finally {
      if (recording) stop();
    }
  }
}

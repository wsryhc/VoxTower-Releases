part of 'web_ui.dart';

class WebBoard {
  WebBoard(this.room);
  final WebRoom room;
  WebCapture get capture => room.capture;
  final panel = el('pad-panel') as web.HTMLDialogElement;
  final clips = <(String, Uint8List)>[];
  int generation = 0;
  bool active = false;
  String? voice;
  web.MediaStream? tab;
  web.AudioBufferSourceNode? pad;
  web.AudioNode? input;
  web.GainNode? level;
  bool allowed(Session s) =>
      s.phase == Phase.active &&
      s.canSpeak &&
      !s.muted &&
      !s.blockedMic &&
      s.rawInput != null;

  void bind() {
    field('pad-volume').value = room.options.padVolume.toString();
    el('pad-value').textContent = '${room.options.padVolume}%';
    button('pad-open').onclick = ((web.Event _) {
      if (active) {
        stop();
        return;
      }
      draw();
      panel.showModal();
    }).toJS;
    button('pad-close').onclick = ((web.Event _) => panel.close()).toJS;
    button('pad-stop').onclick = ((web.Event _) => stop()).toJS;
    button('pad-tab').onclick = ((web.Event _) => unawaited(start(null))).toJS;
    button('pad-import').onclick = ((web.Event _) => field(
      'pad-file',
    ).click()).toJS;
    field('pad-file').onchange = ((web.Event _) => unawaited(load())).toJS;
    field('pad-volume').oninput = ((web.Event _) {
      el('pad-value').textContent = '${field("pad-volume").value}%';
      level?.gain.value = volume;
      room.options.padVolume = (volume * 100).round();
      room.saveOptions();
    }).toJS;
  }

  double get volume => field('pad-volume').valueAsNumber / 100;
  Future<void> load() async {
    final f = field('pad-file').files?.item(0);
    field('pad-file').value = '';
    if (f == null || clips.length >= SoundClip.capacity) return;
    try {
      if (f.size > SoundClip.maxFile) throw const FormatException();
      final bytes = (await f.arrayBuffer().toDart).toDart.asUint8List();
      String status = '';
      if (f.name.toLowerCase().endsWith('.voxpack')) {
        final checked = await pluginPayload(bytes);
        if (!checked.$2) {
          if (field('trusted-packs').checked) {
            el('pad-note').textContent = '已阻止未签名音效包。';
            return;
          }
          if (!web.window.confirm('该音效包未签名。只导入来源可信的音频，确认继续？')) return;
        }
        final items = SoundClip.bundle(checked.$1);
        status = checked.$2 ? '发布签名已验证 · ' : '未签名 · ';
        if (clips.length + items.length > SoundClip.capacity) {
          el('pad-note').textContent = '音效板剩余位置不足，最多 12 条。';
          return;
        }
        clips.addAll(
          items.entries.map(
            (e) => (e.key, SoundClip.read(base64Decode(e.value))),
          ),
        );
      } else if (clips.length < SoundClip.capacity) {
        clips.add((f.name, SoundClip.read(bytes)));
      }
      el('pad-note').textContent = '$status点击音效可发送到频道';
      draw();
    } catch (_) {
      el('pad-note').textContent = f.name.toLowerCase().endsWith('.voxpack')
          ? '请选择 1 MiB 以内的有效频道音效包。'
          : SoundClip.format;
    }
  }

  void sync(Session s) {
    button('pad-open').hidden = s.listenOnly.toJS;
    if (active && (!allowed(s) || voice != s.station?.voice)) stop();
    if (panel.open) draw();
  }

  void draw() {
    final s = room.current;
    final can = s != null && allowed(s) && !active;
    button('pad-tab').disabled = !can;
    button('pad-import').disabled = clips.length >= SoundClip.capacity;
    button('pad-stop').hidden = (!active).toJS;
    button('pad-open')
      ..textContent = active ? '停止混音' : '音效板'
      ..setAttribute('aria-pressed', active.toString());
    if (!can && !active) el('pad-note').textContent = '请在可发言的频道开麦后使用。';
    final list = el('pad-list')..textContent = '';
    for (final item in clips) {
      final row = web.HTMLDivElement()..className = 'row';
      row.appendChild(
        web.HTMLButtonElement()
          ..className = 'secondary'
          ..textContent = '▶  ${item.$1}'
          ..disabled = !can
          ..onclick = ((web.Event _) => unawaited(start(item.$2))).toJS,
      );
      row.appendChild(
        web.HTMLButtonElement()
          ..className = 'secondary'
          ..textContent = '移除'
          ..onclick = ((web.Event _) {
            clips.remove(item);
            draw();
          }).toJS,
      );
      list.appendChild(row);
    }
  }

  void release(web.MediaStream stream) {
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
  }

  Future<void> start(Uint8List? bytes) async {
    final s = room.current;
    if (s == null || active || !allowed(s)) return;
    final ticket = ++generation;
    voice = s.station?.voice;
    active = true;
    draw();
    el('pad-note').textContent = '正在准备混音…';
    try {
      if (bytes == null) {
        final stream = await web.window.navigator.mediaDevices
            .getDisplayMedia(
              {
                    'video': {'displaySurface': 'browser', 'frameRate': 1},
                    'audio': true,
                    'systemAudio': 'exclude',
                    'monitorTypeSurfaces': 'exclude',
                    'selfBrowserSurface': 'exclude',
                    'surfaceSwitching': 'exclude',
                  }.jsify()
                  as web.DisplayMediaStreamOptions,
            )
            .toDart;
        if (ticket != generation) {
          release(stream);
          return;
        }
        tab = stream;
        final video = stream.getVideoTracks().toDart;
        if (video.length != 1 ||
            video.first.getSettings().displaySurface != 'browser' ||
            stream.getAudioTracks().toDart.length != 1) {
          throw const FormatException('请仅选择其他标签页并勾选共享音频。未发送任何画面或声音。');
        }
        for (final track in stream.getTracks().toDart) {
          track.onended = ((web.Event _) {
            if (ticket == generation) stop();
          }).toJS;
        }
        // Keep the browser's sharing indicator and stop control. No video
        // track is ever attached to the WebRTC senders.
        video.first.enabled = false;
      }
      if (capture.changing) throw const FormatException('正在切换声音设置，请稍后再试。');
      capture.boardActive = true;
      await capture.adjust(s, capture.value);
      if (ticket != generation) return;
      if (!allowed(s) || voice != s.station?.voice || capture.mixBus == null) {
        throw StateError('route');
      }
      final ctx = capture.ctx!;
      level = ctx.createGain()..gain.value = volume;
      level!.connect(capture.mixBus!);
      if (bytes == null) {
        if (tab!.getTracks().toDart.any(
          (track) => track.readyState != 'live',
        )) {
          throw StateError('ended');
        }
        input = ctx.createMediaStreamSource(tab!)..connect(level!);
      } else {
        final pcm = Int16List.view(
          bytes.buffer,
          bytes.offsetInBytes,
          bytes.length ~/ 2,
        );
        final buffer = ctx.createBuffer(1, pcm.length, 48000);
        final samples = Float32List(pcm.length);
        for (int i = 0; i < pcm.length; i++) {
          samples[i] = pcm[i] / 32768;
        }
        buffer.copyToChannel(samples.toJS, 0);
        pad = ctx.createBufferSource()
          ..buffer = buffer
          ..onended = ((web.Event _) {
            if (ticket == generation) stop();
          }).toJS;
        input = pad!..connect(level!);
        pad!.start();
      }
      el('pad-note').textContent = bytes == null ? '正在分享标签页声音' : '正在发送音效';
      draw();
    } catch (e) {
      if (ticket != generation) return;
      stop();
      el('pad-note').textContent = e is FormatException
          ? e.message
          : bytes == null
          ? '未能开始分享。请在支持标签页音频的桌面浏览器授权。'
          : '音效发送失败，请稍后重试。';
    }
  }

  void stop({bool leaving = false}) {
    ++generation;
    active = false;
    input?.disconnect();
    input = null;
    level?.disconnect();
    level = null;
    pad?.stop();
    pad = null;
    if (tab != null) release(tab!);
    tab = null;
    final s = room.current;
    final routed = capture.boardActive;
    capture.boardActive = false;
    if (!leaving && routed && s != null && !s.ended && !capture.changing) {
      unawaited(capture.adjust(s, capture.value));
    }
    el('pad-note').textContent = '';
    draw();
  }

  void close() {
    panel.close();
    stop(leaving: true);
  }
}

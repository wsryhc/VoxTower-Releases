part of 'web_ui.dart';

class SoundPanel {
  final dialog = el('sound-panel') as web.HTMLDialogElement;
  final profile = el('profile') as web.HTMLSelectElement;
  final device = el('input-device') as web.HTMLSelectElement;
  final sample = el('sample') as web.HTMLAudioElement;
  VoiceProfile saved = VoiceProfile.clear;
  String deviceId = '';
  VoiceProfile get selected => VoiceProfile.values.byName(profile.value);
  Map<String, dynamic> get constraints => saved.constraints(deviceId);
  Session? session;
  web.MediaStream? local;
  web.MediaRecorder? recorder;
  String? sampleUrl;
  Timer? timer;
  int generation = 0;
  bool switching = false;

  void selectMode(VoiceProfile mode) {
    saved = mode;
    for (final option in VoiceProfile.values) {
      button(
        'quick-${option.name}',
      ).setAttribute('aria-pressed', (option == saved).toString());
    }
    el('quick-info').textContent = saved.description;
    button('room-setup').textContent = '麦克风 · ${saved.label}';
  }

  late WebRoom owner;
  void bind(WebRoom room) {
    owner = room;
    selectMode(room.options.profile ?? saved);
    for (final option in VoiceProfile.values) {
      button('quick-${option.name}').onclick = ((web.Event e) {
        selectMode(option);
        owner.options.profile = option;
        owner.saveOptions();
      }).toJS;
    }
    button('setup').onclick = ((web.Event e) => open(null)).toJS;
    profile.onchange = ((web.Event e) => selectionChanged()).toJS;
    device.onchange = ((web.Event e) => selectionChanged()).toJS;
    button('devices').onclick = ((web.Event e) {
      unawaited(preview(false));
    }).toJS;
    button('record').onclick = ((web.Event e) {
      if (local != null) {
        clearPreview();
      } else {
        unawaited(preview(true));
      }
    }).toJS;
    button('discard').onclick = ((web.Event e) => close()).toJS;
    button('apply').onclick = ((web.Event e) {
      unawaited(apply());
    }).toJS;
    dialog.oncancel = ((web.Event e) {
      e.preventDefault();
      if (!switching) close();
    }).toJS;
  }

  void selectionChanged() {
    clearPreview();
    el('profile-info').textContent = selected.description;
    message('sound-error', null);
  }

  void open(Session? room) {
    if (dialog.open || switching) return;
    session = room;
    profile.value = saved.name;
    device.value = deviceId;
    if (device.selectedIndex < 0 && deviceId.isNotEmpty) {
      device.appendChild(
        web.HTMLOptionElement()
          ..value = deviceId
          ..textContent = owner.options.inputLabel,
      );
      device.value = deviceId;
    }
    el('preview').hidden = (room != null).toJS;
    el('device-info').textContent = room == null
        ? '点击获取设备时会请求麦克风权限。'
        : '更换设备后会静音。仅切换声音模式会保留当前开麦状态。';
    selectionChanged();
    dialog.showModal();
    if (room != null) {
      final track = room.inputTrack;
      if (track is MediaStreamTrackWeb) describe(track.jsTrack);
      unawaited(listDevices(generation, device.value));
    }
  }

  void close() {
    clearPreview();
    session = null;
    if (dialog.open) dialog.close();
  }

  void describe(web.MediaStreamTrack track) {
    final settings = track.getSettings().dartify() as Map;
    String state(String key) => switch (settings[key]) {
      true => '开',
      false => '关',
      _ => '未知',
    };
    el('actual').textContent = [
      '当前采集',
      if (settings['sampleRate'] != null) '${settings['sampleRate']} Hz',
      '回声消除${state('echoCancellation')}',
      '降噪${state('noiseSuppression')}',
      '自动增益${state('autoGainControl')}',
    ].join(' · ');
  }

  Future<void> listDevices(int id, String previous) async {
    try {
      final items = await web.window.navigator.mediaDevices
          .enumerateDevices()
          .toDart;
      if (generation != id) return;
      device.textContent = '';
      void option(String value, String label) {
        device.appendChild(
          web.HTMLOptionElement()
            ..value = value
            ..textContent = label,
        );
      }

      option('', '系统默认麦克风');
      for (final info in items.toDart) {
        if (info.kind == 'audioinput' &&
            info.deviceId.isNotEmpty &&
            info.deviceId != 'default') {
          option(
            info.deviceId,
            info.label.isEmpty ? '麦克风 ${device.length}' : info.label,
          );
        }
      }
      device.value = previous;
      if (device.selectedIndex < 0) {
        option(previous, '所选麦克风不可用，请重新选择');
        device.value = previous;
      }
    } catch (_) {
      if (generation == id) message('sound-error', '无法列出输入设备，仍可使用系统默认麦克风。');
    }
  }

  Future<void> apply() async {
    if (switching) return;
    final mode = selected;
    final id = device.value;
    final room = session;
    clearPreview();
    message('sound-error', null);
    switching = true;
    button('apply').disabled = button('discard').disabled = profile.disabled =
        device.disabled = true;
    try {
      if (room != null && (mode != saved || deviceId != id)) {
        await room.replaceInput(
          mode.constraints(id),
          differentDevice: deviceId != id,
        );
        if (room != session || room.ended) return;
      }
      selectMode(mode);
      if (id != deviceId) {
        owner.options
          ..input = id
          ..inputLabel = id.isEmpty
              ? ''
              : device.selectedOptions.item(0)?.textContent ?? '';
      }
      deviceId = id;
      owner.options.profile = mode;
      owner.saveOptions();
      close();
    } catch (_) {
      if (dialog.open) message('sound-error', '麦克风切换失败，已保留原设置。请检查设备和权限。');
    } finally {
      switching = false;
      button('apply').disabled = button('discard').disabled = profile.disabled =
          device.disabled = false;
    }
  }

  static void release(web.MediaStream? stream) {
    if (stream == null) return;
    for (final t in stream.getTracks().toDart) {
      t.stop();
    }
  }

  void clearPreview() {
    generation++;
    timer?.cancel();
    final r = recorder;
    recorder = null;
    if (r != null && r.state != 'inactive') r.stop();
    release(local);
    local = null;
    sample.pause();
    sample.removeAttribute('src');
    sample.load();
    sample.hidden = true.toJS;
    if (sampleUrl != null) web.URL.revokeObjectURL(sampleUrl!);
    sampleUrl = null;
    el('actual').textContent = '';
    el('sound-status').textContent = '试音只在本机回放，关闭设置后清除。';
    button('record')
      ..disabled = false
      ..textContent = '试录 4 秒';
    button('devices').disabled = false;
  }

  Future<void> preview(bool record) async {
    if (session != null || !dialog.open) return;
    clearPreview();
    final id = generation;
    final input = device.value;
    message('sound-error', null);
    button('record').disabled = button('devices').disabled = true;
    el('sound-status').textContent = '正在请求麦克风权限…';
    try {
      final stream = await web.window.navigator.mediaDevices
          .getUserMedia(
            {'audio': selected.constraints(input), 'video': false}.jsify()
                as web.MediaStreamConstraints,
          )
          .toDart;
      if (id != generation) {
        release(stream);
        return;
      }
      local = stream;
      describe(stream.getAudioTracks().toDart.first);
      unawaited(listDevices(id, input));
      if (!record) {
        release(stream);
        local = null;
        el('sound-status').textContent = '已释放麦克风，请选择设备后试音。';
        button('record').disabled = button('devices').disabled = false;
        return;
      }
      final r = web.MediaRecorder(stream);
      recorder = r;
      final chunks = <web.Blob>[];
      r.ondataavailable = ((web.Event e) {
        if (generation == id) chunks.add((e as web.BlobEvent).data);
      }).toJS;
      r.onerror = ((web.Event e) {
        if (generation != id) return;
        clearPreview();
        message('sound-error', '浏览器未能录音，请检查设备。');
      }).toJS;
      r.onstop = ((web.Event e) {
        if (generation != id) return;
        release(stream);
        local = null;
        recorder = null;
        timer?.cancel();
        button('record')
          ..disabled = false
          ..textContent = '重新试录';
        button('devices').disabled = false;
        if (chunks.isEmpty) {
          el('sound-status').textContent = '没有录到声音，请重新试录。';
          return;
        }
        final blob = web.Blob(
          chunks.toJS,
          web.BlobPropertyBag(type: r.mimeType),
        );
        sampleUrl = web.URL.createObjectURL(blob);
        sample
          ..src = sampleUrl!
          ..hidden = false.toJS;
        el('sound-status').textContent = '点击播放试听，仅保存在本页内存中。';
      }).toJS;
      r.start();
      el('sound-status').textContent = '正在本机试录，请说一句话…';
      button('record')
        ..disabled = false
        ..textContent = '取消试录';
      timer = Timer(const Duration(seconds: 4), () {
        if (generation == id && r.state != 'inactive') r.stop();
      });
    } catch (_) {
      if (id != generation) return;
      clearPreview();
      message('sound-error', '无法试音，请确认使用 HTTPS 或本机地址，并允许使用麦克风。');
    }
  }
}

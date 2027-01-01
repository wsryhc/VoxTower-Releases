import 'attachments.dart' show previewType, riskyContainer;
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:dart_webrtc/dart_webrtc.dart'
    show MediaStreamTrackWeb, MediaStreamWeb, MediaStream;
import 'package:web/web.dart' as web;
import 'invitation.dart';
import 'public_node.dart';
import 'session.dart';
import 'media.dart';
import 'call_options.dart';
import 'portable_profile.dart';
import 'voice_profile.dart';
import 'rtc_web.dart' show playback, peakLimiter;
import 'audio_mix.dart';
import 'sound_clip.dart';
import 'verified.dart';
part 'web_board.dart';

part 'web_audio.dart';
part 'web_tools.dart';
part 'web_capture.dart';
part 'web_station.dart';
part 'web_access.dart';
part 'web_privacy.dart';
part 'web_chat.dart';

web.HTMLElement el(String id) =>
    web.document.getElementById(id)! as web.HTMLElement;
web.HTMLInputElement field(String id) => el(id) as web.HTMLInputElement;
web.HTMLButtonElement button(String id) => el(id) as web.HTMLButtonElement;

void message(String id, String? text) {
  el(id)
    ..hidden = (text == null || text.isEmpty).toJS
    ..textContent = text ?? '';
}

@JS('voxCredential')
external JSPromise<JSString> credential(
  JSString op,
  JSString origin,
  JSString nick,
  JSString password,
);

String initial(String name) =>
    name.isEmpty ? '?' : String.fromCharCode(name.runes.first);

class WebRoom {
  int _selection = 0;
  bool permanent = false;
  final options = CallOptions();
  Timer? pokeTimer;
  int memberSelection = 0;
  final sound = SoundPanel();
  final capture = WebCapture();
  late final board = WebBoard(this);
  Session? current;
  final occupants = <PeerLink, web.HTMLElement>{};
  void Function(String, Uint8List)? pendingUpload;
  web.HTMLDialogElement get preview => el('picture') as web.HTMLDialogElement;
  web.HTMLDialogElement get confirmUpload =>
      el('confirm-upload') as web.HTMLDialogElement;
  String? pictureUrl;
  int displayed = -1, lastJump = -1;
  String? lastChannel;
  bool wasEditing = false;
  final nick = field('nick'),
      link = field('link'),
      mic = field('mic'),
      draft = field('draft');

  void pushMode(bool value) {
    final session = current;
    final previousGate = options.gate;
    options.push = value;
    session?.setPushMode(value);
    if (session != null && previousGate != options.gate) {
      capture.followMode(session);
    }
    saveOptions();
  }

  String missingShown = '';
  String chosenOutput = '';
  late final Future<void> startupDevices;

  Future<void> restoreDevices() async {
    final input = options.input, output = options.output;
    if (input.isEmpty && output.isEmpty) {
      sound.deviceId = chosenOutput = '';
      return;
    }
    final inputs = <String>{}, outputs = <String>{};
    try {
      final devices = await web.window.navigator.mediaDevices
          .enumerateDevices()
          .toDart
          .timeout(const Duration(seconds: 3));
      for (final d in devices.toDart) {
        if (d.kind == 'audioinput') inputs.add(d.deviceId);
        if (d.kind == 'audiooutput') outputs.add(d.deviceId);
      }
    } catch (_) {}
    if (input != options.input || output != options.output) return;
    sound.deviceId = inputs.contains(input) ? input : '';
    chosenOutput = outputs.contains(output) ? output : '';
    final missing = options.missingDevices(inputs, outputs).join('\n');
    if (missing.isNotEmpty && missing != missingShown) {
      final keep = web.window.confirm(
        '上次使用的设备不可用或浏览器未授权\n$missing\n本次使用系统默认，入房仍保持静音。确定保留设备偏好，取消则忘记失效设备。',
      );
      if (!keep) {
        if (sound.deviceId.isEmpty) options.input = options.inputLabel = '';
        if (chosenOutput.isEmpty) options.output = options.outputLabel = '';
        saveOptions();
      }
    }
    missingShown = missing;
  }

  Future<void> connectAudio(Session s) async {
    await startupDevices;
    if (s.ended || s != current) return;
    await restoreDevices();
    if (s.ended || s != current) return;
    s.adaptive = options.adaptive;
    s.pushMode = options.push;
    playback.restore(chosenOutput, options.volume);
    await s.connect(mic.checked, audio: sound.constraints);
  }

  void bindVoice() {
    final mute = button('mute');
    button('ptt').onclick = ((web.Event _) {
      final s = current;
      if (s != null) pushMode(!s.pushMode);
    }).toJS;
    mute.onclick = ((web.Event _) {
      if (current?.pushMode == true && current!.blockedMic) {
        current!.shortcutMute();
      } else if (current?.pushMode == false) {
        current?.toggleMic();
      }
    }).toJS;
    mute.onpointerdown = ((web.PointerEvent e) {
      if (current?.pushMode == true && e.button == 0) {
        mute.setPointerCapture(e.pointerId);
        current?.hold(true);
      }
    }).toJS;
    final release = ((web.Event _) {
      current?.hold(false);
    }).toJS;
    for (final event in ['pointerup', 'pointercancel', 'lostpointercapture']) {
      mute.addEventListener(event, release);
    }
    web.window.addEventListener('blur', release);
    web.document.addEventListener('visibilitychange', release);
    var lostNetwork = false;
    web.window.addEventListener(
      'offline',
      ((web.Event _) {
        lostNetwork = true;
      }).toJS,
    );
    web.window.addEventListener(
      'online',
      ((web.Event _) {
        current?.checkNetwork(changed: lostNetwork);
        lostNetwork = false;
      }).toJS,
    );
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (!web.document.hidden) current?.checkNetwork();
      }).toJS,
    );
    int code(web.KeyboardEvent e) {
      if (e.code.startsWith('Key') || e.code.startsWith('Digit')) {
        return e.code.codeUnitAt(e.code.length - 1);
      }
      if (e.code.startsWith('F')) {
        return 111 + (int.tryParse(e.code.substring(1)) ?? -111);
      }
      return 0;
    }

    web.document.onkeydown = ((web.KeyboardEvent e) {
      final s = current;
      if (s == null ||
          e.metaKey ||
          web.document.querySelector('dialog[open]') != null) {
        return;
      }
      final k = code(e);
      if (k == 0) return;
      final index = options.keys.indexOf(
        k +
            256 *
                ((e.altKey ? 1 : 0) +
                    (e.ctrlKey ? 2 : 0) +
                    (e.shiftKey ? 4 : 0)),
      );
      if (index < 0 || index == 0 && !s.pushMode) return;
      e.preventDefault();
      if (e.repeat) return;
      if (index == 0) {
        s.hold(true);
      } else if (index == 1) {
        s.shortcutMute();
      } else if (index == 2) {
        toggleSpeaker();
      } else if (board.allowed(s) &&
          !board.active &&
          board.clips.length > index - 3) {
        unawaited(board.start(board.clips[index - 3].$2));
      }
    }).toJS;
    web.document.onkeyup = ((web.KeyboardEvent e) {
      if (code(e) == (options.keys[0] & 255) ||
          ['Control', 'Shift', 'Alt'].contains(e.key)) {
        current?.hold(false);
      }
    }).toJS;
    button('volume-cancel').onclick =
        ((web.Event e) => volumeDialog.close()).toJS;
    field('personal').oninput = ((web.Event e) {
      el('volume-value').textContent = '${field('personal').value}%';
    }).toJS;
  }

  web.HTMLDialogElement get volumeDialog =>
      el('volume-panel') as web.HTMLDialogElement;
  bool checkingVersion = false;
  DateTime? lastWebCheck;
  Future<void> checkWebVersion() async {
    if (current != null ||
        checkingVersion ||
        web.document.hidden ||
        web.document.querySelector('dialog[open]') != null) {
      return;
    }
    final now = DateTime.now();
    if (lastWebCheck != null && now.difference(lastWebCheck!).inMinutes < 5) {
      return;
    }
    lastWebCheck = now;
    checkingVersion = true;
    try {
      final res = await web.window
          .fetch(
            '/'.toJS,
            web.RequestInit(
              method: 'HEAD',
              cache: 'no-store',
              redirect: 'error',
            ),
          )
          .toDart
          .timeout(const Duration(seconds: 8));
      if (!res.ok) return;
      final deployed = int.tryParse(res.headers.get('X-VoxTower-Web') ?? '');
      if (deployed == null ||
          deployed <= buildNumber ||
          current != null ||
          web.document.querySelector('dialog[open]') != null) {
        return;
      }
      final key = 'vt-refreshed-$deployed';
      if (web.window.sessionStorage.getItem(key) != null) return;
      web.window.sessionStorage.setItem(key, '1');
      web.window.location.reload();
    } catch (_) {
    } finally {
      checkingVersion = false;
    }
  }

  void bind() {
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event e) {
        if (!web.document.hidden) unawaited(checkWebVersion());
      }).toJS,
    );
    bindChat();
    bindOptions();
    mic.checked = options.microphone;
    sound.bind(this);
    startupDevices = restoreDevices();
    playback.onOutput = (id, label) {
      options
        ..output = id
        ..outputLabel = label;
      chosenOutput = id;
      saveOptions();
    };
    playback.bindOutput();
    button('sponsor-invite').textContent = communityJoinAction;
    button('sponsor-invite').onclick = ((web.Event _) {
      if (!permanent &&
          RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(link.value.trim())) {
        link.value = communityInvite(link.value);
        showSite();
      }
    }).toJS;
    final preview = button('preview-room');
    preview.onclick = ((web.Event e) {
      final original = link.value;
      if (permanent || preview.disabled) return;
      final invitation = Invitation.parse(original);
      if (!invitation.browserSafe ||
          invitation.site.origin != Uri.base.origin) {
        return;
      }
      preview.disabled = true;
      message('preview-info', '正在查询…');
      unawaited(
        previewInvitation(invitation).then((result) {
          preview.disabled = false;
          if (!permanent && link.value == original) {
            message('preview-info', result);
          }
        }),
      );
    }).toJS;
    final probe = button('probe');
    probe.hidden = (Uri.base.scheme != 'https').toJS;
    probe.onclick = ((web.Event e) {
      probe.disabled = true;
      message('probe-info', '正在检测信令和 STUN…');
      unawaited(
        checkPublicNode(Uri.parse(Uri.base.origin)).then((info) {
          message('probe-info', info);
          probe.disabled = false;
        }),
      );
    }).toJS;
    capture.bind(this);
    board.bind();
    field('volume').max = AudioMix.maxVolume.toString();
    button('reset-volume').onclick = ((web.Event e) {
      options.volume = 100;
      saveOptions();
      unawaited(playback.setVolume(100));
    }).toJS;
    button('reset-gain').onclick = ((web.Event e) {
      final s = current;
      if (s != null) unawaited(capture.adjust(s, 100));
    }).toJS;
    if (Uri.base.queryParameters['listen'] == '1') mic.checked = false;
    field('volume').oninput = ((web.Event e) {
      options.volume = field('volume').valueAsNumber.round();
      saveOptions();
      unawaited(playback.setVolume(options.volume.toDouble()));
    }).toJS;
    button('room-setup').onclick = ((web.Event e) {
      final s = current;
      if (s != null && !s.listenOnly && !s.ended) sound.open(s);
    }).toJS;
    link.oninput = ((web.Event e) {
      message('error', null);
      showSite();
    }).toJS;
    mic.onchange = ((web.Event e) {
      options.microphone = mic.checked;
      saveOptions();
      showMode();
    }).toJS;
    el('entry').onsubmit = ((web.Event e) {
      e.preventDefault();
      join();
    }).toJS;
    el('chat-form').onsubmit = ((web.Event e) {
      e.preventDefault();
      final text = draft.value.trim();
      if (current == null || text.isEmpty || draft.disabled) return;
      draft.value = current!.chat.submit(draft.value);
      draft.focus();
    }).toJS;
    for (final id in ['cancel', 'leave']) {
      el(id).onclick = ((web.Event e) {
        current?.leave();
      }).toJS;
    }
    bindVoice();
    web.window.onpagehide = ((web.Event e) {
      sound.close();
      current?.leave();
    }).toJS;
    showSite();
    bindStation();
    try {
      bindPrivacy();
    } catch (_) {
      button('safety-open').disabled = true;
    }
    showMode();
    button('join').disabled = false;
  }

  void showSite() {
    button('sponsor-invite').hidden =
        (permanent ||
                !RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(link.value.trim()))
            .toJS;
    button('preview-room').hidden = true.toJS;
    message('preview-info', null);
    if (permanent) {
      showStation();
      return;
    }
    Invitation? invite;
    try {
      invite = Invitation.parse(link.value);
    } on FormatException {
      // The input can still be incomplete.
    }
    final other =
        invite != null &&
        invite.browserSafe &&
        invite.site.origin != Uri.base.origin;
    button('preview-room').hidden =
        (invite == null || !invite.browserSafe || other).toJS;
    nick.required = false; // join() validates it after choosing the site.
    button('join').textContent = other ? '前往邀请站点' : '申请加入';
    button('probe').hidden = (other || Uri.base.scheme != 'https').toJS;
    message('probe-info', null);
    el('site').textContent = other
        ? '确认信任 ${invite.site.origin} 后再前往。邀请会自动填入，昵称和麦克风权限不会转交。'
        : invite?.pin != null
        ? '局域网手机邀请需要使用 Windows 或 Android 客户端。'
        : invite == null
        ? communityJoinHint
        : '将连接到 ${invite.site.origin}，请确认你信任该站点。';
  }

  void showMode() {
    for (final profile in VoiceProfile.values) {
      button('quick-${profile.name}').disabled = !mic.checked;
    }
    button('setup').hidden = (!mic.checked).toJS;
    el('quick-info').textContent = mic.checked
        ? sound.saved.description
        : '仅收听时无需设置麦克风。开启上方开关即可选择模式。';
    el('mode').textContent = mic.checked ? '入房时保持静音' : '仅收听，不申请录音权限';
  }

  void join() {
    if (current != null) return;
    try {
      if (permanent) {
        joinStation();
        return;
      }
      final invitation = Invitation.parse(link.value);
      if (invitation.pin != null) {
        message(
          'error',
          '这是局域网客户端邀请，请粘贴到 Android 或 Windows 客户端。房主本机浏览器请用「复制本机网页邀请」。',
        );
        return;
      }
      if (!invitation.browserSafe) {
        message('error', '公网邀请需要 HTTPS，请向房主索取安全链接。');
        return;
      }
      if (invitation.site.origin != Uri.base.origin) {
        // Keep the coordinator's Origin check. Only the canonical invitation
        // is handed off, and the token remains in the URL fragment.
        final target = web.URL(invitation.toString());
        if (target.origin != invitation.site.origin || target.pathname != '/') {
          message('error', '邀请地址格式不正确，请重新复制。');
          return;
        }
        if (web.window.confirm('前往 ${target.origin} 加入临时房？\n请确认这是你信任的站点。')) {
          web.window.location.assign(target.href);
        }
        return;
      }
      final name = nick.value.trim();
      if (name.isEmpty || name.runes.length > 24) {
        message('error', '请输入 1～24 个字符的昵称。');
        return;
      }
      message('error', null);
      final s = Session(invitation.site, name, guestKey: invitation.key);
      s.onPoke = showPoke;
      s.onFile = receiveAttachment;
      current = s;
      s.onChanged = () => render(s);
      render(s);
      unawaited(connectAudio(s));
    } on FormatException catch (e) {
      message('error', e.message);
    }
  }

  void render(Session s) {
    if (s != current) return;
    occupants.clear();
    final active = s.phase == Phase.active;
    el('home').hidden = active.toJS;
    button('dismiss').hidden = (!s.ended).toJS;
    el('room-origin').textContent = s.site.authority;
    el('lobby').hidden = (active || (s.ended && s.reason == null)).toJS;
    el('kinds').hidden = (!s.ended).toJS;
    el('room').classList.toggle('station', s.station != null);
    el('channels').hidden = (s.station == null).toJS;
    final progress = s.station?.progress;
    button('transfer-pause')
      ..hidden = (s.station?.resumeTools != true).toJS
      ..textContent = s.station?.transferPaused == true ? '继续' : '暂停';
    el('transfer-bar').hidden = (progress == null).toJS;
    el('transfer-label').textContent = progress ?? '';
    button('attach')
      ..hidden = false.toJS
      ..disabled = !s.canAttach
      ..title = s.fileHint;
    el('chat-title').textContent = s.station == null ? '房间聊天' : s.station!.text;
    el('room-title').textContent = s.station == null ? '临时语音房' : '常驻服务器';
    el('room').hidden = (!active).toJS;
    el('entry').hidden = (!s.ended).toJS;
    el('wait').hidden = (active || s.ended).toJS;

    if (s.ended) {
      el('room').classList.remove('drawer');
      el('room').classList.remove('people-open');
      if (s.reason == null) el('home').removeAttribute('inert');
      dismissPoke();
      memberSelection++;
      for (final id in [
        'playback',
        'member-tools',
        'voice-editor',
        'channel-layout',
        'access-panel',
        'channel-password',
      ]) {
        dialog(id).close();
      }
      el('actions').textContent = el('details').textContent = '';
      button('speaker').textContent = '扬声器';
      button('speaker').setAttribute('aria-pressed', 'false');
      field('deaf').checked = false;
      volumeDialog.close();
      preview.close();
      confirmUpload.close();
      clearPicture();
      pendingUpload = null;
      playback.reset();
      board.close();
      capture.close();
      sound.close();
      message('error', s.reason);
      dialog('inbox-panel').close();
      dialog('presence-panel').close();
      button('presence').hidden = true.toJS;
      el('presence-items').textContent = '';
      el('presence-summary').textContent = '';
      web.document.title = 'VoxTower · 加入临时房';
      current = null;
      unawaited(checkWebVersion());
      s.dispose();
      lastChannel = null;
      lastJump = displayed = -1;
      wasEditing = false;
      el('find-bar').hidden = true.toJS;
      field('find-chat').value = '';
      draft.value = '';
      for (final id in [
        'members',
        'messages',
        'notice',
        'summary',
        'count',
        'channels',
      ]) {
        el(id).textContent = '';
      }
      return;
    }
    if (!active) {
      el('status').textContent = s.phase == Phase.waiting
          ? '等待房主批准…'
          : '正在连接，请按浏览器提示确认权限…';
      return;
    }

    playback.listOutputsOnce();
    button('room-setup').hidden = s.listenOnly.toJS;
    board.sync(s);
    capture.sync(s);
    el('listen-hint').hidden = (!s.listenOnly).toJS;
    field('push-option')
      ..checked = s.pushMode
      ..disabled = s.listenOnly;
    button('ptt')
      ..hidden = s.listenOnly.toJS
      ..setAttribute('aria-pressed', s.pushMode.toString())
      ..textContent = s.pushMode ? '按住模式' : '按住说话';
    button('mute')
      ..disabled = !s.canSpeak
      ..textContent = !s.canSpeak
          ? '仅收听'
          : s.blockedMic
          ? '解除静音'
          : s.pushMode
          ? (s.muted ? '按住说话' : '松开静音')
          : s.muted
          ? '开麦'
          : '静音';
    if (s.station != null) {
      renderStation(s, s.station!);
      return;
    }
    final peers = s.peers.values;
    el('count').textContent =
        '${s.publicRoom ? (s.hasStun ? "公网 · STUN" : "公网") : "房间成员"}  ·  ${peers.length + 1} / ${s.roomCapacity}';
    el('summary').textContent =
        '直连 ${peers.where((p) => p.connected).length} / ${peers.length}';
    final members = el('members')..textContent = '';
    void add(String name, String state, [PeerLink? peer]) {
      final row = web.HTMLLIElement();
      row.appendChild(web.document.createElement('b')..textContent = name);
      row.appendChild(web.document.createElement('small')..textContent = state);
      row.setAttribute('data-initial', initial(name));
      if (peer == null) capture.markSelf(row);
      if (peer != null) {
        hookMember(row, name, peer);
        if (s.canRetry(peer)) {
          row.appendChild(
            web.HTMLButtonElement()
              ..className = 'user-volume'
              ..textContent = '重新直连'
              ..onclick = ((web.Event e) {
                e.stopPropagation();
                s.retryPeer(peer);
              }).toJS,
          );
        }
      }
      members.appendChild(row);
    }

    add(
      '${s.name}（我）',
      s.listenOnly
          ? '仅收听'
          : s.muted
          ? '已静音'
          : '已开麦',
    );
    for (final peer in peers) {
      add(peer.name, peer.status, peer);
    }
    message(
      'notice',
      [
        if (s.recoveryHint != null || s.notice != null)
          s.recoveryHint ?? s.notice!,
        if (s.weakLink) '弱网 · 语音优先，附件已降速',
        if (s.fileWarning != null) s.fileWarning!,
        if (peers.any((p) => p.status == '未能直连' || p.status == '连接中断'))
          s.directHint,
      ].join(' '),
    );

    final writable = peers.any((p) => p.writable);
    draft
      ..disabled = !writable
      ..placeholder = writable ? '发送临时消息' : '等待成员连接';
    button('send').disabled = !writable;
    renderChat(s);
  }
}

void main() => WebRoom().bind();

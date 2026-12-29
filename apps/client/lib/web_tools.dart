part of 'web_ui.dart';

extension RoomActions on WebRoom {
  web.HTMLDialogElement dialog(String id) => el(id) as web.HTMLDialogElement;
  web.HTMLSelectElement combo(int i) => el('key-$i') as web.HTMLSelectElement;
  void saveOptions() {
    try {
      web.window.localStorage.setItem('voxtower.settings.v1', options.encode());
    } catch (_) {
      message('settings-note', '浏览器未允许保存设置。');
    }
  }

  void showPoke(String from, String text) {
    el('poke-who').textContent = '$from 戳了你';
    el('poke-body').textContent = text;
    el('poke').hidden = false.toJS;
    pokeTimer?.cancel();
    pokeTimer = Timer(const Duration(seconds: 6), dismissPoke);
  }

  void dismissPoke() {
    pokeTimer?.cancel();
    el('poke').hidden = true.toJS;
    el('poke-who').textContent = el('poke-body').textContent = '';
  }

  void toggleSpeaker() {
    playback.muteOutput(!playback.deaf);
    field('deaf').checked = playback.deaf;
    button('speaker')
      ..textContent = playback.deaf ? '恢复声音' : '扬声器'
      ..setAttribute('aria-pressed', playback.deaf.toString());
  }

  void bindOptions() {
    try {
      options.read(
        web.window.localStorage.getItem('voxtower.settings.v1') ?? '{}',
      );
    } catch (_) {}
    if (options.pack != null) {
      options.pack = null;
      saveOptions();
    }
    field('adaptive').checked = options.adaptive;
    field('adaptive').onchange = ((web.Event _) {
      options.adaptive = field('adaptive').checked;
      current?.adaptive = options.adaptive;
      saveOptions();
    }).toJS;
    capture.preferred = options.noise;
    field('threshold').value = options.threshold.toString();
    capture.threshold(options.threshold);
    field('threshold').oninput = ((web.Event _) {
      options.threshold = int.parse(field('threshold').value);
      capture.threshold(options.threshold);
      saveOptions();
    }).toJS;
    field('deaf').onchange = ((web.Event _) => toggleSpeaker()).toJS;
    button('speaker').onclick = ((web.Event _) => toggleSpeaker()).toJS;
    button('poke-dismiss').onclick = ((web.Event _) => dismissPoke()).toJS;
    button('member-close').onclick = ((web.Event _) => dialog(
      'member-tools',
    ).close()).toJS;
    field('push-option').onchange = ((web.Event _) {
      pushMode(field('push-option').checked);
    }).toJS;
    for (int i = 0; i < options.keys.length; i++) {
      final input = combo(i);
      for (final item in bindings.entries) {
        input.appendChild(
          web.HTMLOptionElement()
            ..value = item.key.toString()
            ..textContent = item.value,
        );
      }
      input.value = options.keys[i].toString();
      input.onchange = ((web.Event _) {
        current?.hold(false);
        final ok = options.rebind(i, int.parse(input.value));
        input.value = options.keys[i].toString();
        message('settings-note', ok ? null : '快捷键不能重复。');
        saveOptions();
        if (current != null) render(current!);
      }).toJS;
    }
    button('reset-keys').onclick = ((web.Event _) {
      current?.hold(false);
      options.keys = [...defaultBindings];
      for (int i = 0; i < options.keys.length; i++) {
        combo(i).value = options.keys[i].toString();
      }
      message('settings-note', null);
      saveOptions();
      if (current != null) render(current!);
    }).toJS;
    final noise = el('noise-mode') as web.HTMLSelectElement;
    noise.value = options.noise.toString();
    noise.onchange = ((web.Event _) {
      options.noise = int.parse(noise.value);
      saveOptions();
      if (current != null) {
        unawaited(
          capture.adjust(current!, capture.value, noise: options.noise),
        );
      }
    }).toJS;
  }

  void hookMember(
    web.HTMLElement row,
    String name,
    PeerLink? peer, {
    Map<String, dynamic>? m,
    bool self = false,
  }) {
    final s = current!;
    if (self) capture.markSelf(row);
    final node = s.station;
    final userId = m?['member'] as String?;
    final hasTrack = peer != null && peer.connected;
    void volume() {
      el('room').classList
        ..remove('people-open')
        ..remove('drawer');
      if (peer == null) return;
      final slider = field('personal')..value = peer.volume.toString();
      el('volume-value').textContent = '${peer.volume}%';
      el('volume-name').textContent = name;
      el('personal-scope').textContent = [
        if (peer.gain.muted) '已静音，解除后恢复至 ${peer.gain.level}%。',
        node == null ? '仅对当前临时房生效。' : '按服务器和昵称保存在本机，复位可清除。',
      ].join(' ');
      void set(int value) {
        volumeDialog.close();
        unawaited(
          peer.setVolume(value).then((ok) {
            if (!ok && current == s) message('notice', '无法调整此音轨，可能已经离开。');
          }),
        );
      }

      button('personal-mute')
        ..textContent = peer.volume == 0 ? '恢复声音' : '静音'
        ..onclick = ((web.Event _) => set(
          peer.gain.muted ? peer.gain.level : 0,
        )).toJS;
      button('personal-reset').onclick = ((web.Event _) => set(100)).toJS;
      button('volume-save').onclick = ((web.Event _) => set(
        int.parse(slider.value),
      )).toJS;
      volumeDialog.showModal();
    }

    void menu() {
      el('room').classList
        ..remove('people-open')
        ..remove('drawer');
      final panel = dialog('member-tools');
      final actions = el('actions')..textContent = '';
      final detail = el('details')..textContent = '';
      el('target-name').textContent = name;
      final token = ++memberSelection;
      void add(String label, void Function() fn) {
        actions.appendChild(
          action(label, () {
            panel.close();
            fn();
          }),
        );
      }

      if (hasTrack) add('音量与静音', volume);
      if (!self && s.station?.has('noPoke') != true) {
        add('戳一戳', () {
          final body = web.window.prompt('给 $name 的临时提醒（最多 160 字）');
          if (body != null && body.trim().isNotEmpty) {
            if (body.runes.length > 160) {
              message('notice', '提醒最多 160 字。');
              return;
            }
            unawaited(s.poke(name, peer, body, member: userId));
          }
        });
      }
      actions.appendChild(
        action('连接信息', () {
          detail.textContent = '正在读取…';
          unawaited(
            s.connectionInfo(peer, name, userId).then((text) {
              if (current == s && memberSelection == token && panel.open) {
                detail.textContent = text;
              }
            }),
          );
        }),
      );
      if (node != null &&
          !self &&
          m != null &&
          node.mayModerate(m) &&
          m['admin'] != true) {
        void run(String type, {String? channel}) => node.command(
          type,
          to: name,
          member: userId,
          seat: m['seat'],
          channel: channel,
        );
        if (node.moderator || m['quiet'] != true || m['localQuiet'] == true) {
          add(
            m['quiet']
                ? '解除禁言'
                : node.moderator
                ? '禁言'
                : '本频道临时禁言',
            () => run('quiet'),
          );
        }
        if (node.moderator) {
          add('移动到频道', () {
            final dest = web.window.prompt('输入频道名\n${node.voices.join("、")}');
            if (dest != null) run('move', channel: dest);
          });
        }
        if (m['voice'] != '') {
          add('踢出语音频道', () {
            if (web.window.confirm('让 $name 离开语音频道并保留文字连接？')) run('eject');
          });
        }
        if (node.moderator) {
          add('踢出服务器', () {
            if (web.window.confirm('确定移出 $name？')) run('kick');
          });
        }
      }
      panel.showModal();
    }

    row.oncontextmenu = ((web.Event event) {
      event.preventDefault();
      menu();
    }).toJS;
    row.onclick = ((web.Event event) {
      if (hasTrack) {
        volume();
      } else {
        menu();
      }
    }).toJS;
    if (hasTrack) {
      if (row.tagName == 'LI') {
        final occupant = occupants[peer];
        peer.onSpeaking = (value) {
          occupant?.classList.toggle('talking', value);
          row.classList.toggle('talking', value);
        };
      } else {
        occupants[peer] = row;
      }
      row.classList.toggle('talking', peer.speaking);
      row.classList.toggle('local-muted', peer.gain.muted);
    }
    if (row.tagName == 'LI') {
      if (hasTrack) {
        row.appendChild(
          action(peer.gain.muted ? '本机静音' : '音量 ${peer.volume}%', () {})
            ..className = 'user-volume',
        );
      }
      row.appendChild(
        web.HTMLButtonElement()
          ..title = '成员操作'
          ..className = 'moderate'
          ..textContent = '•••'
          ..onclick = ((web.Event event) {
            event.stopPropagation();
            menu();
          }).toJS,
      );
    }
  }
}

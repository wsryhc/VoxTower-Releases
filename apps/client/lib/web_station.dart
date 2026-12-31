part of 'web_ui.dart';

extension StationWeb on WebRoom {
  web.HTMLSelectElement get saved => el('saved') as web.HTMLSelectElement;
  List<String> favorites() {
    try {
      return List<String>.from(
        jsonDecode(web.window.localStorage.getItem('voxtower.sites') ?? '[]'),
      );
    } catch (_) {
      return [];
    }
  }

  int get loadToken => _selection;
  Future<void> recall(String site, {bool quick = false}) async {
    clearSecrets();
    field('server').value = site;
    showStation();
    final token = loadToken;
    if (site != Uri.base.origin || !favorites().contains(site)) return;
    try {
      final value = (await credential(
        'load'.toJS,
        site.toJS,
        ''.toJS,
        ''.toJS,
      ).toDart).toDart;
      if (value.isEmpty ||
          token != loadToken ||
          !permanent ||
          current != null ||
          field('server').value != site ||
          field('password').value.isNotEmpty) {
        return;
      }
      final pair = List<String>.from(jsonDecode(value));
      nick.value = pair.first;
      final (server, personal) = SavedLogin.unpack(pair.last);
      field('password').value = server;
      accountMode.value = personal.isEmpty ? 'guest' : 'login';
      accountFields();
      field('account-secret').value = personal;
      field('remember').checked = true;
      if (quick) joinStation();
    } catch (_) {
      message('error', '无法读取浏览器中的密码，请重新输入。');
    }
  }

  Future<bool> storeFavorite(
    String site,
    String name,
    String? password, {
    bool remove = false,
  }) async {
    final next = favorites()..remove(site);
    if (!remove) next.insert(0, site);
    if (site == Uri.base.origin) {
      await credential(
        (password == null ? 'delete' : 'save').toJS,
        site.toJS,
        name.toJS,
        (password ?? '').toJS,
      ).toDart;
    }
    web.window.localStorage.setItem('voxtower.sites', jsonEncode(next));
    showFavorites();
    return true;
  }

  Future<void> removeFavorite(String site) async {
    try {
      if (!web.window.confirm('删除 $site 的本机收藏和已存密码？')) return;
      await storeFavorite(site, '', null, remove: true);
      if (options.lastStation == site) {
        options.lastStation = '';
        saveOptions();
      }
      clearSecrets();
      showStation();
    } catch (_) {
      message('book-error', '无法删除本机收藏。');
    }
  }

  void showFavorites() {
    final list = el('favorites')..textContent = '';
    if (favorites().isEmpty) {
      list.appendChild(
        web.document.createElement('small')..textContent = '收藏的服务器会显示在这里',
      );
    }
    for (final site in favorites()) {
      try {
        final uri = stationSite(site);
        if (uri.origin != site) continue;
        void select(bool quick) {
          el('home').classList.remove('drawer');
          button('permanent').click();
          unawaited(recall(site, quick: quick));
        }

        list.appendChild(
          web.HTMLDivElement()
            ..className = 'bookmark'
            ..appendChild(
              action(uri.authority, () => select(true))..title = site,
            )
            ..appendChild(action('编辑', () => select(false)))
            ..appendChild(
              action('×', () => unawaited(removeFavorite(site)))
                ..title = '删除收藏和密码',
            ),
        );
      } on FormatException {
        continue;
      }
    }
    saved.textContent = '';
    for (final site in ['', ...favorites()]) {
      saved.appendChild(
        web.HTMLOptionElement()
          ..value = site
          ..textContent = site.isEmpty ? '我的服务器' : site,
      );
    }
  }

  void clearSecrets() {
    _selection++;
    field('remember').checked = false;
    field('password').value = '';
    field('admin-key').value = '';
    field('admin-otp').value = '';
    field('bind-admin').checked = true;
    accountMode.value = 'guest';
    accountFields();
  }

  web.HTMLSelectElement get accountMode =>
      el('account-mode') as web.HTMLSelectElement;
  void bindingRow() {
    el('bind-row').hidden =
        (!['login', 'register'].contains(accountMode.value) ||
                field('admin-key').value.trim().isEmpty)
            .toJS;
  }

  void accountFields() {
    field('takeover').checked = false;
    el('takeover-row').hidden = (accountMode.value != 'login').toJS;
    bindingRow();
    final recover = accountMode.value == 'recover';
    field('account-secret').value = '';
    field('account-repeat').value = field('recovery-code').value = '';
    el('recovery-fields').hidden = (!recover).toJS;
    el('admin-field').hidden = recover.toJS;
    el('otp-field').hidden = recover.toJS;
    if (recover) field('admin-key').value = '';
    el('secret-title').textContent = recover
        ? '新个人密码 · 至少 8 个字符'
        : '个人密码 · 至少 8 个字符';
    el('account-field').hidden = (accountMode.value == 'guest').toJS;
    el('remember-title').textContent = accountMode.value == 'guest'
        ? '收藏并记住服务器密码'
        : '收藏并记住服务器和个人密码';
  }

  void bindStation() {
    field('admin-key').oninput = ((web.Event _) => bindingRow()).toJS;
    accountMode.onchange = ((web.Event _) {
      accountFields();
      showStation();
    }).toJS;
    field('server').value = Uri.base.origin;
    showFavorites();
    void mode(bool selected) {
      el('home').classList.remove('drawer');
      el('home').setAttribute('inert', '');
      el('lobby').hidden = false.toJS;
      button('dismiss').hidden = false.toJS;
      permanent = selected;
      clearSecrets();
      el('invite-label').hidden = selected.toJS;
      el('station-form').hidden = (!selected).toJS;
      el('entry-title').textContent = selected ? '连接常驻服务器' : '加入临时房';
      el('privacy').textContent = selected
          ? '服务器转发语音，文字按服务器设置保留。只连接信任的站点。'
          : '仅直连 · 成员可能看到彼此的公网 IP。部分网络可能无法互通。';
      link.required = !selected;
      button('permanent').setAttribute('aria-pressed', selected.toString());
      button('temporary').setAttribute('aria-pressed', (!selected).toString());
      message('error', null);
      message('probe-info', null);
      showSite();
    }

    button('permanent').onclick = ((web.Event e) => mode(true)).toJS;
    button('temporary').onclick = ((web.Event e) => mode(false)).toJS;
    for (final id in ['new-server', 'open-server']) {
      button(id).onclick = ((web.Event e) {
        mode(true);
        unawaited(recall(Uri.base.origin));
      }).toJS;
    }
    for (final id in ['new-room', 'open-room']) {
      button(id).onclick = ((web.Event e) => mode(false)).toJS;
    }
    button('dismiss').onclick = ((web.Event e) {
      if (current != null) return;
      clearSecrets();
      el('home').removeAttribute('inert');
      el('lobby').hidden = true.toJS;
    }).toJS;
    field('server').oninput = ((web.Event e) {
      clearSecrets();
      showStation();
    }).toJS;
    saved.onchange = ((web.Event e) {
      if (saved.value.isNotEmpty) {
        unawaited(recall(saved.value));
      }
    }).toJS;
    button('star').onclick = ((web.Event e) {
      try {
        final site = stationSite(field('server').value).origin;
        final list = favorites();
        if (list.contains(site)) {
          unawaited(removeFavorite(site));
          return;
        }
        list.insert(0, site);
        web.window.localStorage.setItem('voxtower.sites', jsonEncode(list));
        showFavorites();
        showStation();
      } catch (_) {
        message('error', '请检查地址和浏览器存储权限。');
      }
    }).toJS;
    button('transfer-pause').onclick = ((web.Event e) {
      current?.station?.pauseTransfer();
    }).toJS;
    button('transfer-stop').onclick = ((web.Event e) {
      current?.station?.cancelTransfer();
    }).toJS;
    button('attach').onclick = ((web.Event e) {
      pendingUpload = current?.prepareUpload();
      field('file').click();
    }).toJS;
    button('picture-close').onclick = ((web.Event e) => preview.close()).toJS;
    preview.onclose = ((web.Event e) {
      if (!preview.open) clearPicture();
    }).toJS;
    button('upload-cancel').onclick =
        ((web.Event e) => confirmUpload.close()).toJS;
    field('file').onchange = ((web.Event e) {
      unawaited(uploadFile());
    }).toJS;
    final auto = field('auto-connect');
    auto.checked = options.autoConnect;
    auto.onchange = ((web.Event e) {
      options.autoConnect = auto.checked;
      saveOptions();
    }).toJS;
    if (Uri.base.fragment == 'server') {
      mode(true);
      unawaited(recall(Uri.base.origin));
    } else if (link.value.isNotEmpty) {
      mode(false);
    } else if (Uri.base.fragment.isEmpty &&
        Uri.base.query.isEmpty &&
        options.autoConnect &&
        options.lastStation == Uri.base.origin &&
        favorites().contains(Uri.base.origin)) {
      mode(true);
      unawaited(recall(Uri.base.origin, quick: true));
    }
  }

  void showStation() {
    String? origin;
    try {
      origin = stationSite(field('server').value).origin;
    } on FormatException {
      origin = null;
    }
    final same = origin == Uri.base.origin;
    el('secrets').hidden = (!same).toJS;
    button('probe').hidden = true.toJS;
    button('star').textContent = favorites().contains(origin) ? '取消收藏' : '收藏';
    el('site').textContent = same
        ? '仅在自己的设备上记住密码。'
        : origin == null
        ? '请填写 HTTPS 域名。'
        : '前往 $origin 后再输入密码。';
    button('join').textContent = same
        ? accountMode.value == 'recover'
              ? '重置密码'
              : '连接服务器'
        : '前往服务器';
    message('error', null);
  }

  void joinStation() {
    final site = stationSite(field('server').value);
    if (site.origin != Uri.base.origin) {
      final target = web.URL('${site.origin}/#server');
      if (target.origin == site.origin &&
          web.window.confirm('前往 ${site.origin} 登录？请核对域名。')) {
        web.window.location.assign(target.href);
      }
      return;
    }
    final name = nick.value.trim(), password = field('password').value;
    if (name.isEmpty || name.runes.length > 24 || password.isEmpty) {
      message('error', '请输入昵称和服务器密码。');
      return;
    }
    final personal = field('account-secret').value;
    if (accountMode.value != 'guest' && personal.isEmpty) {
      message('error', '请填写个人密码。');
      return;
    }
    if (accountMode.value == 'recover' &&
        (field('account-repeat').value != personal ||
            field('recovery-code').value.trim().isEmpty)) {
      message('error', '请输入恢复码并确认两次新密码一致。');
      return;
    }
    final station = Station(
      password,
      field('admin-key').value.trim(),
      otp: field('admin-otp').value.trim(),
      mode: accountMode.value,
      bindAdmin: field('bind-admin').checked,
      takeover: field('takeover').checked,
      secret: personal,
      recoveryCode: field('recovery-code').value.trim(),
    );
    station.requestPassword = channelPassword;
    final remember = field('remember').checked;
    station.onAccepted = (pass) async {
      final ok =
          (!remember && !favorites().contains(site.origin)) ||
          await storeFavorite(site.origin, name, remember ? pass : null);
      options.lastStation = ok && remember ? site.origin : '';
      saveOptions();
      return ok;
    };
    clearSecrets();
    final s = Session(site, name, station: station);
    s.onPoke = showPoke;
    s.onFile = receiveAttachment;
    message('error', null);
    current = s;
    s.onChanged = () => render(s);
    render(s);
    unawaited(connectAudio(s));
  }

  void clearPicture() {
    (el('picture-image') as web.HTMLImageElement).removeAttribute('src');
    el('picture-name').textContent = '';
    button('picture-save').onclick = null;
    if (pictureUrl != null) web.URL.revokeObjectURL(pictureUrl!);
    pictureUrl = null;
  }

  void receiveAttachment(String name, Uint8List bytes, String? mime) {
    if (mime == null &&
        riskyContainer(name) &&
        !web.window.confirm('保存 $name？压缩包、文档和插件可能包含不安全内容。请先核对来源。')) {
      return;
    }
    final blob = web.Blob(
      [bytes.toJS].toJS,
      web.BlobPropertyBag(type: mime ?? 'application/octet-stream'),
    );
    final url = web.URL.createObjectURL(blob);
    void save() {
      final a = web.HTMLAnchorElement()
        ..href = url
        ..download = name;
      a.click();
    }

    if (mime == null) {
      save();
      Timer(const Duration(seconds: 5), () => web.URL.revokeObjectURL(url));
      return;
    }
    clearPicture();
    pictureUrl = url;
    el('picture-name').textContent = name;
    (el('picture-image') as web.HTMLImageElement)
      ..alt = '图片加载失败'
      ..src = url;
    button('picture-save').onclick = ((web.Event e) => save()).toJS;
    if (!preview.open) preview.showModal();
  }

  Future<void> uploadFile() async {
    final s = current;
    final input = field('file');
    final file = input.files?.item(0);
    final upload = pendingUpload;
    pendingUpload = null;
    input.value = '';
    if (s == null || file == null || !s.canAttach || upload == null) return;
    if (file.size == 0 || file.size > s.limitMiB * 1048576) {
      s.warnFile('请选择不超过 ${s.limitMiB} MiB 的非空图片或文件。');
      return;
    }
    final Uint8List bytes;
    try {
      bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
    } catch (_) {
      if (s == current) s.warnFile('无法读取文件。');
      return;
    }
    if (s != current || s.ended || confirmUpload.open) return;
    final image = el('upload-image') as web.HTMLImageElement;
    final mime = previewType(file.name, bytes);
    String? url;
    if (mime != null) {
      url = web.URL.createObjectURL(
        web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime)),
      );
      image.src = url;
    }
    image.hidden = (url == null).toJS;
    el('upload-detail').textContent = '${file.name}\n\n${s.shareNote}';
    confirmUpload.onclose = ((web.Event e) {
      image.removeAttribute('src');
      if (url != null) web.URL.revokeObjectURL(url);
      el('upload-detail').textContent = '';
      button('upload-confirm').onclick = null;
    }).toJS;
    button('upload-confirm').onclick = ((web.Event e) {
      confirmUpload.close();
      if (s == current) upload(file.name, bytes);
    }).toJS;
    confirmUpload.showModal();
  }

  web.HTMLButtonElement action(
    String title,
    void Function() run, {
    bool selected = false,
  }) {
    return web.HTMLButtonElement()
      ..type = 'button'
      ..className = selected ? '' : 'secondary'
      ..textContent = title
      ..onclick = ((web.Event e) => run()).toJS;
  }

  void voiceEditor(Station node, [String? existing]) {
    final create = existing == null;
    final panel = dialog('voice-editor');
    final rule = node.rule(existing ?? '');
    final capacity = el('voice-capacity') as web.HTMLSelectElement;
    final name = field('voice-name');
    final temporary = field('voice-temporary');
    name
      ..value = existing ?? ''
      ..readOnly = !create;
    el('voice-heading').textContent = create
        ? '新建语音频道'
        : rule.temporary
        ? '临时频道设置'
        : '频道设置';
    capacity.textContent = '';
    for (int i = 0; i <= 20; i++) {
      capacity.appendChild(
        web.HTMLOptionElement()
          ..value = '$i'
          ..textContent = i == 0 ? '跟随服务器（20 人）' : '$i 人',
      );
    }
    capacity.value = '${rule.capacity}';
    temporary.checked = rule.temporary;
    field('voice-broadcast').checked = rule.broadcast;
    el('temporary-row').hidden = (!create).toJS;
    message('voice-error', null);
    void label() => button('voice-save').textContent = !create
        ? '保存'
        : temporary.checked
        ? '创建并加入'
        : '创建';
    label();
    temporary.onchange = ((web.Event e) => label()).toJS;
    button('voice-cancel').onclick = ((web.Event e) => panel.close()).toJS;
    button('voice-delete')
      ..hidden = (create || existing == node.voices.first).toJS
      ..onclick = ((web.Event e) {
        if (existing == null || current?.station != node) return;
        if (web.window.confirm(
          '删除「$existing」将使 ${node.occupants(existing)} 人退出语音，文字聊天不受影响。',
        )) {
          node.command('remove', kind: 'voice', channel: existing);
          panel.close();
        }
      }).toJS;
    button('voice-save').onclick = ((web.Event e) {
      if (current?.station != node || !node.admin || !node.online) {
        message('voice-error', '连接已变化，请重新打开频道设置。');
        return;
      }
      final title = existing ?? name.value.trim();
      final limit = int.parse(capacity.value);
      if (title.isEmpty || (create && node.voices.contains(title))) {
        message('voice-error', '请填写未使用的频道名称。');
        return;
      }
      if (!create && limit > 0 && limit < node.occupants(title)) {
        message('voice-error', '人数上限不能低于频道当前人数。');
        return;
      }
      node.configure(
        title,
        VoiceRule(
          capacity: limit,
          broadcast: field('voice-broadcast').checked,
          temporary: temporary.checked,
        ),
        create: create,
      );
      panel.close();
    }).toJS;
    panel.onclose = ((web.Event e) {
      button('voice-save').onclick = null;
      button('voice-delete').onclick = null;
      temporary.onchange = null;
      button('voice-cancel').onclick = null;
      panel.onclose = null;
    }).toJS;
    panel.showModal();
    if (create) name.focus();
  }

  void arrangePanel(Station node) {
    final panel = dialog('channel-layout');
    final picker = el('layout-channel') as web.HTMLSelectElement;
    final pos = el('layout-position') as web.HTMLSelectElement;
    final link = el('layout-link') as web.HTMLSelectElement;
    final topic = field('layout-topic');
    final texts = node.texts.toList(), voices = node.voices.toList();
    final channels = [
      for (final t in texts) ('text', t),
      for (final v in voices) ('voice', v),
    ];
    if (channels.isEmpty) return;
    void add(web.HTMLSelectElement list, String key, String caption) {
      list.appendChild(
        web.HTMLOptionElement()
          ..value = key
          ..textContent = caption,
      );
    }

    picker.textContent = link.textContent = '';
    for (int i = 0; i < channels.length; i++) {
      add(
        picker,
        '$i',
        '${channels[i].$1 == "text" ? "文字" : "语音"} · ${channels[i].$2}',
      );
    }
    add(link, '', '不关联');
    for (final t in texts) {
      add(link, t, '# $t');
    }
    void select() {
      final (kind, name) = channels[picker.selectedIndex];
      final voice = kind == 'voice';
      final rooms = voice ? voices : texts;
      final index = rooms.indexOf(name);
      pos.textContent = '';
      pos.disabled = index == 0;
      if (index == 0) {
        add(pos, '0', '默认频道 · 固定首位');
      } else {
        for (int i = 1; i < rooms.length; i++) {
          add(pos, '$i', '第 ${i + 1} 位');
        }
      }
      pos.value = '$index';
      el('layout-link-row').hidden = (!voice).toJS;
      el('layout-topic-row').hidden = voice.toJS;
      link.value = node.linkedText[name] ?? '';
      topic.value = node.topics[name] ?? '';
    }

    select();
    picker.onchange = ((web.Event _) => select()).toJS;
    button('layout-cancel').onclick = ((web.Event _) => panel.close()).toJS;
    button('layout-save').onclick = ((web.Event _) {
      final (kind, name) = channels[picker.selectedIndex];
      if (node == current?.station) {
        node.arrange(
          kind,
          name,
          int.parse(pos.value),
          kind == 'text' ? topic.value : link.value,
        );
      }
      panel.close();
    }).toJS;
    panel.onclose = ((web.Event _) {
      button('layout-save').onclick = null;
      button('layout-cancel').onclick = null;
      picker.onchange = null;
      panel.onclose = null;
    }).toJS;
    panel.showModal();
  }

  void renderStation(Session session, Station node) {
    el('count').textContent =
        '${node.admin ? "管理员 · " : ""}在线 ${node.members.length} / 20';
    el('summary').textContent = node.summary;
    message(
      'notice',
      [
        if (session.notice != null) session.notice!,
        if (node.warning != null) node.warning!,
      ].join(' '),
    );
    final panel = el('channels')..textContent = '';
    if (node.accountTools) {
      panel.appendChild(
        action(node.accountTitle, () => accessPanel(node, personal: true))
          ..id = 'open-account',
      );
    }
    if (node.accountTools && node.accountHint.isNotEmpty) {
      panel.appendChild(
        web.HTMLDivElement()
          ..className = 'category'
          ..textContent = node.accountHint,
      );
    }
    if (node.admin && node.accessTools) {
      panel.appendChild(
        action('服务器管理', () => accessPanel(node))..id = 'open-access',
      );
    }
    if (node.admin && node.layoutTools) {
      panel.appendChild(
        action('整理频道', () => arrangePanel(node))..id = 'open-layout',
      );
    }
    for (final kind in ['text', 'voice']) {
      final voice = kind == 'voice', label = voice ? '语音频道' : '文字频道';
      final rooms = voice ? node.voices : node.texts;
      final header = web.HTMLDivElement()
        ..className = 'row'
        ..textContent = label;
      if (node.admin) {
        header.appendChild(
          action('+ 新建', () {
            if (voice && node.voiceTools) {
              voiceEditor(node);
              return;
            }
            final title = web.window.prompt('新建$label');
            if (title != null) node.command('add', kind: kind, channel: title);
          })..setAttribute('data-add', kind),
        );
      }
      panel.appendChild(header);
      for (final (category, name) in node.channels(kind)) {
        if (category.isNotEmpty) {
          panel.appendChild(
            web.HTMLDivElement()
              ..className = 'category'
              ..textContent = category,
          );
        }
        final label = node.channelLabel(kind, name);
        final row = web.HTMLDivElement()..className = 'row';
        final pick = action(
          voice
              ? label
              : '#  $label${node.badge(name).isEmpty ? "" : "   ·  ${node.badge(name)}"}',
          () => node.command(kind, channel: name),
          selected: (voice ? node.voice : node.text) == name,
        );
        pick.classList.add('channel');
        pick.setAttribute('data-kind', kind);
        pick.setAttribute('data-name', name);
        if (voice && node.voiceTools) {
          final description = web.HTMLSpanElement()..textContent = label;
          description.appendChild(
            web.document.createElement('small')
              ..className = node.full(name) ? 'full' : ''
              ..textContent = node.voiceInfo(name),
          );
          pick.textContent = '';
          pick.appendChild(description);
        }
        if (!voice && node.topics.containsKey(name)) {
          final caption = web.HTMLSpanElement()..textContent = pick.textContent;
          caption.appendChild(
            web.document.createElement('small')
              ..className = 'topic'
              ..textContent = node.topics[name],
          );
          pick.textContent = '';
          pick.appendChild(caption);
        }
        row.appendChild(pick);
        if (node.admin && voice && node.voiceTools) {
          row.appendChild(
            action('设置', () => voiceEditor(node, name))
              ..setAttribute('data-edit', name)
              ..setAttribute('aria-label', '设置语音频道 $name'),
          );
        } else if (node.admin && name != rooms.first) {
          row.appendChild(
            action('删除', () {
              if (web.window.confirm('确定删除「$name」和频道记录？')) {
                node.command('remove', kind: kind, channel: name);
              }
            }),
          );
        }
        panel.appendChild(row);
        if (voice) {
          final to = node.linkedText[name];
          if (to != null) {
            panel.appendChild(
              action('↳  # $to', () => node.command('text', channel: to))
                ..className = 'linked-text secondary'
                ..setAttribute('data-linked', name),
            );
          }
          for (final member in node.members.where((m) => m['voice'] == name)) {
            final occupant = web.HTMLDivElement()
              ..className = 'occupant'
              ..textContent =
                  '${member['name']}${member['quiet'] ? ' · 禁言' : ''}';
            final self = member['name'] == session.name;
            hookMember(
              occupant,
              member['name'],
              self ? null : session.peers[member['seat']],
              m: member,
              self: self,
            );
            panel.appendChild(occupant);
          }
        }
      }
    }
    if (node.voice.isNotEmpty) {
      panel.appendChild(
        action('退出语音，保留文字', () => node.command('voice', channel: '')),
      );
    }
    final members = el('members')..textContent = '';
    for (final m in node.members) {
      final name = m['name'] as String;
      final li = web.HTMLLIElement();
      li.appendChild(web.document.createElement('b')..textContent = name);
      li.appendChild(
        web.document.createElement('small')
          ..textContent =
              '${memberTag(m)}${m["voice"] == "" ? "仅文字" : m["voice"]}${m["quiet"] ? " · 禁言" : ""}',
      );
      li.setAttribute('data-initial', initial(name));
      hookMember(
        li,
        name,
        name == session.name ? null : session.peers[m['seat']],
        m: m,
        self: name == session.name,
      );
      members.appendChild(li);
    }
    draft
      ..disabled = !node.writable
      ..placeholder = node.archivedText
          ? '归档频道仅可阅读'
          : node.has('readOnly')
          ? '身份组仅可阅读'
          : '发送频道消息';
    button('send').disabled = !node.writable;
    button('attach').disabled = !node.canAttach;
    renderChat(session);
  }
}

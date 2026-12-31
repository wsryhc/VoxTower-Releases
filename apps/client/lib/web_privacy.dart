part of 'web_ui.dart';

extension WebPrivacy on WebRoom {
  void bindPrivacy() {
    final panel = dialog('safety');
    final key = field('backup-pass'),
        repeat = field('backup-again'),
        secrets = field('backup-login');
    final storage = web.window.localStorage;
    bool busy = false;
    void clear() {
      key.value = '';
      repeat.value = '';
      secrets.checked = false;
    }

    void status(String text) => el('backup-note').textContent = text;
    Future<void> run(String task) async {
      if (busy || current != null) return;
      final pass = key.value;
      final include = secrets.checked;
      final site = Uri.base.origin;
      if (task != 'erase' &&
          (pass.trim().runes.length < 12 || utf8.encode(pass).length > 256)) {
        status('请输入至少 12 个字符、最多 256 字节的备份口令。');
        return;
      }
      if (task == 'export' && pass != repeat.value) {
        status('导出时请再输入一次相同的口令。');
        return;
      }
      busy = true;
      status('正在处理…');
      for (final id in ['export', 'import', 'erase', 'done']) {
        button('backup-$id').disabled = true;
      }
      try {
        if (task == 'erase') {
          if (!web.window.confirm('清除此网页保存的本站登录密码并关闭自动连接？地址和其他网站不受影响。')) {
            status('已取消。');
            return;
          }
          await credential('delete'.toJS, site.toJS, ''.toJS, ''.toJS).toDart;
          options
            ..lastStation = ''
            ..autoConnect = false;
          field('auto-connect').checked = false;
          saveOptions();
          clearSecrets();
          showFavorites();
          status('本站保存的登录密码已清除。');
          return;
        }
        if (task == 'export') {
          final sites = <SiteRow>[];
          for (final origin in favorites()) {
            final row = {'site': origin};
            if (origin == site && include) {
              final value = (await credential(
                'load'.toJS,
                site.toJS,
                ''.toJS,
                ''.toJS,
              ).toDart).toDart;
              if (value.isNotEmpty) {
                final pair = List<String>.from(jsonDecode(value));
                row.addAll({'nick': pair.first, 'password': pair.last});
              }
            }
            sites.add(row);
          }
          const prefix = 'voxtower.chat.';
          final mixes = <String, String>{};
          for (int i = 0; i < storage.length; i++) {
            final k = storage.key(i);
            if (k != null &&
                k.startsWith(prefix) &&
                mixKey.hasMatch(k.substring(prefix.length))) {
              mixes[k.substring(prefix.length)] = storage.getItem(k)!;
            }
          }
          final raw = await encryptProfile(
            pass,
            PortableProfile(
              PortableProfile.preferences(options),
              sites,
              mixes,
            ).encode(),
          );
          final blob = web.Blob(
            [raw.toJS].toJS,
            web.BlobPropertyBag(type: 'application/octet-stream'),
          );
          final url = web.URL.createObjectURL(blob);
          (web.HTMLAnchorElement()
                ..href = url
                ..download =
                    'VoxTower-${DateTime.now().millisecondsSinceEpoch}.vtbackup')
              .click();
          Timer(
            const Duration(seconds: 15),
            () => web.URL.revokeObjectURL(url),
          );
          status('加密备份已生成，请核对浏览器下载并单独保管口令。');
          return;
        }
        final file = field('backup-file').files?.item(0);
        if (file == null || file.size > portableLimit) {
          throw const FormatException();
        }
        final data = PortableProfile.parse(
          await decryptProfile(
            pass,
            (await file.arrayBuffer().toDart).toDart.asUint8List(),
          ),
        );
        final row = data.sites
            .where((s) => s['site'] == site && s.containsKey('password'))
            .firstOrNull;
        final replace = row != null && include;
        if (!web.window.confirm(
          '导入 ${data.sites.length} 个收藏、声音设置和成员音量？自动连接将关闭。${replace ? "将覆盖 $site 的登录密码。" : "不导入密码。"}',
        )) {
          status('已取消。');
          return;
        }
        final merged = CallOptions()..read(options.encode());
        data.applyTo(merged);
        final changes = {
          'voxtower.settings.v1': merged.encode(),
          'voxtower.sites': jsonEncode(
            {...favorites(), for (final s in data.sites) s['site']!}.toList(),
          ),
          for (final e in data.mixes.entries) 'voxtower.chat.${e.key}': e.value,
        };
        final old = {for (final k in changes.keys) k: storage.getItem(k)};
        try {
          changes.forEach((k, v) => storage.setItem(k, v));
          if (replace) {
            await credential(
              'save'.toJS,
              site.toJS,
              (row['nick'] ?? '').toJS,
              row['password']!.toJS,
            ).toDart;
          }
        } catch (_) {
          old.forEach((k, v) {
            if (v == null) {
              storage.removeItem(k);
            } else {
              storage.setItem(k, v);
            }
          });
          rethrow;
        }
        web.window.location.reload();
      } catch (_) {
        status('操作失败。请检查口令、备份格式和浏览器存储权限。');
      } finally {
        busy = false;
        clear();
        field('backup-file').value = '';
        for (final id in ['export', 'import', 'erase', 'done']) {
          button('backup-$id').disabled = false;
        }
      }
    }

    button('safety-open').onclick = ((web.Event _) {
      if (current != null) return;
      clear();
      status('');
      panel.showModal();
    }).toJS;
    panel.oncancel = ((web.Event e) {
      if (busy) e.preventDefault();
    }).toJS;
    panel.onclose = ((web.Event _) => clear()).toJS;
    button('backup-done').onclick = ((web.Event _) => panel.close()).toJS;
    button('backup-erase').onclick = ((web.Event _) => unawaited(
      run('erase'),
    )).toJS;
    button('backup-export').onclick = ((web.Event _) => unawaited(
      run('export'),
    )).toJS;
    button('backup-import').onclick = ((web.Event _) => field(
      'backup-file',
    ).click()).toJS;
    field('backup-file').onchange = ((web.Event _) => unawaited(
      run('import'),
    )).toJS;
    field('trusted-packs').checked =
        storage.getItem('voxtower.signedOnly') == '1';
    field('trusted-packs').onchange = ((web.Event _) => storage.setItem(
      'voxtower.signedOnly',
      field('trusted-packs').checked ? '1' : '0',
    )).toJS;
  }
}

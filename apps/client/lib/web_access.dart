part of 'web_ui.dart';

extension AccessWeb on WebRoom {
  Future<String?> channelPassword(String name) {
    final done = Completer<String?>();
    final panel = dialog('channel-password');
    final input = field('unlock-secret')..value = '';
    el('unlock-title').textContent = '进入 $name';
    panel.returnValue = '';
    panel.onclose = ((web.Event _) {
      done.complete(panel.returnValue == 'ok' ? input.value : null);
      input.value = '';
      panel.onclose = null;
    }).toJS;
    panel.showModal();
    input.focus();
    return done.future;
  }

  Future<void> accessPanel(Station node, {bool personal = false}) async {
    final model = personal
        ? AccessEditor(node, {}, personal: true)
        : await node.editor();
    if (model == null || current?.station != node || !node.online) return;
    final panel = dialog('access-panel');
    final body = el('access-fields');
    final save = button('access-save')..disabled = false;
    el('access-title').textContent = model.title;
    bool active = true;
    void renderFields() {
      message('access-error', null);
      body.textContent = '';
      void select(
        String id,
        String title,
        Map<String, String> choices,
        String value,
        void Function(String) change,
      ) {
        final label = web.HTMLLabelElement()..textContent = title;
        final picker = web.HTMLSelectElement()..id = 'access-$id';
        for (final item in choices.entries) {
          picker.appendChild(
            web.HTMLOptionElement()
              ..value = item.key
              ..textContent = item.value,
          );
        }
        picker.value = value;
        picker.onchange = ((web.Event _) => change(picker.value)).toJS;
        label.appendChild(picker);
        body.appendChild(label);
      }

      final sections = model.sections;
      if (sections.length > 1) {
        final group = web.HTMLDivElement()
          ..id = 'management-sections'
          ..setAttribute('role', 'group')
          ..setAttribute('aria-label', '管理分类');
        for (final section in sections.entries) {
          final activeSection = model.section == section.key;
          final tab = action(
            section.key,
            () {
              if (activeSection) return;
              model.select(section.value.keys.first);
              renderFields();
              el('access-action').focus();
            },
            selected: activeSection,
          )..setAttribute('aria-pressed', '$activeSection');
          group.appendChild(tab);
        }
        body.appendChild(group);
      }
      select('action', '操作', model.visibleOptions, model.action, (v) {
        model.select(v);
        renderFields();
        el('access-action').focus();
      });
      if (model.showTarget) {
        select('target', '管理对象', model.targets, model.target, (v) {
          model.focus(v);
          renderFields();
        });
      }
      void note(String text) =>
          body.appendChild(web.HTMLParagraphElement()..textContent = text);
      if (model.sectionNote.isNotEmpty) note(model.sectionNote);
      if (model.hint.isNotEmpty) note(model.hint);
      if (model.action == 'security') {
        final result = web.HTMLParagraphElement();
        body.appendChild(
          action('从 GitHub 核对正式版', () async {
            result.textContent = '正在查询…';
            try {
              final response = await web.window
                  .fetch(
                    AccessEditor.latestUrl.toJS,
                    web.RequestInit(redirect: 'error', credentials: 'omit'),
                  )
                  .toDart
                  .timeout(const Duration(seconds: 8));
              if (!response.ok) {
                throw const FormatException();
              }
              result.textContent = model.compareVersion(
                (await response.text().toDart).toDart,
              );
            } catch (_) {
              result.textContent = '无法访问 GitHub 正式版信息，请稍后重试。';
            }
          }),
        );
        body.appendChild(result);
      }
      if (model.action == 'audit') {
        if (model.log.isNotEmpty) {
          body.appendChild(
            action(
              '导出日志 JSON',
              () => receiveAttachment(model.auditFile, model.auditBytes, null),
            )..id = 'export-audit',
          );
        }
        for (final row in model.log) {
          note(row);
        }
      }
      for (final f in model.fields) {
        if (f.choices != null) {
          select(f.id, f.label, f.choices!, f.value, (v) => f.value = v);
          continue;
        }
        final label = web.HTMLLabelElement()..textContent = f.label;
        final input = web.HTMLInputElement()..id = 'access-${f.id}';
        if (f.checked != null) {
          label.className = 'toggle';
          input.type = 'checkbox';
          input.checked = f.checked!;
          input.onchange = ((web.Event _) {
            f.checked = input.checked;
          }).toJS;
          label.prepend(input);
        } else {
          input.type = f.sensitive ? 'password' : 'text';
          input.autocomplete = 'off';
          input.value = f.value;
          input.oninput = ((web.Event _) {
            f.value = input.value;
          }).toJS;
          label.appendChild(input);
        }
        body.appendChild(label);
      }
      save.hidden = (!model.editable).toJS;
      save.textContent = switch (model.action) {
        'archive' => '归档',
        'restore' => '恢复',
        'unbind' => '解除绑定',
        'upgrade' => '注册',
        'issue' || 'backup' => '生成',
        'revoke' => '撤销',
        'change' => '修改密码',
        'ban' => '封禁',
        'unban' => '解封',
        'dropGroup' => '删除',
        _ => '保存',
      };
    }

    renderFields();
    Future<void> submit() async {
      try {
        final data = model.submit();
        if (model.usesAccount) {
          save.disabled = true;
          body.setAttribute('inert', '');
          message('access-error', null);
          final answer = await node.account(data);
          if (!active || !panel.open) return;
          body.removeAttribute('inert');
          body.textContent = '';
          el('access-title').textContent = '操作成功';
          body.appendChild(
            web.HTMLParagraphElement()
              ..id = 'account-result'
              ..textContent = answer,
          );
          save.hidden = true.toJS;
          return;
        }
        node.manage(data);
        panel.close();
      } on FormatException catch (e) {
        if (!active) return;
        body.removeAttribute('inert');
        save.disabled = false;
        message('access-error', e.message);
      }
    }

    save.onclick = ((web.Event _) => unawaited(submit())).toJS;
    button('access-close').onclick = ((web.Event _) => panel.close()).toJS;
    panel.onclose = ((web.Event _) {
      active = false;
      body.removeAttribute('inert');
      save.onclick = null;
      button('access-close').onclick = null;
      body.textContent = '';
      panel.onclose = null;
    }).toJS;
    panel.showModal();
  }
}

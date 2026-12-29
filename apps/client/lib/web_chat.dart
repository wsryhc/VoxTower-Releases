part of 'web_ui.dart';

extension ChatControls on WebRoom {
  void showInbox(Session s) {
    final box = s.chat.inbox;
    final panel = dialog('inbox-panel');
    message('inbox-error', null);
    button('inbox-close').onclick = ((web.Event _) => panel.close()).toJS;
    button('inbox-read').onclick = ((web.Event _) => box.readAll()).toJS;
    final check = field('notify-system');
    check.disabled = false;
    check.onchange = ((web.Event _) {
      check.disabled = true;
      unawaited(
        box.enableAlerts(check.checked).then((ok) {
          if (current != s) return;
          check.disabled = false;
          check.checked = box.alerts;
          message(
            'inbox-error',
            ok ? null : '请在支持通知的浏览器中允许通知，并使用 HTTPS 或本机地址。',
          );
        }),
      );
    }).toJS;
    panel.onclose = ((web.Event _) {
      button('inbox-close').onclick = null;
      button('inbox-read').onclick = null;
      check.onchange = null;
      el('alert-list').textContent = '';
      panel.onclose = null;
    }).toJS;
    panel.showModal();
    renderInbox(s);
  }

  void renderInbox(Session s) {
    final c = s.chat;
    final box = c.inbox;
    el('inbox-note').textContent = box.note;
    field('notify-system').checked = box.alerts;
    button('inbox-read').disabled = box.total == 0;
    final list = el('alert-list')..textContent = '';
    for (final key in s.station?.texts ?? ['']) {
      final row = web.HTMLDivElement()..className = 'alert-pref';
      final header = web.HTMLDivElement()..className = 'row';
      header.appendChild(
        web.document.createElement('b')
          ..textContent = s.station == null ? '临时房聊天' : '#  $key',
      );
      if (box.count(key) > 0) {
        header.appendChild(
          action('${c.badge(key)} 条未读  ›', () {
            dialog('inbox-panel').close();
            box.open(key);
          }),
        );
      }
      final modes = web.HTMLDivElement()..className = 'alert-modes';
      for (final mode in AlertMode.values) {
        modes.appendChild(
          action(mode.label, () => box.setMode(key, mode))
            ..setAttribute('aria-pressed', (box.mode(key) == mode).toString()),
        );
      }
      row
        ..appendChild(header)
        ..appendChild(modes);
      list.appendChild(row);
    }
  }

  void bindChat() {
    button('presence').onclick = ((web.Event _) {
      final s = current;
      if (s == null) return;
      dialog('presence-panel').showModal();
      renderPresence(s);
      el('presence-items').scrollTop = 0;
    }).toJS;
    button('chat-tools').onclick = ((web.Event e) {
      final s = current;
      if (s == null) return;
      final c = s.chat;
      final panel = dialog('member-tools');
      el('target-name').textContent = s.station?.text ?? '临时房聊天';
      el('details').textContent = '在当前保留的消息中查找';
      final actions = el('actions')..textContent = '';
      void add(String label, void Function() fn) {
        actions.appendChild(
          action(label, () {
            panel.close();
            fn();
          }),
        );
      }

      add('未读与提醒', () => showInbox(s));
      add('搜索消息', () {
        el('find-bar').hidden = false.toJS;
        field('find-chat').focus();
      });
      if (c.supports) {
        add('查看置顶', () => c.filter('', pinned: true));
      }
      add(c.silent ? '恢复未读提醒' : '静音此频道', c.toggleMute);
      if (c.unread > 0) add('全部已读', () => c.markRead());
      panel.showModal();
    }).toJS;
    field('find-chat').oninput = ((web.Event e) => current?.chat.filter(
      field('find-chat').value,
    )).toJS;
    button('find-close').onclick = ((web.Event e) {
      el('find-bar').hidden = true.toJS;
      field('find-chat').value = '';
      current?.chat.go(null);
    }).toJS;
    button('jump-chat').onclick = ((web.Event e) {
      final c = current?.chat;
      if (c == null) return;
      if (c.unread > 0) {
        c.markRead(locate: true);
      } else {
        c.go(null);
      }
    }).toJS;
    button('cancel-chat').onclick = ((web.Event e) {
      if (current != null) draft.value = current!.chat.cancel(draft.value);
      draft.focus();
    }).toJS;
    button('at-chat').onclick = ((web.Event e) {
      final s = current;
      if (s == null) return;
      final panel = dialog('member-tools');
      el('target-name').textContent = '提及成员';
      el('details').textContent = '';
      final actions = el('actions')..textContent = '';
      for (final member in s.chat.members) {
        actions.appendChild(
          action('@$member', () {
            panel.close();
            draft.value = s.chat.insertMention(draft.value, member);
            draft.focus();
          }),
        );
      }
      panel.showModal();
    }).toJS;
    el('messages').onscroll = ((web.Event e) {
      final log = el('messages');
      current?.chat.browsing =
          log.scrollHeight - log.clientHeight - log.scrollTop > 44;
    }).toJS;
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event e) {
        current?.chat.background = web.document.hidden;
      }).toJS,
    );
  }

  void chatActions(Session s, ChatLine line) {
    final c = s.chat;
    final panel = dialog('member-tools');
    el('target-name').textContent = line.author;
    el('details').textContent = line.snippet;
    final actions = el('actions')..textContent = '';
    for (final label in c.actions(line)) {
      actions.appendChild(
        action(label, () {
          panel.close();
          if (s.ended || !s.history.contains(line) || line.removed) return;
          if (label == '复制') {
            web.window.navigator.clipboard
                .writeText(line.text)
                .toDart
                .catchError((Object _) {
                  message('notice', '请允许剪贴板访问或手动复制。');
                  return null;
                });
            return;
          }
          if (label == '撤回' && !web.window.confirm('撤回这条消息？已经复制或下载的内容无法收回。')) {
            return;
          }
          draft.value = c.choose(line, label, draft.value);
          if (c.composing || label == '@提及') draft.focus();
        }),
      );
    }
    panel.showModal();
  }

  void renderPresence(Session s) {
    final list = s.activity.recent;
    final bar = button('presence');
    bar.hidden = list.isEmpty.toJS;
    final text = list.isEmpty
        ? ''
        : '${list.first.time}   ${list.first.message}';
    final summary = el('presence-summary');
    if (summary.textContent != text) summary.textContent = text;
    if (dialog('presence-panel').open) {
      final items = el('presence-items');
      final body = list.map((e) => '${e.time}    ${e.message}').join('\n');
      if (items.textContent != body) items.textContent = body;
    }
  }

  void renderChat(Session s) {
    renderPresence(s);
    final c = s.chat;
    final channel = c.channel;
    final count = c.inbox.total;
    final title = count == 0 ? 'VoxTower' : '($count) VoxTower';
    if (web.document.title != title) web.document.title = title;
    if (count > 0) {
      button('chat-tools').setAttribute('data-unread', '');
    } else {
      button('chat-tools').removeAttribute('data-unread');
    }
    if (dialog('inbox-panel').open) renderInbox(s);
    c.background = web.document.hidden;
    if (lastChannel != channel) {
      if (lastChannel != null &&
          !wasEditing &&
          (s.station?.texts.contains(lastChannel) ?? false)) {
        c.drafts[lastChannel!] = draft.value;
      }
      draft.value = c.drafts[channel] ?? '';
      lastChannel = channel;
      el('find-bar').hidden = true.toJS;
      field('find-chat').value = '';
    }
    if (c.focus != null ||
        (!c.filtered && field('find-chat').value.isNotEmpty)) {
      field('find-chat').value = '';
      el('find-bar').hidden = true.toJS;
    }
    wasEditing = c.editing != null;
    button('at-chat').disabled = !s.writable || c.members.isEmpty;
    button('chat-tools').title = c.silent ? '聊天工具 · 已静音' : '聊天工具';
    button('chat-tools').classList.toggle('muted', c.silent);
    el('channel-menu').textContent = c.others == 0 ? '☰' : '☰ ${c.others}';
    el('compose-chat').hidden = (!c.composing).toJS;
    el('compose-label').textContent = c.composing
        ? '${c.composeLabel}  ·  ${c.summary}'
        : '';
    button('send').textContent = c.editing != null ? '保存' : '发送';
    final jump = button('jump-chat');
    jump.hidden = (c.unread == 0 && c.focus == null && !c.pins).toJS;
    jump.textContent = c.unread > 0
        ? c.inbox.jumpLabel
        : c.pins
        ? '置顶消息  ·  返回聊天'
        : '回到最新';
    if (displayed == s.messageCount) return;
    displayed = s.messageCount;
    final log = el('messages');
    final locating = c.jump != lastJump;
    lastJump = c.jump;
    final before = log.scrollTop;
    final atEnd = log.scrollHeight - log.clientHeight - before < 44;
    log.textContent = '';
    web.HTMLElement? focus;
    final visible = c.visible;
    if (visible.isEmpty && c.filtered) {
      log.textContent = c.pins ? '暂无置顶消息' : '没有匹配的消息';
    }
    for (final item in visible) {
      final line = web.HTMLParagraphElement()
        ..setAttribute('data-initial', initial(item.author));
      if (c.focus == item.id) {
        focus = line;
        line.classList.add('located');
      } else if (c.highlighted(item)) {
        line.classList.add('mentioned');
      }
      final head = web.HTMLDivElement()..className = 'chat-meta';
      head.appendChild(
        web.document.createElement('b')..textContent = item.author,
      );
      head.appendChild(
        web.document.createElement('small')
          ..textContent = [
            if (item.pinned) s.station == null ? '本机置顶' : '置顶',
            item.stamp,
            if (item.edited) '已编辑',
          ].join('  '),
      );
      if (!item.removed) {
        final more = action('•••', () => chatActions(s, item))
          ..className = 'message-menu'
          ..title = '消息操作'
          ..setAttribute('aria-label', '消息操作');
        head.appendChild(more);
        line.oncontextmenu = ((web.Event e) {
          if (web.window.getSelection()?.isCollapsed == false) return;
          e.preventDefault();
          chatActions(s, item);
        }).toJS;
      }
      line.appendChild(head);
      if (!item.removed && item.reply.isNotEmpty) {
        final parent = c.find(item.reply);
        line.appendChild(
          action('↳  ${parent?.snippet ?? "原消息已不在记录中"}', () => c.go(item.reply))
            ..className = 'quote-chat'
            ..disabled = parent == null,
        );
      }
      if (item.file == null) {
        line.appendChild(
          web.document.createElement('span')
            ..textContent = item.text
            ..className = item.removed ? 'removed-chat' : 'body-chat',
        );
      } else {
        final card = web.HTMLDivElement()..className = 'attachment';
        card.appendChild(
          web.document.createElement('span')..textContent = item.text,
        );
        for (final (label, run) in s.fileActions(item)) {
          card.appendChild(action(label, run ?? () {})..disabled = run == null);
        }
        line.appendChild(card);
      }
      if (c.filtered && item.id.isNotEmpty) {
        line.appendChild(
          action('定位', () => c.go(item.id))..className = 'locate-chat',
        );
      }
      log.appendChild(line);
    }
    if (locating && (c.focus != null || c.filtered)) {
      log.scrollTop = focus == null ? 0 : focus.offsetTop - log.offsetTop - 10;
    } else {
      log.scrollTop = (locating || atEnd) ? log.scrollHeight : before;
    }
  }
}

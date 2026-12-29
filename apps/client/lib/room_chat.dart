part of 'room.dart';

extension _RoomChat on _RoomState {
  void _replaceDraft(String text) {
    draft.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _typing.requestFocus();
  }

  void _syncDraft() {
    final chat = s.chat;
    if (_draftChannel != chat.channel) {
      final key = _draftChannel;
      if (key != null &&
          !_wasEditing &&
          (s.station?.texts.contains(key) ?? false)) {
        chat.drafts[key] = draft.text;
      }
      _draftChannel = chat.channel;
      draft.text = chat.drafts[chat.channel] ?? '';
    }
    _wasEditing = chat.editing != null;
  }

  Future<void> _mention() async {
    final names = s.chat.members, channel = s.chat.channel;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                '提及成员',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            for (final name in names)
              ListTile(
                leading: const Icon(Icons.alternate_email_rounded, color: mint),
                title: Text(name),
                onTap: () => Navigator.pop(ctx, name),
              ),
          ],
        ),
      ),
    );
    if (mounted &&
        chosen != null &&
        s.chat.channel == channel &&
        s.chat.members.contains(chosen)) {
      _replaceDraft(s.chat.insertMention(draft.text, chosen));
    }
  }

  Future<void> _messageMenu(ChatLine m) async {
    final c = s.chat;
    if (m.removed) return;
    const icons = {
      '回复': Icons.reply_rounded,
      '@提及': Icons.alternate_email,
      '复制': Icons.copy_rounded,
      '编辑': Icons.edit_outlined,
      '置顶': Icons.push_pin_outlined,
      '本机置顶': Icons.push_pin_outlined,
      '取消本机置顶': Icons.push_pin,
      '取消置顶': Icons.push_pin,
      '撤回': Icons.undo_rounded,
    };
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                m.snippet,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: soft, fontSize: 13),
              ),
            ),
            for (final label in c.actions(m))
              ListTile(
                leading: Icon(
                  icons[label],
                  color: label == '撤回' ? Colors.redAccent : mint,
                ),
                title: Text(label),
                onTap: () => Navigator.pop(ctx, label),
              ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null || m.removed || !s.history.contains(m)) {
      return;
    }
    if (selected == '复制') {
      await Clipboard.setData(ClipboardData(text: m.text));
      return;
    }
    if (selected == '撤回') {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('撤回这条消息？'),
          content: const Text('已经复制或下载的内容无法收回。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('撤回'),
            ),
          ],
        ),
      );
      if (!mounted || yes != true) return;
    }
    final value = c.choose(m, selected, draft.text);
    if (c.composing || selected == '@提及') _replaceDraft(value);
  }

  Future<void> _openInbox() async {
    final inbox = s.chat.inbox;
    final desktop = defaultTargetPlatform == TargetPlatform.windows;
    String? error;
    bool busy = false;
    final next = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => ValueListenableBuilder(
          valueListenable: settingsUpdates,
          builder: (_, _, _) => AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 20,
            ),
            contentPadding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
            title: const Text('未读与提醒'),
            content: SizedBox(
              width: 490,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      inbox.note,
                      style: const TextStyle(
                        color: soft,
                        fontSize: 13,
                        height: 1.55,
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(desktop ? '后台闪烁任务栏' : '后台系统提醒'),
                      subtitle: Text(
                        inbox.systemNote,
                        style: const TextStyle(fontSize: 12, color: soft),
                      ),
                      value: inbox.alerts,
                      onChanged: busy
                          ? null
                          : (enabled) async {
                              refresh(() {
                                busy = true;
                                error = null;
                              });
                              final ok = await inbox.enableAlerts(enabled);
                              if (ctx.mounted) {
                                refresh(() {
                                  busy = false;
                                  if (!ok) error = '请在系统设置中允许 VoxTower 发送通知。';
                                });
                              }
                            },
                    ),
                    if (error != null)
                      Text(error!, style: const TextStyle(color: Colors.amber)),
                    const Divider(),
                    for (final key in s.station?.texts ?? [''])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    s.station == null ? '临时房聊天' : '#  $key',
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: key == s.chat.channel
                                          ? mint
                                          : null,
                                    ),
                                  ),
                                ),
                                if (inbox.count(key) > 0)
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, key),
                                    child: Text('${s.chat.badge(key)} 条未读  ›'),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                for (final mode in AlertMode.values)
                                  Expanded(
                                    flex: mode == AlertMode.mentions
                                        ? 5
                                        : mode == AlertMode.all
                                        ? 4
                                        : 3,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      child: Semantics(
                                        selected: inbox.mode(key) == mode,
                                        child: TextButton(
                                          onPressed: () =>
                                              inbox.setMode(key, mode),
                                          style: TextButton.styleFrom(
                                            backgroundColor:
                                                inbox.mode(key) == mode
                                                ? mint.withValues(alpha: .19)
                                                : panel,
                                            foregroundColor:
                                                inbox.mode(key) == mode
                                                ? mint
                                                : soft,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 2,
                                            ),
                                            minimumSize: const Size(0, 40),
                                          ),
                                          child: Text(
                                            mode.label,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    const Text(
                      '其他频道支持提及和回复提醒。打开频道时核对保留的未读。静音不影响语音和戳一戳。',
                      style: TextStyle(fontSize: 12, color: soft, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: inbox.total > 0 ? inbox.readAll : null,
                child: const Text('全部已读'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('完成'),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && next != null) inbox.open(next);
  }

  Widget _chatTools() {
    final c = s.chat;
    return PopupMenuButton<String>(
      tooltip: '聊天工具',
      icon: Icon(
        c.silent
            ? Icons.notifications_off_outlined
            : Icons.manage_search_rounded,
      ),
      onSelected: (key) async {
        switch (key) {
          case 'inbox':
            await _openInbox();
          case 'mute':
            c.toggleMute();
          case 'pins':
            c.filter('', pinned: true);
          case 'read':
            c.markRead();
          case 'search':
            final q = await showDialog<String>(
              context: context,
              builder: (ctx) {
                var query = c.query;
                return AlertDialog(
                  title: const Text('搜索消息'),
                  content: TextFormField(
                    initialValue: query,
                    maxLength: 100,
                    autofocus: true,
                    decoration: const InputDecoration(hintText: '当前频道的文字或昵称'),
                    onChanged: (v) => query = v,
                    onFieldSubmitted: (v) => Navigator.pop(ctx, v),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, query),
                      child: const Text('查找'),
                    ),
                  ],
                );
              },
            );
            if (mounted && q != null) c.filter(q.trim());
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'search', child: Text('搜索消息')),
        PopupMenuItem(
          value: 'inbox',
          child: Text(
            c.inbox.total == 0 ? '未读与提醒' : '未读与提醒  ·  ${c.inbox.total}',
          ),
        ),
        if (c.supports) const PopupMenuItem(value: 'pins', child: Text('查看置顶')),
        PopupMenuItem(
          value: 'mute',
          child: Text(c.silent ? '恢复未读提醒' : '静音此频道'),
        ),
        if (c.unread > 0)
          const PopupMenuItem(value: 'read', child: Text('全部已读')),
      ],
    );
  }

  Widget _chatItem(ChatLine m) {
    final c = s.chat;
    final parent = c.find(m.reply);
    final highlighted = c.focus == m.id || c.highlighted(m);
    return GestureDetector(
      onLongPress: () => _messageMenu(m),
      onSecondaryTapUp: (_) => _messageMenu(m),
      child: Container(
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.fromLTRB(8, 8, 4, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: highlighted ? mint.withValues(alpha: .13) : null,
          border: highlighted
              ? Border.all(color: mint.withValues(alpha: .38))
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: c.mine(m)
                  ? const Color(0xff433b71)
                  : const Color(0xff23464a),
              child: Text(
                m.author.characters.firstOrNull ?? '?',
                style: TextStyle(color: c.mine(m) ? mint : live),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          m.author,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: mint,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (m.pinned)
                        const Icon(
                          Icons.push_pin_rounded,
                          color: mint,
                          size: 15,
                        ),
                      const SizedBox(width: 7),
                      Text(
                        '${m.stamp}${m.edited ? " · 已编辑" : ""}',
                        style: const TextStyle(color: soft, fontSize: 11),
                      ),

                      if (!m.removed)
                        IconButton(
                          tooltip: '消息操作',
                          icon: const Icon(
                            Icons.more_horiz_rounded,
                            size: 18,
                            color: soft,
                          ),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          onPressed: () => _messageMenu(m),
                        ),
                    ],
                  ),
                  if (!m.removed && m.reply.isNotEmpty)
                    Material(
                      color: mint.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(7),
                      child: InkWell(
                        onTap: parent == null ? null : () => c.go(parent.id),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 6,
                          ),
                          child: Text(
                            '↳  ${parent?.snippet ?? "原消息已不在记录中"}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, color: mint),
                          ),
                        ),
                      ),
                    ),
                  if (m.removed)
                    const Text(
                      '消息已撤回',
                      style: TextStyle(color: soft, fontSize: 13),
                    )
                  else if (m.file == null)
                    SelectableText(m.text)
                  else
                    Container(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                      decoration: BoxDecoration(
                        color: skin('panel', panel),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: edge),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.insert_drive_file_outlined,
                                size: 17,
                                color: soft,
                              ),
                              const SizedBox(width: 7),
                              Flexible(child: Text(m.text)),
                            ],
                          ),
                          Wrap(
                            children: [
                              for (final (label, action) in s.fileActions(m))
                                TextButton(
                                  onPressed: action,
                                  child: Text(label),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  if (c.filtered && m.id.isNotEmpty)
                    TextButton(
                      onPressed: () => c.go(m.id),
                      child: const Text('定位'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timeline() {
    final c = s.chat;
    final list = c.visible;
    if (list.isEmpty) return Center(child: Text(c.pins ? '暂无置顶消息' : '没有匹配的消息'));
    final pivot = c.focus == null
        ? -1
        : list.indexWhere((m) => m.id == c.focus);
    final key = ValueKey((c.channel, c.jump));
    const center = ValueKey('selected-message');
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth == 0) c.browsing = pivot >= 0 || n.metrics.pixels > 48;
        return false;
      },
      child: pivot < 0
          ? ListView.builder(
              key: key,
              reverse: true,
              padding: const EdgeInsets.all(10),
              itemCount: list.length,
              itemBuilder: (ctx, i) => _chatItem(list[list.length - 1 - i]),
            )
          : CustomScrollView(
              key: key,
              center: center,
              anchor: .12,
              slivers: [
                SliverList.builder(
                  itemCount: pivot,
                  itemBuilder: (_, i) => _chatItem(list[pivot - i - 1]),
                ),
                SliverList.builder(
                  key: center,
                  itemCount: list.length - pivot,
                  itemBuilder: (_, i) => _chatItem(list[pivot + i]),
                ),
              ],
            ),
    );
  }
}

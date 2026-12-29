part of 'station_widgets.dart';

Future<String?> askChannelPassword(BuildContext context, String name) {
  String secret = '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('进入 $name'),
      content: TextField(
        autofocus: true,
        obscureText: true,
        decoration: const InputDecoration(labelText: '频道密码'),
        onChanged: (v) => secret = v,
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, secret),
          child: const Text('进入'),
        ),
      ],
    ),
  );
}

Future<void> showAccessPanel(
  BuildContext context,
  Station node, {
  bool personal = false,
}) async {
  final model = personal
      ? AccessEditor(node, {}, personal: true)
      : await node.editor();
  if (model == null || !context.mounted || !node.online) return;
  String? error, answer;
  bool pending = false;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, refresh) {
        Widget pick(
          String label,
          Map<String, String> choices,
          String current,
          ValueChanged<String> change,
        ) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: VoxPicker<String>(
            initialValue: current,
            decoration: InputDecoration(labelText: label),
            items: [
              for (final item in choices.entries)
                DropdownMenuItem(
                  value: item.key,
                  child: Text(item.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v != null) {
                refresh(() {
                  error = null;
                  change(v);
                });
              }
            },
          ),
        );
        if (answer != null) {
          return AlertDialog(
            title: const Text('操作成功'),
            content: SingleChildScrollView(child: SelectableText(answer!)),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('关闭'),
              ),
            ],
          );
        }
        if (pending) {
          return const AlertDialog(content: LinearProgressIndicator());
        }
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 20,
          ),
          title: Text(model.title),
          content: SizedBox(
            width: 410,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  pick('操作', model.options, model.action, model.select),
                  if (model.showTarget)
                    pick('管理对象', model.targets, model.target, model.focus),
                  if (model.hint.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(model.hint),
                    ),
                  if (model.action == 'audit' && model.log.isNotEmpty)
                    TextButton.icon(
                      icon: const Icon(Icons.download_outlined),
                      label: const Text('导出日志 JSON'),
                      onPressed: () async {
                        try {
                          final path = await FilePicker.platform.saveFile(
                            dialogTitle: '导出操作日志',
                            fileName: model.auditFile,
                            bytes: model.auditBytes,
                          );
                          if (path != null && context.mounted) {
                            refresh(() => answer = '已导出操作日志。');
                          }
                        } catch (_) {
                          if (context.mounted) {
                            refresh(() => error = '导出失败，请选择可写位置。');
                          }
                        }
                      },
                    ),
                  if (model.action == 'audit')
                    for (final entry in model.log)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Text(entry),
                      ),
                  for (final f in model.fields)
                    if (f.choices != null)
                      pick(f.label, f.choices!, f.value, (v) => f.value = v)
                    else if (f.checked != null)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: f.checked,
                        title: Text(f.label),
                        onChanged: (v) => refresh(() => f.checked = v),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TextFormField(
                          key: ObjectKey(f),
                          initialValue: f.value,
                          obscureText: f.sensitive,
                          enableSuggestions: false,
                          autocorrect: false,
                          decoration: InputDecoration(labelText: f.label),
                          onChanged: (v) => f.value = v,
                        ),
                      ),
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
            if (model.editable)
              FilledButton(
                onPressed: () async {
                  try {
                    final data = model.submit();
                    if (model.usesAccount) {
                      refresh(() {
                        pending = true;
                        error = null;
                      });
                      final result = await node.account(data);
                      if (context.mounted) {
                        refresh(() {
                          answer = result;
                          pending = false;
                        });
                      }
                      return;
                    }
                    node.manage(data);
                    Navigator.pop(ctx);
                  } on FormatException catch (e) {
                    if (context.mounted) {
                      refresh(() {
                        error = e.message;
                        pending = false;
                      });
                    }
                  }
                },
                child: Text(switch (model.action) {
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
                }),
              ),
          ],
        );
      },
    ),
  );
}

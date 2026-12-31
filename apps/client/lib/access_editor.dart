part of 'session.dart';

// Stored only inside the existing per-origin protected credential.
abstract final class SavedLogin {
  static const _prefix = '\u0000vt22:';
  static String pack(String server, String secret) =>
      secret.isEmpty ? server : _prefix + jsonEncode([server, secret]);
  static (String, String) unpack(String raw) {
    if (!raw.startsWith(_prefix)) return (raw, '');
    final pair = List<String>.from(jsonDecode(raw.substring(_prefix.length)));
    return (pair.first, pair.last);
  }
}

String memberTag(Map m) {
  if (m['admin'] == true) return '管理员 · ';
  if (m['registered'] != true) return '';
  final group = m['group'] as String? ?? '';
  return group.isEmpty ? '已注册 · ' : '$group · ';
}

class AccessField {
  final String id, label;
  bool get sensitive =>
      const {'current', 'secret', 'repeat', 'adminKey'}.contains(id);
  final Map<String, String>? choices;
  String value;
  bool? checked;
  AccessField(
    this.id,
    this.label, {
    this.value = '',
    this.checked,
    this.choices,
  });
}

// Native and web share the same form, validation and wire messages.
class AccessEditor {
  final Station node;
  final Map<String, dynamic> data;
  final bool personal;
  AccessEditor(this.node, this.data, {this.personal = false}) {
    select(
      personal
          ? options.keys.first
          : node.managementTools
          ? 'overview'
          : 'access',
    );
  }
  Map get system => overview['system'] ?? {};
  List get sessions => system['sessions'] ?? [];
  String get securityStatus {
    final free = system['free'] as int;
    final note = system['maintenance'] as String;
    final events = system['events'] as List? ?? [];
    return [
      '核心 V${system["version"]} · Web ${system["web"] == "" ? "未加载" : "V${system["web"]}"} · ${system["platform"]}',
      '运行 ${Duration(seconds: overview["health"]?["seconds"] ?? 0).inMinutes} 分钟 · ${system["workers"]} 个 Go 协程',
      if (free >= 0)
        '磁盘剩余 ${free >> 20} MiB · 保留 ${system["reserve"] >> 20} MiB${free <= system["reserve"] ? " · 暂停上传" : ""}',
      '站点密码和管理密钥${system["sealed"] == true ? "已加密" : "未加密"} · 动态码${system["otp"] == true ? "已启用" : "未启用"}',
      if (note.isNotEmpty) '维护中 · $note',
      '当前受限网络 ${system["locked"]} 个 · 记录按分钟合并，最多 160 条，保留 14 天',
      if (system["unsaved"] == true) '安全记录写入失败，请检查磁盘和权限。',
      for (final e in events.reversed)
        '${date(e["at"])}　${e["kind"]} ×${e["count"]}',
    ].join('\n');
  }

  static const latestUrl =
      'https://api.github.com/repos/wsryhc/VoxTower-Releases/releases/latest';
  String compareVersion(String json) {
    final tag = jsonDecode(json)['tag_name'];
    if (tag is! String || !RegExp(r'^v[0-9]{1,6}$').hasMatch(tag)) {
      throw const FormatException();
    }
    final version = int.parse(tag.substring(1));
    final webVersion = int.tryParse(system['web'] ?? '');
    return 'GitHub 正式版 V$version · 核心 V${system["version"]} · 网页 ${webVersion == null ? "未知" : "V$webVersion"}\n${system["version"] < version || webVersion != null && webVersion < version ? "有更新，请备份后手动部署。" : "没有更高的正式版。"}';
  }

  static const securityActions = {
    'security': '安全与运行状态',
    'maintenance': '维护模式',
    'signOut': '在线设备与下线',
    'rotateAdmin': '轮换管理员密钥',
  };
  static const actions = {
    'access': '频道分类与访问',
    'group': '创建或编辑身份组',
    'assign': '分配身份组',
    'dropGroup': '删除身份组',
    'ban': '封禁成员',
    'unban': '封禁列表与解封',
    'audit': '操作日志',
  };
  static const management = {
    'overview': '服务器概览',
    'traffic': '常驻语音流量日报',
    'previewRole': '身份组权限预览',
    'unbind': '管理员绑定与解除',
    'archive': '归档频道',
    'restore': '恢复归档频道',
    'content': '聊天与附件保留',
  };
  static const nodeActions = {
    'nodeTraffic': '临时房间统计',
    'community': '允许公益开房',
    'communityLimits': '公益开房限制',
    'hostSecret': '修改私人开房密钥',
    'serverPassword': '修改常驻服务器进入密码',
  };
  static const accountActions = {
    'policy': '游客与注册设置',
    'issue': '签发临时恢复码',
    'revoke': '撤销临时恢复码',
  };
  Map<String, String> get options => personal
      ? node.registered
            ? {
                'change': '修改个人密码',
                'backup': node.hasRecovery ? '重新生成恢复码' : '生成恢复码',
              }
            : node.registrationClosed && !node.admin
            ? {'guest': '当前游客权限'}
            : {'upgrade': '注册当前昵称'}
      : {
          ...actions,
          if (overview['system'] is Map) ...securityActions,
          if (node.accountTools) ...accountActions,
          if (node.managementTools) ...management,
          if (overview['health']?['bandwidth'] is Map) 'bandwidth': '出口带宽保护与告警',
          if (node.managementTools && overview['coordination'] is Map)
            for (final entry in nodeActions.entries)
              if ((!entry.key.startsWith('community') ||
                      overview['coordination']['available'] == true) &&
                  (entry.key != 'hostSecret' ||
                      overview['coordination']['public'] == true))
                entry.key: entry.value,
        };
  // Only list operations advertised by this server. Section changes recreate
  // the form, so secrets and confirmations never carry over to another action.
  static const categories = {
    '常驻服务器设置': [
      'overview',
      'serverPassword',
      'policy',
      'unbind',
      'issue',
      'revoke',
      'content',
      'audit',
    ],
    '安全与维护': ['security', 'signOut', 'maintenance', 'rotateAdmin'],
    '频道与权限': [
      'access',
      'group',
      'assign',
      'dropGroup',
      'previewRole',
      'archive',
      'restore',
      'ban',
      'unban',
    ],
    '临时协调服务': ['nodeTraffic', 'hostSecret', 'community', 'communityLimits'],
    '流量监控与带宽保护': ['bandwidth', 'traffic'],
  };
  Map<String, Map<String, String>> get sections {
    if (personal) return {};
    final allowed = options;
    return {
      for (final group in categories.entries)
        if (group.value.any(allowed.containsKey))
          group.key: {
            for (final id in group.value)
              if (allowed.containsKey(id)) id: allowed[id]!,
          },
    };
  }

  String get section =>
      categories.entries.firstWhere((g) => g.value.contains(action)).key;
  Map<String, String> get visibleOptions =>
      personal ? options : sections[section]!;
  String get sectionNote => switch (action) {
    'nodeTraffic' || 'hostSecret' || 'community' || 'communityLimits' =>
      overview['coordination']?['available'] == true
          ? '同一协调站支持两种开房方式。私人开房用密钥，公益开房用签名凭据。访客只需邀请。'
          : '协调站帮助临时房成员建立直连。语音、聊天和文件由成员直接传输。',
    _ => '',
  };
  bool get showTarget =>
      action == 'previewRole' ||
      editable &&
          !personal &&
          !nodeActions.containsKey(action) &&
          !const {
            'policy',
            'content',
            'bandwidth',
            'rotateAdmin',
            'maintenance',
          }.contains(action);
  bool get usesAccount =>
      personal ||
      action == 'bandwidth' ||
      securityActions.containsKey(action) ||
      accountActions.containsKey(action) ||
      management.containsKey(action) ||
      nodeActions.containsKey(action);
  String get title => personal ? node.accountTitle : '服务器管理';
  static const flags = {
    'moderate': '管理成员 · 移动、禁言、踢出',
    'chat': '管理聊天 · 置顶、撤回',
    'broadcast': '允许在广播频道发言',
    'listenOnly': '语音仅收听',
    'readOnly': '文字只读',
    'noFiles': '禁止上传和下载文件',
    'noPoke': '禁止戳一戳',
  };
  static const events = {
    ...actions,
    ...accountActions,
    ...management,
    ...nodeActions,
    ...securityActions,
    'bind': '绑定管理员',
    'resetBinding': '重置后解除管理员',
    'rotate': '更换密钥后解除管理员',
    'recover': '重置密码',
    'change': '修改密码',
    'upgrade': '游客注册',
    'backup': '生成恢复码',
    'add': '新建频道',
    'remove': '删除频道',
    'layout': '整理频道',
    'createVoice': '新建语音频道',
    'configureVoice': '设置语音频道',
    'kick': '踢出服务器',
    'eject': '踢出频道',
    'quiet': '调整禁言',
    'move': '移动成员',
    'recall': '撤回消息',
    'pin': '置顶消息',
    'unpin': '取消置顶',
  };
  String action = '', target = '', hint = '';
  final targets = <String, String>{};
  final fields = <AccessField>[];
  Map get overview => data['overview'] ?? {};
  List get admins => overview['admins'] ?? [];
  Uint8List get auditBytes => Uint8List.fromList(
    utf8.encode(
      const JsonEncoder.withIndent('  ').convert(data['audit'] ?? []),
    ),
  );
  String get auditFile =>
      'VoxTower-audit-${DateTime.now().millisecondsSinceEpoch}.json';
  String get nodeUsage {
    final info = overview['coordination'] as Map;
    final days = (overview['health']?['days'] ?? []) as List;
    String show(Map day, String key) =>
        (((day[key] ?? 0) as num) / 1024).toStringAsFixed(1);
    final total = info['total'] as Map;
    return [
      '临时房 ${info["rooms"]}/24 · 已入房 ${info["clients"]} 人 · 连接 ${info["connections"]}/128',
      if (info['available'] == true)
        '公益房 ${info["community"]}/${info["cap"]} · ${info["enabled"] == true ? "开放" : "已暂停"} · 网页合计限速 128 KiB/s',
      if (info.containsKey('private'))
        '私人房 ${info["private"]} 间 / ${info["privateClients"]} 人 · 公益房 ${info["community"]} 间 / ${info["communityClients"]} 人 · 私人累计开房 ${info["privateCreated"]} 次',
      '本次启动以来 · 单位 KiB（↓ 收 / ↑ 发）',
      '信令 ↓ ${show(total, "signalIn")} ↑ ${show(total, "signalOut")}',
      'STUN ↓ ${show(total, "stunIn")} ↑ ${show(total, "stunOut")}',
      if (info['available'] == true)
        '网页 ↑ ${show(total, "pages")} · 公益开房 ${total["created"] ?? 0} 次',
      '拒绝或限流 ${total["blocked"] ?? 0} 次 · STUN 限流 ${total["stunBlocked"] ?? 0} 次',
      '统计信令、内置 STUN 和受限速的网页响应正文，不含协议开销。临时房语音、聊天和文件直连。常驻语音请看「流量监控与带宽保护」。',
      '最近 30 个运行日 · UTC · 每分钟保存',
      for (final d in days.reversed)
        if (d['signalIn'] != null ||
            d['pages'] != null ||
            d['stunIn'] != null ||
            d['blocked'] != null)
          '${d["day"]}  信令 ↓${show(d, "signalIn")} ↑${show(d, "signalOut")} · STUN ↓${show(d, "stunIn")} ↑${show(d, "stunOut")} · 网页 ↑${show(d, "pages")} · 公益 ${d["created"] ?? 0} · 拒绝 ${(d["blocked"] ?? 0) + (d["stunBlocked"] ?? 0)}',
    ].join('\n');
  }

  String get usage {
    final h = overview['health'];
    final days = (h?['days'] ?? []) as List;
    String mb(num x) => (x / mib).toStringAsFixed(2);
    num sum(String k) => days.fold<num>(0, (prev, d) => prev + d[k]);
    return [
      '按 UTC 日期统计，保留最近 30 个运行日。每分钟保存一次，仅统计常驻语音 UDP 端口。',
      if (h?['unsaved'] == true) '日报写入失败，请检查服务器数据目录。',
      '以下日期合计   ↓ ${mb(sum("rx"))}   ↑ ${mb(sum("tx"))} MiB',
      for (final d in days.reversed)
        '${d["day"]}   ↓ ${mb(d["rx"])}   ↑ ${mb(d["tx"])} MiB',
      if (days.isEmpty) '暂无统计，请确认核心已更新。',
    ].join('\n');
  }

  String get bandwidth {
    final b = overview['health']?['bandwidth'];
    if (b is! Map) return '';
    String rate(String k) => ((b[k] as num) / 1000000).toStringAsFixed(3);
    return '\n\n出口估算 ${rate("total")} Mbps  ·  启动后峰值 ${rate("peak")} Mbps\n网页 ${rate("page")}  ·  临时房信令与 STUN ${rate("bridge")}  ·  常驻消息和附件 ${rate("socket")} Mbps\n${b["kbps"] == 0 ? "带宽保护关闭" : "出口 ${b["kbps"] / 1000} Mbps · 网页和附件共享 ${rate("budget")} Mbps"}${b["high"] == true ? " · 持续高负载" : ""}\n仅统计本核心处理的流量，不含其他程序、代理缓存和协议开销。';
  }

  String get traffic {
    final h = overview['health'];
    if (h is! Map) return '';
    String mb(num n) => (n / mib).toStringAsFixed(2);
    String rate(num n) => (n / 1000).toStringAsFixed(1);
    final minutes = h['seconds'] ~/ 60;
    return '\n\n服务已运行 ${minutes ~/ 60} 小时 ${minutes % 60} 分钟   ·   信令延迟 ≥250 ms 的成员 ${h["slow"]} 人\n语音端口近 2 秒   ↓ ${rate(h["inBps"])}   ↑ ${rate(h["outBps"])} kbps\n启动至今   收 ${mb(h["rx"])}   发 ${mb(h["tx"])} MiB\n上传预留   ${mb(h["reserved"])} MiB\n以上为常驻语音 UDP。$bandwidth';
  }

  String rolePreview(String id) {
    final guest = id == 'guest';
    final group = id.startsWith('group:') ? id.substring(6) : '';
    if (guest && node.guests == 'members') return '本站已关闭游客登录。';
    final List perms = guest
        ? switch (node.guests) {
            'listen' => ['readOnly', 'listenOnly', 'noFiles', 'noPoke'],
            'limited' => ['noFiles', 'noPoke'],
            _ => [],
          }
        : groups[group] ?? [];
    final out = <String>[
      '以普通成员身份预览，未计算临时禁言、频道人数上限和个人封禁。',
      ...perms.map((p) => flags[p] ?? p.toString()),
      if (perms.contains('noFiles') ||
          perms.contains('readOnly') ||
          node.uploadsOff ||
          (guest && node.membersUpload))
        '不可上传附件',
    ];
    final access = data['access'] ?? {};
    for (final kind in ['text', 'voice']) {
      final v = kind == 'voice';
      final shown = <String>[], hidden = <String>[];
      for (final name in v ? node.voices : node.texts) {
        final g = access['$kind:$name'] ?? {};
        if (g['archived'] == true ||
            (g['private'] == true &&
                (guest ||
                    (g['members'] != true &&
                        !(g['groups'] ?? []).contains(group))))) {
          hidden.add(name);
          continue;
        }
        final listen =
            v &&
            (perms.contains('listenOnly') ||
                (node.rule(name).broadcast && !perms.contains('broadcast')));
        shown.add(
          [
            name,
            if (group.isNotEmpty && (g['managers'] ?? []).contains(group))
              '频道管理',
            if (g['password'] == true) '需密码',
            if (listen) '仅收听',
          ].join(' · '),
        );
      }
      out.add('\n${v ? "语音" : "文字"}频道');
      out.add('可见   ${shown.isEmpty ? "无" : shown.join("、")}');
      if (hidden.isNotEmpty) out.add('隐藏   ${hidden.join("、")}');
    }
    return out.join('\n');
  }

  String get snapshot {
    final limits = overview['limits'] ?? {};
    final mb = ((overview['bytes'] ?? 0) / 1048576).toStringAsFixed(2);
    return '当前在线   ${overview["online"]} / 20    ·    游客 ${overview["guests"]}\n语音在线   ${overview["voice"]}    ·    可发言 ${overview["publish"]}\n注册账号   ${accounts.length}    ·    身份组 ${groups.length}\n绑定管理员   ${admins.isEmpty ? "无" : admins.join("、")}\n生效封禁   ${overview["bans"]}    ·    已归档 ${overview["archived"]}\n保留消息   ${overview["posts"]} 条\n附件占用   $mb / ${limits["quota"]} MiB$traffic\n\n重新打开面板刷新数据。';
  }

  Map get groups => data['groups'] ?? {};
  Map get accounts => data['accounts'] ?? {};
  List get bans => data['bans'] ?? [];
  bool get editable =>
      action != 'traffic' &&
      action != 'previewRole' &&
      action != 'audit' &&
      targets.isNotEmpty;
  static String date(int seconds) => DateTime.fromMillisecondsSinceEpoch(
    seconds * 1000,
  ).toLocal().toString().substring(0, 16);
  Iterable<String> get log sync* {
    for (final e in (data['audit'] as List? ?? []).reversed) {
      yield '${date(e["at"])}  ·  ${e["actor"]}\n${events[e["event"]] ?? e["event"]}  ${e["target"]}';
    }
  }

  final _members = <String, String>{};
  void select(String type) {
    action = type;
    targets.clear();
    switch (action) {
      case 'overview':
      case 'security':
        break;
      case 'signOut':
        for (final s in sessions) {
          if (s['id'] != node.chat.self) {
            targets[s['name']] = '${s["name"]} · ${s["device"]}';
          }
        }
      case 'maintenance':
      case 'rotateAdmin':
        targets[''] = '';
        break;
      case 'previewRole':
        targets['guest'] = '游客';
        targets['member'] = '注册成员 · 无身份组';
        for (final g in groups.keys) {
          targets['group:$g'] = g;
        }
      case 'unbind':
        for (final n in admins) {
          targets[n] = n;
        }
      case 'archive':
      case 'restore':
        for (final kind in ['text', 'voice']) {
          final voice = kind == 'voice';
          for (final name in (voice ? node.voices : node.texts).skip(1)) {
            final key = '$kind:$name';
            if (voice && node.rule(name).temporary) continue;
            if ((action == 'restore') == node.archived.contains(key)) {
              targets[key] = voice ? '语音 · $name' : '# $name';
            }
          }
        }
      case 'access':
        for (final t in node.texts) {
          targets['text:$t'] = '# $t';
        }
        for (final v in node.voices) {
          targets['voice:$v'] = '语音 · $v';
        }
      case 'group':
      case 'dropGroup':
        if (action == 'group') targets[''] = '＋ 新建身份组';
        for (final g in groups.keys) {
          targets[g] = g;
        }
      case 'guest':
        break;
      case 'upgrade':
      case 'change':
      case 'backup':
      case 'serverPassword':
      case 'hostSecret':
      case 'community':
      case 'policy':
      case 'bandwidth':
      case 'content':
        targets[''] = '';
        break;
      case 'issue':
      case 'revoke':
      case 'assign':
        for (final n in accounts.keys) {
          targets[n] = n;
        }
      case 'ban':
        targets[''] = '输入离线昵称或账号';
        _members.clear();
        for (final m in node.members) {
          if (m['admin'] == true) continue;
          final n = m['name'] as String;
          _members[n] = m['member'];
          targets[n] = '$n · 在线';
        }
        for (final n in accounts.keys) {
          if (!node.members.any((m) => m['name'] == n)) targets[n] = '$n · 离线';
        }
      case 'unban':
        for (final b in bans) {
          targets[b['id']] =
              '${b["name"]} · ${b["until"] == 0 ? "永久" : date(b["until"])}';
        }
    }
    focus(targets.isEmpty ? '' : targets.keys.first);
  }

  void focus(String key) {
    target = key;
    hint = '';
    fields.clear();
    if (!editable) {
      hint = switch (action) {
        'audit' => log.isEmpty ? '暂无操作记录' : '最近 200 条 · 本地时间',
        'assign' || 'issue' || 'revoke' => '暂无注册账号',
        'overview' => snapshot,
        'security' => securityStatus,
        'signOut' => '当前仅本机在线。',
        'traffic' => usage,
        'nodeTraffic' => nodeUsage,
        'communityLimits' =>
          '全站最多同时开放 ${overview["coordination"]["cap"]} 间公益房，每个公网 IP 同时最多 2 间，10 分钟内最多创建 6 次。\n每房最多 $temporaryRoomCapacity 人（含房主），最长 8 小时。房主独处 20 分钟后自动关闭。\n这些限制由服务端执行，不能在此修改。',
        'previewRole' => rolePreview(key),
        'unbind' => '暂无已绑定的管理员账号。',
        'archive' => '没有可归档的常驻频道。',
        'restore' => '暂无已归档的频道。',
        'guest' => '当前服务器已关闭自助注册，请联系管理员。',
        'unban' => '暂无封禁记录',
        _ => '暂无身份组',
      };
      return;
    }
    void check(String id, String label, [bool checked = false]) =>
        fields.add(AccessField(id, label, checked: checked));
    switch (action) {
      case 'maintenance':
        final text = system['maintenance'] as String;
        hint = '开启后只允许管理员新登录。在线成员可以继续使用，已验证的在线会话可以切网恢复。临时房不受影响。';
        check('closed', '开启维护模式', text.isNotEmpty);
        fields.add(AccessField('message', '维护提示 · 最多 100 字', value: text));
        check('confirm', '确认更改登录限制');
      case 'signOut':
        final session = sessions.firstWhere((s) => s['name'] == key);
        hint =
            '${session["registered"] == true ? "账号" : "游客"} · ${session["device"]}（客户端报告）\n连接时间 ${date(session["since"])} · ${session["rtt"]} ms\n下线后可重新登录，长期限制请使用封禁。';
        if (session['admin'] == true) {
          fields.add(AccessField('adminKey', '重新输入服务器管理员密钥'));
        }
        check('confirm', '确认断开 $key 的当前会话');
      case 'rotateAdmin':
        hint = '立即废止旧密钥，解除全部管理员绑定并断开所有管理员（包括本机）。请先单独保存新密钥。';
        fields.addAll([
          AccessField('adminKey', '当前管理员密钥'),
          AccessField('secret', '新密钥 · 至少 24 个字符，无空格'),
          AccessField('repeat', '再次输入新密钥'),
        ]);
        check('confirm', '已保存新密钥，确认撤销全部绑定并下线');
      case 'community':
      case 'serverPassword':
      case 'hostSecret':
        fields.add(AccessField('adminKey', '重新输入服务器管理员密钥'));
        if (action == 'community') {
          hint = '关闭后不再接受新的公益开房请求。已开的房间、私人开房和常驻服务器不受影响。';
          check(
            'enabled',
            '允许使用有效的 .voxpass 凭据开房',
            overview['coordination']['enabled'] == true,
          );
        } else {
          final host = action == 'hostSecret';
          hint = host
              ? '20～128 字节，不含空格。保存后原私人开房密钥失效。已开房间和常驻服务器进入密码不变。'
              : '仅影响常驻服务器后续登录，临时开房不受影响。其他设备需更新收藏密码。至少 12 个字符，最多 128 字节。';
          fields.add(AccessField('secret', host ? '新私人开房密钥' : '新服务器进入密码'));
          fields.add(AccessField('repeat', '再次输入'));
        }
        check('confirm', '确认立即生效');
      case 'unbind':
        hint = '当前已绑定 · ${admins.join("、")}\n解除后该账号立即断开，重新登录不再自动获得管理权限。';
        fields.add(AccessField('adminKey', '重新输入服务器管理员密钥'));
        check('confirm', '确认解除 $key 的管理员绑定');
      case 'archive':
      case 'restore':
        hint = action == 'archive'
            ? '频道对普通成员隐藏，语音成员会被移出。保留原权限和消息，附件仍按期过期。管理员只能阅读归档文字。'
            : '恢复后按该频道的访问设置重新开放。';
        check('confirm', '确认${options[action]} · ${targets[key]}');
      case 'bandwidth':
        final kbps = overview['health']['bandwidth']['kbps'] as int;
        hint =
            '优先保障语音，按出口的 80% 减去语音和协调流量，动态控制网页和分块下载。持续 6 秒达到 80% 时提醒在线管理员并写服务日志。不会主动降低通话码率。$bandwidth';
        fields.add(
          AccessField(
            'preset',
            '带宽保护',
            value: kbps == 0
                ? 'off'
                : kbps == 3000
                ? 'three'
                : 'custom',
            choices: const {'off': '关闭', 'three': '3 Mbps 预设', 'custom': '自定义'},
          ),
        );
        fields.add(
          AccessField(
            'mbps',
            '自定义出口 Mbps（仅自定义时生效）',
            value: kbps == 0 ? '3' : '${kbps / 1000}',
          ),
        );
        break;
      case 'content':
        final limits = overview['limits'] ?? {};
        void option(String id, String label, Map<String, String> values) {
          fields.add(
            AccessField(
              id,
              label,
              choices: values,
              value: limits[id].toString(),
            ),
          );
        }
        option('lines', '每个文字频道的消息数', const {
          '25': '25 条',
          '50': '50 条',
          '100': '100 条',
          '200': '200 条',
        });
        option('minutes', '新附件最长保留', const {
          '15': '15 分钟',
          '60': '1 小时',
          '360': '6 小时',
          '1440': '24 小时',
        });
        option('quota', '全站附件总配额', const {
          '25': '25 MiB',
          '100': '100 MiB',
          '250': '250 MiB',
        });
        if (node.partTools) {
          option('fileMiB', '单个新附件上限', const {
            '2': '2 MiB',
            '5': '5 MiB',
            '10': '10 MiB',
          });
          check(
            'membersUpload',
            '仅注册账号和管理员可上传',
            limits['membersUpload'] == true,
          );
        }
        check('uploadsOff', '暂停新上传，已有附件仍可下载', limits['uploadsOff'] == true);
        hint = '调低消息条数立即清除超出的历史和对应附件，包含置顶和归档记录。调低配额仅限制新上传。保存后会停止未完成的上传。';
        check('confirm', '确认应用到所有频道');
      case 'policy':
        fields.add(
          AccessField(
            'guests',
            '游客权限',
            value: data['guests'] ?? '',
            choices: const {
              '': '允许正常聊天',
              'limited': '可聊天，禁文件和戳一戳',
              'listen': '只读和收听',
              'members': '仅注册账号可加入',
            },
          ),
        );
        check('closed', '关闭自助注册', data['closed'] == true);
        hint = '切换为仅账号时会立即断开在线游客。管理员密钥仍可进入。关闭注册可防止游客自行注册以解除限制。';
      case 'issue':
      case 'revoke':
        hint = '临时码 15 分钟有效。请先核实本人身份，切勿公开分享。撤销仅影响管理员签发的临时码。';
        check('confirm', '确认${options[action]} · $target');
      case 'backup':
        hint = '仅显示一次，请单独保存。重新生成会作废所有旧码。';
        fields.add(AccessField('current', '当前个人密码'));
      case 'change':
      case 'upgrade':
        if (action == 'change') {
          hint = node.hasRecovery
              ? '改密后旧恢复码失效，已记住的本机密码会同步更新。'
              : '请在上方选择「生成恢复码」并妥善保存。改密后需重新生成。';
          fields.add(AccessField('current', '当前个人密码'));
        } else {
          if (node.admin && node.managementTools) {
            check('bindAdmin', '将管理员权限绑定到这个注册账号', true);
          }
          hint = '注册后保留当前昵称，可以加入账号专属频道和身份组。不会退出语音。若已勾选记住密码，本机收藏会一并更新。';
        }
        fields.add(AccessField('secret', '新个人密码 · 至少 8 个字符'));
        fields.add(AccessField('repeat', '再次输入个人密码'));
      case 'access':
        final g = data['access']?[key] ?? {};
        fields.add(
          AccessField('category', '分类名称 · 留空不分类', value: g['category'] ?? ''),
        );
        if (key == 'text:${node.texts.first}') {
          hint = '默认文字频道始终公开。';
          break;
        }
        hint = '管理委派不会授予进入权，也不能跳过密码。语音管理员可临时禁言、踢出本频道，文字管理员可置顶、撤回本频道消息。';
        check('private', '私密频道', g['private'] == true);
        if (node.accountTools) {
          check('members', '允许全部注册账号 · 不限身份组', g['members'] == true);
        }
        for (final name in groups.keys) {
          check(
            'allow-$name',
            '允许 · $name',
            (g['groups'] ?? []).contains(name),
          );
          if (node.channelTools) {
            check(
              'manage-$name',
              '委派频道管理 · $name',
              (g['managers'] ?? []).contains(name),
            );
          }
        }
        fields.add(
          AccessField(
            'secret',
            g['password'] == true ? '新密码 · 留空保留原密码' : '频道密码 · 可选，至少 6 个字符',
          ),
        );
        if (g['password'] == true) check('reset', '取消现有密码');
      case 'group':
        if (key.isEmpty) fields.add(AccessField('name', '身份组名称 · 最多 24 个字符'));
        for (final f in flags.entries) {
          check(f.key, f.value, (groups[key] ?? []).contains(f.key));
        }
      case 'dropGroup':
        hint = '删除前请先移除成员和私密频道对该组的关联。';
        check('confirm', '确认删除 $key');
      case 'assign':
        fields.add(
          AccessField(
            'group',
            '身份组',
            value: accounts[key] ?? '',
            choices: {'': '普通成员', for (final g in groups.keys) g: g},
          ),
        );
      case 'ban':
        if (key.isEmpty) fields.add(AccessField('to', '账号或昵称'));
        fields.add(
          AccessField(
            'hours',
            '封禁时长',
            value: '24',
            choices: const {
              '1': '1 小时',
              '24': '1 天',
              '168': '7 天',
              '720': '30 天',
              '0': '永久',
            },
          ),
        );
        fields.add(AccessField('reason', '理由 · 可选'));
        if (_members.containsKey(key)) check('blockIP', '同时封禁 IP，会影响同一网络其他人');
        hint = '默认按账号或昵称封禁。游客更换昵称仍可能加入。';
        check('confirm', '确认封禁并断开连接');
      case 'unban':
        final b = bans.firstWhere((b) => b['id'] == key);
        hint =
            'IP · ${b["ip"] ?? "未封禁"}\n理由 · ${b["reason"] == "" ? "未填写" : b["reason"]}';
        check('confirm', '确认解除这条封禁');
    }
    if (system.isNotEmpty &&
        const {'policy', 'assign', 'access', 'group'}.contains(action)) {
      check('confirm', '确认更改${options[action]}');
    }
  }

  Map<String, dynamic> submit() {
    if (!editable) throw const FormatException('请先选择管理对象。');
    final f = {for (final field in fields) field.id: field};
    String value(String key) => f[key]?.value.trim() ?? '';
    bool on(String key) => f[key]?.checked == true;
    if (f.containsKey('confirm') && !on('confirm')) {
      throw const FormatException('请先勾选确认。');
    }
    if (action == 'bandwidth') {
      final n = double.tryParse(value('mbps'));
      final preset = value('preset');
      if (preset == 'custom' &&
          (n == null || !n.isFinite || n < 0.5 || n > 1000)) {
        throw const FormatException('请输入 0.5～1000 Mbps。');
      }
      return {
        'type': 'account',
        'mode': action,
        'bandwidthKbps': preset == 'off'
            ? 0
            : preset == 'three'
            ? 3000
            : (n! * 1000).round(),
      };
    }
    if (usesAccount) {
      if (f.containsKey('adminKey') && value('adminKey').isEmpty) {
        throw const FormatException('请输入服务器管理员密钥。');
      }
      final secret = f['secret']?.value ?? '';
      if (action == 'rotateAdmin' &&
          (secret.runes.length < 24 ||
              utf8.encode(secret).length > 128 ||
              RegExp(r'\s').hasMatch(secret))) {
        throw const FormatException('新密钥至少 24 个字符、最多 128 字节且不能有空格。');
      }
      if (action == 'hostSecret' &&
          (secret.length < 20 ||
              RegExp(r'\s').hasMatch(secret) ||
              utf8.encode(secret).length > 128)) {
        throw const FormatException('私人密钥至少 20 个字符，最多 128 字节，不能有空格。');
      }
      if (action == 'serverPassword' &&
          (secret.runes.length < 12 ||
              utf8.encode(secret).length > 128 ||
              secret.trim() != secret)) {
        throw const FormatException('服务器进入密码至少 12 个字符，最多 128 字节，首尾不能留空。');
      }
      if (f.containsKey('current') && value('current').isEmpty) {
        throw const FormatException('请输入当前个人密码。');
      }
      if (f.containsKey('secret') &&
          (secret.runes.length < 8 || secret != f['repeat']?.value)) {
        throw const FormatException('新密码至少 8 个字符，且两次输入必须相同。');
      }
      return {
        'type': 'account',
        'mode': action,
        if (target.isNotEmpty) 'to': target,
        if (action == 'maintenance') ...{
          'closed': on('closed'),
          'text': value('message'),
        },
        if (action == 'signOut')
          'member': sessions.firstWhere((s) => s['name'] == target)['id'],
        if (f.containsKey('current')) 'current': f['current']!.value,
        if (secret.isNotEmpty) 'secret': secret,
        if (action == 'upgrade' && on('bindAdmin')) 'bindAdmin': true,
        if (f.containsKey('adminKey')) 'adminKey': value('adminKey'),
        if (action == 'community') 'closed': !on('enabled'),
        if (action == 'content')
          'limits': {
            for (final key in ['lines', 'minutes', 'quota'])
              key: int.parse(value(key)),
            if (node.partTools) ...{
              'fileMiB': int.parse(value('fileMiB')),
              'membersUpload': on('membersUpload'),
            },
            'uploadsOff': on('uploadsOff'),
          },
        if (action == 'policy') ...{
          'guests': value('guests'),
          'closed': on('closed'),
        },
      };
    }
    final msg = <String, dynamic>{'type': action};
    switch (action) {
      case 'access':
        final secret = f['secret']?.value ?? '';
        if (secret.isNotEmpty && (on('reset') || secret.runes.length < 6)) {
          throw const FormatException('密码需至少 6 个字符，不能同时取消密码。');
        }
        msg.addAll({
          'kind': target.split(':').first,
          'channel': target.substring(target.indexOf(':') + 1),
          'category': value('category'),
          'private': on('private'),
          if (node.accountTools) 'members': on('private') && on('members'),
          if (node.channelTools)
            'managers': [
              for (final g in groups.keys)
                if (on('manage-$g')) g,
            ],
          'allowed': [
            if (on('private'))
              for (final g in groups.keys)
                if (on('allow-$g')) g,
          ],
          'reset': on('reset'),
          if (secret.isNotEmpty) 'secret': secret,
        });
      case 'group':
        final name = target.isEmpty ? value('name') : target;
        if (name.isEmpty || target.isEmpty && groups.containsKey(name)) {
          throw const FormatException('请填写未被使用的名称。');
        }
        if (on('broadcast') && on('listenOnly')) {
          throw const FormatException('广播发言和仅收听不能同时选择。');
        }
        msg.addAll({'name': name, 'permit': flags.keys.where(on).toList()});
      case 'dropGroup':
        msg['name'] = target;
      case 'assign':
        msg.addAll({'to': target, 'group': value('group')});
      case 'ban':
        final to = target.isEmpty ? value('to') : target;
        if (to.isEmpty) throw const FormatException('请输入封禁对象。');
        msg.addAll({
          'to': to,
          'member': ?_members[target],
          'hours': int.parse(value('hours')),
          'reason': value('reason'),
          'blockIP': on('blockIP'),
        });
      case 'unban':
        msg['id'] = target;
    }
    return msg;
  }
}

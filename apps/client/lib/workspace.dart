import 'packs.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'main.dart' show mint, live, soft, panel, edge, Brand;
import 'station_widgets.dart';

class Beacon extends CustomPainter {
  const Beacon();

  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 440, size.height / 208);
    const center = Offset(220, 105);
    final haze = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0x666756cf), Color(0x006756cf)],
      ).createShader(Rect.fromCircle(center: center, radius: 180));
    c.drawOval(Rect.fromCenter(center: center, width: 360, height: 204), haze);
    final moon = Rect.fromCircle(center: center, radius: 78);
    c.drawOval(
      moon,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xffe3dfff), Color(0xffae9aff), Color(0xff6555c9)],
        ).createShader(moon),
    );
    final p = Paint();
    final stars = math.Random(15);
    for (var i = 0; i < 86; i++) {
      final at = Offset(
        40 + stars.nextDouble() * 360,
        12 + stars.nextDouble() * 130,
      );
      if ((at - center).distance < 83) continue;
      final r = stars.nextDouble() * 1.2 + .35;
      p.color = const Color(0xffd5cdff).withValues(alpha: r / 1.8);
      c.drawCircle(at, r, p);
      if (i % 7 == 0) {
        c.drawOval(Rect.fromCenter(center: at, width: 1, height: 10), p);
        c.drawOval(Rect.fromCenter(center: at, width: 7, height: 1), p);
      }
    }
    void shape(int color, List<(double, double)> points) {
      final path = Path()
        ..addPolygon([for (final (x, y) in points) Offset(x, y)], true);
      c.drawPath(path, p..color = Color(color));
    }

    shape(0xff6861b2, [
      (50, 155),
      (115, 123),
      (138, 129),
      (177, 97),
      (229, 139),
      (276, 106),
      (322, 127),
      (353, 122),
      (400, 161),
    ]);
    shape(0xff9990e2, [
      (142, 126),
      (177, 97),
      (162, 121),
      (169, 120),
      (156, 131),
    ]);
    shape(0xff494682, [
      (20, 164),
      (101, 139),
      (150, 151),
      (172, 136),
      (244, 123),
      (289, 141),
      (346, 115),
      (370, 139),
      (421, 164),
    ]);
    shape(0xff363362, [
      (0, 168),
      (75, 151),
      (102, 156),
      (154, 132),
      (200, 141),
      (258, 137),
      (285, 153),
      (316, 150),
      (361, 138),
      (440, 168),
      (351, 176),
      (309, 189),
      (220, 198),
      (126, 187),
      (68, 174),
    ]);
    for (final x in <double>[
      64,
      75,
      81,
      98,
      133,
      141,
      149,
      154,
      163,
      289,
      296,
      308,
      329,
      345,
      353,
      365,
      371,
      381,
    ]) {
      final h = 11 + stars.nextDouble() * 19;
      final y = x > 120 && x < 180 ? 143.0 : 156.0;
      shape(0xff363362, [(x - 5, y), (x, y - h), (x + 5, y)]);
    }
    final beam = Paint()
      ..color = const Color(0xff302c5a)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 5;
    c.drawPath(
      Path()
        ..moveTo(200, 153)
        ..lineTo(220, 69)
        ..lineTo(240, 153),
      beam,
    );
    beam.strokeWidth = 3;
    for (final y in <double>[91, 109, 127]) {
      final dx = (y - 69) / 4.2;
      for (final side in [-1, 1]) {
        c.drawLine(
          Offset(220 + dx * side, y),
          Offset(220 - (dx + 4) * side, y + 18),
          beam,
        );
      }
    }
    c.drawLine(const Offset(209, 96), const Offset(231, 96), beam);
    const signal = Offset(220, 61);
    c.drawCircle(signal, 9, p..color = const Color(0xff5749bb));
    c.drawCircle(signal, 4, p..color = Colors.white);
    beam
      ..strokeWidth = 4
      ..color = const Color(0xff5749bb);
    for (final radius in <double>[19, 31]) {
      for (final side in [-1, 1]) {
        c.drawArc(
          Rect.fromCircle(center: signal, radius: radius),
          (side < 0 ? math.pi : 0) - .73,
          1.46,
          false,
          beam,
        );
      }
    }
    shape(0xff282748, [
      (53, 164),
      (115, 158),
      (175, 162),
      (216, 146),
      (268, 156),
      (328, 153),
      (388, 165),
      (249, 180),
      (156, 177),
    ]);
    for (final (x, y, w) in <(double, double, double)>[
      (142, 171, 50),
      (280, 173, 60),
      (214, 177, 72),
      (240, 183, 58),
      (209, 189, 27),
    ]) {
      c.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: w, height: 2),
        p..color = const Color(0xff8375d5),
      );
    }
    c.restore();
  }

  @override
  bool shouldRepaint(Beacon old) => false;
}

class _JoinTile extends StatelessWidget {
  const _JoinTile(this.icon, this.label, this.detail, this.accent, this.open);
  final String icon;
  final String label, detail;
  final Color accent;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 208,
    child: Material(
      color: look.wallpaper
          ? skin('panel', panel).withValues(alpha: .82)
          : accent.withValues(alpha: .075),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: accent.withValues(alpha: .32)),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        hoverColor: accent.withValues(alpha: .12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: PackIcon(
                  icon,
                  color: accent,
                  size: 22,
                  fallbackIcon: icon == 'createRoom' ? Icons.add_rounded : null,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      style: const TextStyle(fontSize: 12, color: soft),
                    ),
                  ],
                ),
              ),
              PackIcon('next', size: 18, color: accent),
            ],
          ),
        ),
      ),
    ),
  );
}

class ChatHome extends StatelessWidget {
  const ChatHome({
    super.key,
    required this.book,
    required this.open,
    required this.select,
    required this.host,
    required this.nickname,
    this.updates,
    required this.remove,
  });
  final Bookmarks book;
  final void Function(bool permanent, bool create) open;
  final void Function(String site, bool quick) select;
  final void Function(String site) remove;
  final bool host;
  final String nickname;
  final VoidCallback? updates;
  Widget _side(BuildContext context, bool drawer) {
    void close() {
      if (drawer) Navigator.pop(context);
    }

    return ColoredBox(
      color: drawer ? skin('panel', panel) : look.pane('sidebar', panel),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 12, 18),
            child: Brand(),
          ),
          const Divider(height: 1),
          const SizedBox(height: 10),
          ListTile(
            leading: PackIcon('addServer'),
            title: Text(tr('添加服务器')),
            onTap: () {
              close();
              open(true, false);
            },
          ),
          ListTile(
            leading: PackIcon('joinRoom'),
            title: Text(tr('加入临时房')),
            onTap: () {
              close();
              open(false, false);
            },
          ),
          if (host)
            ListTile(
              leading: PackIcon('createRoom'),
              title: Text(tr('创建房间')),
              onTap: () {
                close();
                open(false, true);
              },
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 22, 18, 12),
            child: Text(
              '服务器收藏',
              style: TextStyle(
                color: soft,
                fontWeight: FontWeight.bold,
                fontSize: 13,
                letterSpacing: 1.5,
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: book,
              builder: (_, _) => ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  if (book.error != null)
                    Text(
                      book.error!,
                      style: const TextStyle(color: Colors.amber),
                    ),
                  if (book.items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: Text(
                        '收藏的服务器会显示在这里',
                        style: TextStyle(color: soft, fontSize: 13),
                      ),
                    ),
                  for (final row in book.items.entries)
                    ListTile(
                      contentPadding: const EdgeInsets.only(left: 6),
                      leading: PackIcon('favorite', color: mint, size: 20),
                      title: Text(
                        Uri.parse(row.key).authority,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        row.value.containsKey('secret')
                            ? '${row.value["nick"]} · 快速连接'
                            : '填写密码',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        close();
                        select(row.key, true);
                      },
                      trailing: PopupMenuButton<String>(
                        icon: PackIcon('more', fallbackIcon: Icons.more_vert),
                        onSelected: (v) {
                          close();
                          if (v == 'edit') {
                            select(row.key, false);
                          } else {
                            remove(row.key);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('编辑连接')),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('删除收藏和密码'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const CircleAvatar(
              backgroundColor: edge,
              child: PackIcon('profile', color: soft),
            ),
            title: Text(
              nickname.isEmpty ? '本机用户' : nickname,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: const Text('未连接  ·  V39', style: TextStyle(color: soft)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: packs, builder: (_, _) => content(context));
  Widget content(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 780;
    return Scaffold(
      drawer: wide
          ? null
          : Drawer(
              child: SafeArea(
                child: Builder(builder: (ctx) => _side(ctx, true)),
              ),
            ),
      body: BackdropBody(
        child: SafeArea(
          child: Row(
            children: [
              if (wide) SizedBox(width: 252, child: _side(context, false)),
              if (wide) const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    SizedBox(
                      height: 68,
                      child: Row(
                        children: [
                          if (!wide)
                            Builder(
                              builder: (ctx) => IconButton(
                                icon: PackIcon('menu'),
                                tooltip: '服务器与收藏',
                                onPressed: () => Scaffold.of(ctx).openDrawer(),
                              ),
                            )
                          else
                            const SizedBox(width: 24),
                          PackIcon('chat', color: soft, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              wide ? tr('聊天') : 'VoxTower',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: PackIcon('appearance'),
                            tooltip: '外观与背景',
                            onPressed: () => editLook(context),
                          ),
                          if (updates != null)
                            IconButton(
                              icon: PackIcon('settings'),
                              tooltip: '启动设置与检查更新',
                              onPressed: updates,
                            ),
                          IconButton(
                            icon: PackIcon('plugins'),
                            tooltip: tr('插件'),
                            onPressed: () => managePacks(context),
                          ),
                          if (wide)
                            const Icon(
                              Icons.circle_outlined,
                              size: 12,
                              color: soft,
                            ),
                          if (wide) const SizedBox(width: 8),
                          if (wide)
                            Text(
                              tr('未连接'),
                              style: const TextStyle(color: soft),
                            ),
                          SizedBox(width: wide ? 20 : 4),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: Align(
                        alignment: look.wallpaper
                            ? const Alignment(0, .41)
                            : Alignment.center,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!look.wallpaper)
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth:
                                        MediaQuery.sizeOf(context).height < 690
                                        ? 268
                                        : 430,
                                  ),
                                  child: const AspectRatio(
                                    aspectRatio: 440 / 208,
                                    child: CustomPaint(painter: Beacon()),
                                  ),
                                ),
                              const SizedBox(height: 14),
                              const Text(
                                '还没有连接服务器',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '选择收藏的服务器，或用邀请链接加入临时房。',
                                style: TextStyle(
                                  color: look.wallpaper
                                      ? skin('text', Colors.white)
                                      : soft,
                                  height: 1.6,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 26),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  _JoinTile(
                                    'addServer',
                                    '常驻服务器',
                                    '用地址和密码连接',
                                    Theme.of(context).colorScheme.primary,
                                    () => open(true, false),
                                  ),
                                  _JoinTile(
                                    'joinRoom',
                                    '加入临时房',
                                    '粘贴邀请链接',
                                    live,
                                    () => open(false, false),
                                  ),
                                  if (host)
                                    _JoinTile(
                                      'createRoom',
                                      '临时开房',
                                      '创建并邀请好友',
                                      const Color(0xffedabd4),
                                      () => open(false, true),
                                    ),
                                ],
                              ),
                              if (!wide)
                                Builder(
                                  builder: (ctx) => TextButton.icon(
                                    icon: PackIcon(
                                      'favorite',
                                      fallbackIcon: Icons.star_outline,
                                    ),
                                    label: const Text('服务器收藏'),
                                    onPressed: () =>
                                        Scaffold.of(ctx).openDrawer(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: skin('panel', panel),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Row(
                        children: [
                          PackIcon('attach', color: soft),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '连接后即可发送消息',
                              style: TextStyle(color: soft),
                            ),
                          ),
                          PackIcon('send', color: soft),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

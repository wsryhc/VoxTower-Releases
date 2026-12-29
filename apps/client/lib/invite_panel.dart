import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';
import 'invitation.dart';
import 'session.dart';

class InvitePanel extends StatefulWidget {
  const InvitePanel(this.session, {super.key});
  final Session session;
  @override
  State<InvitePanel> createState() => _InvitePanelState();
}

class _InvitePanelState extends State<InvitePanel> {
  bool expanded = false;
  late final Timer clock;
  Session get s => widget.session;
  @override
  void initState() {
    super.initState();
    clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted &&
          !s.recovering &&
          s.invitation != null &&
          TickerMode.of(context)) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    clock.cancel();
    super.dispose();
  }

  Future<void> copy({bool local = false}) async {
    final text = local ? s.localInvitation : s.invitation;
    if (!s.canInvite || text == null) return;
    var status = local ? '已复制本机网页邀请，仅限这台电脑使用。' : '已复制邀请链接，请在倒计时结束前使用。';
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      status = '无法复制，请允许剪贴板访问。';
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(status)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final seconds = s.inviteSeconds;
    final valid = s.canInvite;
    final local = Invitation.localOnly((s.lanSite ?? s.site).host);
    final color = Theme.of(context).colorScheme.primary;
    final time =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Text(
          s.recovering
              ? '正在恢复房间…'
              : valid
              ? '邀请剩余  $time'
              : '邀请已过期，请更新',
          style: TextStyle(
            color: valid ? color : Colors.amber,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: valid ? copy : null,
          icon: const Icon(Icons.link),
          label: Text(s.lanSite != null ? '复制手机 / 电脑邀请' : '复制邀请链接'),
        ),
        if (local)
          const Text('当前地址仅限本机使用。手机加入需选择局域网或公网开房。')
        else ...[
          OutlinedButton.icon(
            onPressed: valid
                ? () => setState(() => expanded = !expanded)
                : null,
            icon: const Icon(Icons.qr_code_rounded),
            label: Text(expanded ? '收起二维码' : '扫码邀请'),
          ),
          if (valid && expanded) ...[
            RepaintBoundary(
              child: InviteCode(s.invitation!, key: ObjectKey(s.invitation)),
            ),
            const SizedBox(height: 8),
            Text(
              s.lanSite != null
                  ? '同一局域网内，请用 Android 客户端扫码。'
                  : 'Android 客户端可扫码加入，也可用手机相机打开网页。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
        if (s.localInvitation != null)
          TextButton(
            onPressed: valid ? () => copy(local: true) : null,
            child: const Text('复制本机网页邀请'),
          ),
        TextButton(
          onPressed: s.recovering ? null : s.renew,
          child: const Text('更新邀请并作废旧链接'),
        ),
      ],
    );
  }
}

class InviteCode extends StatefulWidget {
  const InviteCode(this.value, {super.key});
  final String value;
  @override
  State<InviteCode> createState() => _InviteCodeState();
}

class _InviteCodeState extends State<InviteCode> {
  late final QrImage image = QrImage(
    QrCode.fromData(
      data: widget.value,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    ),
  );
  @override
  Widget build(BuildContext context) => Semantics(
    label: '临时房邀请二维码',
    image: true,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 256),
        child: AspectRatio(
          aspectRatio: 1,
          child: CustomPaint(painter: _CodePainter(image)),
        ),
      ),
    ),
  );
}

class _CodePainter extends CustomPainter {
  const _CodePainter(this.image);
  final QrImage image;
  @override
  void paint(Canvas c, Size size) {
    final n = image.moduleCount;
    final unit = size.shortestSide / (n + 8);
    final p = Paint()
      ..isAntiAlias = false
      ..color = Colors.white;
    c.drawRect(Offset.zero & size, p);
    p.color = const Color(0xff101020);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (image.isDark(y, x)) {
          c.drawRect(
            Rect.fromLTRB(
              (x + 4) * unit,
              (y + 4) * unit,
              (x + 5) * unit,
              (y + 5) * unit,
            ),
            p,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_CodePainter old) => old.image != image;
}

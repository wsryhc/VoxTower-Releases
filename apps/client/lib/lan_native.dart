import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:web_socket_channel/io.dart';
import 'invitation.dart';

IOWebSocketChannel pinnedChannel(Uri site, String pin) {
  if (site.scheme != 'https' ||
      site.port != 8788 ||
      !Invitation.privateIPv4(site.host)) {
    throw const FormatException('无效的局域网邀请。');
  }
  // This private client has no public roots and accepts only the exact
  // ephemeral certificate carried in the invite. Ordinary HTTPS is unchanged.
  final client = HttpClient(context: SecurityContext(withTrustedRoots: false))
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 7)
    ..badCertificateCallback = (cert, host, port) {
      final now = DateTime.now();
      return host == site.host &&
          port == site.port &&
          !now.isBefore(cert.startValidity) &&
          now.isBefore(cert.endValidity) &&
          base64Url
                  .encode(sha256.convert(cert.der).bytes)
                  .replaceAll('=', '') ==
              pin;
    };
  return IOWebSocketChannel.connect(
    signalUri(site),
    customClient: client,
    connectTimeout: const Duration(seconds: 9),
  );
}

Future<Map<String, String>> lanInterfaces() async {
  final result = <String, String>{};
  final virtual = RegExp(
    r'vmware|virtual|vbox|vethernet|wsl|docker|tun\d*\b|clash|tailscale|wireguard',
    caseSensitive: false,
  );
  final wifi = RegExp(r'wi-fi|wlan|wireless|无线', caseSensitive: false);
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  int rank(NetworkInterface card) => virtual.hasMatch(card.name)
      ? 2
      : wifi.hasMatch(card.name)
      ? 0
      : 1;
  interfaces.sort((a, b) => rank(a).compareTo(rank(b)));
  for (final card in interfaces) {
    for (final ip in card.addresses) {
      if (Invitation.privateIPv4(ip.address)) {
        result[ip.address] = '${card.name} · ${ip.address}';
      }
    }
  }
  return result;
}

class LanHost {
  final Process _child;
  final Uri site;
  final String pin;
  LanHost._(this._child, this.site, this.pin);
  static Future<LanHost> start(
    String address, {
    String? core,
    String? web,
  }) async {
    if (!Invitation.privateIPv4(address)) {
      throw const FormatException('请先选择局域网网卡。');
    }
    final dir = File(Platform.resolvedExecutable).parent;
    final binary =
        core ?? File.fromUri(dir.uri.resolve('voxtower-core.exe')).path;
    final assets = web ?? Directory.fromUri(dir.parent.uri.resolve('web')).path;
    if (!File(binary).existsSync()) {
      throw const FormatException('缺少局域网服务。请解压完整体验包后启动。');
    }
    final child = await Process.start(binary, [
      '-lan',
      address,
      '-web',
      assets,
    ]);
    unawaited(child.stderr.drain<void>());
    try {
      final line = await child.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 8));
      final data = jsonDecode(line) as Map<String, dynamic>;
      if (data['site'] != 'https://$address:8788' ||
          !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(data['pin'] as String)) {
        throw const FormatException('局域网启动信息异常');
      }
      return LanHost._(child, Uri.parse(data['site']), data['pin']);
    } catch (_) {
      child.kill();
      throw const FormatException('局域网启动失败，请刷新网卡，检查 8788 端口是否已被占用。');
    }
  }

  Future<void> close() async {
    try {
      await _child.stdin.close();
      await _child.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      _child.kill();
    }
  }
}

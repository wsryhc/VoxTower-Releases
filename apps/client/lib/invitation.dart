/// This prototype serves Web and signalling from the same site root.
class Invitation {
  final Uri site;
  final String key;
  final String? pin;
  const Invitation(this.site, this.key, {this.pin});

  // Never navigate the browser to a pinned LAN endpoint or a cleartext
  // remote site. Loopback is needed for the desktop's local web invitations.
  bool get browserSafe =>
      pin == null &&
      (site.scheme == 'https' ||
          const {'localhost', '127.0.0.1', '::1'}.contains(site.host));

  static bool privateIPv4(String host) {
    final octets = host.split('.');
    if (octets.length != 4 ||
        octets.any(
          (s) =>
              !RegExp(r'^(0|[1-9][0-9]{0,2})$').hasMatch(s) ||
              int.parse(s) > 255,
        )) {
      return false;
    }
    final a = int.parse(octets[0]), b = int.parse(octets[1]);
    return a == 10 ||
        (a == 192 && b == 168) ||
        (a == 172 && b >= 16 && b <= 31);
  }

  static bool localOnly(String host) =>
      host == 'localhost' ||
      host == '::1' ||
      host == '0.0.0.0' ||
      host == '::' ||
      RegExp(r'^127\.[0-9.]+$').hasMatch(host);

  static Uri parseSite(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !['', '/'].contains(uri.path) ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const FormatException('请输入完整的 http 或 https 站点地址，不含路径。');
    }
    return Uri.parse(uri.origin);
  }

  factory Invitation.parse(String value) {
    final parts = value.trim().split('#invite=');
    final match = RegExp(
      r'^([A-Za-z0-9_-]{32})(?:&pin=([A-Za-z0-9_-]{43}))?$',
    ).firstMatch(parts.last);
    if (parts.length != 2 || match == null) {
      throw const FormatException('请粘贴房主复制的完整邀请链接。');
    }
    final site = parseSite(parts.first);
    final pin = match.group(2);
    if (pin != null &&
        (site.scheme != 'https' ||
            site.port != 8788 ||
            !privateIPv4(site.host))) {
      throw const FormatException('局域网邀请地址不正确，请重新复制完整链接。');
    }
    return Invitation(site, match.group(1)!, pin: pin);
  }

  @override
  String toString() =>
      '${site.origin}/#invite=$key${pin == null ? '' : '&pin=$pin'}';
}

Uri signalUri(Uri site) => site.replace(
  scheme: site.scheme == 'https' ? 'wss' : 'ws',
  path: '/v1/events',
);

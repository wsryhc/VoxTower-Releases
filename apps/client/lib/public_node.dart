import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'invitation.dart';
import 'rtc_native.dart' if (dart.library.js_interop) 'rtc_web.dart';

const communitySite = 'https://voice.wsryhc.top';
const communityName = '官方公益协调站 · WSRYHC';
const communityJoinHint = '粘贴完整邀请链接，或输入官方公益协调站的 32 位邀请码。访客无需开房凭据。';
const communityJoinAction = '使用官方公益协调站邀请码';

String communityInvite(String input) {
  final code = input.trim();
  if (!RegExp(r'^[A-Za-z0-9_-]{32}$').hasMatch(code)) {
    throw const FormatException('请先粘贴官方公益协调站的 32 位邀请码。完整邀请链接可以直接加入。');
  }
  return '$communitySite/#invite=$code';
}

Uri publicSite(String address) {
  final uri = Invitation.parseSite(address);
  if (uri.scheme != 'https' ||
      Invitation.localOnly(uri.host) ||
      Invitation.privateIPv4(uri.host)) {
    throw const FormatException(
      '公网开房请填写 HTTPS 域名，例如 https://voice.example.com',
    );
  }
  return uri;
}

bool validStun(Object? value) =>
    value is String &&
    RegExp(
      r'^stun:(?:[a-zA-Z0-9.-]+|\[[a-fA-F0-9:]+\])(?::[0-9]{1,5})?$',
    ).hasMatch(value);

// A diagnostic connection sends neither the invitation nor the host credential.
// No microphone and no peer are needed for ICE candidate gathering.
Future<String> checkPublicNode(Uri site) async {
  WebSocketChannel? socket;
  String stun;
  try {
    final ws = WebSocketChannel.connect(signalUri(site));
    socket = ws;
    final response = ws.stream.first.timeout(const Duration(seconds: 9));
    ws.sink.add(jsonEncode({'type': 'probe'}));
    final parts = await Future.wait<dynamic>([
      response,
      ws.ready.timeout(const Duration(seconds: 8)),
    ], eagerError: true);
    final data = jsonDecode(parts.first as String);
    if (data['type'] != 'ready' ||
        data['origin'] != site.origin ||
        !validStun(data['stun'])) {
      return 'WSS 已连接。请核对服务端公网模式、域名和 STUN 设置。';
    }
    stun = data['stun'] as String;
  } catch (_) {
    return '信令连接失败，请检查 HTTPS 证书、域名和 Nginx 的 /v1/events WebSocket 转发。';
  } finally {
    unawaited(socket?.sink.close().catchError((_) {}));
  }

  RTCPeerConnection? pc;
  try {
    final result = Completer<bool>();
    final test = await createPeerConnection({
      'iceServers': [
        {'urls': stun},
      ],
      'sdpSemantics': 'unified-plan',
    });
    pc = test;
    test.onIceCandidate = (candidate) {
      if (!result.isCompleted &&
          (candidate.candidate ?? '').contains(' typ srflx ')) {
        result.complete(true);
      }
    };
    await test.createDataChannel('probe', RTCDataChannelInit());
    await test.setLocalDescription(await test.createOffer());
    if (await result.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () => false,
    )) {
      return 'WSS 正常，已通过 STUN 发现映射地址。能否直连还取决于双方网络。';
    }
    return 'WSS 正常，未发现映射地址。请检查 $stun 的 UDP 放行和域名解析。仍可尝试直连。';
  } catch (_) {
    return 'WSS 正常，当前设备无法完成 WebRTC 网络检测。';
  } finally {
    try {
      await pc?.close();
      await pc?.dispose();
    } catch (_) {}
  }
}

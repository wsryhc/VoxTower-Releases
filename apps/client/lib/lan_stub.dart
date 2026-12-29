import 'package:web_socket_channel/web_socket_channel.dart';

WebSocketChannel pinnedChannel(Uri site, String pin) =>
    throw UnsupportedError('请在客户端中使用局域网邀请。');
Future<Map<String, String>> lanInterfaces() async => {};

abstract class LanHost {
  Uri get site;
  String get pin;
  static Future<LanHost> start(String address) =>
      throw UnsupportedError('仅 Windows 可开房。');
  Future<void> close();
}

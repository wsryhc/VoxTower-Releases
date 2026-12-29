import 'dart:js_interop';
import 'package:web/web.dart' as web;

Future<String?> load(String key) async =>
    web.window.localStorage.getItem('voxtower.chat.$key');
Future<void> write(String key, String value) async =>
    web.window.localStorage.setItem('voxtower.chat.$key', value);
@JS('voxAllowAlerts')
external JSPromise<JSBoolean> _allow();
@JS('voxChatAlert')
external void _show(JSNumber kind);
Future<bool> allow() async => (await _allow().toDart).toDart;
Future<void> alert(bool mention) async => _show((mention ? 2 : 1).toJS);
Future<void> clear() async => _show(0.toJS);

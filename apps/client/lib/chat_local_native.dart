import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

Future<File> _path(String key) async {
  final dir = await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  return File('${dir.path}/chat-$key.json');
}

Future<void> _queue = Future.value();

Future<String?> load(String key) async {
  await _queue;
  final file = await _path(key);
  if (!await file.exists() || await file.length() > 160000) return null;
  return file.readAsString();
}

Future<void> write(String key, String value) {
  final job = _queue.then((_) async {
    final file = await _path(key);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(value, flush: true);
    await tmp.rename(file.path);
  });
  _queue = job.catchError((Object _) {});
  return job;
}

MethodChannel get _platform =>
    MethodChannel(Platform.isWindows ? 'voxtower/shortcuts' : 'voxtower/audio');
Future<bool> allow() async {
  if (!Platform.isWindows && !Platform.isAndroid) return false;
  return await _platform.invokeMethod<bool>('requestChatAlerts') ?? false;
}

Future<void> alert(bool mention) async {
  await _platform.invokeMethod<void>('chatAlert', mention);
}

Future<void> clear() async {
  await _platform.invokeMethod<void>('clearChatAlert');
}

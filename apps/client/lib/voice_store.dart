import 'dart:async';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'call_options.dart';

/// One writer for the lobby and all rooms. A partial write never replaces
/// the last good settings. Coalesce slider updates while a write is in flight.
class VoiceStore {
  VoiceStore({this.directory});
  final Directory? directory;
  final options = CallOptions();
  Future<File> _file() async {
    final dir = directory ?? await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File('${dir.path}/voice-settings.json');
  }

  Future<void> load() async {
    try {
      final file = await _file();
      if (await file.exists()) options.read(await file.readAsString());
    } catch (_) {
      /* First launch or unreadable preferences. */
    }
  }

  Future<void> _tail = Future.value();
  String? _latest;
  Future<void> save() {
    final data = options.encode();
    _latest = data;
    final task = _tail.then((_) async {
      if (data != _latest) return;
      final file = await _file();
      final pending = File('${file.path}.$pid.tmp');
      await pending.writeAsString(data, flush: true);
      await pending.rename(file.path);
    });
    _tail = task.catchError((_) {});
    return task;
  }
}

import 'dart:async';
import 'dart:convert';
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

  String? _good;
  bool recovered = false;
  Future<void> load() async {
    try {
      final file = await _file();
      for (final source in [file, File('${file.path}.bak')]) {
        try {
          if (!await source.exists()) continue;
          final raw = await source.readAsString();
          if (jsonDecode(raw) is! Map) continue;
          CallOptions().read(raw);
          options.read(raw);
          _good = raw;
          recovered = source != file;
          return;
        } catch (_) {
          /* Try the last complete settings file. */
        }
      }
    } catch (_) {
      /* Defaults when platform storage is unavailable. */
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
      final previous = _good;
      if (previous == data && !recovered) return;
      final backup = File('${file.path}.bak.$pid.tmp');
      await backup.writeAsString(previous ?? data, flush: true);
      await backup.rename('${file.path}.bak');
      final pending = File('${file.path}.$pid.tmp');
      await pending.writeAsString(data, flush: true);
      await pending.rename(file.path);
      _good = data;
      recovered = false;
    });
    _tail = task.catchError((_) {});
    return task;
  }
}

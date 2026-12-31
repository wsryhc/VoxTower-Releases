import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

const mib = 1024 * 1024;
const directLimit = 10 * mib;
bool validFileName(String name) =>
    name.trim() == name &&
    name.isNotEmpty &&
    !name.endsWith('.') &&
    utf8.encode(name).length <= 180 &&
    !RegExp(
      r'[\\/:*?"<>|\x00-\x1f\x7f-\x9f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]',
    ).hasMatch(name) &&
    !RegExp(
      r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
      caseSensitive: false,
    ).hasMatch(name);

bool imageName(String name) =>
    RegExp(r'\.(png|jpe?g)$', caseSensitive: false).hasMatch(name);

// Bound decoder work before handing a requested raster to the UI.
String? previewType(String name, Uint8List bytes) {
  if (!imageName(name) || bytes.length < 24) return null;
  final b = ByteData.sublistView(bytes);
  bool fits(int w, int h) =>
      w > 0 && h > 0 && w <= 8192 && h <= 8192 && w * h <= 12582912;
  if (name.toLowerCase().endsWith('.png')) {
    if (b.getUint32(0) != 0x89504e47 ||
        b.getUint32(4) != 0x0d0a1a0a ||
        b.getUint32(8) != 13 ||
        b.getUint32(12) != 0x49484452 ||
        !fits(b.getUint32(16), b.getUint32(20))) {
      return null;
    }
    for (int i = 8; i + 12 <= bytes.length;) {
      final type = b.getUint32(i + 4);
      if (type == 0x6163544c) return null; // APNG
      i += 12 + b.getUint32(i);
      if (type == 0x49454e44) return i == bytes.length ? 'image/png' : null;
    }
  } else if (b.getUint16(0) == 0xffd8) {
    int i = 2;
    while (i + 9 <= bytes.length && bytes[i++] == 255) {
      final marker = bytes[i++];
      if (marker == 255) {
        i--;
        continue;
      }
      final length = b.getUint16(i);
      if (length < 2 || i + length > bytes.length || marker == 0xda) {
        return null;
      }
      if (marker == 0xc0 || marker == 0xc2) {
        return length >= 8 && fits(b.getUint16(i + 5), b.getUint16(i + 3))
            ? 'image/jpeg'
            : null;
      }
      i += length;
    }
  }
  return null;
}

final blockedExtensions =
    'exe msi msp scr com pif bat cmd ps1 sh reg hta js cjs mjs vbs vbe jse wsf wsh lnk url scf dll sys cpl jar apk appx msix svg svgz html htm xhtml iso img docm xlsm pptm desktop appref-ms chm sct msc psm1 vxd inf website'
        .split(' ')
        .toSet();
bool riskyContainer(String name) => const {
  'zip',
  '7z',
  'rar',
  'gz',
  'tar',
  'bz2',
  'xz',
  'voxpack',
  'doc',
  'xls',
  'ppt',
  'pdf',
  'docx',
  'xlsx',
  'pptx',
}.contains(name.split('.').last.toLowerCase());
String? blockedAttachment(String name, Uint8List data) {
  final suffix = name.split('.').last.toLowerCase();
  if (!validFileName(name) ||
      blockedExtensions.contains(suffix) ||
      RegExp(
        r'^(conin\$|conout\$|con|prn|aux|nul|com[0-9]|lpt[0-9])\s*(\.|$)',
        caseSensitive: false,
      ).hasMatch(name)) {
    return '已拦截程序、脚本、活动文件或不安全文件名。';
  }
  final head = String.fromCharCodes(data.take(512)).trimLeft().toLowerCase();
  if ((data.length >= 2 && data[0] == 77 && data[1] == 90) ||
      head.startsWith('\x7felf') ||
      head.startsWith('#!') ||
      RegExp(
        r'^<(?:!doctype\s+html|html|script|svg|iframe)\b',
      ).hasMatch(head)) {
    return '已拦截可能伪装成普通附件的程序、脚本或网页。';
  }
  if (imageName(name)) {
    final type = previewType(name, data);
    if (type != (suffix == 'png' ? 'image/png' : 'image/jpeg')) {
      return '图片过大、文件损坏或扩展名与实际格式不符。';
    }
  }
  return null;
}

class SharedFile {
  SharedFile(
    this.peer,
    this.id,
    this.name,
    this.size,
    this.digest, {
    this.bytes,
  });
  final String? peer;
  final int id, size;
  final String name, digest;
  final Uint8List? bytes;
  final recipients = <String>{};
  String get key => '$peer/$id';
  String get label =>
      '$name · ${size < 1024
          ? "$size B"
          : size < mib
          ? "${(size / 1024).ceil()} KiB"
          : "${(size / mib).toStringAsFixed(1)} MiB"}';
  Timer? expiry;
}

class _Request {
  _Request(this.file, this.serial, this.preview) : data = Uint8List(file.size);
  final SharedFile file;
  final int serial;
  final bool preview;
  final Uint8List data;
  int offset = 0;
  bool paused = false, parked = false;
  Timer? timeout;
  int get percent => offset * 100 ~/ data.length;
}

// Binary frames share the reliable ordered text channel. Older clients
// ignore them. Only members who received an offer may pull the file.
class DirectFiles {
  DirectFiles(this.send, this.add, this.changed, this.warn, this.received);
  final Future<bool> Function(String, Uint8List) send;
  final void Function(SharedFile) add;
  final void Function() changed;
  final void Function(String) warn;
  final void Function(String, Uint8List, bool) received;
  bool Function()? congested;
  final _files = <String, SharedFile>{};
  final _ready = <String>{}, _sending = <String>{};
  // Keep at most one newer pull while the previous batch is finishing.
  final _queued = <String, (SharedFile, int, int)>{};
  static const chunk = 12 * 1024, batch = 4 * chunk;
  int _next = 0;
  _Request? _request;
  bool _closed = false;
  bool get ready => _ready.isNotEmpty && !_closed;
  SharedFile? lookup(String key) => _files[key];
  int? progress(String key) =>
      _request?.file.key == key ? _request!.percent : null;
  bool get busy => _request != null;

  Future<bool> _control(String to, List<Object> data) =>
      send(to, Uint8List.fromList([0, ...utf8.encode(jsonEncode(data))]));
  void hello(String peer) {
    if (!_closed) unawaited(_control(peer, ['files/1']));
  }

  void _keep(SharedFile f) {
    _files[f.key] = f;
    f.expiry = Timer(const Duration(hours: 1), () => forget(f.key));
  }

  Future<void> share(String name, Uint8List data, Set<String> audience) async {
    if (_closed ||
        !validFileName(name) ||
        data.isEmpty ||
        data.length > directLimit) {
      return;
    }
    final used = _files.values.fold<int>(
      0,
      (n, f) => n + (f.bytes?.length ?? 0),
    );
    if (used + data.length > 20 * mib) {
      warn('共享中的文件超过 20 MiB，请先停止共享旧附件。');
      return;
    }
    final f = SharedFile(
      null,
      ++_next,
      name,
      data.length,
      sha256.convert(data).toString(),
      bytes: data,
    );
    _keep(f);
    f.recipients.addAll(audience.intersection(_ready));
    await Future.wait(
      f.recipients.toList().map((peer) async {
        if (!await _control(peer, ['offer', f.id, name, f.size, f.digest])) {
          f.recipients.remove(peer);
        }
      }),
    );
    if (_closed || !_files.containsKey(f.key)) return;
    if (f.recipients.isEmpty) {
      forget(f.key);
      warn('没有可接收附件的成员，请双方使用 V8 或更高版本。');
      return;
    }
    add(f);
    if (f.recipients.length < audience.length) {
      warn('已向 ${f.recipients.length}/${audience.length} 位成员共享，其他成员尚未连接或版本过旧。');
    }
  }

  void forget(String key, {bool notify = true}) {
    final f = _files.remove(key);
    if (f == null) return;
    f.expiry?.cancel();
    if (_request?.file == f) cancel();
    for (final peer in f.recipients) {
      unawaited(_control(peer, ['gone', f.id]));
    }
    if (notify) changed();
  }

  void leave(String peer) {
    _queued.remove(peer);
    _ready.remove(peer);
    for (final f in _files.values.toList()) {
      if (f.peer == peer ||
          (f.recipients.remove(peer) && f.recipients.isEmpty)) {
        forget(f.key);
      }
    }
    changed();
  }

  void dispose() {
    _closed = true;
    for (final f in _files.values) {
      f.expiry?.cancel();
    }
    _queued.clear();
    _files.clear();
    _ready.clear();
    _request?.timeout?.cancel();
    _request = null;
  }

  void request(String key, bool preview) {
    final f = _files[key];
    if (f == null || f.peer == null || busy) return;
    final r = _request = _Request(f, ++_next, preview);
    changed();
    unawaited(_pull(r));
  }

  void cancel([String? reason]) {
    _request?.timeout?.cancel();
    _request = null;
    if (reason != null) warn(reason);
    changed();
  }

  bool get paused => _request?.paused == true;
  void togglePause() {
    final r = _request;
    if (r == null) return;
    r.paused = !r.paused;
    if (!r.paused && r.parked) {
      r.parked = false;
      unawaited(_pull(r));
    }
    changed();
  }

  Future<void> _pull(_Request r) async {
    if (r.paused) {
      r.timeout?.cancel();
      r.parked = true;
      return;
    }
    r.timeout?.cancel();
    r.timeout = Timer(const Duration(seconds: 20), () => cancel('接收超时，请重试。'));
    final ok = await _control(r.file.peer!, [
      'get',
      r.file.id,
      r.serial,
      r.offset,
    ]);
    if (!ok && _request == r) cancel('连接中断，请重试。');
  }

  void handle(String peer, Uint8List bytes) {
    if (_closed || bytes.isEmpty || bytes.length > chunk + 9) return;
    if (bytes[0] == 1) {
      final r = _request;
      if (r == null || r.file.peer != peer || bytes.length <= 9) return;
      final header = ByteData.sublistView(bytes);
      if (header.getUint32(1) != r.serial) return;
      final end = r.offset + bytes.length - 9;
      if (header.getUint32(5) != r.offset ||
          end > r.data.length ||
          (end < r.data.length && bytes.length != chunk + 9)) {
        cancel('附件数据异常，请重新接收。');
        return;
      }
      final previous = r.percent;
      r.data.setRange(r.offset, end, bytes, 9);
      r.offset = end;
      if (end == r.data.length) {
        cancel();
        if (sha256.convert(r.data).toString() != r.file.digest) {
          warn('附件校验失败，已丢弃。');
          return;
        }
        received(r.file.name, r.data, r.preview);
      } else {
        if (previous ~/ 5 != r.percent ~/ 5) changed();
        if (end % batch == 0) unawaited(_pull(r));
      }
      return;
    }
    if (bytes[0] != 0 || bytes.length > 1024) return;
    dynamic msg;
    try {
      msg = jsonDecode(utf8.decode(bytes.sublist(1)));
    } on FormatException {
      return;
    }
    switch (msg) {
      case ['files/1']:
        if (_ready.add(peer)) {
          hello(peer);
          changed();
        }
      case ['offer', int id, String name, int size, String hash]:
        if (!_ready.contains(peer) ||
            id <= 0 ||
            id > 0xffffffff ||
            !validFileName(name) ||
            size <= 0 ||
            size > directLimit ||
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
          return;
        }
        final f = SharedFile(peer, id, name, size, hash);
        if (_files.containsKey(f.key)) return;
        _keep(f);
        add(f);
      case ['gone', int id]:
        forget('$peer/$id');
      case ['get', int id, int serial, int offset]:
        final f = _files['null/$id'];
        if (f == null ||
            !f.recipients.contains(peer) ||
            offset < 0 ||
            offset >= f.size ||
            offset % batch != 0 ||
            serial <= 0 ||
            serial > 0xffffffff) {
          return;
        }
        if (_sending.add(peer)) {
          unawaited(_serve(peer, f, serial, offset));
        } else {
          _queued[peer] = (f, serial, offset);
        }
    }
  }

  // Only a small window may be outstanding. A cancelled receiver stops
  // requesting batches. Pace fast links to limit bursts during calls.
  Future<void> _serve(String peer, SharedFile f, int serial, int start) async {
    try {
      final elapsed = Stopwatch()..start();
      for (int i = start; i < start + batch && i < f.size; i += chunk) {
        if (_files[f.key] != f || !f.recipients.contains(peer)) return;
        final end = (i + chunk).clamp(0, f.size);
        final frame = Uint8List(end - i + 9)..[0] = 1;
        ByteData.sublistView(frame)
          ..setUint32(1, serial)
          ..setUint32(5, i);
        frame.setRange(9, frame.length, f.bytes!, i);
        if (i + chunk >= start + batch || end == f.size) {
          final delay =
              (congested?.call() == true ? 480 : 32) -
              elapsed.elapsedMilliseconds;
          if (delay > 0) {
            await Future<void>.delayed(Duration(milliseconds: delay));
          }
          if (_files[f.key] != f || !f.recipients.contains(peer)) return;
          await send(peer, frame);
          return;
        }
        if (!await send(peer, frame)) return;
      }
    } finally {
      final next = _queued.remove(peer);
      if (next == null) {
        _sending.remove(peer);
      } else {
        unawaited(_serve(peer, next.$1, next.$2, next.$3));
      }
    }
  }
}

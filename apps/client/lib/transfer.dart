part of 'session.dart';

// Exactly one unacknowledged block. The session owns the transfer, not the
// current chat widget. Stale responses cannot complete a later selection.
class _Transfer {
  _Transfer(
    this.node,
    this.name, {
    this.file,
    this.messageID,
    this.preview = false,
    Uint8List? bytes,
  }) : channel = node.text,
       id = (++node._serial).toString(),
       data = bytes,
       digest = bytes == null ? '' : sha256.convert(bytes).toString();
  static const block = 48 * 1024;
  final Station node;
  final String name, channel, id;
  final String? file, messageID;
  final Stopwatch _paint = Stopwatch()..start();
  final bool preview;
  Uint8List? data;
  String digest;
  int offset = 0;
  Timer? delay, timeout;
  bool waiting = false;
  bool paused = false, offline = false, probe = false;
  String receipt = '';
  Timer? expiry;
  void toggle() {
    paused = !paused;
    if (paused) {
      delay?.cancel();
      _expire();
    } else if (!offline) {
      expiry?.cancel();
      if (!waiting) next();
    }
    node._s._refresh();
  }

  void _expire() {
    expiry?.cancel();
    expiry = Timer(
      const Duration(minutes: 5),
      () => stop(cancel: true, error: '续传等待已超时，请重试。'),
    );
  }

  void disconnected() {
    if (!node.resumeTools || (sending && receipt.isEmpty)) {
      stop(refresh: false);
      return;
    }
    delay?.cancel();
    timeout?.cancel();
    offline = true;
    waiting = false;
    probe = sending;
    _expire();
  }

  void reconnect() {
    if (!offline || !active) return;
    if (!node.resumeTools || node.text != channel) {
      stop(error: '频道变化，已取消续传。');
      return;
    }
    offline = false;
    if (!paused) {
      expiry?.cancel();
      next();
    }
  }

  bool get active => node._transfer == this;
  bool get sending => file == null;
  int get percent => data == null ? 0 : offset * 100 ~/ data!.length;
  String get label =>
      '${offline
          ? "等待重连 · "
          : paused
          ? "暂停 · "
          : ""}${sending ? "上传" : "接收"} $percent% · ${node._s.weakLink ? "语音优先 · " : ""}$name';
  void start() {
    node._transfer = this;
    node.warning = null;
    next();
    node._s._filesChanged();
  }

  void stop({String? error, bool cancel = false, bool refresh = true}) {
    if (!active) return;
    delay?.cancel();
    timeout?.cancel();
    expiry?.cancel();
    node._transfer = null;
    if (cancel && sending && node.online) {
      node._send({'type': 'cancelUpload', 'id': id, 'resume': receipt});
    }
    if (error != null) node.warning = error;
    if (refresh) node._s._filesChanged();
  }

  void next() {
    if (!active || paused || offline || waiting) return;
    if (!node.ready ||
        channel != node.text ||
        (sending ? !node.canUpload : node.has('noFiles'))) {
      stop(cancel: true, error: '频道或权限已变化，传输已取消。');
      return;
    }
    waiting = true;
    timeout = Timer(
      const Duration(seconds: 30),
      () => stop(cancel: true, error: '附件传输超时，请重试。'),
    );
    final b = data;
    node._send({
      'type': sending ? 'upload' : 'download',
      'mode': 'part',
      'id': id,
      'channel': channel,
      'offset': offset,
      if (!sending) 'file': file,
      if (sending && b != null) ...{
        'size': b.length,
        'digest': digest,
        'text': name,
        if (probe)
          'resume': receipt
        else
          'data': base64Encode(
            Uint8List.sublistView(
              b,
              offset,
              (offset + block).clamp(0, b.length),
            ),
          ),
      },
    });
  }

  void accept(Map m) {
    if (!active || !waiting || m['id'] != id) return;
    timeout?.cancel();
    waiting = false;
    if (m['error'] is String) {
      stop(error: m['error']);
      return;
    }
    try {
      if (sending) {
        final size = data!.length;
        if (m['receipt'] is String) receipt = m['receipt'];
        if (probe) {
          final int saved = m['offset'];
          if (m['resumed'] != true ||
              saved < offset ||
              saved > offset + block ||
              saved >= size ||
              saved % block != 0) {
            throw const FormatException();
          }
          offset = saved;
          probe = false;
          next();
          return;
        }
        if (m['offset'] != (offset + block).clamp(0, size) ||
            (m['done'] == true) != (m['offset'] == size)) {
          throw const FormatException();
        }
        offset = m['offset'];
        if (offset == size) {
          stop();
          return;
        }
      } else {
        final int size = m['size'];
        if (size < 1 ||
            size > directLimit ||
            m['file'] != file ||
            m['offset'] != offset) {
          throw const FormatException();
        }
        if (offset == 0) {
          digest = m['digest'];
          if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
            throw const FormatException();
          }
          data = Uint8List(size);
        }
        final String encoded = m['data'];
        if (size != data!.length || encoded.length > 65536) {
          throw const FormatException();
        }
        final chunk = base64Decode(encoded);
        final end = (offset + block).clamp(0, size);
        if (chunk.length != end - offset) throw const FormatException();
        data!.setRange(offset, end, chunk);
        offset = end;
        if (offset == size) {
          if (sha256.convert(data!).toString() != digest) {
            throw const FormatException();
          }
          stop();
          node._s._receiveFile(name, data!, preview);
          return;
        }
      }
    } catch (_) {
      stop(cancel: true, error: '附件不完整或校验失败，请重试。');
      return;
    }
    final ms = node._s.weakLink
        ? 480
        : node.voice.isNotEmpty
        ? 95
        : 32;
    delay = Timer(Duration(milliseconds: ms), next);
    if (_paint.elapsedMilliseconds >= 180) {
      _paint.reset();
      node._s._refresh();
    }
  }
}

import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'publisher.dart';

const buildNumber = 36;

Future<Uint8List> unpackEnvelope(Uint8List raw, String kind) async {
  if (raw.length > (kind == 'release' ? 16384 : 1048576)) {
    throw const FormatException();
  }
  final m = jsonDecode(utf8.decode(raw));
  if (m is! Map ||
      m.length != 3 ||
      m['format'] != 'vox-$kind-1' ||
      m['payload'] is! String ||
      m['signature'] is! String) {
    throw const FormatException();
  }
  final payload = base64Decode(m['payload']);
  final bytes = base64Decode(m['signature']);
  if (bytes.length != 64) throw const FormatException();
  final key = SimplePublicKey(
    base64Decode(publisherKey),
    type: KeyPairType.ed25519,
  );
  final message = BytesBuilder(copy: false)
    ..add(utf8.encode('VoxTower/$kind/1\x00'))
    ..add(payload);
  if (!await Ed25519().verify(
    message.takeBytes(),
    signature: Signature(bytes, publicKey: key),
  )) {
    throw const FormatException('发布签名无效');
  }
  return payload;
}

Future<(Uint8List, bool)> pluginPayload(Uint8List bytes) async {
  if (bytes.length > 1048576) throw const FormatException();
  final m = jsonDecode(utf8.decode(bytes));
  if (m is! Map) throw const FormatException();
  if (!m.containsKey('format') &&
      !m.containsKey('signature') &&
      !m.containsKey('payload')) {
    return (bytes, false);
  }
  return (await unpackEnvelope(bytes, 'pack'), true);
}

class ReleaseInfo {
  final int version, size;
  final String digest;
  const ReleaseInfo._(this.version, this.size, this.digest);
  static Future<ReleaseInfo> parse(Uint8List raw, String platform) async {
    final m = jsonDecode(utf8.decode(await unpackEnvelope(raw, 'release')));
    final a = m[platform];
    final int version = m['version'], size = a['size'];
    final String hash = a['sha256'];
    if (version <= 0 ||
        version > 999999 ||
        size < 1 ||
        size > 400 * 1024 * 1024 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const FormatException();
    }
    return ReleaseInfo._(version, size, hash);
  }
}

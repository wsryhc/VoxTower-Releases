import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'public_node.dart';
import 'verified.dart';

class CommunityPass {
  final String document;
  final DateTime expires;
  const CommunityPass(this.document, this.expires);
  bool get expired => !DateTime.now().isBefore(expires);
  String get expiryLabel => expires.toLocal().toString().substring(0, 16);
}

Future<CommunityPass> readCommunityPass(
  Uint8List bytes, {
  DateTime? now,
}) async {
  if (bytes.isEmpty || bytes.length > 4096) {
    throw const FormatException('凭据大小无效。');
  }
  final doc = jsonDecode(utf8.decode(await unpackEnvelope(bytes, 'room-pass')));
  if (doc is! Map ||
      doc.length != 4 ||
      doc['origin'] != communitySite ||
      doc['scope'] != 'temporary:create' ||
      doc['issued'] is! int ||
      doc['expires'] is! int) {
    throw const FormatException('凭据的站点或用途不匹配。');
  }
  final int issued = doc['issued'], expires = doc['expires'];
  final clock = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  if (issued <= 0 ||
      issued > clock + 300 ||
      expires <= issued ||
      expires - issued > 180 * 86400) {
    throw const FormatException('有效期异常，请检查系统时间和凭据。');
  }
  if (expires <= clock) {
    throw const FormatException('凭据已过期，请导入新的 .voxpass 文件。');
  }
  return CommunityPass(
    utf8.decode(bytes),
    DateTime.fromMillisecondsSinceEpoch(expires * 1000, isUtc: true),
  );
}

Future<File> _location() async =>
    File('${(await getApplicationSupportDirectory()).path}/WSRYHC.voxpass');

Future<CommunityPass?> savedCommunityPass() async {
  try {
    final file = await _location();
    if (await file.length() > 4096) return null;
    return await readCommunityPass(await file.readAsBytes());
  } catch (_) {
    return null;
  }
}

Future<void> removeCommunityPass() async {
  final f = await _location();
  if (await f.exists()) await f.delete();
}

Future<CommunityPass?> importCommunityPass() async {
  final result = await FilePicker.platform.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['voxpass'],
    allowMultiple: false,
  );
  if (result == null) return null;
  final input = File(result.files.single.path!);
  if (await input.length() > 4096) throw const FormatException();
  final bytes = await input.readAsBytes();
  final pass = await readCommunityPass(bytes);
  final dest = await _location();
  await dest.parent.create(recursive: true);
  final pending = File('${dest.path}.$pid.tmp');
  await pending.writeAsBytes(bytes, flush: true);
  await pending.rename(dest.path);
  return pass;
}

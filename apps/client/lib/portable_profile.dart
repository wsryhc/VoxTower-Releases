import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'call_options.dart';
import 'session.dart' show SavedLogin, stationSite;

typedef SiteRow = Map<String, String>;
const portableLimit = 2 * 1024 * 1024;
const _prefs = {
  'adaptive',
  'gain',
  'volume',
  'padVolume',
  'gate',
  'push',
  'profile',
  'noise',
  'threshold',
};
final mixKey = RegExp(r'^mix-[0-9a-f]{64}$');

class PortableProfile {
  PortableProfile(this.options, this.sites, this.mixes);
  final Map<String, dynamic> options;
  final List<SiteRow> sites;
  final Map<String, String> mixes;
  int get savedCount => sites.where((s) => s.containsKey('password')).length;
  static Map<String, dynamic> preferences(CallOptions options) {
    final map = jsonDecode(options.encode()) as Map<String, dynamic>;
    return {for (final k in _prefs) k: map[k]};
  }

  void applyTo(CallOptions target) {
    final all = jsonDecode(target.encode()) as Map<String, dynamic>;
    target.read(
      jsonEncode({
        ...all,
        ...options,
        if (options.containsKey('gate')) 'gateManual': true,
        'autoConnect': false,
        'lastStation': '',
      }),
    );
  }

  String encode() =>
      jsonEncode({'settings': options, 'sites': sites, 'mix': mixes});
  static PortableProfile parse(String text) {
    final doc = jsonDecode(text);
    if (doc is! Map ||
        doc.length != 3 ||
        doc['settings'] is! Map ||
        doc['sites'] is! List ||
        doc['mix'] is! Map ||
        doc['sites'].length > 256 ||
        doc['mix'].length > 128) {
      throw const FormatException();
    }
    final settings = Map<String, dynamic>.from(doc['settings']);
    // Portable profiles store concrete settings, including an explicit false.
    final safe = preferences(
      CallOptions()..read(jsonEncode({...settings, 'gateManual': true})),
    );
    if (safe.length != settings.length ||
        !safe.keys.every(
          (k) => settings.containsKey(k) && safe[k] == settings[k],
        )) {
      throw const FormatException();
    }
    final rows = <SiteRow>[];
    final seen = <String>{};
    for (final item in doc['sites']) {
      final row = SiteRow.from(item);
      final site = row['site']!, nick = row['nick'] ?? '';
      if (site.length > 1024 ||
          stationSite(site).origin != site ||
          !seen.add(site) ||
          row.keys.any(
            (k) => !const {'site', 'nick', 'password'}.contains(k),
          ) ||
          nick.runes.length > 24 ||
          RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(nick)) {
        throw const FormatException();
      }
      if (row['password'] case final String raw) {
        final (server, personal) = SavedLogin.unpack(raw);
        if (server.isEmpty ||
            utf8.encode(server).length > 128 ||
            utf8.encode(personal).length > 128 ||
            SavedLogin.pack(server, personal) != raw) {
          throw const FormatException();
        }
      }
      rows.add(row);
    }
    final mixes = Map<String, String>.from(doc['mix']);
    for (final row in mixes.entries) {
      if (!mixKey.hasMatch(row.key) || row.value.length > 32000) {
        throw const FormatException();
      }
      final values = jsonDecode(row.value);
      if (values is! Map || values.length > 256) {
        throw const FormatException();
      }
      for (final entry in values.entries) {
        final v = entry.value;
        if (!mixKey.hasMatch('mix-${entry.key}') ||
            v is! List ||
            v.length != 2 ||
            v[0] is! int ||
            v[0] < 1 ||
            v[0] > 100 ||
            v[1] is! bool) {
          throw const FormatException();
        }
      }
    }
    return PortableProfile(safe, rows, mixes);
  }
}

// Single, fixed-cost format. Files never select algorithms, KDF work factors
// or filesystem paths. Always authenticate before parsing any user data.
final _magic = ascii.encode('VoxTower/profile/1\n');
Future<SecretKey> _profileKey(String password, List<int> salt) async {
  if (password.trim().runes.length < 12 || utf8.encode(password).length > 256) {
    throw const FormatException('请使用 12 个字符以上的独立备份口令。');
  }
  return Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 600000,
    bits: 256,
  ).deriveKeyFromPassword(password: password, nonce: salt);
}

Future<Uint8List> encryptProfile(String password, String text) async {
  final data = utf8.encode(PortableProfile.parse(text).encode());
  if (data.length + _magic.length + 44 > portableLimit) {
    throw const FormatException('备份超过 2 MiB。');
  }
  final random = Random.secure();
  final salt = List.generate(16, (_) => random.nextInt(256));
  final box = await AesGcm.with256bits().encrypt(
    data,
    secretKey: await _profileKey(password, salt),
    aad: _magic,
  );
  return Uint8List.fromList([..._magic, ...salt, ...box.concatenation()]);
}

Future<String> decryptProfile(String password, Uint8List raw) async {
  final start = _magic.length;
  if (raw.length > portableLimit ||
      raw.length <= start + 44 ||
      !List.generate(start, (i) => i).every((i) => raw[i] == _magic[i])) {
    throw const FormatException();
  }
  final box = SecretBox.fromConcatenation(
    Uint8List.sublistView(raw, start + 16),
    nonceLength: 12,
    macLength: 16,
  );
  final data = await AesGcm.with256bits().decrypt(
    box,
    secretKey: await _profileKey(password, raw.sublist(start, start + 16)),
    aad: _magic,
  );
  return PortableProfile.parse(utf8.decode(data)).encode();
}

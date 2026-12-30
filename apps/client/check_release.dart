// Run from apps/client after publishing, or pass a local staging directory.
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'lib/github_updates.dart';
import 'lib/verified.dart';

Future<void> main(List<String> args) async {
  final mirror = args.length == 1 && args.first == '--mirror';
  final local = args.isNotEmpty && !mirror;
  final client = GithubUpdates(mirror: mirror);
  final external = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20);
  try {
    final raw = !local
        ? await client.manifest()
        : await File('${args.single}/release.json').readAsBytes();
    final release = await ReleaseInfo.parse(raw, 'windows');
    final extras = {
      if (release.version >= 33) 'web': 'VoxTower-Web-V${release.version}.zip',
      'linuxServer': 'VoxTower-Baota-linux-amd64.zip',
      'windowsServer': 'VoxTower-Server-Windows-x64.zip',
      'guide': 'SELF-HOSTING.md',
      'pluginGuide': 'PLUGIN-DEVELOPMENT.md',
      'pluginExamples': 'VoxTower-Plugin-Examples.zip',
    };
    for (final id in [...releaseAssets.keys, if (!mirror) ...extras.keys]) {
      if (id == 'windowsSetup' && release.version < 33) continue;
      final meta = await ReleaseInfo.parse(raw, id);
      final url = extras.containsKey(id)
          ? Uri.https(
              'github.com',
              '/$releaseRepo/releases/download/v${meta.version}/${extras[id]}',
            )
          : releaseUrl(id, version: meta.version);
      final remote = local
          ? null
          : extras.containsKey(id)
          ? await (await external.getUrl(url)).close()
          : await client.request(id, version: meta.version);
      if (remote != null && remote.statusCode != 200) {
        throw StateError('HTTP ${remote.statusCode} for $id');
      }
      final Stream<List<int>> bytes =
          remote ?? File('${args.single}/${url.pathSegments.last}').openRead();
      int size = 0;
      final hash = await sha256
          .bind(
            bytes.map((b) {
              size += b.length;
              return b;
            }),
          )
          .first;
      if (meta.version != buildNumber ||
          size != meta.size ||
          hash.toString() != meta.digest) {
        throw StateError('Invalid $id release');
      }
      stdout.writeln('Verified signed $id v${meta.version}, $size bytes');
    }
  } finally {
    external.close(force: true);
    client.close();
  }
}

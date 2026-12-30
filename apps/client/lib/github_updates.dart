import 'dart:async';
import 'dart:io';
import 'dart:ffi' show Abi;
import 'dart:typed_data';
import 'verified.dart';

const releaseRepo = 'wsryhc/VoxTower-Releases';
const mirrorHost = 'gh-proxy.org';

const releaseAssets = <String, String>{
  'windowsSetup': 'VoxTower-Setup-x64.exe',
  'windows': 'VoxTower-Windows.zip',
  'android': 'VoxTower-Android.apk',
  'arm64-v8a': 'VoxTower-Android-arm64-v8a.apk',
  'armeabi-v7a': 'VoxTower-Android-armeabi-v7a.apk',
  'x86_64': 'VoxTower-Android-x86_64.apk',
};

// Use the running process ABI, including 32-bit Android on 64-bit hardware.
String updateTarget(Abi abi) => switch (abi) {
  Abi.androidArm64 => 'arm64-v8a',
  Abi.androidArm => 'armeabi-v7a',
  Abi.androidX64 => 'x86_64',
  Abi.windowsX64 => 'windows',
  _ => 'android',
};

String get currentTarget {
  if (!Platform.isWindows) return updateTarget(Abi.current());
  final root = File(Platform.resolvedExecutable).parent.parent;
  return File('${root.path}/installed.ini').existsSync()
      ? 'windowsSetup'
      : 'windows';
}

Uri releaseUrl(String item, {int? version, bool mirror = false}) {
  const origin = 'https://github.com/$releaseRepo/releases';
  final base = mirror ? 'https://$mirrorHost/$origin' : origin;
  if (item == 'manifest') {
    return Uri.parse('$base/latest/download/release.json');
  }
  if (version == null || version < 28 || version > 999999) {
    throw const FormatException();
  }
  final name = releaseAssets[item];
  if (name == null) {
    throw const FormatException();
  }
  // Pin the artifact to the signed version even if latest changes during a download.
  return Uri.parse('$base/download/v$version/$name');
}

Uri githubRedirect(Uri source, String location, {bool mirror = false}) {
  final next = source.resolve(location);
  const hosts = {
    'github.com',
    'release-assets.githubusercontent.com',
    'objects.githubusercontent.com',
    'github-releases.githubusercontent.com',
  };
  bool secure(Uri url) =>
      url.scheme == 'https' &&
      url.port == 443 &&
      url.userInfo.isEmpty &&
      !url.hasFragment;
  if (secure(next)) {
    if (hosts.contains(next.host)) return next;
    // The proxy wraps GitHub's signed CDN URL in its own HTTPS redirect.
    if (mirror &&
        next.host == mirrorHost &&
        next.path.startsWith('/https://')) {
      final nested = Uri.tryParse(next.path.substring(1));
      if (nested != null && secure(nested) && hosts.contains(nested.host)) {
        return next;
      }
    }
  }
  throw const FormatException('更新源返回了不受信任的下载地址。');
}

class GithubUpdates {
  GithubUpdates({this.mirror = false});
  final bool mirror;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  void close() => _http.close(force: true);
  Future<HttpClientResponse> request(String item, {int? version}) async {
    var url = releaseUrl(item, version: version, mirror: mirror);
    for (int step = 0; step <= 5; step++) {
      final req = await _http.getUrl(url).timeout(const Duration(seconds: 20));
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, 'VoxTower/$buildNumber');
      final response = await req.close().timeout(const Duration(seconds: 25));
      if (response.statusCode == 200) return response;
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (!response.isRedirect || location == null) {
        throw HttpException('GitHub HTTP ${response.statusCode}');
      }
      url = githubRedirect(url, location, mirror: mirror);
      await response.drain<void>().timeout(const Duration(seconds: 10));
    }
    throw const HttpException('GitHub 重定向次数过多');
  }

  Future<Uint8List> manifest() async {
    final data = BytesBuilder(copy: false);
    await for (final bytes in (await request(
      'manifest',
    )).timeout(const Duration(seconds: 20))) {
      if (data.length + bytes.length > 16384) throw const FormatException();
      data.add(bytes);
    }
    return data.takeBytes();
  }
}

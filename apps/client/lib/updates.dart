import 'dart:async';
import 'dart:io';
import 'github_updates.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'verified.dart';
import 'call_options.dart';

class ReleaseManager extends ChangeNotifier {
  ReleaseManager(this.options, this.save);
  final CallOptions options;
  final Future<void> Function() save;
  bool closed = false, checked = false, busy = false;
  static const _startup = MethodChannel('voxtower/startup');
  bool? launch;
  String? startupError;
  Future<void> initializeStartup() async {
    if (!Platform.isWindows) return;
    try {
      await _startup.invokeMethod<bool>('tray', options.tray);
      launch = await _startup.invokeMethod<bool>('launch');
      if (!closed) notifyListeners();
    } catch (_) {
      startupError = '无法读取 Windows 启动设置。';
    }
  }

  Future<void> changeStartup(String key, bool enabled) async {
    try {
      startupError = null;
      if (key == 'launch') {
        launch = await _startup.invokeMethod<bool>('launch', enabled);
        if (launch != enabled) startupError = 'Windows 未能更改开机启动设置。';
      } else {
        if (key == 'tray') {
          await _startup.invokeMethod<bool>('tray', enabled);
          options.tray = enabled;
        } else {
          options.autoConnect = enabled;
        }
        await save();
      }
    } catch (_) {
      startupError = '启动设置保存失败，请检查系统权限。';
    }
    if (!closed) notifyListeners();
  }

  GithubUpdates? _client;
  bool get automatic => options.githubUpdates;
  String get platform => currentTarget;
  String note = '从 GitHub Releases 获取更新，与语音服务器无关。';
  ReleaseInfo? info;
  File? ready;
  void update(String s) {
    note = s;
    if (!closed) notifyListeners();
  }

  void autoCheck() {
    if (checked || !automatic) return;
    checked = true;
    unawaited(check());
  }

  @override
  void dispose() {
    closed = true;
    _client?.close();
    super.dispose();
  }

  Future<void> check({bool download = false}) async {
    if (busy || closed) return;
    busy = true;
    ready = null;
    info = null;
    update('正在核对更新清单…');
    File? temp;
    try {
      final client = _client = GithubUpdates();
      final r = await ReleaseInfo.parse(await client.manifest(), platform);
      if (closed) return;
      if (r.version <= buildNumber) {
        update('当前为 V$buildNumber，GitHub 上没有更新版本。');
        return;
      }
      info = r;
      if (!download && !(automatic && options.autoFetch)) {
        update('发现 V${r.version} · ${(r.size / 1048576).ceil()} MiB，发布签名已验证。');
        return;
      }
      final folder = await Directory(
        '${(await getTemporaryDirectory()).path}/vt-updates',
      ).create(recursive: true);
      final dest = File(
        '${folder.path}/VoxTower-${r.version}.${platform == "windowsSetup"
            ? "exe"
            : Platform.isWindows
            ? "zip"
            : "apk"}',
      );
      if (!await matches(dest, r)) {
        final file = temp = File('${dest.path}.$pid.part');
        final response = await client.request(platform, version: r.version);
        if (response.contentLength >= 0 && response.contentLength != r.size) {
          throw const FormatException();
        }
        int total = 0, last = -1;
        final sink = await file.open(mode: FileMode.write);
        try {
          await for (final bytes in response.timeout(
            const Duration(seconds: 35),
          )) {
            total += bytes.length;
            if (closed || total > r.size) throw const FormatException();
            await sink.writeFrom(bytes);
            final pct = total * 100 ~/ r.size;
            if (pct != last) {
              update('下载 V${r.version} · $pct%');
              last = pct;
            }
          }
        } finally {
          await sink.close();
        }
        if (!await matches(file, r)) throw const FormatException();
        await file.rename(dest.path);
        temp = null;
      }
      ready = dest;
      update('V${r.version} 下载和校验完成。请在通话结束后安装。');
    } catch (_) {
      update('更新失败，请检查 GitHub 连接、文件校验或可用空间。');
    } finally {
      _client?.close();
      _client = null;
      if (temp != null) {
        try {
          await temp.delete();
        } catch (_) {}
      }
      busy = false;
      if (!closed) notifyListeners();
    }
  }

  static Future<bool> matches(File file, ReleaseInfo r) async =>
      await file.exists() &&
      await file.length() == r.size &&
      (await sha256.bind(file.openRead()).first).toString() == r.digest;
  Future<void> install() async {
    if (busy || closed || ready == null || info == null) return;
    busy = true;
    update('正在重新校验安装文件…');
    try {
      final f = ready!, r = info!;
      if (!await matches(f, r) || closed) throw const FormatException();
      await save();
      if (closed) return;
      if (Platform.isAndroid) {
        await const MethodChannel(
          'voxtower/audio',
        ).invokeMethod<void>('installUpdate', f.path);
        update('请在系统安装界面确认。若被拦截，先允许此来源再点安装。');
      } else if (platform == 'windowsSetup') {
        await Process.start(f.path, const [], mode: ProcessStartMode.detached);
        update('请退出当前客户端，再按安装向导提示完成升级。');
      } else if (Platform.isWindows) {
        final root = await getApplicationSupportDirectory();
        final next = await root.createTemp('VoxTower-V${r.version}-');
        final system = Platform.environment['SystemRoot']!;
        final result = await Process.run(
          '$system\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
          [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            r"Expand-Archive -LiteralPath $env:VT_PACKAGE -DestinationPath $env:VT_DEST -ErrorAction Stop",
          ],
          environment: {'VT_PACKAGE': f.path, 'VT_DEST': next.path},
        );
        if (result.exitCode != 0 ||
            !await File('${next.path}/Start-Local.cmd').exists()) {
          throw const FormatException();
        }
        await Process.start('$system\\explorer.exe', [
          next.path,
        ], mode: ProcessStartMode.detached);
        update('已独立安装至 ${next.path}。退出旧客户端后，在新目录打开 Start-Local.cmd。');
      }
    } catch (_) {
      update('无法完成安装，请检查文件或系统安装权限。');
    } finally {
      busy = false;
      if (!closed) notifyListeners();
    }
  }

  Widget panel() => ListenableBuilder(
    listenable: this,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('启动与后台', style: TextStyle(fontWeight: FontWeight.w600)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('自动连接上次服务器'),
          subtitle: const Text('仅使用已记住密码的常驻服，不自动顶替登录，入房保持静音。'),
          value: options.autoConnect,
          onChanged: (v) => changeStartup('connect', v),
        ),
        if (Platform.isWindows) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('最小化到系统托盘'),
            subtitle: const Text('单击托盘图标恢复，右键可退出。关闭窗口仍会退出。'),
            value: options.tray,
            onChanged: (v) => changeStartup('tray', v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('开机自动启动'),
            subtitle: const Text('当前 Windows 用户登录后启动 VoxTower。'),
            value: launch ?? false,
            onChanged: launch == null
                ? null
                : (v) => changeStartup('launch', v),
          ),
          if (startupError != null) Text(startupError!),
        ],
        const Divider(),
        const Text(
          '客户端更新 · V$buildNumber',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const Text('GitHub · $releaseRepo'),
        if (Platform.isAndroid) Text('自动匹配安装包 · $platform'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('启动 VoxTower 时自动检查更新'),
          subtitle: const Text('直连 GitHub。下载后验证发布签名和文件完整性。'),
          value: automatic,
          onChanged: (v) {
            options.githubUpdates = v;
            options.autoFetch = false;
            unawaited(save());
            notifyListeners();
            if (v) unawaited(check());
          },
        ),
        if (automatic)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('自动下载新版'),
            subtitle: const Text('可能使用移动流量，安装前仍会确认。'),
            value: options.autoFetch,
            onChanged: (v) {
              options.autoFetch = v;
              unawaited(save());
              notifyListeners();
            },
          ),
        Text(note),
        Wrap(
          children: [
            TextButton(
              onPressed: busy ? null : () => check(),
              child: const Text('检查更新'),
            ),
            if (info != null && ready == null)
              TextButton(
                onPressed: busy ? null : () => check(download: true),
                child: const Text('下载更新'),
              ),
            if (ready != null)
              FilledButton(
                onPressed: busy ? null : install,
                child: Text(platform == 'windows' ? '安装到新目录' : '打开系统安装器'),
              ),
          ],
        ),
      ],
    ),
  );
}

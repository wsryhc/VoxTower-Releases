# Android 签名维护 · V38

## 先保住升级能力

Android 7～12L 使用旧证书，Android 13 及以上使用新发布证书和轮换记录。四种包必须保持同一包名、版本和签名配置。旧证书来自早期版本使用的调试密钥库，仍然需要严格保管。请勿分发 Flutter 输出目录中的中间 APK。

签名材料位于发布电脑当前 Windows 用户下。保留 `%USERPROFILE%\.android\debug.keystore` 和 `%USERPROFILE%\.android\VoxTower\` 完整目录。新密钥的本地口令受当前 Windows 用户保护，单独拷走 `password.dpapi` 无法保证换机可用。不要重新执行初始化，也不要将文件上传到 Git、网盘共享或 Release。

## 首次离线备份

在发布电脑上使用原 Windows 账号，连接安全的离线存储设备，在仓库根目录执行以下命令。把盘符和新目录名换成自己的，目标目录必须尚不存在。

```powershell
.\scripts\Backup-AndroidSigning.ps1 -Destination 'E:\VoxTower-Android-offline'
```

按提示输入两次独立强口令，20～128 位可打印 ASCII 字符，不含空格。脚本只读取原文件，使用 JDK 的 keytool 将新旧私钥分别用新口令封装为 `voxtower.p12` 和 `legacy.p12`，校验条目并复制 `signing.lineage`。确认提示完成后，分开保管三个文件和口令。请勿把口令写入脚本或命令历史。客户端的 .vtbackup 不包含发布密钥。

## 换机后演练

安装 JDK 17 和 Android SDK Build Tools 34 或更高版本。在干净机器上用可信的测试 APK 操作，只输出到临时目录，不覆盖正式包。以下命令在当前 PowerShell 进程暂时传递口令，完成后清理。

```powershell
$keys = 'E:\VoxTower-Android-offline'
$pass = Read-Host '离线备份口令' -AsSecureString
try {
    $env:VOXTOWER_ANDROID_PASSWORD = ([Net.NetworkCredential]::new('', $pass)).Password
    $env:VOXTOWER_ANDROID_LEGACY_PASSWORD = $env:VOXTOWER_ANDROID_PASSWORD
    .\scripts\Sign-Android.ps1 -KeyHome $keys -LegacyStore "$keys\legacy.p12" -InputApk '.\apps\client\build\app\outputs\flutter-apk\app-release.apk' -OutputApk "$env:TEMP\VoxTower-recovery-check.apk"
} finally {
    Remove-Item Env:\VOXTOWER_ANDROID_PASSWORD,Env:\VOXTOWER_ANDROID_LEGACY_PASSWORD -ErrorAction SilentlyContinue
    $pass.Dispose()
}
```

用 `apksigner verify --verbose --print-certs` 核对两个证书 SHA-256 指纹与原 V38 包一致。覆盖安装测试应在 Android 13 以上和旧系统各做一次，并核对收藏、登录和音频设置。验证失败时保留原应用和原密钥。

## 正常构建

在原发布电脑上运行 `.\scripts\Build-Android.ps1 -Preview`，核对 dist/V38-test 下四个 APK。只用于开发时运行 `.\scripts\Build-Android.ps1 -Development`，输出至独立的 android-development 目录。开发包不能替代已分发的正式包。轮换选项详见 [Android apksigner](https://developer.android.com/tools/apksigner)。

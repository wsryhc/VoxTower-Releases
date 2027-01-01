# 客户端更新与签名

## 发布身份

官方发布操作需要独立保管的 Ed25519 私钥。它能签发更新及本项目插件，不受服务器管理员密钥保护。请另行加密备份，限制文件访问。不要复制到服务器、源码仓库、网页目录或分发包。发布脚本支持通过 VOXTOWER_KEY_DIR 指向自己的密钥目录。

公钥固定在 apps/client/lib/publisher.dart，现有安装只认可该公钥。首次创建项目才使用 `node scripts/publish.cjs init`。已有公钥且找不到私钥时脚本会停止。丢失密钥需重新建立信任并向用户手动分发新版。插件签名方法见 [插件文档](plugins/README.md)。

## GitHub 发布流程

[VoxTower-Releases](https://github.com/wsryhc/VoxTower-Releases) 同时托管源码和发布包。首页通过正常 Git 提交维护。使用已登录的 Git Credential Manager，或在受保护的发布环境中提供 GH_TOKEN。不要把凭据写入命令或提交到仓库。Android 发布使用[签名轮换流程](scripts/ANDROID-SIGNING.md)。请保存新旧签名材料和轮换记录，分发时只使用脚本校验过的成品。

新版本必须递增 pubspec.yaml 与 verified.dart 的版本，核对网页、构建脚本、部署脚本和界面标识，并更新 scripts/release-notes.md。以下以 V39 为例。在项目根目录执行前先替换版本号。

使用 Inno Setup 7 编译中文安装向导。将 ISCC.exe 加入 PATH 或设置 ISCC_EXE 为完整路径。Build-Installer.ps1 仅使用本次公开的 Windows ZIP，并核对客户端与网页版本。安装程序随签名更新清单验证，目前没有 Authenticode 签名。安装版用 installed.ini 识别后续 EXE 更新，便携版仍获取 ZIP。

```powershell
.\scripts\Build-Local.ps1 -Android -SideBySide
.\scripts\Build-Public.ps1
.\scripts\Build-Installer.ps1
node scripts/publish.cjs release 39 dist/github-v39
$env:DART_EXE = 'C:\flutter\bin\cache\dart-sdk\bin\dart.exe'
node scripts/check-releases.cjs dist/github-v39
node scripts/github-release.cjs draft 39
# 确认仓库、发布说明与十四项附件（含插件教程和示例 ZIP）后执行
node scripts/github-release.cjs publish 39
node scripts/check-releases.cjs
# 再使用客户端镜像路径验证六个原生安装包
node scripts/check-releases.cjs --mirror
```

先将通过检查的源码提交并推送到公开 main 分支。V32 起发布脚本将该提交绑定到版本标签，准备草稿前须确认远程提交与本地一致。

V39 的插件示例 ZIP 应包括星波夜空、星屑图标、进出提示、制作工具和 wallpapers 横竖屏图。检查插件包时同时验证原生客户端的安装预览及旧图标包回退。

上传前脚本验证十二个文件的签名清单。发布前再次比对 GitHub 资产的大小与 SHA-256。首次安装从公开发布页手动下载。V28 起客户端使用最新稳定版的签名清单，按签名中的版本号下载对应安装包。V35 起可手动选择 GH-Proxy 镜像，默认仍用 GitHub。两条路径都验证同一份签名清单和文件哈希。未选择镜像时不会向第三方镜像发请求，更新不使用语音服务器。网页随站点更新。服务端和指南也在清单内，应用只请求适合自己的客户端。

## Android 单独构建

在项目根目录运行 `scripts/Build-Android.ps1`，首次构建前在 apps/client 执行 flutter pub get。脚本依次编译三个架构和通用版，Android Gradle 按 target-platform 排除依赖自带的其他架构库。每个 APK 都检查 Flutter、WebRTC、JNI 与降噪库。使用同一 versionCode，避免独立包与通用包之间的升级被判定为降级。上传前用 Android SDK 的 apksigner 检查所有包与旧版安装证书一致。发布脚本仅操作 wsryhc/VoxTower-Releases。

V31 起，发布脚本从已签名清单读取 issued，在内存中签发独立的 180 天 room-pass，无需公益口令，私钥留在本机。重试同一草稿必须保留原暂存目录和时间戳。服务器仅保存发布公钥。凭据不进客户端、部署包或源码仓库。文件可复制，不能证明下载来源。到期前发布新版本和新凭据，紧急时由管理员关闭公益开房。

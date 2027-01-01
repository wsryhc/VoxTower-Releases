<p align="center">
  <img src="docs/images/voxtower.webp" width="100%" alt="VoxTower — 和朋友一起，随时开麦。支持 Windows、Android 和 Web。">
</p>

<p align="center">
  <strong>VoxTower · 和朋友跨平台语音组队</strong><br>
  用 Windows 开临时房，朋友用手机或浏览器就能加入。想保留频道和消息，可以自建常驻服。
</p>

<p align="center">
  <a href="https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Setup-x64.exe"><strong>Windows 下载</strong></a>
  &nbsp; · &nbsp;
  <a href="https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-arm64-v8a.apk"><strong>Android 下载</strong></a>
  &nbsp; · &nbsp;
  <a href="https://voice.wsryhc.top/"><strong>网页版 ↗</strong></a>
</p>

<p align="center">
  <a href="GUIDE.md">指南</a> ·
  <a href="deploy/SELF-HOSTING.md">自建服务器</a> ·
  <a href="plugins/README.md">插件</a> ·
  <a href="https://github.com/wsryhc/VoxTower-Releases/releases">版本记录</a> ·
  <a href="LICENSE">许可</a>
</p>

## 第一次使用

- **加入朋友的房间**　用浏览器打开公网邀请链接，或在客户端点「加入临时房」粘贴完整链接。输入昵称，等房主批准。访客无需开房密钥。
- **临时组队**　在 Windows 上点「临时开房」。同一网络下打开「局域网开房」。跨网选「公网开房」，使用[官方公益凭据](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/WSRYHC.voxpass)或自建协调站的私人开房密钥。
- **加入常驻服**　点「常驻服务器」，填写地址、昵称和进入密码。收藏后下次可以直接连接。还没有服务器？[查看自建指南](deploy/SELF-HOSTING.md)。

临时房最多 **5 人（含房主）**，房主退出即解散。语音、文字和文件在成员之间直传，成员可能看到彼此的网络地址。网络限制导致无法直连时，可改用常驻服务器。常驻服支持 **20 人在线**，由服务器转发语音，保留频道、账号和最近消息。

## 通话和聊天

| 频道聊天 | 本地 AI 降噪 |
| :--- | :--- |
| [![组队文字频道、语音成员和聊天记录](docs/images/chat.webp)](docs/images/chat.webp) | [![麦克风增益、语音感应和本地 AI 降噪设置](docs/images/voice.webp)](docs/images/voice.webp) |
| 在语音频道里聊天，同时发图片、传小文件、回复消息或 @ 队友。每个人的音量和静音选择都可以单独保存。 | 自动模式会先评估设备性能。键盘声太明显时，可以调高语音感应门限，或在 Windows 上设置全局按住说话快捷键。 |

以上为网页端示例会话，点击图片可查看原图。另有 [手机浏览器界面](docs/images/phone.webp) 和 [服务器管理面板](docs/images/manage.webp)。

- **切换网络**　常驻通话中从 Wi-Fi 切到移动网络，可接回原频道。恢复后保持静音，准备好再开麦。
- **边玩边聊**　Windows 支持最小化到系统托盘、全局麦克风和扬声器快捷键，也能分享指定应用的声音。
- **V39 通话更新**　修复 Windows 单侧无声、扬声器静音和中文目录启动问题。Android 可[选择蓝牙通话或媒体输出](GUIDE.md#android-蓝牙耳机)，三端会记住手动设置的语音感应开关。
- **安全与备份**　[跨端加密迁移](GUIDE.md#v38--客户端安全与备份)、原生端升级前恢复点、插件停用、附件检查与 Android 签名轮换。
- **站点升级**　V38 核心可继续使用，仅需替换网页即可更新浏览器端。[升级说明](deploy/SELF-HOSTING.md#v39-升级和带宽保护)涵盖只换网页和更新完整部署包两种方式。
- **管理小队**　服主可以设置频道权限、分配身份组、查看流量和备份数据。小带宽站点可选 3 Mbps 预设或自定义出口带宽。

## 自定义外观与插件

[![星波夜空与星屑图标在常驻房间中的效果，模拟会话](docs/images/starwave.webp)](docs/images/starwave.webp)

可以在本机选择图片、调整配色、背景模糊和面板透明度。Windows 和 Android 还可以安装双图主题、49 个位置的图标包、语言包、进出提示音、频道音效和快捷回复。网页端可在「外观」里单独选择壁纸。

想试试图中的效果？解压示例 ZIP，先在「插件 → 从文件安装」导入 `starwave.voxpack`，再导入 `star-icons.voxpack`。网页用户可直接选择 wallpapers 里的图片。

[插件开发教程](plugins/README.md) · [下载示例 ZIP](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Plugin-Examples.zip)

## 下载与部署

| 平台 | 选择安装包 |
| --- | --- |
| Windows x64 | [EXE 安装程序](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Setup-x64.exe) 可选安装目录。使用 [便携 ZIP](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Windows.zip) 时，解压到新目录并运行 `Start-Local.cmd`。 |
| Android | 多数手机选 [ARM64](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-arm64-v8a.apk)，不确定选 [通用 APK](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android.apk)。另有 [ARMv7](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-armeabi-v7a.apk) 和 [x86_64](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-x86_64.apk)。 |
| 浏览器 | [打开网页版](https://voice.wsryhc.top/) 或直接访问朋友分享的站点。站点管理员可下载 [V39 网页包](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Web-V39.zip)。 |
| 自建服务端 | [Linux x64 / 宝塔](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Baota-linux-amd64.zip) · [Windows Server x64](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Server-Windows-x64.zip) · [安装、升级与恢复](deploy/SELF-HOSTING.md) |

> **已有用户请覆盖升级。** Android 请勿卸载或清除数据。Windows 安装程序尚无 Authenticode 签名，系统可能提示未知发布者。请从 [GitHub Releases](https://github.com/wsryhc/VoxTower-Releases/releases/latest) 的 **Assets** 下载安装包，源码压缩包中没有可执行程序。

[查看 V39 更新说明](https://github.com/wsryhc/VoxTower-Releases/releases/tag/v39) · [配置下载镜像](GUIDE.md#切换更新源) · [查看版本记录](GUIDE.md#版本记录)

## 源码与开发

[Flutter / Dart 客户端](apps/client) · [Go 服务端](server/core) · [信令协议](contracts/signaling.md) · [开发路线图](ROADMAP.md) · [构建与发布](RELEASE.md)

<details>
<summary><strong>从源码运行 VoxTower</strong></summary>

准备 Flutter 3.38.3、Dart 3.10.1 和 Go 1.24 或兼容版本。Windows 桌面构建还需要 Visual Studio C++ 构建工具和 Windows SDK。构建 Android 时准备好 Android SDK 与兼容的 JDK。

Windows 首次获取 Flutter 插件时需要创建符号链接。若出现 `Building with plugins requires symlink support`，请在允许的开发环境中启用 Windows 开发者模式或使用具备符号链接权限的构建环境，再运行 `flutter pub get`。只使用成品客户端无需配置开发环境。

在仓库根目录打开 PowerShell，运行以下命令构建 Windows 客户端、内置网页和本地核心。

```powershell
.\scripts\Build-Local.ps1
.\dist\VoxTower-local\Start-Local.cmd
```

自行开发 Android 版本使用 `.\scripts\Build-Android.ps1 -Development`，产物单独放在 android-development 目录。官方包的签名和密钥备份见[维护说明](scripts/ANDROID-SIGNING.md)。仅测试核心可运行以下命令。

```sh
cd server/core
go test ./...
go build .
```

各平台的图标资源已包含在源码中。需要调整标志时，可安装 Node.js 和 sharp 后运行 `node scripts/build-icons.cjs` 统一生成 Windows、Android 和网页图标。

开发和自建不需要官方发布私钥。提交问题时请删去邀请链接、IP、账号、密码、密钥和真实站点的配置。自行分发修改版请显著标注变更，配置独立的签名与更新来源。

V31 及更早版本的发布标签只包含说明文件，可单独查看 [V31 源码快照](https://github.com/wsryhc/VoxTower-Releases/tree/c6ec2353b8ee43a4420c0a7222e2bc82b42d5dd1)。从 V32 起，每次发布标签都包含对应源码。

</details>

## 许可范围

VoxTower 原创部分适用 [VoxTower 使用许可协议 1.1](LICENSE)。允许个人修改、免费分享和公益自建。分发时请保留许可与版权声明，修改版须标明变更。

| 使用方式 | 许可范围 |
| --- | --- |
| 租用云服务器开常驻服，向成员按月收取站点使用费 | 允许，可合理获利 |
| 为客户部署独立实例，收取安装配置、带宽和维护费 | 允许 |
| 转卖安装包、发行收费修改版、出售激活码或软件功能 | 未经书面授权不得进行 |
| 利用官方公益协调站或公益凭据向他人收费 | 未经书面授权不得进行 |
| 企业将软件用于内部办公或客服 | 须另获书面授权 |

本项目公开源码，保留商业使用限制。第三方组件沿用各自的许可，包括 [RNNoise](apps/client/native/rnnoise/COPYING) 和相关[版权声明](apps/client/native/notices/RNNoise.txt)。其他商业授权请联系维护者 [@wsryhc](https://github.com/wsryhc)。

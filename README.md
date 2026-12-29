# VoxTower

VoxTower 是面向游戏小队和朋友群的语音聊天软件。Windows 可以开临时房，Windows、Android 和浏览器都可以凭邀请加入。想保留频道、账号和聊天记录时，可以在自己的 Linux 或 Windows 服务器上运行常驻服。

**[下载最新版](https://github.com/wsryhc/VoxTower-Releases/releases/latest)** · [自建服务器](deploy/SELF-HOSTING.md) · [制作插件](plugins/README.md) · [使用指南](GUIDE.md) · [非商业许可](LICENSE)

> 源码公开，限非商业使用。允许个人修改、免费分享和公益自建。倒卖、收费托管和企业业务使用须事先获得权利人书面授权。修改版须标明变更，分发时保留许可和版权声明。

## 客户端下载

| 平台 | 安装方式 |
| --- | --- |
| [Windows x64 下载 ZIP](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Windows.zip) | 解压到新目录，退出旧客户端，运行 Start-Local.cmd。 |
| [Android ARM64 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-arm64-v8a.apk) | 大部分较新的安卓手机首选。 |
| [Android ARMv7 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-armeabi-v7a.apk) | 32 位 ARM 系统。 |
| [Android x86_64 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-x86_64.apk) | 适合 x86_64 模拟器或对应设备。 |
| [Android 通用 APK](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android.apk) | 在手机上打开 APK，按系统提示安装。测试版沿用旧版的本地调试签名证书。遇到签名冲突时请先联系发布者，避免卸载丢失数据。 |
| 网页端 | 访问所加入的 VoxTower 站点即可。 |

Windows 和 Android 客户端可以检查 GitHub 更新。网页由站点提供，随站点部署更新。请从发布页的附件下载可执行版本。V31 及更早的发布标签创建于源码合并之前，这些标签下的 Source code 压缩包只有说明文件。完整 V31 源码请从本仓库的 [main 分支](https://github.com/wsryhc/VoxTower-Releases/tree/main) 获取。

## 怎么选房间

| 使用场景 | 做法 | 语音传输 |
| --- | --- | --- |
| 临时组队 | Windows 开房，朋友打开邀请链接 | 成员间直连，严格 NAT 下可能失败，成员可能看到对方的网络地址 |
| 长期使用 | 自建常驻服，用地址、昵称和站点密码加入 | 服务端转发，带宽需求随发言者和听众人数增加 |

[Linux x64 部署包](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Baota-linux-amd64.zip) 和 [Windows Server x64 部署包](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Server-Windows-x64.zip) 均可选择只开临时协调站，或同时提供常驻频道和临时开房。自建站使用自己的私人开房密钥。

## 插件和源码

- [插件教程与示例](plugins/README.md) 支持主题、语言、提示语音、频道音效和快捷回复。也可以直接[下载 V31 示例包](https://github.com/wsryhc/VoxTower-Releases/releases/download/v31/VoxTower-Plugin-Examples.zip)。
- [客户端](apps/client) 使用 Flutter 和 Dart。[Go 服务端](server/core) 负责协调、频道管理和常驻语音转发。参见[信令协议](contracts/signaling.md)和[功能进度](ROADMAP.md)。
- [部署指南](deploy/SELF-HOSTING.md) 涵盖新装、升级与备份。已有站点升级前请先备份配置和数据。

### 从源码运行

准备 Flutter 3.38.3、Dart 3.10.1 和 Go 1.24 或兼容版本。Windows 桌面构建还需要 Visual Studio C++ 构建工具和 Windows SDK。构建 Android 时准备好 Android SDK 与兼容的 JDK。

Windows 首次获取 Flutter 插件时需要创建符号链接。若出现 `Building with plugins requires symlink support`，请在允许的开发环境中启用 Windows 开发者模式或使用具备符号链接权限的构建环境，再运行 `flutter pub get`。只使用成品客户端无需配置开发环境。

在仓库根目录打开 PowerShell，运行以下命令构建 Windows 客户端、内置网页和本地核心。

```powershell
.\scripts\Build-Local.ps1
.\dist\VoxTower-local\Start-Local.cmd
```

要同时生成 Android 安装包，使用 `.\scripts\Build-Local.ps1 -Android`。仅测试核心可运行以下命令。

```sh
cd server/core
go test ./...
go build .
```

开发和自建不需要官方发布私钥。提交问题时请删去邀请链接、IP、账号、密码、密钥和真实站点的配置。自行分发修改版请显著标注变更，配置独立的签名与更新来源。

## 许可范围

VoxTower 原创部分适用 [VoxTower 非商业使用许可协议 1.0](LICENSE)。该协议限制商业使用，不属于 OSI 定义的开源许可证。第三方组件保留各自的许可，包括 [RNNoise](apps/client/native/rnnoise/COPYING) 和相关[版权声明](apps/client/native/notices/RNNoise.txt)。商业授权请联系维护者 [@wsryhc](https://github.com/wsryhc)。

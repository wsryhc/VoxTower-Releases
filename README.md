# <img src="apps/client/assets/voxtower.png" width="44" alt=""> VoxTower

VoxTower 是面向游戏小队和朋友群的语音聊天软件。Windows 可以开临时房，Windows、Android 和浏览器都可以凭邀请加入。想保留频道、账号和聊天记录时，可以在自己的 Linux 或 Windows 服务器上运行常驻服。

**[下载最新版](https://github.com/wsryhc/VoxTower-Releases/releases/latest)** · [自建服务器](deploy/SELF-HOSTING.md) · [制作插件](plugins/README.md) · [使用指南](GUIDE.md) · [使用许可](LICENSE)

> **允许自建服务器收费托管。** 个人和企业均可出租自建常驻服、按月收费，并就带宽、存储、部署和运维获得合理利润。不得倒卖软件、对原有功能收费或转售官方公益资源。其他商业用途须另获书面授权。详见[使用许可第三、四条](LICENSE)。

## [V35 更新](https://github.com/wsryhc/VoxTower-Releases/releases/tag/v35)

- **可选更新源**　Windows 和 Android 在首页齿轮「启动设置与检查更新 → 客户端更新 → 更新源」选择「GitHub 官方源」或「GH-Proxy 镜像」。默认直连 GitHub，选择保存在本机。手动检查、启动检查和下载都使用所选来源。切换后点击「检查更新」即可。
- **镜像说明**　镜像由第三方 [GH-Proxy](https://gh-proxy.com/docs/github-accelerator) 提供，下载域名为 gh-proxy.org。镜像可见请求 IP、客户端版本和公开文件名，不会收到服务器密码、邀请或开房密钥。两种来源都验证发布签名与安装包 SHA-256。镜像可能同步延迟或暂时不可用，可切回官方源重试。网页随站点部署更新，不通过镜像更新。
- **加入与收藏**　Windows、Android 和网页统一使用「加入临时房」「添加服务器」和「服务器收藏」。访客只需邀请，不用填写开房密钥。
- **Windows 临时开房**　本地模式默认仅限本机，可打开局域网开房。公网模式中，「自建协调站」使用私人开房密钥，「官方公益协调站 · WSRYHC」使用独立的签名凭据。切换时会清空私人密钥输入框。
- **服务器管理**　原「权限管理」分为「常驻服务器设置」「频道与权限」「临时协调服务」「流量监控与带宽保护」。管理员可在「临时协调服务」查看临时房间统计。仅官方公益协调站显示公益开关与限制。
- **站点升级**　已有 V34 核心的站点只需将 [VoxTower-Web-V35.zip](https://github.com/wsryhc/VoxTower-Releases/releases/download/v35/VoxTower-Web-V35.zip) 中的 voxtower.js 和 index.html 更新到网页目录。V33 及更早版本请先备份再使用完整部署包。

## [V34 更新](https://github.com/wsryhc/VoxTower-Releases/releases/tag/v34)

- **切网恢复**　手机在 Wi-Fi 和移动网络间切换时可以接回原来的常驻频道，无需顶替登录。恢复后保持静音，请手动开麦。
- **启动设置**　可自动连接上次的常驻服。Windows 还可最小化到托盘、登录系统后自动启动。三个选项默认关闭。
- **站点管理**　支持备份、校验和恢复。出口带宽保护默认关闭，可选择 3 Mbps 预设或自定义，并在持续高负载时提醒管理员。

切网恢复需要同时更新客户端和服务端。已有站点请先备份，再升级完整部署包。详见[自建指南](deploy/SELF-HOSTING.md)。

## V33 更新

- **Windows 安装程序**支持选择目录、创建快捷方式和从系统设置卸载。安装版后续更新使用 EXE，便携版和旧版更新继续使用 ZIP。
- **手机导航**左上角打开频道或临时房信息，右上角打开成员列表。平板在空间允许时直接显示频道。
- **进出记录**在聊天顶部显示最新动态，点击查看本次连接的最近 100 条。记录成员加入、离开和可见语音频道切换，离开后清空，不影响聊天未读数。

## 房间与部署

[查看三端功能入口和各项管理操作](GUIDE.md#从哪里开房和管理服务器)。

- 临时房最多 **5 人（含房主）**，常驻服最多 20 人。五人直连时，每位发言者最多向其他四人各发一份音频。使用旧协调站时上限仍为 4 人。
- Windows、Android 和网页版统一使用紫色渐变底的白色声波标志。
- Linux 标准安装启用开机自启。运行 `systemctl is-enabled voxtower.service` 可查看设置。详见[自建与升级指南](deploy/SELF-HOSTING.md)。

## 客户端下载

| 平台 | 安装方式 |
| --- | --- |
| [Windows x64 下载 EXE 安装程序](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Setup-x64.exe) | 推荐。可选安装目录，从开始菜单或桌面快捷方式启动。 |
| [Windows x64 便携 ZIP](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Windows.zip) | 解压到新目录，退出旧客户端，运行 Start-Local.cmd。 |
| [Android ARM64 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-arm64-v8a.apk) | 大部分较新的安卓手机首选。 |
| [Android ARMv7 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-armeabi-v7a.apk) | 32 位 ARM 系统。 |
| [Android x86_64 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-x86_64.apk) | 适合 x86_64 模拟器或对应设备。 |
| [Android 通用 APK](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android.apk) | 在手机上打开 APK，按系统提示安装。测试版沿用旧版的本地调试签名证书。遇到签名冲突时请先联系发布者，避免卸载丢失数据。 |
| 网页端 | 访问所加入的 VoxTower 站点即可。 |

Windows 和 Android 客户端可以通过 GitHub 或手动选择的镜像检查更新。网页由站点提供，随站点部署更新。请从发布页的附件下载可执行版本。V31 及更早的发布标签创建于源码合并之前，这些标签下的 Source code 压缩包只有说明文件。[V31 源码快照](https://github.com/wsryhc/VoxTower-Releases/tree/c6ec2353b8ee43a4420c0a7222e2bc82b42d5dd1) 单独保留。从 V32 起，每次发布标签都包含对应源码。

## 怎么选房间

| 使用场景 | 做法 | 语音传输 |
| --- | --- | --- |
| 临时组队 | Windows 开房，朋友打开邀请链接 | 成员间直连，严格 NAT 下可能失败，成员可能看到对方的网络地址 |
| 长期使用 | 自建常驻服，用地址、昵称和站点密码加入 | 服务端转发，带宽需求随发言者和听众人数增加 |

[Linux x64 部署包](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Baota-linux-amd64.zip) 和 [Windows Server x64 部署包](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Server-Windows-x64.zip) 均可选择只开临时协调站，或同时提供常驻频道和临时开房。自建协调站使用自己的私人开房密钥。

## 插件和源码

- [插件教程与示例](plugins/README.md) 支持主题、语言、提示语音、频道音效和快捷回复。也可以直接[下载示例包](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Plugin-Examples.zip)。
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

各平台的图标资源已包含在源码中。需要调整标志时，可安装 Node.js 和 sharp 后运行 `node scripts/build-icons.cjs` 统一生成 Windows、Android 和网页图标。

开发和自建不需要官方发布私钥。提交问题时请删去邀请链接、IP、账号、密码、密钥和真实站点的配置。自行分发修改版请显著标注变更，配置独立的签名与更新来源。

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

# VoxTower 客户端下载

## V35 · 开房与服务器管理

- **可选更新源**　Windows 和 Android 在首页齿轮「启动设置与检查更新 → 客户端更新 → 更新源」选择「GitHub 官方源」或「GH-Proxy 镜像」。默认直连 GitHub，选择保存在本机。手动检查、启动检查和下载都使用所选来源。切换后点击「检查更新」即可。
- **镜像说明**　镜像由第三方 [GH-Proxy](https://gh-proxy.com/docs/github-accelerator) 提供，下载域名为 gh-proxy.org。镜像可见请求 IP、客户端版本和公开文件名，不会收到服务器密码、邀请或开房密钥。两种来源都验证发布签名与安装包 SHA-256。镜像可能同步延迟或暂时不可用，可切回官方源重试。网页随站点部署更新，不通过镜像更新。
- **加入与收藏**　Windows、Android 和网页统一使用「加入临时房」「添加服务器」和「服务器收藏」。访客只需邀请，不用填写开房密钥。
- **Windows 临时开房**　本地模式默认仅限本机，可打开局域网开房。公网模式中，「自建协调站」使用私人开房密钥，「官方公益协调站 · WSRYHC」使用独立的签名凭据。切换时会清空私人密钥输入框。
- **服务器管理**　原「权限管理」分为「常驻服务器设置」「频道与权限」「临时协调服务」「流量监控与带宽保护」。管理员可在「临时协调服务」查看临时房间统计。仅官方公益协调站显示公益开关与限制。
- **站点升级**　已有 V34 核心的站点只需将 [VoxTower-Web-V35.zip](https://github.com/wsryhc/VoxTower-Releases/releases/download/v35/VoxTower-Web-V35.zip) 中的 voxtower.js 和 index.html 更新到网页目录。V33 及更早版本请先备份再使用完整部署包。

VoxTower 是独立的语音聊天软件，支持常驻服务器和临时房。这里提供 Windows 和 Android 客户端、签名清单与版本说明。加入服务器需要向服主获取地址和凭据。

| 平台 | 安装方式 |
| --- | --- |
| [Windows x64 下载 EXE 安装程序](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Setup-x64.exe) | 推荐。可选安装目录，从开始菜单或桌面快捷方式启动。 |
| [Windows x64 便携 ZIP](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Windows.zip) | 解压到新目录，退出旧客户端，运行 Start-Local.cmd。 |
| [Android ARM64 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-arm64-v8a.apk) | 大部分较新的安卓手机首选。 |
| [Android ARMv7 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-armeabi-v7a.apk) | 32 位 ARM 系统。 |
| [Android x86_64 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-x86_64.apk) | 适合 x86_64 模拟器或对应设备。 |
| [Android 通用 APK](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android.apk) | 在手机上打开 APK，按系统提示安装。测试版沿用旧版的本地调试签名证书。遇到签名冲突时请先联系发布者，避免卸载丢失数据。 |
| 网页端 | 访问所加入的 VoxTower 站点即可。 |

临时房最多 5 人（含房主），公网房间以协调站容量为准。要使用五人房请使用 V32 或更高版本的客户端和核心。旧四人站仍可加入。

## 自建服务

[自建指南](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/SELF-HOSTING.md) · [Linux x64](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Baota-linux-amd64.zip) · [Windows Server x64](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Server-Windows-x64.zip)

可单独部署临时协调站，也可以运行带临时开房功能的常驻服。「自建协调站」使用私人开房密钥。「官方公益协调站 · WSRYHC」使用有效的签名凭据。访客只需房主分享的邀请。

## 更新

安装版从快捷方式启动时会一并提供本机网页，关闭客户端后自动停止随它启动的服务。请先退出旧版并关闭旧的本机服务窗口。使用 ZIP 请继续运行 Start-Local.cmd。

只需下载一个 APK。不确定选哪个时可用通用包。V28 更新到 V29 会下载通用包，V29 起后续更新会自动匹配当前运行架构。

从 V27 或更早版本升级时，请先手动下载一次。V28 起，可在首页点击「检查更新」，也可以开启启动检查和自动下载。客户端默认直连 GitHub，V35 起可以手动选择镜像。客户端验证发布者签名与安装包哈希，安装前由你确认。无法连接 GitHub 时仍可正常加入语音。

请在 [最新发布](https://github.com/wsryhc/VoxTower-Releases/releases/latest) 的 Assets 中选择对应平台的文件。[源码和构建方法](https://github.com/wsryhc/VoxTower-Releases) 见仓库首页。

## 使用许可

允许个人修改、免费分享和公益自建。个人和企业可以按月出租自建常驻服，就服务器、带宽、存储、代部署和运维收费并合理获利。不得倒卖软件、对软件本身或原有功能收费，也不得利用官方公益资源收费。其他商业用途须另获书面授权。分发时请保留随附的 [LICENSE](https://github.com/wsryhc/VoxTower-Releases/blob/main/LICENSE) 和版权声明，修改版须标明变更。

## V35 · 开房与服务器管理

- **可选更新源**　Windows 和 Android 在首页齿轮「启动设置与检查更新 → 客户端更新 → 更新源」选择「GitHub 官方源」或「GH-Proxy 镜像」。默认直连 GitHub，选择保存在本机。手动检查、启动检查和下载都使用所选来源。切换后点击「检查更新」即可。
- **镜像说明**　镜像由第三方 [GH-Proxy](https://gh-proxy.com/docs/github-accelerator) 提供，下载域名为 gh-proxy.org。镜像可见请求 IP、客户端版本和公开文件名，不会收到服务器密码、邀请或开房密钥。两种来源都验证发布签名与安装包 SHA-256。镜像可能同步延迟或暂时不可用，可切回官方源重试。网页随站点部署更新，不通过镜像更新。
- **加入与收藏**　Windows、Android 和网页统一使用「加入临时房」「添加服务器」和「服务器收藏」。访客只需邀请，不用填写开房密钥。
- **Windows 临时开房**　本地模式默认仅限本机，可打开局域网开房。公网模式中，「自建协调站」使用私人开房密钥，「官方公益协调站 · WSRYHC」使用独立的签名凭据。切换时会清空私人密钥输入框。
- **服务器管理**　原「权限管理」分为「常驻服务器设置」「频道与权限」「临时协调服务」「流量监控与带宽保护」。管理员可在「临时协调服务」查看临时房间统计。仅官方公益协调站显示公益开关与限制。
- **站点升级**　已有 V34 核心的站点只需将 [VoxTower-Web-V35.zip](https://github.com/wsryhc/VoxTower-Releases/releases/download/v35/VoxTower-Web-V35.zip) 中的 voxtower.js 和 index.html 更新到网页目录。V33 及更早版本请先备份再使用完整部署包。

- Windows 和 Android 请覆盖安装，保留现有收藏和设置。无需卸载或清除数据。
- EXE、ZIP 和 APK 的哈希包含在签名更新清单中。Windows EXE 暂无 Authenticode 签名，系统可能显示未知发布者。
- [自建指南](https://github.com/wsryhc/VoxTower-Releases/blob/main/deploy/SELF-HOSTING.md) · [插件教程](https://github.com/wsryhc/VoxTower-Releases/blob/main/plugins/README.md) · [使用许可 1.1](https://github.com/wsryhc/VoxTower-Releases/blob/main/LICENSE)。允许自建服务器收费托管，未经授权不得销售软件、对软件功能收费或利用官方公益资源收费。
- Windows 公益房主可手动下载独立的 WSRYHC.voxpass 后导入，仍在有效期的旧版签名凭据可继续使用。访客只需邀请链接。
- Android 安装一个 APK 即可。通常选择 arm64-v8a，旧 32 位系统选择 armeabi-v7a，模拟器可选 x86_64，不确定时用通用包。沿用测试版安装证书。

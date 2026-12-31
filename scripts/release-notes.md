## V38 · 客户端加密备份与服务器安全管理

本次同时更新 Windows、Android、网页和自建服务端，包含 V37 测试版的服务器改动。使用 V36 的用户可以直接升级。

### 下载与安装

| 平台 | 选哪个文件 |
| --- | --- |
| Windows x64 | [安装程序](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Setup-x64.exe) · [便携版](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Windows.zip) |
| Android | [ARM64](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Android-arm64-v8a.apk) · [ARMv7](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Android-armeabi-v7a.apk) · [x86_64](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Android-x86_64.apk) · [通用包](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Android.apk) |
| 自建服务器 | [Linux x64 / 宝塔](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Baota-linux-amd64.zip) · [Windows Server x64](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Server-Windows-x64.zip) · [独立网页](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Web-V38.zip) |

**保留原应用数据，直接覆盖安装。** 安卓手机通常选 ARM64，安装一个 APK 即可。Android 13 及以上采用轮换后的发布证书，旧系统继续使用原证书。遇到签名冲突，请先核对包的来源并保留原应用。Windows 安装程序没有 Authenticode 签名，系统可能提示未知发布者。

### 主要变化

- **换设备**　在首页打开「安全与备份」，用独立口令导出声音偏好、成员音量与收藏。登录密码默认不导出。Windows 和 Android 从 V38 开始，会在导入或应用内安装更新前保存本机设置恢复点。
- **插件与附件**　原生端支持逐个停用插件和只启用发布签名已验证的插件。网页可限制临时音效包。三端会检查危险文件名、常见程序和脚本特征以及图片尺寸。
- **应用更新**　增加版本回退拦截和安装前复核。Android 还会核对包名、版本与签名历史。
- **服务器管理**　在「服务器管理 → 安全与维护」查看状态、结束在线会话、设置维护模式或轮换管理员密钥。站长可启用动态验证码、凭据保护和加密备份。

### 站长升级

- **V36 或更早版本**　先备份数据和配置，再使用完整部署包。标准 Linux 站点在新包解压目录运行 `sudo bash update.sh`。重启将中断通话并结束临时房。请将备份口令及启用的主密钥单独保存。
- **已使用 V37 核心**　可保留原核心，同时替换网页的 `voxtower.js` 和 `index.html`，刷新后检查 Web V38 标记。
- **公益开房**　Windows 房主可单独下载并导入 WSRYHC.voxpass。仍在有效期内的旧签名凭据可继续使用，访客只需邀请链接。

[使用指南](https://github.com/wsryhc/VoxTower-Releases/blob/v38/GUIDE.md) · [自建与恢复](https://github.com/wsryhc/VoxTower-Releases/blob/v38/deploy/SELF-HOSTING.md) · [插件教程](https://github.com/wsryhc/VoxTower-Releases/blob/v38/plugins/README.md) · [插件示例](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Plugin-Examples.zip) · [使用许可](https://github.com/wsryhc/VoxTower-Releases/blob/v38/LICENSE)

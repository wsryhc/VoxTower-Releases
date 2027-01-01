## V39 · 耳机播放与语音感应

Windows 修复单侧无声、扬声器静音失效和中文目录启动问题。Android 增加蓝牙模式选择。三端都能记住语音感应开关。

### 下载与安装

| 平台 | 选哪个文件 |
| --- | --- |
| Windows x64 | [安装程序](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Setup-x64.exe) · [便携版](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Windows.zip) |
| Android | [ARM64](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Android-arm64-v8a.apk) · [ARMv7](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Android-armeabi-v7a.apk) · [x86_64](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Android-x86_64.apk) · [通用包](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Android.apk) |
| 自建服务器 | [Linux x64 / 宝塔](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Baota-linux-amd64.zip) · [Windows Server x64](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Server-Windows-x64.zip) · [独立网页](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Web-V39.zip) |

**保留原应用数据，直接覆盖安装。** 安卓手机通常选 ARM64，安装一个 APK 即可。Android 13 及以上采用轮换后的发布证书，旧系统继续使用原证书。遇到签名冲突，请先核对包的来源并保留原应用。Windows 安装程序没有 Authenticode 签名，系统可能提示未知发布者。

### 主要变化

- **Windows**　修复部分耳机只能听到右声道、关闭扬声器后仍有声音，以及安装或解压到中文路径后无法启动的问题。若两侧音量仍不一致，可在「设置 → 输出」点击「检查播放状态」。
- **Android**　新增自动、系统媒体输出和通话三种模式。蓝牙媒体模式下用耳机听、手机说。需要耳机麦克风时选择通话模式，进出语音时其他应用仍可能短暂外放或改变音质。首次进房后切换模式需要完全退出并重新打开应用。
- **Windows、Android 和网页**　普通开麦默认启用语音感应，按住说话默认关闭感应。进房仍然静音。旧版没有记录是否手动关闭过感应，升级后如需保持关闭，请在「设置 → 输入」关一次。此后切换频道和发言模式都会保留手动选择。
- **进房杂音**　Windows 和 Android 在新连接开始时短暂淡入，日常按住说话不额外等待。

### 站长升级

- **V36 或更早版本**　先备份数据和配置，再使用完整部署包。标准 Linux 站点在新包解压目录运行 `sudo bash update.sh`。重启将中断通话并结束临时房。请将备份口令及启用的主密钥单独保存。
- **已使用 V37 或 V38 核心**　可以只替换网页的 `voxtower.js` 和 `index.html`，刷新后检查 `Web V39`。完整包包含 V39 核心，更新核心前请安排停机。
- **公益开房**　Windows 房主可单独下载并导入 WSRYHC.voxpass。仍在有效期内的旧签名凭据可继续使用，访客只需邀请链接。

[使用指南](https://github.com/wsryhc/VoxTower-Releases/blob/v39/GUIDE.md) · [自建与恢复](https://github.com/wsryhc/VoxTower-Releases/blob/v39/deploy/SELF-HOSTING.md) · [插件教程](https://github.com/wsryhc/VoxTower-Releases/blob/v39/plugins/README.md) · [插件示例](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Plugin-Examples.zip) · [使用许可](https://github.com/wsryhc/VoxTower-Releases/blob/v39/LICENSE)

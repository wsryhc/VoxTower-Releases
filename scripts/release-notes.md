## V32 · 五人临时房与声波图标

- 临时房上限调整为 **5 人，含房主**。本机、局域网、私人公网协调站和公益站均适用。待审批和短时重连保留的席位计入上限。常驻服在线上限仍为 20 人。
- Windows、Android 和网页端按协调站实际容量显示人数。V32 客户端可以连接旧的四人站。要开五人房请升级房主客户端及实际使用的协调核心，建议访客同步升级。
- Windows、Android 和网页使用与左上角一致的紫底白色声波图标。更新后若仍显示旧图标，请重新固定任务栏快捷方式或刷新浏览器页面。
- Linux 标准安装默认开启自启。升级前备份配置和数据，在新部署包目录运行 `sudo bash update.sh`。可用 `bash update.sh --status` 查看自启和运行状态。升级会结束正在运行的临时房。
- [自建指南](https://github.com/wsryhc/VoxTower-Releases/blob/main/deploy/SELF-HOSTING.md) · [插件教程](https://github.com/wsryhc/VoxTower-Releases/blob/main/plugins/README.md) · [使用许可 1.1](https://github.com/wsryhc/VoxTower-Releases/blob/main/LICENSE)。允许自建服务器收费托管，未经授权不得销售软件、对软件功能收费或利用官方公益资源收费。
- Windows 公益房主可手动下载独立的 WSRYHC.voxpass 后导入，仍在有效期的 V31 签名文件可继续使用。访客只需邀请链接。
- Android 安装一个 APK 即可。通常选择 arm64-v8a，旧 32 位系统选择 armeabi-v7a，模拟器可选 x86_64，不确定时用通用包。沿用测试版安装证书。

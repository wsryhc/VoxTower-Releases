## V34 · 切网恢复与启动设置

- Windows、Android 和网页共用常驻服会话恢复。手机从 Wi-Fi 切到移动网络后，同一会话可以接回原有频道。恢复凭据仅保存在内存。账号仍须通过密码验证，其他设备不会自动顶替。恢复后保持静音，需要讲话时手动开麦。
- Windows 和 Android 在首页齿轮内设置「自动连接上次服务器」。先在 V34 成功登录一次并勾选记住密码。网页的开关在常驻服登录表单，只对同一浏览器、同一站点首页生效，带邀请或指定入口时不自动连。临时房不自动加入。
- Windows 的「最小化到系统托盘」和「开机自动启动」分别设置。单击托盘图标恢复，右键可退出。点窗口关闭按钮仍会退出。开机启动在当前用户登录 Windows 后生效。三个开关默认都关闭。
- 升级请直接覆盖安装。保留相同 Android 应用和安装证书，避免卸载或清数据。原生客户端以临时文件完成设置写入，并保留上一份可读的声音和启动设置，主文件损坏时尝试读取备用文件。收藏及受保护的密码仍在原有本机存储。
- 站点请使用完整 V34 部署包。标准 Linux 站先运行 `sudo bash backup.sh backup`，确认成功后再运行 `sudo bash update.sh`。管理员可在权限管理启用 3 Mbps 预设或自定义带宽。
- EXE、ZIP 和 APK 的哈希包含在签名更新清单中。Windows EXE 暂无 Authenticode 签名，系统可能显示未知发布者。
- [自建指南](https://github.com/wsryhc/VoxTower-Releases/blob/main/deploy/SELF-HOSTING.md) · [插件教程](https://github.com/wsryhc/VoxTower-Releases/blob/main/plugins/README.md) · [使用许可 1.1](https://github.com/wsryhc/VoxTower-Releases/blob/main/LICENSE)。允许自建服务器收费托管，未经授权不得销售软件、对软件功能收费或利用官方公益资源收费。
- Windows 公益房主可手动下载独立的 WSRYHC.voxpass 后导入，仍在有效期的 V31 签名文件可继续使用。访客只需邀请链接。
- Android 安装一个 APK 即可。通常选择 arm64-v8a，旧 32 位系统选择 armeabi-v7a，模拟器可选 x86_64，不确定时用通用包。沿用测试版安装证书。

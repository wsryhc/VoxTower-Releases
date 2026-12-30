# VoxTower 客户端下载

## V34 · 切网恢复与启动设置

- Windows、Android 和网页共用常驻服会话恢复。手机从 Wi-Fi 切到移动网络后，同一会话可以接回原有频道。恢复凭据仅保存在内存。账号仍须通过密码验证，其他设备不会自动顶替。恢复后保持静音，需要讲话时手动开麦。
- Windows 和 Android 在首页齿轮内设置「自动连接上次服务器」。先在 V34 成功登录一次并勾选记住密码。网页的开关在常驻服登录表单，只对同一浏览器、同一站点首页生效，带邀请或指定入口时不自动连。临时房不自动加入。
- Windows 的「最小化到系统托盘」和「开机自动启动」分别设置。单击托盘图标恢复，右键可退出。点窗口关闭按钮仍会退出。开机启动在当前用户登录 Windows 后生效。三个开关默认都关闭。
- 升级请直接覆盖安装。保留相同 Android 应用和安装证书，避免卸载或清数据。原生客户端以临时文件完成设置写入，并保留上一份可读的声音和启动设置，主文件损坏时尝试读取备用文件。收藏及受保护的密码仍在原有本机存储。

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

可单独部署临时协调站，也可以运行带临时开房功能的常驻服。自建站使用自己的私人开房密钥。公益开房另需有效的签名凭据。访客只需房主分享的邀请。

## 更新

安装版从快捷方式启动时会一并提供本机网页，关闭客户端后自动停止随它启动的服务。请先退出旧版并关闭旧的本机服务窗口。使用 ZIP 请继续运行 Start-Local.cmd。

只需下载一个 APK。不确定选哪个时可用通用包。V28 更新到 V29 会下载通用包，V29 起后续更新会自动匹配当前运行架构。

从 V27 或更早版本升级时，请先手动下载一次。V28 起，可在首页点击「检查更新」，也可以开启启动检查和自动下载。客户端直连 GitHub，验证发布者签名与安装包哈希，安装前由你确认。无法连接 GitHub 时仍可正常加入语音。

请在 [最新发布](https://github.com/wsryhc/VoxTower-Releases/releases/latest) 的 Assets 中选择对应平台的文件。[源码和构建方法](https://github.com/wsryhc/VoxTower-Releases) 见仓库首页。

## 使用许可

允许个人修改、免费分享和公益自建。个人和企业可以按月出租自建常驻服，就服务器、带宽、存储、代部署和运维收费并合理获利。不得倒卖软件、对软件本身或原有功能收费，也不得利用官方公益资源收费。其他商业用途须另获书面授权。分发时请保留随附的 [LICENSE](https://github.com/wsryhc/VoxTower-Releases/blob/main/LICENSE) 和版权声明，修改版须标明变更。

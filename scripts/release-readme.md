# VoxTower 客户端下载

## V39 · 耳机播放与语音感应

- **Windows**　修复部分耳机只能听到右声道、关闭扬声器后仍有声音，以及安装或解压到中文路径后无法启动的问题。若两侧音量仍不一致，可在「设置 → 输出」点击「检查播放状态」。
- **Android**　新增自动、系统媒体输出和通话三种模式。蓝牙媒体模式下用耳机听、手机说。需要耳机麦克风时选择通话模式，进出语音时其他应用仍可能短暂外放或改变音质。首次进房后切换模式需要完全退出并重新打开应用。
- **三端语音感应**　普通开麦默认启用语音感应，按住说话默认关闭感应。进房仍然静音。旧版没有记录是否手动关闭过感应，升级后如需保持关闭，请在「设置 → 输入」关一次。此后切换频道和发言模式都会保留手动选择。
- **进房杂音**　Windows 和 Android 在新语音连接建立时短暂淡入，按住说话时不会反复触发。

## V38 · 客户端安全与备份

**换设备前**，退出通话，在 Windows 或 Android 首页打开「启动设置与检查更新 → 安全与备份」。网页从首页进入「安全与备份」。输入独立口令并重复一次，导出 `.vtbackup`。口令至少 12 个字符、最多 256 字节，忘记后无法找回。请把口令和文件分开保管。备份由客户端本地加密，文件上限 2 MiB。

| 场景 | 处理方式 |
| --- | --- |
| 迁移到新设备 | 可带走声音偏好、成员音量和静音、服务器收藏。默认不带密码。设备选择、快捷键、插件、图片、聊天和管理员密钥不随文件迁移。只导入自己创建的文件。 |
| 导入收藏 | 导入关闭自动连接。原生端保留其他收藏，同站有密码的记录会覆盖本机登录信息。网页须另行勾选才会读写当前站点的保存密码。**不要把含其他站点密码的备份交给不信任的网页**，解密发生在该网页运行环境。 |
| 在原电脑或手机上恢复 | 原生端可手动保存一个恢复点。导入、从 V38 及以上版本发起应用内安装前都会更新它。恢复会替换收藏、声音、设备、快捷键和成员音量，关闭自动连接。恢复点绑定本机，不能恢复旧版程序。第一次从旧版本升级请保留原应用数据。 |
| 清理设备 | 「清除登录密码」保留收藏地址，原生端同时移除本机恢复点。网页仅清除当前站点的登录密码。已导出的备份需自行保管或删除。 |

**插件和附件**　Windows 和 Android 的插件设置中可以单独停用插件，或者启用「仅启用发布签名已验证的插件」。网页的相应开关用于临时音效包。三端在临时房和常驻服检查文件名、常见程序与脚本特征、PNG/JPEG 格式和尺寸。压缩包、文档等需谨慎处理，客户端不会检查压缩包内部内容。

**更新**　Windows 和 Android 记录已验证的新版本，拦截更新源回退，交给安装器前再次核对安装包。Android 还会核对包名、版本和证书历史。Android 13 及以上使用轮换后的发布证书，Android 7～12L 保留旧证书以兼容覆盖升级。安装遇到冲突请先保留数据并核对来源。Windows 安装器没有购买代码签名证书。

## 服务器安全与维护（V37 起）

解压后用 Start-Local.cmd 启动。管理员连接 V37 或更新的常驻服，在「服务器管理 → 安全与维护」查看运行状态、在线会话、维护开关和密钥轮换。动态验证码只在站长配置后填写。

### V36 外观与提示音

![VoxTower 星波夜空主题和星屑图标，模拟会话](https://raw.githubusercontent.com/wsryhc/VoxTower-Releases/v39/docs/images/starwave.webp)

- **三端外观**　首页点调色板或「外观」即可选本地图片，也可只换配色。支持背景定位、暗色遮罩、模糊、面板和消息气泡透明度。设置只在本地保存。
- **Windows 与 Android**　支持横竖屏双图主题、49 个可替换图标位置和成员进出提示。安装前可预览主题和图标。个人背景优先，想看完整主题可选「使用插件原样」并保存。
- **体验示例**　下载 [插件示例 ZIP](https://github.com/wsryhc/VoxTower-Releases/releases/download/v39/VoxTower-Plugin-Examples.zip)，解压后在「插件 → 从文件安装」分别选择 `starwave.voxpack` 和 `star-icons.voxpack`。试用过旧图标包的用户请再次导入，确认替换。可选的 `arrival.voxpack` 会替换当前提示音包。
- **网页用户**　在首页「外观」或「设置 → 外观」中选择图片。示例 ZIP 的 wallpapers 目录提供横竖屏原图。浏览器不安装主题和图标包。
- **站点升级**　使用同版完整部署包。Linux 标准安装在解压目录运行 `sudo bash update.sh`。升级前另存数据和配置，重启会中断通话。备份口令和启用的主密钥请单独保存。

### 下载与升级

VoxTower 是独立的语音聊天软件，支持常驻服务器和临时房。这里提供 Windows 和 Android 客户端、签名清单与版本说明。加入服务器需要向服主获取地址和凭据。

| 平台 | 安装方式 |
| --- | --- |
| [Windows x64 下载 EXE 安装程序](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Setup-x64.exe) | 推荐。可选安装目录，从开始菜单或桌面快捷方式启动。 |
| [Windows x64 便携 ZIP](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Windows.zip) | 解压到新目录，退出旧客户端，运行 Start-Local.cmd。 |
| [Android ARM64 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-arm64-v8a.apk) | 大部分较新的安卓手机首选。 |
| [Android ARMv7 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-armeabi-v7a.apk) | 32 位 ARM 系统。 |
| [Android x86_64 下载](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android-x86_64.apk) | 适合 x86_64 模拟器或对应设备。 |
| [Android 通用 APK](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Android.apk) | 在手机上打开 APK，按系统提示安装。Android 13 起使用轮换后的发布证书。遇到签名冲突时请先联系发布者，避免卸载丢失数据。 |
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

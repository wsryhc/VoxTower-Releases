# VoxTower V36 自建指南

## 选择部署方式

[Linux x64 部署包](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Baota-linux-amd64.zip) · [Windows Server x64 部署包](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Server-Windows-x64.zip) · [客户端](https://github.com/wsryhc/VoxTower-Releases/releases/latest)

两个压缩包都带网页、Nginx 配置和本指南。只下载服务器对应的一个包，部署在自己控制的机器上。自建协调站自动生成私人开房密钥，无需公益开房凭据。已有站点请先查看[升级说明](#v36-升级和带宽保护)。

| 你想实现的功能 | 选用模式 | 公网端口 |
| --- | --- | --- |
| Windows 房主临时开房，把邀请发给朋友 | Temporary 协调站 | TCP 443、UDP 3478 |
| 固定地址、频道、账号、权限、消息及语音分发，也可开临时房 | Station 常驻服 | TCP 443、UDP 3478、UDP 18988 |

临时房最多 5 人（含房主），待审批和短时重连保留位计入上限。V36 客户端可连接旧四人站。公网五人房需要升级协调站核心，本机及局域网模式需要升级房主的 Windows 客户端和随附核心。常驻服上限仍为 20 人。

临时协调站负责网页、邀请、连接协商和 STUN。语音、聊天和文件在成员间直连，成员可能互相看到网络地址。建立连接后还有心跳和重连流量。这里不提供 TURN 音频中继，严格 NAT 或封锁 UDP 的网络可能无法直连。常驻频道由服务器转发语音，上传带宽消耗会随发言人数和听众增加。需要两种功能时只装 Station。

**首次安装**　[准备域名和网络](#1-准备域名和网络) → [Linux 与宝塔](#2-linux-x86_64-和宝塔) 或 [Windows Server](#3-windows-server-x64) → [配置反向代理并验收](#4-接通-nginx-并验收)

**日常维护**　[备份与恢复](#备份验证与恢复) · [旧站升级](#5-旧站升级和恢复) · [托管许可](#自建服务器可以收费吗)

## 协调服务与开房权限

一个核心可以同时提供常驻服务器和临时协调服务。公益开房和私人开房共用协调服务，分别使用签名凭据和私人开房密钥，无需另装一套程序。只有官方公益协调站提供「允许公益开房」及「公益开房限制」。自建协调站请使用「公网开房 → 自建协调站」。只部署临时协调服务时没有常驻管理面板。

下文的「服务器管理」在V34 客户端中叫「权限管理」，旧版在同一操作菜单中选择具体项目。新界面兼容 V34 核心。

## V36 升级和带宽保护

**已运行 V34 或 V35 核心**　下载 [VoxTower-Web-V36.zip](https://github.com/wsryhc/VoxTower-Releases/releases/download/v36/VoxTower-Web-V36.zip)，先备份旧网页，再将 voxtower.js 和 index.html 依次替换到当前网页目录。标准 Linux 路径是 /opt/voxtower/web/。不需要更换核心、重启服务或重新配置 Nginx。刷新首页确认显示 Web V36，若仍显示旧版，请检查浏览器与反向代理缓存。新版网页首页会显示「外观」入口。图片、图标和个人配色保存在使用者设备上，无需为主题开放上传目录。

**V33 及更早版本或需要完整升级**　仅更新网页不会补齐旧核心缺少的切网恢复和带宽保护。先安排维护窗口，备份与完整升级可能中断通话，临时房需要重新创建。

在标准 Linux 常驻服上，将 V36 完整部署包解压到网站目录以外的独立目录，在该目录运行以下命令。首次安装按后文的安装步骤操作。

```bash
sudo bash backup.sh backup
# 确认输出 Backup ID，再执行升级
sudo bash update.sh
bash update.sh --status
```

升级后刷新首页确认 Web V36。管理员进入「服务器管理 → 流量监控与带宽保护 → 出口带宽保护与告警」，选择 3 Mbps 预设或自定义 0.5～1000 Mbps 并保存。默认关闭，配置持久保存在本站，重新打开概览可查看最近采样和启动后峰值。

- 保护开启后，每两秒按出口设置的 80% 减去常驻语音和临时协调流量，分配网页与附件的共享下载额度，最低保留 16,000 字节/秒供传输继续。官方公益协调站仍保留原有网页限速。高负载时分块下载可能提示稍后重试，旧版不分块下载需要新版客户端。保护不改语音码率，不限制其他软件和 Nginx 缓存直接发出的流量，无法保证整台机器始终低于设定值。
- 连续三次采样达到 80% 时向在线管理员提示并记录服务日志。连续三次低于 65% 后解除高负载状态，告警间隔最短一分钟。统计包括核心计数的常驻语音 UDP、常驻 WebSocket、临时房信令、内置 STUN 和由限速处理器发送的网页，不含协议额外开销。运行独立纯临时站时没有常驻管理面板。
- Windows、Android 和网页需更新到 V36。先以账号或游客加入常驻语音，再让手机切换网络，观察电脑成员列表及恢复后的双向语音。恢复时保持静音。不要勾选顶替登录来测试自动恢复。

## 备份验证与恢复

标准 Linux 常驻服执行 `sudo bash backup.sh backup` 会短暂停服，完成后恢复原有运行状态。备份存放在 `/var/backups/voxtower/备份ID/`。目录中有 station.zip、node.env、host.key 和服务单元副本。备份包含账号、密码验证信息、管理员密钥和聊天数据，**未加密**，请保存在私有目录并另做安全的异机备份。不要放到网页目录或提交到 GitHub。备份不会自动清理，需自行管理保留数量。

```bash
# 把 BACKUP_ID 换成实际输出的 ID。验证不需要停服
sudo bash backup.sh verify BACKUP_ID
# 下行仅在确实需要回退站点数据时使用
sudo bash backup.sh restore BACKUP_ID --confirm
```

恢复先校验备份并在新目录试读。停服后尝试备份当前数据，保留原目录并切换到恢复副本。若旧库已损坏无法生成新快照，仍保留原目录。原服务运行时，重启健康检查失败会尝试回退。恢复会回到备份时的账号、密码、权限、消息和未过期附件，临时房、待续传片段和过期附件不会恢复。域名、系统服务、host.key 和 Nginx 等机器配置不会自动替换，换机时另行核对。请只恢复自己信任的备份，校验码用于检查文件损坏。

Windows 服务器请先停止原服务，在解压目录用 PowerShell 操作。示例使用私有数据目录，目标 ZIP 和恢复目录均需是新路径。

```powershell
$root = Join-Path $env:LOCALAPPDATA 'VoxTower-Server\voice.example.com'
.\voxtower-core.exe -station-dir "$root\station" -backup "$root\before-v36.zip"
.\voxtower-core.exe -verify-backup "$root\before-v36.zip"
.\voxtower-core.exe -restore "$root\before-v36.zip" -station-dir "$root\restored"
```

将示例域名换为自己的域名。还需另存站点 host.key 和启动参数。确认新目录无误后，停服并将原 station 目录改名留存，再将 restored 改名为 station，按原方式启动。

## 自建服务器可以收费吗？

可以。按[使用许可第三条](https://github.com/wsryhc/VoxTower-Releases/blob/main/LICENSE)，个人和企业可以出租自己管理的常驻服或独立实例，向成员按月收取站点服务费，并就带宽、存储、代部署和运维获得合理利润。也可以受托在客户的服务器上安装和配置 VoxTower。

例如，会员到期后可以停止其访问你托管的服务器。不得借此限制用户自行安装软件、收取软件激活费或出售原有功能。收费服务请使用自己或客户的基础设施，不得利用官方公益协调站和公益凭据收费。企业办公等其他商业用途仍需另获书面授权。

## 1. 准备域名和网络

1. 用独立子域名，以下把 `voice.example.com` 全部替换为你自己的小写域名。先配置 A 记录直指公网 IPv4，等解析生效。建议先关闭 CDN 代理。为这个域名配置 Nginx 站点和有效的 HTTPS 证书，使用默认 443 端口。申请证书如需 HTTP 验证，另放行 TCP 80。
2. 在云安全组、系统防火墙中放行上表端口。有路由器时将相应的 TCP 和 UDP 端口原样映射到这台机器。Nginx 和核心运行在同一机器，核心只监听本机 HTTP 127.0.0.1:18987，请勿将它暴露到公网。
3. 部署文件和数据放在网站根目录之外。检查端口没有被其他服务占用。下面 Linux 和 Windows 二选一，然后完成第 4 节。

## 2. Linux x86_64 和宝塔

需要 systemd、bash、unzip、curl 和可用的 sudo 权限。用宝塔文件管理上传 ZIP 到个人主目录，或在服务器终端下载。以下使用新的空目录，已上传可跳过 curl。

```bash
mkdir -p ~/voxtower-v33
cd ~/voxtower-v33
curl -fL https://github.com/wsryhc/VoxTower-Releases/releases/download/v33/VoxTower-Baota-linux-amd64.zip -o server.zip
unzip server.zip
```

### A. 只开临时协调站

```bash
sudo bash install.sh --temporary voice.example.com
sudo systemctl status voxtower.service --no-pager
```

执行第 4 节后，私下查看 `sudo cat /etc/voxtower/host.key`。只给可信的房主使用。Windows 客户端选择「临时开房 → 公网开房 → 自建协调站」，填 `https://voice.example.com` 和私人开房密钥。开房后只把邀请链接发给朋友。Android、网页和 Windows 访客粘贴完整邀请即可。

### B. 开常驻服并保留临时开房

```bash
sudo bash install.sh --station voice.example.com
sudo systemctl status voxtower.service --no-pager
```

执行第 4 节后，在私人终端分别查看初始进入密码和管理员密钥。请勿将输出截图发到群里。

```bash
sudo cat /var/lib/voxtower/password.txt
sudo cat /var/lib/voxtower/admin.key
```

普通用户只需要 HTTPS 地址、昵称和进入密码。站长注册或登录时填写管理员密钥并选择绑定账号。登录后从频道栏打开「服务器管理」，在「常驻服务器设置」修改常驻服务器进入密码，在「临时协调服务」修改私人开房密钥。两者独立。更新进入密码后，请同步更新本地收藏。启用新私人密钥后它优先于原 host.key，保留原文件以供启动。临时房的开法见 A。

如需更换 UDP 端口，首次安装时可在域名后加 STUN 端口，常驻服还可再加媒体端口，例如 `--station voice.example.com 3479 18989`。已安装可编辑 `/etc/voxtower/node.env` 的 VOX_STUN_PORT 和 VOX_MEDIA_PORT。常驻服默认从域名解析媒体 IPv4，如内网解析与外网不同，设置 VOX_MEDIA_IP 为实际公网 IPv4。修改后同步调整防火墙，执行 `sudo systemctl restart voxtower.service`。

### 重启后会自动启动吗？

Linux 标准安装会执行 `systemctl enable voxtower.service`。无论安装的是临时协调站还是常驻服，系统重启时都会尝试启动同名服务。常驻频道和账号从磁盘恢复，正在进行的通话会断开，临时房需要重开。通过终端直接运行核心不会自动注册开机启动。

在服务器上执行以下两条命令，依次查看开机自启和当前状态。

```bash
systemctl is-enabled voxtower.service
systemctl is-active voxtower.service
```

持久自启且当前正在运行时，应分别显示 `enabled` 和 `active`。V36 包的解压目录也可执行 `bash update.sh --status` 查看。普通升级沿用现有设置，不会强行开启已手动关闭的自启。

若显示 `disabled`，希望启用自启并立即启动时运行 `sudo systemctl enable --now voxtower.service`。若显示 `not-found`，请核对安装方式和服务名。启动失败时查看 `sudo journalctl -u voxtower.service -b -n 50 --no-pager`。若本机健康检查正常而域名打不开，另查宝塔 Nginx 是否随系统启动。

## 3. Windows Server x64

解压到 `C:\VoxTower`，在 PowerShell 进入该目录。以下命令只运行一种。请用固定的普通用户账号运行。启动脚本默认在前台运行，关闭窗口或按 Ctrl+C 会停服。需要开机启动时，在任务计划程序中以同一账号运行对应命令，并设置正确的工作目录。

**只开临时协调站**

```powershell
Set-Location C:\VoxTower
.\Start-Server.ps1 -Mode Temporary -Domain voice.example.com
```

**开常驻服并保留临时开房**

```powershell
Set-Location C:\VoxTower
.\Start-Server.ps1 -Mode Station -Domain voice.example.com
```

如果系统阻止下载的脚本，先核对来源和脚本内容，确认可信后在文件属性里解除该脚本的锁定。可选参数有 `-StunPort 3478`、常驻服专用的 `-MediaPort 18988` 和 `-MediaIP 公网IPv4`。追加 `-Check` 可只检查启动参数。

在运行账号的 `%LOCALAPPDATA%\VoxTower-Server\voice.example.com\` 中查看 host.key。常驻服还会创建 station 目录，里面有 password.txt 和 admin.key。请限制该目录的读取权限。完成下一节后按第 2 节 A 或 B 的客户端步骤使用。

## 4. 接通 Nginx 并验收

宝塔打开「网站 → 对应域名 → 设置 → 配置文件」。在现有 HTTPS 的 `server { ... }` 内、所有 location 块外加入对应系统的一行。保留已有证书和 HTTPS 跳转。已有该行时不要重复添加。包里的 nginx.conf 是站点片段，不可覆盖 Nginx 主配置。

Linux 使用

```nginx
include /opt/voxtower/nginx.conf;
```

Windows 使用

```nginx
include C:/VoxTower/nginx.conf;
```

在宝塔测试配置、保存并重载 Nginx。独立 Linux Nginx 可用 `sudo nginx -t && sudo nginx -s reload`。Windows 在 Nginx 安装目录先运行 `.\nginx.exe -t`，成功后执行 `.\nginx.exe -s reload`。

- 在服务机访问 `http://127.0.0.1:18987/healthz`，再用手机流量访问 `https://voice.example.com/healthz`，都应返回 ok。打开域名首页检查 Web V36。
- 临时站用 Windows 在公网开房，用手机流量打开邀请，双方批准、互发文字并检查双向语音。纯临时站不能常驻登录。
- 常驻服用两台设备加入同一频道，相互说话。退出重进后确认频道、账号和消息保留。
- 502 先查本机健康检查和进程。网页能开却连不上时，核对域名与 HTTPS、[WebSocket 升级头](https://nginx.org/en/docs/http/websocket.html)以及 /v1/events 和 /v1/station 的转发。片段已用 X-Real-IP 覆盖外部传入值。若前置代理，需先按可信代理地址段恢复访客 IP。
- 只有语音不通时，检查 UDP 放行、映射及媒体地址，HTTP 健康检查不能验证 UDP。Linux 查日志可用 `sudo journalctl -u voxtower.service -n 50 --no-pager`。

## 5. 旧站升级和恢复

升级会短暂断线并结束临时房。先安排停服窗口，在无写入时做完整备份或磁盘快照。保留旧程序、Nginx 片段、配置、密钥和数据。不要把备份放入网站目录。

- Linux 标准部署备份 /etc/voxtower、/var/lib/voxtower、/opt/voxtower 和 /etc/systemd/system/voxtower.service。确保原服务正在运行且健康，在新解压目录执行 `sudo bash update.sh`。只更新程序与内置网页，保留原模式、账号和密码。不要重跑 install.sh。旧站若缺少真实 IP 转发，请对照包内 nginx.conf 在 /opt/voxtower/nginx.conf 的两个 WebSocket 块内各保留一条 `proxy_set_header X-Real-IP $remote_addr;`，测试通过后重载。
- Windows 停止旧程序，备份用户数据和程序目录，另解压新包，保留自己的 Nginx 配置。用原账号、原域名和相同模式启动，检查 Nginx include 路径。
- 完成后重复第 4 节。自行托管网页的站点同时更新 web 目录。若需回退，先停服，恢复同一次备份的程序、配置和数据后再启动。

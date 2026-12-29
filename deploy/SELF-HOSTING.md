# VoxTower V33 自建指南

### 从 V32 更新网页

V33 的进出记录由客户端生成。V32 核心、数据库、Nginx 和域名配置均可沿用。使用[网页独立包](https://github.com/wsryhc/VoxTower-Releases/releases/download/v33/VoxTower-Web-V33.zip)，解压到临时目录。先备份原网页，再依次替换站点的 `voxtower.js` 和 `index.html`。标准宝塔部署的目录为 `/opt/voxtower/web/`，请保留原文件的读取权限。强制刷新确认显示 **Web V33**。只替换网页无需重启，已经打开的页面需刷新后生效。若要从更早版本升级核心，请按完整包流程操作。

[Linux x64 部署包](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Baota-linux-amd64.zip) · [Windows Server x64 部署包](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Server-Windows-x64.zip) · [客户端](https://github.com/wsryhc/VoxTower-Releases/releases/latest)

两个压缩包都带网页、Nginx 配置和本指南。只下载服务器对应的一个包，部署在自己控制的机器上。自建站自动生成自己的私人开房密钥，无需公益站凭据。已有站点请直接看第 5 节。

| 你想实现的功能 | 选用模式 | 公网端口 |
| --- | --- | --- |
| Windows 房主临时开房，把邀请发给朋友 | Temporary 协调站 | TCP 443、UDP 3478 |
| 固定地址、频道、账号、权限、消息及语音分发，也可开临时房 | Station 常驻服 | TCP 443、UDP 3478、UDP 18988 |

临时房最多 5 人（含房主），待审批和短时重连保留位计入上限。V33 客户端可连接旧四人站。公网五人房需要升级协调站核心，本机及局域网模式需要升级房主的 Windows 客户端和随附核心。常驻服上限仍为 20 人。

临时协调站负责网页、邀请、连接协商和 STUN。语音、聊天和文件在成员间直连，成员可能互相看到网络地址。建立连接后还有心跳和重连流量。这里不提供 TURN 音频中继，严格 NAT 或封锁 UDP 的网络可能无法直连。常驻频道由服务器转发语音，上传带宽消耗会随发言人数和听众增加。需要两种功能时只装 Station。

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

执行第 4 节后，私下查看 `sudo cat /etc/voxtower/host.key`。只给可信的房主使用。Windows 客户端在「临时开房 → 公网开房」选择自建协调站，填 `https://voice.example.com` 和私人开房密钥。开房后只把邀请链接发给朋友。Android、网页和 Windows 访客粘贴完整邀请即可。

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

普通用户只需要 HTTPS 地址、昵称和进入密码。站长先注册并登录自己的账号，再在权限管理中验证管理员密钥，今后使用该账号管理。管理面板可修改进入密码和私人开房密钥，修改后同步更新本地收藏。启用新私人密钥后它优先于原 host.key，保留原文件以供启动。临时房的开法见 A。

如需更换 UDP 端口，首次安装时可在域名后加 STUN 端口，常驻服还可再加媒体端口，例如 `--station voice.example.com 3479 18989`。已安装可编辑 `/etc/voxtower/node.env` 的 VOX_STUN_PORT 和 VOX_MEDIA_PORT。常驻服默认从域名解析媒体 IPv4，如内网解析与外网不同，设置 VOX_MEDIA_IP 为实际公网 IPv4。修改后同步调整防火墙，执行 `sudo systemctl restart voxtower.service`。

### 重启后会自动启动吗？

Linux 标准安装会执行 `systemctl enable voxtower.service`。无论安装的是临时协调站还是常驻服，系统重启时都会尝试启动同名服务。常驻频道和账号从磁盘恢复，正在进行的通话会断开，临时房需要重开。通过终端直接运行核心不会自动注册开机启动。

在服务器上执行以下两条命令，依次查看开机自启和当前状态。

```bash
systemctl is-enabled voxtower.service
systemctl is-active voxtower.service
```

持久自启且当前正在运行时，应分别显示 `enabled` 和 `active`。V33 包的解压目录也可执行 `bash update.sh --status` 查看。普通升级沿用现有设置，不会强行开启已手动关闭的自启。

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

- 在服务机访问 `http://127.0.0.1:18987/healthz`，再用手机流量访问 `https://voice.example.com/healthz`，都应返回 ok。打开域名首页检查 Web V33。
- 临时站用 Windows 在公网开房，用手机流量打开邀请，双方批准、互发文字并检查双向语音。纯临时站不能常驻登录。
- 常驻服用两台设备加入同一频道，相互说话。退出重进后确认频道、账号和消息保留。
- 502 先查本机健康检查和进程。网页能开却连不上时，核对域名与 HTTPS、[WebSocket 升级头](https://nginx.org/en/docs/http/websocket.html)以及 /v1/events 和 /v1/station 的转发。片段已用 X-Real-IP 覆盖外部传入值。若前置代理，需先按可信代理地址段恢复访客 IP。
- 只有语音不通时，检查 UDP 放行、映射及媒体地址，HTTP 健康检查不能验证 UDP。Linux 查日志可用 `sudo journalctl -u voxtower.service -n 50 --no-pager`。

## 5. 旧站升级和恢复

升级会短暂断线并结束临时房。先安排停服窗口，在无写入时做完整备份或磁盘快照。保留旧程序、Nginx 片段、配置、密钥和数据。不要把备份放入网站目录。

- Linux 标准部署备份 /etc/voxtower、/var/lib/voxtower、/opt/voxtower 和 /etc/systemd/system/voxtower.service。确保原服务正在运行且健康，在新解压目录执行 `sudo bash update.sh`。只更新程序与内置网页，保留原模式、账号和密码。不要重跑 install.sh。旧站若缺少真实 IP 转发，请对照包内 nginx.conf 在 /opt/voxtower/nginx.conf 的两个 WebSocket 块内各保留一条 `proxy_set_header X-Real-IP $remote_addr;`，测试通过后重载。
- Windows 停止旧程序，备份用户数据和程序目录，另解压新包，保留自己的 Nginx 配置。用原账号、原域名和相同模式启动，检查 Nginx include 路径。
- 完成后重复第 4 节。自行托管网页的站点同时更新 web 目录。若需回退，先停服，恢复同一次备份的程序、配置和数据后再启动。

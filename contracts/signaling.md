# 临时房信令 v0

客户端连接站点根路径下的 `/v1/events`。每个 WebSocket 对应一名参与者。跨网需通过 HTTPS 和 WSS。开发机默认绑定 127.0.0.1。

每帧一个 UTF-8 JSON 对象。客户端只传目标 `to`，来源 ID 由服务器填充。当前版本把建房、兑换和事件合并到一个有状态连接，避免跨请求携带房主凭据。V16 支持短时恢复，不能使用成员 ID 或邀请代替恢复凭据。

| 动作 | 客户端发送 | 服务端响应 |
|---|---|---|
| 检测公网 | `{"type":"probe"}` | 公网模式返回 `ready`、`origin`、`stun` 后关闭连接，不建房、不读取密钥 |
| 公网建房 | `{"type":"create","name":"小满","hostKey":"..."}` | 只通过 WSS 发送。失败返回 host_key 或 room_limit，成功返回 created，密钥不回传 |
| 建房 | `{"type":"create","name":"小满"}` | created，包含 id、invite 和可选 stun |
| 加入 | `{"type":"join","name":"阿岚","invite":"..."}` | waiting，房主收到 request 和 id、name |
| 审批 | `{"type":"accept","to":"..."}` 或 reject | 新人收到 joined 和每位原成员的 peer，原成员收到 offerTo，拒绝时返回 error |
| 协商 | offer、answer 或 ice，携带 to 与 data | 目标收到同类型、发送者 id 和 data。data 为标准 SDP 描述或候选对象 |
| 轮换邀请 | `{"type":"renew"}` | renewed 包含新 invite，旧链接失效，不清退已申请成员 |
| 退出 | leave 或正常关闭 | 其余成员收到 left。房主离开则全部收到 ended |

既有成员给新成员发起 offer 并创建可靠有序的 text 数据通道。收到远端描述前先缓存候选。临时消息只发已连通的成员，发送成功只表示本地通道已接受。每条最多 1000 个 UTF-16 代码单元，内存最多保留 120 条。

邀请使用 24 个安全随机字节编码为 32 位 URL 安全字符串，有效期 15 分钟。邀请片段由网页在启动前移出地址栏，用户确认后才通过 WebSocket 发送。房主审批与更新邀请按当前连接身份校验。错误帧为 `{"type":"error","code":"invite"}`。常见错误有 invite、name、duplicate、full、rejected、forbidden 和 desktop_only。

V32 最多 5 名成员，包含房主、待审批者和短时重连保留位。`preview`、`created`、`joined`、`resumed` 和 `full` 错误通过 `capacity` 返回实际容量。旧核心仅在预览提供容量，其余事件未携带时按 4 人处理。官方客户端只在 Windows 桌面版提供建房。服务端拒绝带浏览器 Origin 的建房请求，无法据此验证任意原生软件的操作系统。公开运营前仍需独立账户授权、限额和审计。

## V16 临时房预览与恢复

- 另开连接发送 `{"type":"preview","invite":"..."}`，有效时收到 `preview` 后关闭。仅返回房主昵称 `name`、含待审批的占用人数 `occupied`、上限 `capacity` 和邀请剩余毫秒 `remaining`。失效返回 `invite` 错误，房主暂时掉线返回 `recovering`。预览不占位、不触发审批。
- 发送 create 或 join 时携带 `recover: true`。仅 created、joined 或 resumed 会向本人下发独立的 `resume` 随机凭据。仅房主会在 created、renewed、resumed 收到当前邀请与剩余毫秒。凭据仅在内存中，禁止写入链接、日志或持久存储。
- 异常断线后，服务端保留已批准席位 20 秒。客户端打开同一站点的新连接，局域网继续核验证书，发送 `{"type":"resume","resume":"..."}`。成功收到 resumed 并轮换凭据，此前连接作废。浏览器和局域网访客入口不能恢复房主席位。主动 leave 不保留席位。超时触发 left 或 ended。无效恢复请求返回 expired。
- 双方都支持恢复时，offerTo 和 peer 携带本次配对标识 `link`。后续 offer、answer、ice 必须原样携带该字段。发送 `{"type":"retry","to":"...","link":"..."}` 只重建对应配对。重建后丢弃旧协商消息。若对方为旧版，协商帧省略 link，不启用逐人重试。
- 恢复后重新建立点对点连接，恢复方保持麦克风关闭。旧数据通道上的附件共享失效，不回放断线期间的消息。正常关闭房间或重启服务会清空所有成员的恢复资格。

## V10 成员操作

临时房的戳一戳通过目标成员的可靠数据通道发送。二进制帧首字节为 2，之后是 1～160 个码点的单行 UTF-8 正文。昵称取自当前对端连接，提醒不进入频道记录。

常驻服通过 `/v1/station` 通信。V14 的 `welcome.voiceTools` 为真时启用语音频道设置。管理员发送 `createVoice` 或 `configureVoice`，携带 `channel` 和 `rule`。规则含 `capacity`（0 跟随站点，1～20 限制频道人数）、`broadcast`（仅管理员发布）和 `temporary`（仅创建时选择）。创建临时频道时可带 `publish`，创建者自动加入。每次 `state.voiceRules` 是以频道名为键的完整快照，缺失或 null 按默认规则处理。`voices` 继续使用字符串列表。旧版仍可使用原来的 `add` 和 `remove`。

服务器统一校验加入、移动、修改容量与发布权限。最后一人离开后回收临时语音频道，重启只恢复常驻频道。连到旧服务端时保留原有增删操作。

`welcome.memberTools` 表示支持新版成员操作。成员列表的 `member` 标识一次登录，`seat` 标识一次语音入座，切换频道会使旧座位失效。下列命令均携带目标昵称 `to` 和列表中的 `member`。

| type | 其他参数 | 结果 |
| --- | --- | --- |
| info | 无 | 单独返回 member、在线秒数 seconds、到服务器的往返毫秒数 rtt。仅本人或管理员收到 ip |
| poke | text | 只向目标发送 name 和 text。发送方间隔 5 秒，接收方间隔 3 秒。禁言期间不可发送 |
| eject | seat | 管理员让普通成员离开语音，保留文字会话 |
| kick | 无 | 管理员断开普通成员的登录，允许其再次加入 |

IP 取自服务端看到的对端地址。本机回环反代需由受信的 Nginx 覆写 `X-Real-IP`。登录 IP 不进入成员列表和历史消息。

## V17 聊天

常驻服 login 发送 `chat:true` 订阅跨频道 activity。welcome 返回 `chatTools:true` 和 `self`（本次登录的公开成员 ID）。历史和实时消息新增 id、owner、sent（Unix 秒）、reply、edited、removed 和 pinned。旧消息升级时仅补 id，不为它认领作者身份。消息体和附件标识只发给当前频道接收者。

发送 message 可带 reply，引用只能指向同一频道中仍存在且未撤回的消息。edit、recall、pin 和 unpin 携带 channel 和 id，edit 另带 text。更新通过 update 的 item 替换原行。服务端从连接取得登录身份。其他频道仅接收 activity 的 channel、id、new、mention、removed。旧客户端通过 history 重新同步。撤回仅保留占位信息，并撤销文件访问。

临时房在现有有序数据通道中以首字节 3 标记聊天控制帧，其余为 UTF-8 JSON 数组。双方声明 `["chat/1"]`，不支持时回退普通文字。后续数组为 [操作, 序号字符串, 正文, 引用标识]。操作可为 send、edit 或 recall。接收方用当前对端 ID 和序号组成唯一标识，拒绝修改其他人的消息。临时房不通过协调服务存储文字或同步本机置顶。

## V21 频道整理和本机成员偏好

常驻服在 `welcome` 返回 `layoutTools: true` 时，管理员可以发送 `layout`。旧核心缺少标志时客户端不显示管理入口。变更后向全体在线成员发送 `state`，增加可选的 `topics` 和 `linkedText` 两个映射。缺失或 null 表示空映射。

| 字段 | 含义 |
| --- | --- |
| `kind` | `text` 或 `voice` |
| `channel` | 对应类别的现有频道名 |
| `position` | 同类列表中的目标下标，从 0 开始。第 0 项固定，其他项不能移入第 0 位 |
| `text` | 文字频道填最多 96 个字符的单行说明，语音频道填关联的文字频道名称。空串清除 |

`topics` 用文字频道名查说明，`linkedText` 用语音频道名查目标文字频道名。点击关联入口走原有的 `text` 操作。排序和关联不修改权限、成员位置、订阅或历史。删除频道时同步清理关联，临时语音频道不写入磁盘。

个人音量与本机静音只保存在客户端，未新增此类协议字段。每次收到可订阅的成员音轨时，按服务器地址、本机昵称和对方昵称查询偏好。临时房访客增加邀请区分。协议中的 `member` 和 `seat` 只在当前登录或当前语音连接有效，不作为跨登录的存储键。

## V22 常驻服账号与权限

- login 保留 name、password 和可选 adminKey，新增 mode（guest 默认、register、login）与 secret（个人密码）。welcome.accessTools 和 registered 表示服务端能力和本次身份。重连时已注册用户走 login。不要记录登录包或 secret。
- state 按观看者过滤，新增 categories、private、locked、group 和 permit。频道键由 text 或 voice、一个冒号及完整频道名构成。members 增加 registered 与 group。text 和 voice 可携带 secret 校验频道密码，解锁只在本次连接有效。被拒绝返回 warning，登录拒绝或封禁返回 denied。
- 管理员请求 control 读取 accounts、groups、access、bans、audit。accounts 映射用户名到组，access 仅返回密码存在标志。group 用 name 和 permit，dropGroup 用 name，assign 用 to 和 group，空组代表普通成员。权限项为 moderate、chat、broadcast、listenOnly、readOnly、noFiles、noPoke。
- access 提交 kind、channel、category、private、allowed（组名列表）、secret（留空不改）和 reset（取消密码）。默认文字频道不能设密码或私密。成员或规则变动后服务端重算访问权限和语音发布资格。
- ban 使用 to、在线目标的 member、hours（0 表示永久）、reason 和 blockIP（默认 false）。unban 使用 id。until 和日志 at 为 Unix 秒。服务端直连时读对端 IP，经回环反代时读 X-Real-IP。

## V23 个人账号与游客规则

- welcome 新增 accountTools 与 hasRecovery。state 与 control 新增 guests、closed。guests 为空表示正常聊天，limited 禁止附件和戳一戳，listen 额外禁止发言和发送文字，members 拒绝游客。closed 控制自助注册。access 的 members 为 true 且 private 为 true 时，所有注册成员均有资格访问该频道，频道密码仍需单独验证。
- 登录后使用 type 为 account 的单请求单响应操作。客户端一次仅发一个请求，响应 type 为 accountResult，成功返回 mode，失败返回 error。upgrade 使用 secret 注册当前昵称。change 使用 current、secret 验证并更换密码。backup 验证 current 后签发个人恢复码。issue、revoke 使用 to 指定管理员临时码的目标。policy 使用 guests 和 closed。只有 backup 和 issue 会把明文 code 返回给当前请求连接。
- 找回密码用独立登录交换，login 的 mode 为 recover，提供 name、password、code、secret 新密码。成功返回 recovered 并结束连接，不会转成登录会话。失败返回 denied。使用成功会清除个人恢复码和临时码，并断开原账号会话。
- 个人恢复码可用到被替换、消费或改密。临时码另有 15 分钟有效期。账号和管理日志不写入明文密码或恢复码。不得记录原始请求和响应。

## V24 管理员与站点策略

- welcome.managementTools 声明支持，bound 表明本人当前是否已绑定。login 的 register、login 和 account 的 upgrade 可带 bindAdmin。仅在服务器已验证管理员密钥且注册身份验证成功时绑定。旧客户端未发送此标志时不会创建新绑定。绑定后客户端清除内存中的管理员密钥，重连时使用账号认证。正常改密保留绑定，恢复重置、解绑和服务端密钥轮换使绑定失效。
- control.overview 添加管理员账号名单、在线与语音统计、注册和频道概览所需的计数、附件占用和策略，只有管理员能读取。state.limits 返回 lines、minutes、quota、uploadsOff。state.archived 返回对当前成员可见的归档频道键。归档文字只允许管理员阅读，归档语音不允许加入。归档不替代备份。
- account 增加 unbind（to、重新验证的 adminKey）、archive 和 restore（to 为带类型前缀的频道键）、content（limits）。解绑会断开目标会话。缩短历史时立即应用于存档并刷新订阅者。管理日志导出复用管理员已有的 control.audit，客户端直接生成 UTF-8 JSON。

## V25 已读、接替与语音恢复

- 客户端在 login 中发送 syncRead=true，并启用聊天协议。welcome.readTools 表示服务端支持，只有 registered=true 才启用账号同步。旧客户端、旧服务器及游客沿用本地进度。首次建立位置使用当时历史末尾。
- state.inbox 按文字频道名给出新增可读频道的未读索引。仅在登录、解锁、重新获得访问权限等情况下发送。缺失的键不表示清空。history.inbox 为当前频道的单个索引。每个索引包含 latest（末条 ID，空频道为空字符串）、gap（位置已超出保留范围）和 items（按时间顺序排列的 id、mention 对）。不包含其他频道正文、已撤回消息或本人账号的消息。跨会话识别回复不会授予编辑权。
- 客户端发送 `{"type":"read","read":{"大厅":"消息ID"}}`，一次最多 12 个频道。核心复核当前权限、是否已建立索引及消息所属频道，仅使用仍保留的 ID 在本频道向前推进。频道删除清理位置。进度随存档保存，断开时和周期任务也会刷新。其他成员不会收到阅读回执。
- 仅 login 的 mode=login 可显式传 takeover=true。验证账号和本站密码后才允许接替同一注册账号，结束旧会话。新会话不继承语音连接。自动重连和收藏不保留接替选项。
- 常驻服恢复语音时在 voice 请求中带当前 seat 和频道名。服务端忽略座位或频道已经变化的恢复请求。正常手动加入可不传 seat。客户端在语音上行失败或所有链路失败时延时复核，先静音，再请求重建连接。单轮最多尝试两次。

## V26 附件和管理

- welcome.partTools 为 true 时启用分块附件。state.limits 和 control.overview.limits 新增 fileMiB（2、5、10）及 membersUpload。旧存档按 2 MiB 处理，旧管理端未发 fileMiB 时保留两项当前值。旧客户端仍可走原有 2 MiB 协议。大附件拒绝整包下载。
- 上传沿用 upload，携带 mode=part、id、channel、text、size、digest、offset、data。id 是本连接的传输编号，text 是文件名，digest 是完整文件的 SHA-256 小写十六进制。offset 从 0 开始，data 是最多 49152 字节的 Base64，除末块必须满块。核心每块检查权限、频道和偏移量。part 响应带 id、下一 offset，最终落盘且消息保存后返回 done=true。失败返回 error。cancelUpload 携带 id 取消暂存。每连接只有一个上传，45 秒无新块、切换频道或断开都会清理。
- 下载使用 download 携带 mode=part、id、file、channel、offset。每次请求重新核对权限和有效期，part 响应带 id、file、size、本块起始 offset、data。第一块提供 digest，接收端核对大小和完整摘要后交给预览或保存。客户端暂停发请求即可停止下载。此协议不支持跨会话续传。
- control.overview.health 仅管理员可见。seconds 为运行秒数，rx、tx 为常驻服语音 UDP 端口自启动累计接收和发送字节，inBps、outBps 为最近采样区间比特每秒，slow 为信令往返延迟至少 250 ms 的人数，reserved 为在途上传总预留字节。不记录媒体内容。

## V27 频道委派、流量、续传和分发

- welcome.channelTools 表示服务端支持 access.managers 身份组列表。省略字段保留原委派，显式空列表清除。state.managed 只提供当前已获权且可访问的频道，语音成员 delegated 表示本人可对该成员执行受限操作。quiet 与 eject 检查 member 和 seat，localQuiet 随离开频道清除。角色不授予受限频道访问权。control.overview.health.days 为最近 30 个运行日的 UTC 日期及 rx、tx 字节。
- welcome.resumeTools 表示支持断点。part 上传非末块确认返回 receipt。掉线后在同账号或同游客名、同一频道完成授权，发原 upload/part 的 id、name 对应的 text、size、digest、offset，resume 携带回执，不带 data。服务端确认后返回 resumed 和最新 offset。下载继续请求原文件的下一偏移即可。所有操作复用文件策略。暂存占用配额，断点有效期最多 5 分钟，进程重启清理。不要记录回执。
- V28 停用 /?vtRelease 更新入口。原生应用从 https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/release.json 取清单，文件按已签名版本下载。网页通过 HEAD / 获取 X-VoxTower-Web 数字版本号。清单与插件分别对前缀 VoxTower/release/1 或 VoxTower/pack/1、单个零字节及原始负载签名。原生客户端只接受高于运行版本的更新，检查签名、长度及 SHA-256。

## V31 公益临时房

- create 增加 community 布尔值。仅连接到已允许公益开房的官方公益协调站时，非浏览器房主可带 community=true 与 pass 字符串开房。pass 为完整 vox-room-pass-1 JSON（最多 4096 字节），不得同时传非空 hostKey。使用发布公钥验签，消息为 VoxTower/room-pass/1、零字节和原始负载。校验 origin、scope=temporary:create、issued 和 expires（Unix 秒），最多 180 天，容忍签发时钟快 300 秒。拒绝旧口令和旧版文件。私人密钥只在 community=false 或省略时验证。邀请和恢复消息中不返回凭据。preview、created、joined、resumed 的 community 表示房间类型，ready 的同名字段表示是否开放。
- 错误码包括 community_off、community_key、community_expired、community_full、rate_limit、proxy_ip、community_timeout。公益凭据只代表公共开房资格，不登录账号。
- 管理员 control.overview.coordination 和 health.days 提供站点计数器及日报。account 新增 mode=serverPassword、hostSecret 和 community，须重新验证 adminKey。前两项以 secret 传新值，后一项以 closed 暂停或启用新建。

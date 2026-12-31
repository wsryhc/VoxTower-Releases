# VoxTower 插件开发教程

用一个 `.voxpack` 文件给小队分享主题、图标、语言、提示音、频道音效或快捷回复。Windows 和 Android 可以直接安装。网页端可以在「外观」里保存个人背景和配色，也能临时导入频道音效，不安装主题和图标包。

> 请先安装 V36 或更新的客户端。V35 只支持旧版配色主题和三种提示音。解压 [V38 示例合集](https://github.com/wsryhc/VoxTower-Releases/releases/download/v38/VoxTower-Plugin-Examples.zip) 后，Windows 和 Android 可分别导入 starwave.voxpack 和 star-icons.voxpack。网页端可以直接选 wallpapers 目录的图片。

[下载教程与示例 ZIP](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Plugin-Examples.zip) · [下载客户端](https://github.com/wsryhc/VoxTower-Releases/releases/latest)

[文件格式](#平台和文件格式) · [安装与移除](#安装试用和移除) · [插件示例](#六类插件示例) · [制作图片主题](#从图片制作主题) · [图标包](#图标包) · [制作音效包](#把自己的-wav-制作成插件) · [发布前检查](#发布前检查)

## 第一次制作，先试快捷回复

1. 用文本编辑器新建 `squad.voxpack`，粘贴下方内容，按 UTF-8 保存。Windows 请确认文件名末尾没有多余的 `.txt`。
2. 打开 VoxTower，在「设置 → 插件 → 从文件安装」选中这个文件。确认安装后打开聊天区的快捷回复，选一句，检查它是否出现在草稿中。
3. 修改 `replies` 里的文字，保存后重新安装。把做好的单个 `.voxpack` 发给朋友，对方就能使用。每台设备独立安装，不需要服务器、账号密钥或应用源码。

```json
{
  "api": 1,
  "kind": "quick-replies",
  "name": "小队集合",
  "replies": ["我到了。", "等我两分钟。"]
}
```

## 平台和文件格式

每个 `.voxpack` 都是一个 UTF-8 JSON 文件，最大 1 MiB。Windows 和 Android 使用相同格式，网页没有插件安装入口，可以从音效板临时读取频道音效包。

## 如何识别签名

V38 起，Windows 和 Android 可按类别暂停、重新启用或移除插件。打开「仅启用发布签名已验证的插件」会暂停未签名的插件，保留原文件。网页在「安全与备份」中设置，仅影响临时音效导入。测试自制包时请检查来源、内容和指纹，严格模式下可使用下方已签名的示例。未签名包不能直接替换已验证的包。

带签名的组队信号（`board-signed.voxpack`）可以用来验证安装提示。Windows 和 Android 在安装及重新加载时检查签名，网页只在临时导入音效包时检查。签名有效显示「发布签名已验证」，签名损坏或来自其他密钥会拒绝。原有未签名的纯数据包可继续使用，界面会注明未签名。请核实未签名文件来源。

制作自己的插件时，直接编辑未签名的示例。只有发布者能生成客户端信任的官方签名。请勿修改带签名的封装、索取发布密钥或把任何密码放进插件。

## 安装、试用和移除

1. 把 Windows 完整包解压到固定目录。首次可运行 `Register-Packs.cmd` 并按 Y，同意为当前账户关联 .voxpack。移动客户端后需重新运行。也可以右键文件，选择打开方式并指向 `client/voxtower.exe`。如果 Windows 已记住其他打开方式，请在默认应用中切换。
2. Android 从文件管理器打开下载的文件，选择 VoxTower。下载站建议使用 MIME `application/vnd.voxtower.pack`。部分文件管理器仅给出内部编号，系统可能不会推荐应用。
3. 任一原生端均可点首页插件图标（默认是拼图），或在房间里打开「设置 → 插件 → 从文件安装」。核对包名、类别和替换提示后点击确认。每类同时保留一个，安装不同类别不会互相覆盖。用户取消或格式错误时保留旧包。
4. 在同一面板点删除即可移除并恢复内置设置。Windows 双击可能打开第二个客户端，切回原窗口会重新读取。插件跟随本机应用数据保存，不经服务器同步。若保留 V10 的旧快捷回复，移除文件包后会恢复旧版内容，也可以单独删除旧版。

## 六类插件示例

所有类型都需要 `api`、`kind`、`name`，再加表格中的第四个字段。只接受对应字段。名称为 1～32 个 Unicode 码点，不能全为空白。所有包只提供数据，宿主不会加载脚本、DLL、远程资源或自动发送消息。

| 示例 | kind | 第四个字段 | 体验方法 |
| --- | --- | --- | --- |
| 星波夜空（`starwave.voxpack`） | theme | data | 横竖屏双图、独立面板透明度、发言高亮 |
| 星屑（`star-icons.voxpack`） | icons | data | 覆盖首页、频道、成员、聊天和设置等 49 个位置 |
| 进出房提醒（`arrival.voxpack`） | sounds | data | 点击试听成员进出提示，安装时会替换旧提示包 |
| 暮色紫（`night.voxpack`） | theme | data | 观察聊天背景、侧栏和主要按钮 |
| 繁体中文（`language.voxpack`） | language | data | 看首页、频道、通话栏和设置标签 |
| 轻提示（`chimes.voxpack`） | sounds | data | 点对应事件试听，再切换麦克风或接收戳一戳 |
| 快捷回复（`replies.voxpack`） | quick-replies | replies | 点聊天区闪电图标，选择一句填入草稿，手动发送 |
| 组队信号（`board.voxpack`） | soundboard | data | 安装后从音效板点击发送，网页点「导入 WAV 或音效包」 |

### 频道音效包

先按后文保存打包脚本，然后在同一目录运行 `node pack-audio.cjs soundboard my.voxpack 收到 收到.wav 集合 集合.wav`。输出文件必须是新文件。用自己有权分发的 WAV，每个音效最多 15 秒，16 位 PCM、单或双声道、8～48 kHz。建议短音效使用 16 kHz 单声道，包含 Base64 后整个包不能超过 1 MiB。

包头使用 `api=1`、`kind=soundboard`、`name`。第四个字段 `data` 使用音效标题作为键，完整 WAV 的 Base64 作为值。标题最多 32 个字符，一个包 1～12 条。客户端验证整个包，任意一条无效都会拒绝导入。不要给提示语音包的事件键添加音效，提示语音只在本机播放。

Windows 和 Android 安装后单独显示在音效板中，移除该插件不会删除用户自己导入的 WAV。网页刷新后清空，临时导入和单条 WAV 共用 12 个位置。可以用 Windows 已配置的音效快捷键触发播放。

### 主题

```json
{"api":1,"kind":"theme","name":"暮色紫","data":{"background":"#181427","panel":"#28203e","accent":"#c6acff"}}
```

主题既可以只改配色，也可以带静态壁纸。安装时可以预览，取消不会覆盖旧主题。个人图片和配色优先于插件。打开「外观与背景」，选择「使用插件原样 → 保存」可清掉覆盖项。「恢复默认 → 保存」清除个人图片和配色，暂停使用主题包，保留独立图标包和语音包。移除图标包可恢复内置图标。

#### 从图片制作主题

把 `make-style.cjs`、`sky.webp`、`portrait.webp` 和下面的 `style.json` 放在同一文件夹。在安装了 Node.js 的电脑上打开此文件夹，运行 `node make-style.cjs style.json my-theme.voxpack`。工具不会覆盖同名文件。只给朋友发送生成的 `.voxpack`，不需要发送原图。只准备一张图时删掉另一个图片字段。

```json
{
  "kind": "theme",
  "name": "我的夜空",
  "data": {
    "desktop": "sky.webp", "mobile": "portrait.webp",
    "background": "#0F1331", "panel": "#101432", "accent": "#C9BDFF",
    "text": "#F6F4FF", "speaking": "#86EFFF",
    "position": 70, "shade": 29, "blur": 0,
    "sidebar": 74, "members": 52, "chat": 9, "bubble": 38
  }
}
```

`style.json` 是制作工具的输入文件。在生成的包中，`api` 为 1，`data` 所有值均为字符串，图片为完整文件的 Base64，不含路径或 `data:` 前缀。所有字段可选，至少提供一项。没有图片时，客户端使用纯色界面。

| 字段 | 格式和作用 |
| --- | --- |
| desktop / mobile | 横屏 / 竖屏自动切换，缺图时使用另一张。静态 PNG、JPEG 或 WebP，每张原始文件最多 600 KiB，最长边 4096，面积最多 840 万像素。推荐 1600 × 900 和 720 × 1280 的 WebP。 |
| background / panel | 背景和面板底色，#RRGGBB，相对亮度 ≤ 0.12 |
| accent / speaking / text | 强调、发言和主要文字颜色，前两项亮度 ≥ 0.35，文字 ≥ 0.65。警告色、禁用色等保留系统样式。 |
| position | 水平裁剪位置 0～100，默认 50。图片比窗口宽时，0 保留左侧，100 保留右侧。 |
| shade / blur | 黑色遮罩 15～85，默认 35。模糊 0～16，默认 0。 |
| sidebar / members | 左侧频道栏和右侧成员栏不透明度 20～100，默认 74 和 66。手机抽屉使用实色。 |
| chat / bubble | 聊天底色和消息气泡不透明度 0～100，默认 15 和 34。 |

建议先压缩再封装。两张图片、图标、签名和 JSON 都会增加最终文件体积，请按每个包的总大小检查 1 MiB 限制。图片和图标会随插件一起分发，请确认有相应授权，并清除不需要的定位等元数据。

### 图标包

新建 `icons.json`，把透明 PNG 放在旁边，运行 `node make-style.cjs icons.json my-icons.voxpack`。建议使用 96 × 96 的方形 PNG，最长边 128，每张最多 32 KiB。视觉上留出约 10% 边距，确保在深色背景上清晰可辨。

```json
{"kind":"icons","name":"我的图标","data":{"settings":"gear.png","send":"star.png"}}
```

「星屑 · 全套图标」为下面 49 个位置都提供了图标。可以只制作想替换的几项。未提供的槽位自动使用客户端图标，旧包的 `channel` 也可用作文字频道图标。自定义图标只改变外观，不改变按钮行为、用户身份或系统应用图标。

| 界面 | 可用键与用途 |
| --- | --- |
| 首页与收藏 | `addServer` 添加服务器 / 常驻服务器，`joinRoom` 加入临时房，`createRoom` 创建房间 / 临时开房，`favorite` 收藏，`profile` 本机用户，`chat` 聊天，`next` 前往，`connect` 连接 |
| 导航与设置 | `menu` 展开侧栏，`members` 成员列表入口，`settings` 设置，`appearance` 外观，`plugins` 插件，`install` 从文件安装，`input` 输入，`output` 输出，`keyboard` 快捷键 |
| 频道 | `channel` 聊天标题，`textChannel` 文字频道，`voiceChannel` 语音频道（包括大厅），`tempRoom` 临时房，`linkedText` 关联文字频道，`exitVoice` 退出语音保留文字 |
| 管理 | `account` 账号，`admin` 服务器管理，`sortChannels` 整理频道，`newChannel` 新建，`channelSettings` 频道设置，`deleteChannel` 删除频道 |
| 成员及进出 | `member` 普通成员，`speaking` 正在说话，`more` 更多操作，`retry` 重连，`arrival` 加入记录，`departure` 离开记录，`invite` 邀请，`qr` 二维码 |
| 聊天 | `attach` 附件，`send` 发送，`mention` 提及，`quick` 快捷回复，`search` 聊天工具，`pin` 置顶，`file` 文件 |
| 通话 | `mic` 麦克风，`speaker` 扬声器，`soundboard` 音效板，`pushToTalk` 按住说话，`leave` 离开通话 |

首页卡片和侧栏使用同一组入口键。Android 仅显示可用的加入入口。语音频道下的成员和在线列表共享成员图标。关麦和本机静音分别复用 `mic` 与 `speaker`，客户端叠加斜线。发言时图标按主题的 `speaking` 颜色着色，建议保留透明背景和清晰的轮廓。停止分享、保存编辑等状态保留内置标志。

旧的九图标示例不会随客户端升级自动替换。请先更新客户端，再安装新版 `star-icons.voxpack` 并确认替换。旧测试客户端无法识别新增键。

### 语言包

```json
{"api":1,"kind":"language","name":"小队用语","data":{"加入临时房":"进队","静音":"闭麦","开麦":"发言"}}
```

可用键见完整示例 `language.voxpack`。当前只开放常用界面文案。每个译文 1～32 个码点，缺省项沿用简体中文。不能替换安装确认、权限和密码提示。

### 语音包

`data` 的键可选 `mute`、`unmute`、`poke` 以及 `join`、`leave`，分别对应关麦、开麦、戳一戳、加入和离开。进出提示依据可见进出记录触发，切换语音频道按进入处理。多人同时变化时只播最后一次，750 毫秒内合并提示，关闭扬声器后不自动播放。可在插件面板逐项试听。值为完整 WAV 文件的 Base64 内容，不加 data 前缀。每条最长 5 秒，需为单声道、16 kHz、16 位 PCM、44 字节标准 WAV 头，无额外元数据。按住说话期间不播放每次按下和松开的提示。声音只在本机播放，建议佩戴耳机。

先按后文保存打包脚本。可用 FFmpeg 转换自己录制的提示音，以下示范将关麦、加入和离开三个事件放在同一个包。请提前准备好同格式的 joined.wav 和 left.wav。

```sh
ffmpeg -i input.wav -map_metadata -1 -fflags +bitexact -ac 1 -ar 16000 -c:a pcm_s16le -t 5 mute.wav
node pack-audio.cjs sounds my-voice.voxpack mute mute.wav join joined.wav leave left.wav
```

### 快捷回复

```json
{"api":1,"kind":"quick-replies","name":"组队常用语","replies":["我已就位。","稍等一下。"]}
```

只接受 1～12 条单行文字，每条最多 160 个码点，总输入不超过 8192 个 UTF-16 代码单元。选择回复会替换原草稿。

## 把自己的 WAV 制作成插件

只在制作音频类插件时需要这一步。把下面的代码复制到一个新文件，保存为 `pack-audio.cjs`。将 WAV 文件放在同一目录，打开终端，按上文对应示例执行命令。命令中的标签和文件名成对出现，带空格的名称用双引号括起来。脚本只读取本地文件、编码和打包，实际音频格式由客户端检查。输出文件已存在时请换个新文件名。

```js
// 保存为 pack-audio.cjs，在装有 Node.js 的电脑上运行
const fs = require('node:fs');
const [kind, output, ...pairs] = process.argv.slice(2);
if (!['sounds', 'soundboard'].includes(kind) ||
    !output?.endsWith('.voxpack') || pairs.length < 1 ||
    pairs.length % 2 || pairs.length > 24) {
  throw Error('需要类型、输出文件和一组或多组标签与 WAV 路径');
}
const data = Object.create(null);
for (let i = 0; i < pairs.length; i += 2) {
  const label = pairs[i], file = pairs[i + 1];
  if (!label.trim() || [...label].length > 32 || label in data ||
      (kind === 'sounds' && !['mute','unmute','poke','join','leave'].includes(label))) {
    throw Error('检查标签名称和重复项');
  }
  if (fs.statSync(file).size > 1048576) throw Error('文件过大');
  data[label] = fs.readFileSync(file).toString('base64');
}
const name = kind === 'sounds' ? '我的提示音' : '小队音效';
const json = JSON.stringify({api: 1, kind, name, data});
if (Buffer.byteLength(json) > 1048576) throw Error('请缩短音频');
fs.writeFileSync(output, json, {flag: 'wx'});
```

## 发布前检查

- 先在本机安装，再换一台设备试用。主题检查聊天文字的对比度，语言包核对原始键名，快捷回复检查换行和长度。
- 提示语音只在自己耳机里听到。测试频道音效时先告知同伴，确认获得所用音频的分发授权。
- 若出现格式错误，先检查 JSON 引号、尾逗号和字段数量。音频包还要确认 WAV 编码与时长，并按最终文件大小计算 1 MiB 限制。带签名的示例只用于验证原始文件，编辑请用同类未签名文件。
- 分享时只需提供做好的 `.voxpack` 和安装说明。现有客户端仅识别表中的六种类型，新增类型需要客户端支持。

## 源码仓库中的工具

在本仓库的 `plugins` 目录中，也可使用 `node make-board.cjs my-board.voxpack 收到.wav 集合.wav` 或 `node make-sounds.cjs my-voice.voxpack mute.wav unmute.wav poke.wav`。请使用新文件名。普通作者无需签名。随附的示例适用 [VoxTower 使用许可](https://github.com/wsryhc/VoxTower-Releases/blob/main/LICENSE)。独立创作的插件不因使用本软件而自动适用项目许可。

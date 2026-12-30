# VoxTower 插件开发教程

用一个 `.voxpack` 文件给小队分享主题、语言、提示音、频道音效或快捷回复。Windows 和 Android 可以直接安装。网页端仅支持临时导入频道音效。

[下载教程与示例 ZIP](https://github.com/wsryhc/VoxTower-Releases/releases/latest/download/VoxTower-Plugin-Examples.zip) · [下载客户端](https://github.com/wsryhc/VoxTower-Releases/releases/latest)

[文件格式](#平台和文件格式) · [安装与移除](#安装试用和移除) · [五种示例](#五种可编辑示例) · [制作音效包](#把自己的-wav-制作成插件) · [发布前检查](#发布前检查)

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

带签名的组队信号（`board-signed.voxpack`）可以用来验证安装提示。Windows 和 Android 在安装及重新加载时检查签名，网页只在临时导入音效包时检查。签名有效显示「发布签名已验证」，签名损坏或来自其他密钥会拒绝。原有未签名的纯数据包可继续使用，界面会注明未签名。请核实未签名文件来源。

制作自己的插件时，直接编辑未签名的示例。只有发布者能生成客户端信任的官方签名。请勿修改带签名的封装、索取发布密钥或把任何密码放进插件。

## 安装、试用和移除

1. 把 Windows 完整包解压到固定目录。首次可运行 `Register-Packs.cmd` 并按 Y，同意为当前账户关联 .voxpack。移动客户端后需重新运行。也可以右键文件，选择打开方式并指向 `client/voxtower.exe`。如果 Windows 已记住其他打开方式，请在默认应用中切换。
2. Android 从文件管理器打开下载的文件，选择 VoxTower。下载站建议使用 MIME `application/vnd.voxtower.pack`。部分文件管理器仅给出内部编号，系统可能不会推荐应用。
3. 任一原生端均可点首页拼图图标，或在房间里打开「设置 → 插件 → 从文件安装」。核对包名、类别和替换提示后点击确认。每类同时保留一个，安装不同类别不会互相覆盖。用户取消或格式错误时保留旧包。
4. 在同一面板点删除即可移除并恢复内置设置。Windows 双击可能打开第二个客户端，切回原窗口会重新读取。插件跟随本机应用数据保存，不经服务器同步。若保留 V10 的旧快捷回复，移除文件包后会恢复旧版内容，也可以单独删除旧版。

## 五种可编辑示例

所有类型都需要 `api`、`kind`、`name`，再加表格中的第四个字段。只接受对应字段。名称为 1～32 个 Unicode 码点，不能全为空白。所有包只提供数据，宿主不会加载脚本、DLL、远程资源或自动发送消息。

| 示例 | kind | 第四个字段 | 体验方法 |
| --- | --- | --- | --- |
| 暮色紫（`night.voxpack`） | theme | data | 观察聊天背景、侧栏和主要按钮 |
| 繁体中文（`language.voxpack`） | language | data | 看首页、频道、通话栏和设置标签 |
| 轻提示（`chimes.voxpack`） | sounds | data | 点已安装语音包试听，再切换麦克风或接收戳一戳 |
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

颜色格式为 #RRGGBB。至少指定一个色值。为保证深色界面文字可读，背景和面板相对亮度不得高于 0.12，强调色不得低于 0.35。此版本提供配色，不替换布局、字体或图片。

### 语言包

```json
{"api":1,"kind":"language","name":"小队用语","data":{"加入临时房":"进队","静音":"闭麦","开麦":"发言"}}
```

可用键见完整示例 `language.voxpack`。当前只开放常用界面文案。每个译文 1～32 个码点，缺省项沿用简体中文。不能替换安装确认、权限和密码提示。

### 语音包

`data` 的键可选 `mute`、`unmute`、`poke`，分别对应静音、开麦、收到戳一戳。值为完整 WAV 文件的 Base64 内容，不加 data 前缀。每条最长 5 秒，需为单声道、16 kHz、16 位 PCM、44 字节标准 WAV 头，无额外元数据。按住说话期间不播放每次按下和松开的提示。声音只在本机播放，建议佩戴耳机。

先按后文保存打包脚本。可用 FFmpeg 转换自己录制的提示音，以下示范只替换静音提示。

```sh
ffmpeg -i input.wav -map_metadata -1 -fflags +bitexact -ac 1 -ar 16000 -c:a pcm_s16le -t 5 mute.wav
node pack-audio.cjs sounds my-voice.voxpack mute mute.wav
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
      (kind === 'sounds' && !['mute','unmute','poke'].includes(label))) {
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
- 分享时只需提供做好的 `.voxpack` 和安装说明。现有客户端仅识别表中的五种类型，新增类型需要客户端支持。

## 源码仓库中的工具

在本仓库的 `plugins` 目录中，也可使用 `node make-board.cjs my-board.voxpack 收到.wav 集合.wav` 或 `node make-sounds.cjs my-voice.voxpack mute.wav unmute.wav poke.wav`。请使用新文件名。普通作者无需签名。随附的示例适用 [VoxTower 使用许可](https://github.com/wsryhc/VoxTower-Releases/blob/main/LICENSE)。独立创作的插件不因使用本软件而自动适用项目许可。

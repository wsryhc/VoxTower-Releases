# 制作 VoxTower 文件插件

每个 `.voxpack` 都是一个 UTF-8 JSON 文件，最大 1 MiB。Windows 和 Android 使用相同格式，网页没有插件安装入口，可以从音效板临时读取频道音效包。

## V27 发布签名

[带签名的组队信号](board-signed.voxpack) 可以用来验证安装提示。Windows 和 Android 在安装及重新加载时检查签名，网页只在临时导入音效包时检查。签名有效显示「发布签名已验证」，签名损坏或来自其他密钥会拒绝。原有未签名的纯数据包可继续使用，界面会注明未签名。请核实未签名文件来源。

在源码仓库根目录运行 `node scripts/publish.cjs pack plugins/board.voxpack plugins/board-signed.voxpack`，替换为自己的输入与输出文件名。签名封装包含 format、payload、signature 三项，文件总大小仍不能超过 1 MiB。内容改动后需重新签名。用户制作未签名插件不需要发布密钥。

## 安装、试用和移除

1. 把 Windows 完整包解压到固定目录。首次可运行 `Register-Packs.cmd` 并按 Y，同意为当前账户关联 .voxpack。移动客户端后需重新运行。也可以右键文件，选择打开方式并指向 `client/voxtower.exe`。如果 Windows 已记住其他打开方式，请在默认应用中切换。
2. Android 从文件管理器打开下载的文件，选择 VoxTower。下载站建议使用 MIME `application/vnd.voxtower.pack`。部分文件管理器仅给出内部编号，系统可能不会推荐应用。
3. 任一原生端均可点首页拼图图标，或在房间里打开「设置 → 插件 → 从文件安装」。核对包名、类别和替换提示后点击确认。每类同时保留一个，安装不同类别不会互相覆盖。用户取消或格式错误时保留旧包。
4. 在同一面板点删除即可移除并恢复内置设置。Windows 双击可能打开第二个客户端，切回原窗口会重新读取。插件跟随本机应用数据保存，不经服务器同步。若保留 V10 的旧快捷回复，移除文件包后会恢复旧版内容，也可以单独删除旧版。

## 先改一个示例

所有类型都需要 `api`、`kind`、`name`，再加表格中的第四个字段。只接受对应字段。名称为 1～32 个 Unicode 码点，不能全为空白。所有包只提供数据，宿主不会加载脚本、DLL、远程资源或自动发送消息。

| 示例 | kind | 第四个字段 | 体验方法 |
| --- | --- | --- | --- |
| [暮色紫](night.voxpack) | theme | data | 观察聊天背景、侧栏和主要按钮 |
| [繁体中文](language.voxpack) | language | data | 看首页、频道、通话栏和设置标签 |
| [轻提示](chimes.voxpack) | sounds | data | 点已安装语音包试听，再切换麦克风或接收戳一戳 |
| [快捷回复](replies.voxpack) | quick-replies | replies | 点聊天区闪电图标，选择一句填入草稿，手动发送 |
| [组队信号](board.voxpack) | soundboard | data | 安装后从音效板点击发送，网页点「导入 WAV 或音效包」 |

### 频道音效包

在插件目录用 Node.js 运行 `node make-board.cjs my.voxpack 收到.wav 集合.wav`。输出文件必须是新文件。用自己有权分发的 WAV，每个音效最多 15 秒，16 位 PCM、单或双声道、8～48 kHz。建议短音效使用 16 kHz 单声道，包含 Base64 后整个包不能超过 1 MiB。

包头使用 `api=1`、`kind=soundboard`、`name`。第四个字段 `data` 使用音效标题作为键，完整 WAV 的 Base64 作为值。标题最多 32 个字符，一个包 1～12 条。客户端验证整个包，任意一条无效都会拒绝导入。不要给提示语音包的事件键添加音效，提示语音只在本机播放。

Windows 和 Android 安装后单独显示在音效板中，移除该插件不会删除用户自己导入的 WAV。网页刷新后清空，临时导入和单条 WAV 共用 12 个位置。各端均需用户点击才发送。

### 主题

```json
{"api":1,"kind":"theme","name":"暮色紫","data":{"background":"#181427","panel":"#28203e","accent":"#c6acff"}}
```

颜色格式为 #RRGGBB。至少指定一个色值。为保证深色界面文字可读，背景和面板相对亮度不得高于 0.12，强调色不得低于 0.35。此版本提供配色，不替换布局、字体或图片。

### 语言包

```json
{"api":1,"kind":"language","name":"小队用语","data":{"加入临时房":"进队","静音":"闭麦","开麦":"发言"}}
```

可用键见 [完整示例](language.voxpack)。当前只开放常用界面文案。每个译文 1～32 个码点，缺省项沿用简体中文。不能替换安装确认、权限和密码提示。

### 语音包

`data` 的键可选 `mute`、`unmute`、`poke`，分别对应静音、开麦、收到戳一戳。值为完整 WAV 文件的 Base64 内容，不加 data 前缀。每条最长 5 秒，需为单声道、16 kHz、16 位 PCM、44 字节标准 WAV 头，无额外元数据。按住说话期间不播放每次按下和松开的提示。声音只在本机播放，建议佩戴耳机。

用自己录制的提示音，在本目录运行下列命令。可用 FFmpeg 转换原始录音，依次处理三个文件。

```sh
ffmpeg -i input.wav -map_metadata -1 -fflags +bitexact -ac 1 -ar 16000 -c:a pcm_s16le -t 5 mute.wav
node make-sounds.cjs my-voice.voxpack mute.wav unmute.wav poke.wav
```

### 快捷回复与扩展

```json
{"api":1,"kind":"quick-replies","name":"组队常用语","replies":["我已就位。","稍等一下。"]}
```

只接受 1～12 条单行文字，每条最多 160 个码点，总输入不超过 8192 个 UTF-16 代码单元。选择回复会替换原草稿。

要增加新类型，先在 `apps/client/lib/packs.dart` 定义字段白名单、资源上限和宿主提供的动作，再实现原生端展示与测试。请勿将敏感凭证放入插件。可在 `apps/client` 执行 `flutter test --no-pub test/packs_test.dart`。

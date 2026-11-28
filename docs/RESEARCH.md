# Phase 0 · 源码与环境研究

## 执行环境

实际交付环境为 Debian 13.7，Linux x86_64。工作区起初没有项目文件或可用 Git 仓库，也没有预装 Swift。临时安装 Swift 6.2.4 以编译和测试核心。此环境无法访问用户的 Apple Silicon Mac。macOS 版本与 SDK、Music.app 字典、缓存实际路径和 schema、媒体操作及 TCC 均待实机确认。[实机环境检查脚本](../scripts/inspect-mac.sh)

下表链接固定到本次读取的 GitHub 提交。源码中的实现与作者记录是参考证据，LyricFloats 的观察记录见 [PROBE_RESULTS.md](PROBE_RESULTS.md)。

| 项目 | 核实许可证 | 实际阅读范围 |
| --- | --- | --- |
| Apple Music Lyrics | MIT | [许可证](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/LICENSE) · [README](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/README.md) |
| SoftLive | MIT | [许可证](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/LICENSE) · [README](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/README.md) |
| Lyrimuse | GPLv3 | [许可证](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/LICENSE) · [README](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/README.md) |
| Lyrical | 公开源码；未发现适用于主项目的许可证 | [文件树](https://github.com/panch076/Lyrical/tree/c6048e37ecd50f35d5b74df7da0e3417638c3fd3) · [README](https://github.com/panch076/Lyrical/blob/c6048e37ecd50f35d5b74df7da0e3417638c3fd3/README.md) |

## Apple Music Lyrics

- 提供者从 `~/Library/Caches/com.apple.Music/` 读取 `Cache.db` 和 `fsCachedData`。由 `cfurl_cache_response.entry_ID` 连接 `cfurl_cache_receiver_data.entry_ID`，筛选 `request_key` 中含 `syllable-lyrics` 的记录，并按 `time_stamp` 降序读取。 `isDataOnFS=0` 表示 `receiver_data` 是内联字节，等于 1 时该字段携带外部文件名。上游使用 `sqlite3 -readonly`，也遍历近期缓存文件，以补足失效索引或路径。[缓存提供者](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/AppleMusicCacheLyricsProvider.swift)
- 解码路径为 `data[].relationships["syllable-lyrics"].data[].attributes.ttmlLocalizations`。该字段支持 XML 字符串、locale 字典、字符串包装的 locale 字典。上游按语言选择并对照其它本地化内容。匹配使用歌名、歌手、专辑、时长以及多语言归一化，部分组合对缺少字段或跨文字系统做放宽处理。LyricFloats 初版采用更保守的匹配门槛，因为歌词串曲会影响 Probe 结论。[缓存提供者](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/AppleMusicCacheLyricsProvider.swift)
- 常驻 helper 内用 `NSAppleScript` 读取播放状态，由主进程按需通过换行分隔的 IPC 请求。TTML 解析使用 XMLParser。渲染使用 attributed string，通过 segment 时间和其字符串内容更新高亮。README 把缓存中的曲目作为前提。源码和文档均没有提供足以回答本项目 B1 实验的证据。[播放 helper](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/PlaybackHelper/main.swift) · [TTML 解析](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/AppleTTMLParser.swift) · [渲染](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/KaraokeRenderer.swift)

## SoftLive

- `AppleMusicSource` 用绑定 Music PID 的 ScriptingBridge 对象获取 `playerState`、`currentTrack`、`playerPosition`，通过 `com.apple.Music.playerInfo` 刷新。上游记录拖动没有通知，播放中只查询 position，每 2 秒校准，定时器容差 0.3 秒，漂移阈值 0.4 秒。该项目的采样延迟、事件 payload 和 seek 观察仍需在目标系统重新验证。播放模型用单次定时器安排歌词行变化。[播放源](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/Sources/SoftLive/Playback/AppleMusic/AppleMusicSource.swift) · [播放文档](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/docs/subsystems/playback.md)
- 当前实现按 UTF-16 范围调用 `CTLineGetOffsetForStringIndex`，CoreText 绘制已唱和未唱图层，对 mask 边界应用 CAKeyframeAnimation。播放锚点变化时重建或冻结动画。单行横向裁剪涉及 RTL 和复杂 glyph run，正式版须针对 bidi、换行和高连字做实机测试。文档描述从 SwiftUI TextRenderer 迁移，项目公布的性能不作为 LyricFloats 的测量值。[CoreText 渲染](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/Sources/SoftLive/UI/Karaoke/KaraokeLayerView.swift) · [UI 文档](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/docs/subsystems/ui.md)
- 词级 provider 通过网易云 YRC 获取起始时间和时长，LRCLIB 和 LRC 属于独立路径。Probe 当前用 Apple 本地歌词作为唯一真实来源。[歌词子系统](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/docs/subsystems/lyrics.md) · [YRC parser](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/Sources/SoftLive/Lyrics/Parsers/YRCParser.swift)

## Lyrimuse

- Go 引擎对标题、歌手、专辑、时长、版本标签、语言和逐词质量分别评估，部分评估项还处理连续混音、合唱署名、跨源佐证。源码区分缓存装载、候选合并与重新匹配。支持多种时间歌词格式并把源差异归一到内部表示。Probe 借鉴的是验证版本身份、诊断落选原因和避免上一首缓存污染的思路。[匹配器](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/lyrimuse-engine/match.go) · [缓存装载](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/lyrimuse-engine/cacheload.go) · [功能清单](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/docs/feature-list.md)
- TTML 处理保留行键、speaker/agent、行内与 metadata 中的多语言附属文本，以及背景和声；渲染层单独管理时序填色。Apple Music 账户连接属于另一类来源，依赖用户连接服务。LyricFloats 的 Probe 仅读取本地官方缓存，独立编写 Swift 实现。[TTML](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/lyrimuse-engine/amllttml.go) · [Apple Music](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/lyrimuse-engine/applemusic.go) · [填色逻辑](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/lyrimuse/Sources/LyrimuseCore/Lyrics/LyricsWindowKaraokeFill.swift)

## Lyrical

- SwiftUI 浮窗用可切换的原生材质表现 Glass，WindowManager 管理面板、click-through 与全屏展示，provider 以 LRCLIB 为主并回退网易云。ShazamKit 路径通过系统音频识别其他播放器，由于 Probe 的输入仅为 Music.app，此路径从功能范围中排除。[浮窗](https://github.com/panch076/Lyrical/blob/c6048e37ecd50f35d5b74df7da0e3417638c3fd3/Sources/Lyrical/Views/FloatingLyricsView.swift) · [WindowManager](https://github.com/panch076/Lyrical/blob/c6048e37ecd50f35d5b74df7da0e3417638c3fd3/Sources/Lyrical/App/WindowManager.swift) · [歌词 provider](https://github.com/panch076/Lyrical/blob/c6048e37ecd50f35d5b74df7da0e3417638c3fd3/Sources/Lyrical/Services/LyricsService.swift)
- `sweepProgress` 用整行开始时间、下一行开始和按字符数估计的时长来推进裁剪。该动画属于估算视觉填色；它不构成真实逐词或逐音节时间戳。Probe 只使用 XML 中明确的 segment 时间区间。[Sweep 模型](https://github.com/panch076/Lyrical/blob/c6048e37ecd50f35d5b74df7da0e3417638c3fd3/Sources/Lyrical/Services/Models.swift)

## 句内逐像素高亮复核 · v0.0.7

- **SoftLive** 用 CoreText 映射 UTF-16 边界到横坐标，并通过 Core Animation 键帧推进已唱图层边缘。一个定时词可以跨多个字形，边缘在该词时长内沿横坐标移动。[源码](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/Sources/SoftLive/UI/Karaoke/KaraokeLayerView.swift)
- **Lyrimuse** 的旧绘制路径在词内使用变化的线性渐变，浮窗换行路径另外缓存行与文字宽度并使用图层。这些是技术参考，Probe 为独立实现。[渐变](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/lyrimuse/Sources/lyrimuse/UI/WordKaraokeGradient.swift) · [换行绘制](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/lyrimuse/Sources/lyrimuse/UI/WrappedKaraokeRows.swift)
- **Apple Music Lyrics** 在真实段时间内以 grapheme cluster 为单位推进，段内仍会逐字跳变。[源码](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/KaraokeRenderer.swift)
- **Lyrical** 的浮窗调用 SweepText，使用整行时长和字数估计推进速度。[浮窗](https://github.com/panch076/Lyrical/blob/c6048e37ecd50f35d5b74df7da0e3417638c3fd3/Sources/Lyrical/Views/FloatingLyricsView.swift) · [进度模型](https://github.com/panch076/Lyrical/blob/c6048e37ecd50f35d5b74df7da0e3417638c3fd3/Sources/Lyrical/Services/Models.swift)

Probe 使用 SwiftUI 排版结果作为灰色基底与高亮遮罩的共同字形来源，时间以原始 TTML 的每段起止为准。[Apple TextRenderer](https://developer.apple.com/documentation/swiftui/textrenderer)

## Apple Music Lyrics 覆盖与浮窗复核 · v0.0.11

- 本次检视的版本仅使用 Apple Music 本地 URL 缓存。未命中时，播放采样触发的处理流程可以每隔 2 秒再查一次。匹配器对文字系统、转写、部分匹配以及歌曲时长采用加权规则。用户实机观察到更高命中率，具体歌曲是否在相同缓存状态下比较仍有待对照验证。[歌词服务](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/LyricsService.swift) · [缓存匹配](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/AppleMusicCacheLyricsProvider.swift) · [重试](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/AppDelegate.swift)
- 浮窗使用已唱和未唱图层，在逐行模式使用估算结束时间和字形位置做扫动。菜单栏歌词通过 60 Hz 定时器绘制，浮窗采用 CVDisplayLink 并在隐藏、暂停或移动时停止。用户观察到的 CPU 偏高仍需通过相同歌曲与显示组合的实机分析确认瓶颈。[浮窗](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/FloatingLyricsWindow.swift) · [菜单栏](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/MenuBarController.swift)
- LyricFloats 的菜单栏仅做控制，逐行扫动沿现有浮窗的字形遮罩推进。缓存匹配接受有限的单字段罗马字转写差异，保持版本歧义拒绝。未来以实机对照数据决定是否加入更长的本地补查或正式评估第三方后备。

## 《虹之间》歌词来源对照 · v0.0.12

用户截图正在播放金贵晟《虹之间》，专辑《I Believe 爱不离》。公开 Apple 目录对 catalog ID `934276542` 的查询结果显示，中国区歌手名为金贵晟，美国区为 Joshua Jin，歌手 ID 均为 `716507455`，时长均为 246.388 秒。美国区的曲名及专辑采用繁体。这个命名差异能解释旧版在候选恰好采用美国区字段时的自动匹配失败。截图未带本机缓存候选，仍需在目标 Mac 判断是这条匹配路径，还是目标 TTML 尚未进入缓存。修复仅接受这个已验证 catalog ID 的歌手别名，且标题、专辑和时长仍须吻合。 [Apple Music 中国区](https://music.apple.com/cn/song/934276542) · [Apple Music 美国区](https://music.apple.com/us/song/934276542)

四款参考软件的可用来源如下。源码能证明具备哪些路径，单次实际预览的来源需要相应软件记录。

| 项目 | 可用路径 |
| --- | --- |
| Apple Music Lyrics | Apple 本地 URL 缓存。缺失时每约 2 秒重扫，匹配对部分本地化差异采用加权判断。 |
| SoftLive | 网易云优先，未命中或请求失败时回退 LRCLIB。 |
| Lyrical | LRCLIB 优先，找不到同步歌词时回退网易云。 |
| Lyrimuse | 本地缓存、可配置的多歌词源及用户连接 Apple Music 账户的官方路径。 |

[Apple Music Lyrics 服务](https://github.com/Takpap/apple-music-lyrics/blob/274105fdc4e514d1600541159bf8a33dc5387a52/Sources/AppleMusicLyrics/LyricsService.swift) · [SoftLive 服务](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/Sources/SoftLive/Lyrics/LyricsService.swift) · [Lyrical 服务](https://github.com/panch076/Lyrical/blob/c6048e37ecd50f35d5b74df7da0e3417638c3fd3/Sources/Lyrical/Services/LyricsService.swift) · [Lyrimuse 来源](https://github.com/Yudaotor/lyrimuse/blob/9d74d785be00faca056bc9b5b1575abe7b7820ea/docs/feature-list.md#feature-lyric-sources)

以公开曲名和歌手搜索 LRCLIB，找到与截图同专辑、同歌手的 246.388209 秒候选，记录 ID 为 `14867033`，同步歌词字段非空。查询也返回原声带等多个同名版本，因此将来接入后备来源时，应优先比对标题、歌手、专辑和复核时长。此验证未保存或发布歌词正文。 [LRCLIB API 文档](https://lrclib.net/docs)

## 前奏与间奏圆点 · v0.0.14

SoftLive 依据歌词的最后一个带时间片段或整行结束时间确定间奏，给前奏与曲中间奏使用不同的最低长度，并把区间均分为三个圆点填色。LyricFloats 采用同样的 5 秒前奏、7 秒曲中间奏阈值，直接使用 TTML 区间。仅带行开始时间的歌词缺少可确认的间奏起点，继续使用原来的预览行为。[SoftLive 时间轴](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/Sources/SoftLive/Lyrics/Lyrics.swift) · [SoftLive 圆点](https://github.com/DigHuang/SoftLive/blob/1107518eba2f290907dabd81e504f1adb2c256dc/Sources/SoftLive/UI/Karaoke/KaraokeLayerView.swift)

## 播放记录与 Apple Catalog ID · v0.0.15

用户截图中的《在你的身边 (0.8x - 原版盛哲)》在 Apple 公开目录的对应版本为 `1639515853`，该版本从台湾区和美国区的 iTunes Search 结果返回，时长 322.958 秒。目录曲名在左括号前无空格，专辑比截图多 `- Single`，采用繁体。搜索亦返回不同 catalog ID 的慢放版和伴奏版。签名、曲速和时长仍待目标 Mac 实机验证，公开目录只验证元数据。[Apple 歌曲页面](https://music.apple.com/tw/song/1639515853)

Music 自动化返回的持久 ID 用于关联该资料库的曲目。缓存身份以 Apple catalog ID 为准。新版先统一排版差异；启用可选目录查询后，对本地失败曲目使用公开 Search API，按标题、歌手、专辑与时长收敛到唯一 ID，再查本地响应。从目录识别出曲目仍需要该版本的歌词已进入可读缓存。[Apple iTunes Search API](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/Searching.html)

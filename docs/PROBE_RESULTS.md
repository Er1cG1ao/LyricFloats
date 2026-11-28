# Lyrics Probe · 验证结果

## v0.0.5 后续观察 · 最后一页

用户报告《最后一页》在粘贴单曲链接后成功显示逐词高亮。截图中 Music 显示简体，Probe 对同一句显示繁体。该次缓存的 locale 未导出，无法区分缓存只含繁体与旧版选择了繁体。v0.0.6 增加中文显示字形与本地曲目匹配记忆，实际重新播放与重启复用待 macOS 复测。

## macOS 27.3 第三轮实测 · v0.0.3

本轮确认逐词与逐行 TTML 都可从 Apple Music 的本机缓存自动匹配、解析并用于 Probe 预览。以下三个命中均使用标题、歌手、专辑和时长匹配。

| 曲目 | 解析精度 | 解析行数 | 带时间戳的段数 | 缓存读取及解析耗时 |
| --- | --- | ---: | ---: | ---: |
| The Way I Still Love You | 逐词 | 107 | 381 | 12 ms |
| 虚拟 | 逐词 | 92 | 472 | 8 ms |
| Touch (feat. Carly Paige) | 逐行 | 96 | 0 | 29 ms |

- 《The Way I Still Love You》首次自动查找未命中，约 3.4 秒后的查找成功，期间歌词索引候选从 4 条增至 5 条。面板状态未记录，缓存何时写入及其触发条件仍待确认。
- 《多远都要在一起》的候选中出现 `Long Distance / G.E.M. / Heartbeat`，时长与第二轮的本地曲目均约 216.882 秒，候选有 TTML。三个本地化字符串均有差异，能解释严格匹配为什么可能漏掉该录音。本轮最终导出对应《Touch》，未记录《多远都要在一起》按精确 ID 命中或预览的结果。
- 《Fainted Priest》匹配到目录响应，响应缺少 Probe 支持的 TTML。一次没有曲目参数的面板检查标记为 `unspecified`。本次导出没有可用于判定关闭面板能否触发新缓存的配对采样。
- `Events + 2 s` 的 296 次查询平均耗时 126.2 ms，最长 274.2 ms。287 个可比播放位置样本的平均绝对漂移为 6.9 ms，最大 146.9 ms。日志捕捉到暂停，用户反馈多首歌曲工作良好。听觉端的歌词对齐误差、seek 恢复时间、CPU 和内存未定量测量。

## macOS 27.3 第二轮实测 · v0.0.2

- `Sacred Play Secret Place` 两次按标题、歌手、专辑和时长命中并解析 Apple Music 缓存里的 TTML，完整读取和解析耗时约 7–8 ms。用户确认 Music 中是逐行显示，Probe 预览也按行推进。本次导出没有保留这一曲的 TTML 粒度字段。
- `多远都要在一起` 在 Music 中有逐段推进。最后一次 Probe 扫描检查 43 个响应体、解码 3 个目录响应，未匹配当前曲目。导出缺少候选 ID 和字段差异，因此尚不清楚目标响应是否存在于本次可读缓存中。全部手动检查标记为 `unspecified`，面板条件仍缺少可对照样本。
- v0.0.3 对每次匹配保留歌曲候选与字段差异，并支持用户粘贴当前曲目的链接，将精确 catalog ID 命中的歌词显示在预览中。成功查找的日志也会记录解析精度和段数。复测需观察该曲的 exact ID、TTML 命中和实际片段进度。

## macOS 27.3 首次实测 · v0.0.1

依据 2026-11-27 用户提供的 Probe 导出，系统报告 Version 27.3 (Build 26C5035r)。Probe 在该 Mac 上运行，Automation 已连接，可读 Music 播放状态、曲目信息、分布式通知和播放位置。设备型号、架构、Xcode、SDK 和代码签名方式未包含在这份导出中。

- **缓存**：`Cache.db` 可读，确认存在 `cfurl_cache_response`、`cfurl_cache_receiver_data` 和 `cfurl_cache_blob_data`。早期查询有 1 个同时满足 `syllable-lyrics` 筛选和 receiver join 的候选，后续为 0；本轮没有匹配或解析出官方 TTML。最后一轮打开 38 个外部缓存文件，耗时约 13.4 ms。v0.0.1 导出缺少响应体解码计数，也没有带 catalog ID 和面板标签的配对样本，因此无法定位所有 miss 或判定打开面板是否触发缓存。
- **播放**：日志捕捉到 Playing、Paused、Stopped 通知，以及 Music 退出与再次运行。一次 `-1728`（取不到对象）和一次 `-1712`（Apple Event 超时）后均有后续成功采样。存在数次 Playing 后很快读到 Stopped，且有进程退出后很快再次出现。导出缺少逐步操作记录，无法区分用户操作、播放器状态变化和查询竞态。
- **同步**：`Events + 2 s` 汇总 44 个带位置的查询，平均 131.9 ms，最慢 252.5 ms。39 个可比样本的平均绝对漂移为 25.1 ms，最大为 544.1 ms，最后一次采样漂移约 1.4 ms。导出时的估算值和最后一次实际位置取自不同时刻，使用同一采样时点计算的 drift 判断偏差。未测量 seek 恢复时间、段落对齐、CPU 或内存。

v0.0.2 增加索引行数以及 `lyrics`、`syllable-lyrics` 字面命中的独立计数，保留原有候选选择。它还导出响应体检查和解码数，并将用户标注的面板状态与 catalog ID 写入手动扫描日志。

## 三个核心问题

| 问题 | 当前结果 |
| --- | --- |
| 当前 macOS 能可靠提取 Apple Music 官方 TTML 吗？ | macOS 27.3 实机已验证对数首已缓存曲目提取并解析官方 TTML，包括中英文逐词歌词与逐行歌词。新入缓存与本地化元数据会影响自动命中，覆盖率待测。 |
| 关闭歌词面板仍能取得当前歌曲官方歌词吗？ | 待 B1–B4。尚无以确认为未缓存的歌曲进行的实机对照数据。已经存在的缓存能否读到与关闭面板是否触发新缓存是两个独立观察项。 |
| 低资源占用的同步能准确显示当前段吗？ | 实机完成多首歌曲的定时预览，用户主观观察良好。本轮播放位置平均绝对漂移为 6.9 ms，seek 延迟、实际 segment 对齐、CPU 和内存待量化。 |

## 环境和构建

| 项目 | 实际观察 |
| --- | --- |
| 执行机 | Debian 13.7，Linux 6.18.57，x86_64 |
| Swift | Swift 6.2.4 Release，target `x86_64-unknown-linux-gnu`，临时工具链 |
| Xcode、macOS SDK、Apple Silicon、Music.app | Linux 执行环境缺少这些组件，用户导出确认 macOS 27.3，硬件和工具链待 `scripts/inspect-mac.sh` |
| 构建 | Swift 核心和测试目标已编译，Swift 解析器检查了 macOS 文件语法。用户在 macOS 27.3 上运行 v0.0.1 至 v0.0.3 并提供实机诊断。 |
| 样本 | 自动化测试使用独立构造的 SQLite 和 TTML。实机使用本地 Apple Music 歌词缓存，导出和项目文档只保留诊断数据。 |

## 实验矩阵

| 测试 | 已完成 | 待实机 |
| --- | --- | --- |
| A · Playback | 合成位置、快慢速率、状态切换、漂移矫正、前后跳转和曲目切换 | Music 启停、通知 payload、出口延迟、脚本权限与播放位置 |
| B · Cache | 合成数据覆盖内联、UUID 文件、多种本地化结构、精确 ID、版本歧义、schema 回退、WAL 及 rollback journal。实机已取到官方 TTML。 | B1–B6。歌词面板条件、实际版本误配、存续与离线行为 |
| C · TTML | 合成数据覆盖结构及 Unicode 边界。实机解析了中英文逐词 TTML 与逐行 TTML，用户观察到正常预览。 | 对照原生歌词段的完整进度，以及更多语言、和声和长音 |
| D · Sync | 时钟跳转、区间边界、歌词重叠、间奏、反向 seek、自定义 offset 计算 | 连续 60 秒、暂停 10 秒、快速切歌、睡眠与唤醒、不同设备听觉延迟 |
| E · Performance | 可选择三种校准方式，诊断记录采样数量、查询时间、漂移、读取及解析耗时 | CPU、内存、实际采样频率、切歌耗时、渲染、seek 恢复时间 |
| F · Failure | 合成数据库和 sidecar 字节不变，schema 不兼容和不存在时返回状态，遇活动 rollback journal 跳过 index | macOS TCC 未授权、拒绝、撤销和实际缓存可读性 |

v0.0.1 的 Debug 与 Release 构建各通过 11 项 Swift Testing 测试。合成套件分别运行约 32 ms 与 22 ms，这些数字只用于复核测试结果。v0.0.2 的 Linux Debug 构建通过 13 项测试，新增覆盖单曲链接解析和索引筛选、receiver join、解码计数各自的差异。100 ms 稳态漂移与 500 ms seek 恢复目标等待 macOS 数据。当前默认 2 s 校准下，若没有 seek 通知，理论检测延迟可接近一个校准周期再加查询时间。

## 权限与已知限制

播放采样需在目标 Mac 用 Automation 授权 LyricFloats Probe 读取 Music。UI 主动连接一次，首次采样出错或权限拒绝后停止自动重试。读取缓存依赖当前 macOS 对该用户路径的实际访问能力。Probe 通过只读 SQLite 和本机文件读取工作，未引入网络、音频捕获或账户连接。

缓存扫描受近期条数和大小限制，缓存没有命中只说明当前可见搜索范围。Music persistent ID 和 Apple Music catalog ID 分开使用。实时 metadata 匹配对录音版本较保守，版本字段一致时可能误配，测试表 B5 需核实。预览使用 SwiftUI segment 着色，正式的逐 glyph mask 和性能测量仍在后续。也需检查常驻 helper 签名及 macOS 的授权归因。

## 进入下一阶段的条件

真实官方逐词 TTML 的提取与预览已通过实机验证。仍需完成 B1–B4 配对采样，以及带操作时间的暂停、恢复和 seek，再根据实测决定默认缓存行为与采样策略。正式同步方案候选为绑定 PID 的 ScriptingBridge 或 Apple Events、独立 position-only 校准和 CoreText / Core Animation。Probe 的时钟、TTML 模型和 Timeline 可以沿用。[实验步骤](TEST_PLAN.md)

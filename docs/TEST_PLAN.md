# Probe 验收与实机实验

## 启动模式

普通启动显示日常主页面。打开浮窗设置，分别调整两行字号、色盘、不透明度与下一句虚化，确认显示实时变化并在重启后保留。分别开启和关闭点穿，普通点击应遵循设置。按住 ⌘ 从文字或透明区域拖动浮窗，暂停时也可操作。macOS 26 或更新版本检查液态玻璃开关。

下方的缓存、同步和诊断步骤使用专用模式。退出普通实例后，用 `open "dist/LyricFloats.app" --args --diagnostics` 打开检查窗口。合成演示可同时传入 `--demo`。

## 先运行冒烟测试

在 Apple Silicon Mac 的源码目录执行：

```bash
./scripts/inspect-mac.sh
swift test
./scripts/build.sh
open "dist/LyricFloats.app" --args --diagnostics --demo
```

演示可在 Music 关闭时运行。点 **Show Preview**，等待循环经过英文、日文、行级歌词与间奏。按住 ⌘ 拖动浮窗，切到另一个应用后观察置顶。点击 **Copy Diagnostics** 并确认导出的 JSON 含时间、查询和段统计，缺少 TTML 与歌词正文数据。完成后退出演示，再不带参数启动应用。

## B · 先回答歌词面板问题

选一首 Apple Music 确实提供实时歌词的未缓存流媒体歌曲。可从该曲搜索结果复制 Apple Music 链接，直接粘贴到 **Apple Music song link or catalog ID**。选择 **Music lyrics panel (manual)** 的 **Closed** 或 **Open**，让导出记录每次采样由你确认的面板状态。对每个样本使用 **Inspect Cache**，观察 **Indexed candidates**、**Lyrics keys / syllable keys / all responses**、**Last lookup** 和 **TTML availability**。日志中的目录级计数与曲目级命中需结合解读。

| 阶段 | 你操作 | 观察并记录 |
| --- | --- | --- |
| B1 | 保持官方歌词面板关闭。先用 catalog ID 建基线，再手动开始播放。播放后约 0、2、5、10、30 秒分别按 **Inspect Cache**。 | 基线若已命中则换歌。每次等扫描结束并记录实际时间，关注是否出现 exact-ID 对应的 TTML。若扫描超过间距，记录漏掉的采样点。 |
| B2 | 保持同一首歌播放，手动打开官方歌词面板并重复检查。 | 若从 miss 变成 hit，记录近似出现时间和 `Parsed`。若多次仍无命中，报告搜索范围、缓存状态和查询时间。 |
| B3 | 再关闭官方面板并检查两次，同步点 **Fetch Current Lyrics**。 | 观察缓存是否仍可读，以及当前曲目 metadata 匹配是否成功。 |
| B4 | 手动退出并重新打开 Music，再播放同曲，保持歌词面板关闭。 | 核对按 ID 命中是否保留，播放时钟和窗口是否恢复。 |
| B5 | 重复同名不同歌手、live、remaster、clean/explicit、不同专辑版本、本地导入与流媒体。 | 对照真实录音版本与 catalog ID，记录命中依据、歧义、误配和合理 miss。 |
| B6 | 在明确同意离线实验后，由用户使用已下载歌曲并在离线条件下重查。 | 记录命中与延迟。 |

单一 miss 只适用于被扫描范围。若数据库不可读、scope 截断，或缓存正在快速变化，记录该次证据不足。B1 和 B2 使用同一曲目，至少以一首新曲重复。全程避免清空或修改 Music 缓存。通过 **Copy Diagnostics** 分享 JSON，可酌情编辑歌曲身份。原始歌词留在本地。

## A · 播放集成

Music 关闭时打开 Probe，确认 running 状态为 No。手动启动 Music 并保持停止，打开 **Connect to Music** 完成一次 Automation 授权。依次播放、暂停、继续、下一首、上一首、前跳、后跳、单曲循环、等歌曲自然结束、退出 Music、重开 Music。

每步记录操作时刻、通知日志是否出现和安全字段、状态或曲目更新时刻、`Query latency`。用于计算事件延迟的操作时刻由用户记下，Query latency 只涵盖采样请求往返。无通知 seek 用 **Drift at sample** 和 anchor 校正日志确认，重复试验区分偶然漏报。拒绝授权后观察自动采样是否停下，使用系统设置撤销已有权限时同样执行验证。

## C · TTML 和预览

合成测试覆盖 XML 结构、Unicode、相对与媒体时间、行/分段精度、译文、罗马音、和声、无效与不完整时间戳。实机分别选中英文和中文歌曲，再选日文或韩文。包含真实分段、逐行、附加语言、和声、持续长音与缺失歌词各一例。对照 Apple Music 和本地 TTML 页的行数、起止和标点，记录段精度，检查窗内暂停冻结、间奏、文本换行与切歌。含版权的完整歌词仅在本机看。

## D · 同步

连续播放至少 60 秒，暂停 10 秒后继续，快速前后 seek、连续切歌，再测试循环、休眠唤醒。分别使用内置扬声器、AirPods、其它外接输出测试。记录取样时刻的实际位置、估算位置、漂移，定位段时间。将 Apple Event 查询耗时、锚点误差、歌词时间戳偏移和听觉设备延迟分开记。Music 如无可用倍速功能，将该项标记为不适用。

## E · 性能

以同一曲目与输出设备比较 250 ms polling、事件 + 1 s、事件 + 2 s。每个模式先测 60 秒运行稳定后的 CPU、内存、采样计数和平均查询时长，再测至少 5 次前后 seek 的恢复时间。分别观察预览开启、预览隐藏、暂停和 Music 关闭的状态。Activity Monitor 记录 Probe 和 helper 的 CPU、内存。需要分辨渲染开销时用 Instruments 的 Time Profiler。记录缓存检索、XML 解析和从切歌到歌词可显示的延迟。每轮切换校准模式会重置聚合计数。诊断中的平均绝对漂移如含 seek，需要把稳态轮次单独保存。

## F · 权限和故障

在目标 macOS 和签名构建下观察 Automation 未授权、拒绝和撤销。macOS 缓存不可读时保存错误类型。用测试临时目录复现 schema 变化、缺少数据库、WAL 与文件回退。实际 Music 缓存如遇锁定或变化，只观察并重试。记录 `inspect-mac.sh` 的系统、SDK、SDEF 和文件存在性输出。

完成首轮请提供环境检查输出、B1–B4 各点结果、一次暂停/恢复/seek 后复制的诊断。通过这些数据可分别判断 cache 实验、播放脚本采样和窗口同步。

## macOS 27 设置窗口验收

使用完整 Xcode 和 macOS 27 SDK 执行 `./scripts/build.sh`，并检查生成的应用包是否包含 `Contents/Resources/Assets.car`。以下项目需要在 macOS 27 实机上验证。

- 确认应用包为 `LyricFloats.app`，Finder 与 Dock 显示 LyricFloats，诊断导出的版本为 `0.1.0`。启动后应打开主设置窗口，Dock 应只出现一个 LyricFloats 图标。切换应用或最小化时图标仍在，从 Dock 恢复窗口。用红色按钮和 ⌘W 分别关闭并从菜单栏重开，确认图标随窗口关闭和重开而消失、出现，歌词浮窗和菜单栏照常工作。
- 分别在 Music 已运行和未运行时启动 LyricFloats。已运行应自动查询，未运行时应等待 Music 打开。首次授权应出现系统提示。拒绝后检查不会重复提示，允许后可手动重连。若 Music 退出后再次打开，应恢复更新歌曲。
- 检查设置窗口在浅色和深色模式下的系统标题栏、红黄绿按钮、底部分页导航及滚动边缘。用 Icon Composer 打开 `Sources/LyricFloats/Resources/LyricFloats.icon`，核对图层顺序、默认和深色预览以及实际 Dock 图标。
- 切换简体中文、English 和跟随系统，核对设置各页、歌曲链接面板和菜单栏。重开应用后检查语言设置，并确认界面语言与歌词字形独立。
- 播放带歌词的歌曲，分别调整已唱与未唱颜色及不透明度，确认下一句跟随未唱样式。关闭下一句后看单行浮窗的高度及换行动画，重新开启后核对字号、距离和虚化。
- 开关液态玻璃背景，检查透明模式、深浅色桌面和辅助功能的减少透明度设置。浮窗点穿与按住 ⌘ 拖动应可照常使用。

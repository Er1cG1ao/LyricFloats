# Lyrics Probe v0.0.1 · 架构

Swift Package 同时提供跨平台可测试的 `LyricFloatsCore` 和 macOS 专用的 `LyricFloats`。构建脚本把 macOS 可执行文件包装成已签名应用。诊断模式和日常界面共享模型、缓存、TTML 与时间轴。Beta 沿用早期构建的 bundle ID，以保留现有设置。

```text
Music.app → Apple events in a persistent helper → playback sample → monotonic clock
Music.app cache → read-only index + bounded data files → match → XMLParser → lyrics model
playback clock + lyrics model → primary timeline → native NSPanel + diagnostic window
```

## 播放

AppKit 通过进程清单检测 Music。MainActor 上的 Probe 监听工作区启动、退出、唤醒通知和 Music 的分布式 `playerInfo`。后台串行队列向同一应用可执行文件的常驻 helper 发送采样请求，NSAppleScript 在 helper 的主线程内调用。脚本只查询播放属性。采样前检查 Music 正在运行，包 ID 目标仍有进程恰好退出时的竞态。正式版优先对比绑定 PID 的 ScriptingBridge。Automation 请求从用户点击 Connect 开始，拒绝后停止自动采样，重新尝试需要用户操作。

以发送与返回的中点估计采样单调时间。Probe 提供纯 250 ms polling、事件 + 1 s、事件 + 2 s 三种模式。默认为事件 + 2 s，每次读取完整状态用于基准对比。状态或曲目改变、事件触发，或者漂移至少 120 ms 时校正时钟。单调时间用于估算，诊断的墙上时间用于把操作和样本对应起来。播放速度默认 1，尚未从 Music 读取。暂无通知的 seek 最晚要等下个校准，延迟还包含 Apple Event 查询时间。

## 歌词

- 在 SQLite3 C API 上检查 schema，按索引扫描近期 `syllable-lyrics` 响应。没有活动 WAL 时用不可变、只读连接。有活动 WAL 时复制数据库和 WAL 到权限为 0700 的临时目录，SQLite 对副本使用只读连接，元数据返回后删除快照。复制上限 256 MiB。前后比较源数据库与 sidecar 的大小、修改时间和 inode，观测到变动时重试一次。有活动 rollback journal 时跳过索引。快照含原缓存布局，属短暂本地副本，进程异常终止可能留下临时目录。
- 只读取关联的响应 body，跳过链接和非 UUID 文件名。必要时用近期 UUID 文件回退。SQL、JSON、XML 和缓存检索均离开 UI 主线程。候选和单个 body 大小有上限。缓存查询任务在切歌时取消，generation 防止过期结果覆盖当前曲目。
- 已知 catalog ID 时精确按 ID 匹配。实时 AppleScript 查询当前仅提供 Music persistent ID，metadata 路径要求标题、歌手、专辑一致且时长差至多 2 秒。搜索范围内同时匹配多个 catalog ID 时报告歧义。相同 metadata 只有一个版本被缓存时仍可能判断错误。
- 统一时间单位为秒。Apple 模式按 media timeline 解析无单位数字和时钟值，带单位的 offset 相对父级。通用 TTML 可以显式启用父级相对模式。支持段落、嵌套 span、开始和结束、dur、继承、常用计时单位、角色、语言、和声以及按键连接的 metadata 译文和罗马音。未声明具体粒度的带真实 span 时间标为 `segment`。禁用外部实体，并限制 XML 体积与深度。
- 二分搜索进行行定位，使用区间前缀最大结束时间识别重叠。浮窗显示当前主歌词和下一行。逐行数据只在整行活动时着色，macOS 15 及之后，真实分段使用 SwiftUI TextRenderer 获取实际 glyph run 的排版几何，按片段时间在字形遮罩中线性推进。跨行片段在换行后继续消费同一个宽度预算。播放中的可见浮窗统一用一条高频时间线驱动字形填色和短暂的换句滚动。暂停及隐藏时停止动画刷新。透明无边框 NSPanel 按用户设置进行鼠标穿透。按住 Command 时浮窗可接收拖动事件，放开后恢复点穿设置。开启点穿且窗口可见时才采样修饰键状态。歌词时间查询与预览焦点分开，旧句最后一个定时片段结束后下一句可先到中央，扫色仍由 TTML 驱动。无可解析歌词时隐藏浮窗并停止修饰键采样。macOS 14 使用原预览样式。

## 正式版架构候选

待目标 Mac 达成 Probe 验收后，以 PID 安全的 Apple Events 或 ScriptingBridge 实现独立的 position-only 校准，对不同频率实测状态恢复。渲染以 CoreText 的 glyph run 和 Core Animation 为首选，布局缓存与动画更新在接口上解耦；比较单次行事件调度与连续动画，在暂停和 seek 时重建正确的 presentation state。官方缓存可用性决定产品是否把缓存提供者作为默认路径和如何展示不可用状态。

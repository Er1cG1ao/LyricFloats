# LyricFloats 0.1.0 beta

LyricFloats 是原生 macOS 菜单栏应用。它读取 Music.app 的播放状态和本地歌词缓存，在可独立移动的置顶窗口中同步显示歌词。

## 在 Mac 上构建和运行

解压 beta 源码包后，双击 `Build and Open LyricFloats.command` 可构建并打开应用。

需要 macOS 14 或更新版本，以及包含 Swift 6 的 Xcode 工具链。要在 macOS 27 上使用系统最新的窗口外观，请使用配备 macOS 27 SDK 的完整 Xcode 构建。构建脚本使用 `actool` 编译分层图标。较旧工具链或只有 Command Line Tools 时，使用兼容图标。

```bash
./scripts/inspect-mac.sh
swift test
./scripts/build.sh
open "dist/LyricFloats.app"
```

脚本生成本机架构的应用，稳定 bundle ID 为 `app.lyricfloats.probe`。默认使用临时签名。可设置 `LYRICFLOATS_SIGN_IDENTITY` 使用已有的本机代码签名身份，以便跨构建保持 Automation 授权。启动时会自动连接已运行的 Music。若 Music 尚未打开，LyricFloats 会等待它启动。首次连接时请允许 macOS 的 Automation 请求。若之前拒绝了，可在系统设置授权后点 **重新连接 Apple Music**。

若路径中出现 `.Trash` 或 `.Trashes`，先在 Finder 的废纸篓中恢复整个 LyricFloats 文件夹。若原位置已有同名目录，将待恢复的文件夹复制到另一处并核对内容。恢复后用新终端进入恢复的目录，运行 `pwd -P` 确认完整路径，再构建和打开应用。

开启 **显示桌面歌词** 后，歌词会随 Apple Music 自动切换。按住 **⌘** 并拖动浮窗任意位置可移动窗口，暂停时也可操作。暂停时歌词停留在暂停位置。默认可以点穿，也可以在浮窗设置关闭点穿。有歌词时间戳的长前奏和间奏会显示三个随播放进度填充的圆点。没有可用歌词时，浮窗自动隐藏。macOS 15 及之后，逐行歌词可按整句时间从左到右填色，逐词歌词沿用官方分段时间。LyricFloats 驻留菜单栏。关闭主窗口后，音符图标仍可以显示、隐藏桌面歌词或重新打开主窗口，也可从这里退出。升级前先从旧版菜单栏或 Dock 退出旧实例。

启动即打开主设置窗口，关闭后可从菜单栏的 **设置…** 重开。窗口打开或最小化时，LyricFloats 在 Dock 显示图标。关闭设置后回到菜单栏驻留模式。底部导航在同一窗口切换 **通用**、**外观**、**歌词匹配**。通用页显示当前歌曲，并提供桌面歌词、鼠标点穿和界面语言选项。外观页可分别调整已唱和未唱的颜色与不透明度，并设置当前句字号。下一句可单独开关，共用未唱颜色和不透明度。开启后可调整字号、虚化和两行中心距离。液态玻璃浮窗背景在 macOS 26 或更新版本和支持该 API 的 Xcode 构建中启用，其他版本使用系统材质。设置保存在本机。

如果自动匹配未命中，主页面会提供 **重新查找** 和 **使用歌曲链接**。选择 **使用歌曲链接** 后，可粘贴当前歌曲的 Apple Music 单曲链接。成功匹配的歌曲 ID 会记在本机。也可在设置启用 **自动查询 Apple 歌曲 ID**。本地匹配失败时仅向 Apple 公共目录发送曲名、歌手和地区查询条件，使用返回的准确版本 ID 复查本地歌词。该选项默认关闭。**中文歌词字形** 可选择简体、繁体或原始字形。

无 Music 环境的原生 UI 演示使用自造歌词。先退出正常模式的 LyricFloats，再运行：

```bash
open "dist/LyricFloats.app" --args --demo
```

## 验证资料

- [首次实机实验与验收步骤](docs/TEST_PLAN.md)
- [当前 Probe 结果与未验证事项](docs/PROBE_RESULTS.md)
- [参考源码与许可证研究](docs/RESEARCH.md)
- [架构](docs/ARCHITECTURE.md)
- [路线图](docs/ROADMAP.md)
- [第三方来源](THIRD_PARTY.md)

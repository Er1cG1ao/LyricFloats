# LyricFloats

**Apple Music 的桌面悬浮歌词。** LyricFloats 在 macOS 菜单栏运行，读取 Music 的播放状态和本地歌词，把同步歌词显示在可移动的置顶浮窗中。

Native floating lyrics for Apple Music on macOS. Lyrics stay visible while you work in other apps.

## 下载 0.1.0 Beta

目前提供源码构建包，需要 **macOS 14 或更新版本**和**支持 Swift 6 的 Xcode 工具链**。建议使用完整 Xcode，以编译分层图标和启用系统支持的 Liquid Glass 效果。 [GitHub Releases](https://github.com/Er1cG1ao/LyricFloats/releases)

1. 解压源码包，双击 `Build and Open LyricFloats.command`。
2. 在 Apple Music 播放歌曲。LyricFloats 会自动连接。首次运行时，请在 macOS 提示中允许自动化访问 Music。
3. 在「通用」开启「显示桌面歌词」。按住 **⌘** 拖动浮窗，即使开启鼠标点穿也可以移动它。

源码构建也可从终端执行：

```bash
./scripts/build.sh
open "dist/LyricFloats.app"
```

## 浮窗与设置

- 支持逐词歌词高亮。只有逐行时间戳时，可根据整句时长估算扫动进度。长前奏和间奏会用圆点显示进度。
- 「外观」可调整已唱和未唱部分的颜色与不透明度、字号、下一句的距离和虚化。浮窗可设为透明，或在支持的系统与构建工具链上启用 Liquid Glass。
- 界面支持简体中文和 English，也可跟随系统。中文歌词字形可独立选择简体、繁体或原始。
- 关闭设置窗口后，LyricFloats 继续驻留菜单栏。点击菜单栏音符可重新打开设置、切换浮窗或退出。

## 找不到歌词时

歌词来自 Apple Music 在这台 Mac 上的缓存。即使 Music 自己能显示歌词，LyricFloats 也可能暂时读取不到对应缓存。可在 Music 打开该曲的歌词面板，再回 LyricFloats 点「重新查找」。如果歌曲版本匹配有误，可用「使用歌曲链接」粘贴当前曲目的 Apple Music 分享链接。

「歌词匹配」里的自动歌曲 ID 查询默认关闭。只有启用后才会向 Apple 公共目录查询歌名、歌手和地区。歌词内容仍从本机缓存读取。

## 反馈与开发

欢迎提交问题。请注明 macOS 版本、LyricFloats 版本和复现步骤。 [GitHub Issues](https://github.com/Er1cG1ao/LyricFloats/issues)

- 核心测试可运行 `swift test`。没有播放环境时，可运行 `open "dist/LyricFloats.app" --args --demo` 查看合成歌词演示。
- [更新日志](CHANGELOG.md) · [测试说明](docs/TEST_PLAN.md) · [第三方参考](THIRD_PARTY.md)

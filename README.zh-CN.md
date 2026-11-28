<p align="center">
  <img src="Branding/LyricFloats.png" width="128" alt="LyricFloats 应用图标">
</p>

# LyricFloats

**为 macOS 上的 Apple Music 提供桌面悬浮歌词。**

LyricFloats 是原生菜单栏应用，自动跟随 Apple Music 播放进度，在可移动的置顶浮窗里显示同步歌词。

[English](README.md) · **简体中文**

[下载 Beta](https://github.com/Er1cG1ao/LyricFloats/releases/tag/v0.1.1-beta) · [从源码构建](#从源码构建) · [反馈问题](https://github.com/Er1cG1ao/LyricFloats/issues)

## 功能

- **同步播放进度。** 自动连接 Music 并高亮正在播放的歌词。只有逐行时间戳时，按整句时长估算扫动进度。
- **自定义桌面浮窗。** 可以调整字号、已唱和未唱部分的颜色与不透明度、下一句的距离与虚化。背景可设为透明，也可在支持的系统上启用 Liquid Glass。
- **按需隐藏歌词。** 暂停和播放结束可分别设置隐藏延迟，也可保留歌词。间奏倒计时圆点会依次整颗变色。
- **按住 ⌘ 拖动。** 即使开启鼠标点穿，按住 Command 也能移动浮窗。关闭设置窗口后，LyricFloats 继续驻留菜单栏。
- **选择界面和歌词字形。** 界面支持 English、简体中文和跟随系统。中文歌词字形可单独选择原始、简体或繁体。

## 安装与使用

**0.1.1 Beta** 提供源码构建包。构建需要 **macOS 14 或更新版本**和**支持 Swift 6 的 Xcode 工具链**。

1. 从 [Beta Release](https://github.com/Er1cG1ao/LyricFloats/releases/tag/v0.1.1-beta) 下载 **Source code (zip)**，解压后双击 `Build and Open LyricFloats.command`。
2. 在 Music 中播放一首歌。首次连接时，请在 macOS 的自动化提示中允许 LyricFloats 访问 Music。
3. 在「通用」开启「显示桌面歌词」，在「外观」调整浮窗样式。

## 歌词来源与隐私

歌词从 Music 的本机缓存读取。有时 Music 能显示歌词，但对应缓存尚不可用。可以打开 Music 的歌词面板，再回 LyricFloats 点「重新查找」。歌曲匹配失败时，可用「使用歌曲链接」粘贴当前曲目的 Apple Music 分享链接。

自动歌曲 ID 查询默认关闭。开启后，LyricFloats 会把歌名、歌手和商店地区发送到 Apple 公共目录，以识别歌曲版本。歌词正文仍从本机缓存读取。

## 从源码构建

```sh
git clone https://github.com/Er1cG1ao/LyricFloats.git
cd LyricFloats
swift test
./scripts/build.sh
open "dist/LyricFloats.app"
```

请使用完整 Xcode 编译分层应用图标。在支持的 macOS 上，使用提供 Liquid Glass API 的 SDK 构建即可启用对应的窗口效果。想在 Music 未播放时试用，可以先退出 LyricFloats，再运行 `open "dist/LyricFloats.app" --args --demo`。

[更新日志](CHANGELOG.md) · [架构](docs/ARCHITECTURE.md) · [测试说明](docs/TEST_PLAN.md)

## 反馈与贡献

反馈时请附上 LyricFloats 版本、macOS 版本及复现步骤。分享诊断内容前，请移除个人信息。 [GitHub Issues](https://github.com/Er1cG1ao/LyricFloats/issues)

## 许可证

LyricFloats 采用 MIT 许可证。 [许可证](LICENSE) · [第三方参考](THIRD_PARTY.md)

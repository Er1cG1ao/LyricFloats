<p align="center">
  <img src="Branding/LyricFloats.png" width="128" alt="LyricFloats app icon">
</p>

# LyricFloats

**Floating lyrics for Apple Music on macOS.**

LyricFloats is a native menu bar app that follows Apple Music playback and displays synchronized lyrics in a movable, always-on-top window.

**English** · [简体中文](README.zh-CN.md)

[Download the beta](https://github.com/Er1cG1ao/LyricFloats/releases/tag/v0.1.1-beta) · [Build from source](#build-from-source) · [Report an issue](https://github.com/Er1cG1ao/LyricFloats/issues)

## What it does

- **Follow the music.** Connect to Music automatically and highlight lyrics in sync. When only line timing is available, the sweep estimates progress across the line.
- **Keep lyrics in view.** Customize the floating window's text size, sung and unsung colors and opacity, and next-line spacing and blur. Use a transparent background or Liquid Glass where supported.
- **Hide lyrics on your schedule.** Set separate delays for pausing and playback ending, or keep lyrics visible. Instrumental countdown dots change color one at a time.
- **Move the window with ⌘.** Hold Command and drag, even with click-through enabled. Closing Settings leaves LyricFloats running in the menu bar.
- **Choose your language.** The interface supports English, Simplified Chinese, and the system setting. Chinese lyric text can independently use the original, simplified, or traditional form.

## Install and start

**0.1.1 Beta** is available as source. Building requires **macOS 14 or later** and Xcode tools with **Swift 6**.

1. Download **Source code (zip)** from the [Beta release](https://github.com/Er1cG1ao/LyricFloats/releases/tag/v0.1.1-beta), extract it, and run `Build and Open LyricFloats.command`.
2. Play a song in Music. On first connection, allow LyricFloats to access Music in the macOS Automation prompt.
3. Turn on **Show desktop lyrics** under **General**. Adjust the window under **Appearance**.

## Lyrics and privacy

LyricFloats reads lyrics from the local Music cache. Music may display lyrics before a matching cache entry is available. If nothing appears, open the song's lyrics panel in Music and choose **Try Again** in LyricFloats. If matching fails, **Use Song Link** accepts the current track's Apple Music share link.

Automatic song ID lookup is off by default. When enabled, it sends track and artist metadata and a storefront to Apple's public catalog to help identify the right recording. Lyrics are still read from the local cache.

## Build from source

```sh
git clone https://github.com/Er1cG1ao/LyricFloats.git
cd LyricFloats
swift test
./scripts/build.sh
open "dist/LyricFloats.app"
```

Use full Xcode to compile the layered app icon. On supported macOS versions, building with an SDK that provides Liquid Glass also enables the corresponding window effects. To try the app without Music playback, quit any running instance and launch with `open "dist/LyricFloats.app" --args --demo`.

[Changelog](CHANGELOG.md) · [Architecture](docs/ARCHITECTURE.md) · [Test plan](docs/TEST_PLAN.md)

## Help and contribute

Include the LyricFloats version, macOS version, and steps to reproduce when reporting an issue. Remove personal information from any diagnostic output you share. [GitHub Issues](https://github.com/Er1cG1ao/LyricFloats/issues)

## License

LyricFloats is available under the MIT License. [License](LICENSE) · [Third-party references](THIRD_PARTY.md)

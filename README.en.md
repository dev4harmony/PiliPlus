<div align="center">
  <img width="160" height="160" src="assets/images/logo/logo.png" alt="PiliPlus logo" />
  <h1>PiliPlus for HarmonyOS / OpenHarmony</h1>
  <p>HarmonyOS / OpenHarmony port of <strong>PiliPlus</strong>, a third-party Bilibili client built with Flutter</p>

  <p>
    <a href="README.md">简体中文</a> | <strong>English</strong>
  </p>

  <p>
    <a href="https://github.com/dev4harmony/PiliPlus/releases"><img src="https://img.shields.io/github/v/release/dev4harmony/PiliPlus?include_prereleases" alt="GitHub Release" /></a>
    <a href="https://github.com/dev4harmony/PiliPlus/stargazers"><img src="https://img.shields.io/github/stars/dev4harmony/PiliPlus" alt="GitHub Stars" /></a>
    <a href="https://github.com/dev4harmony/PiliPlus/releases"><img src="https://img.shields.io/github/downloads/dev4harmony/PiliPlus/total" alt="GitHub Downloads" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/github/license/dev4harmony/PiliPlus" alt="License" /></a>
  </p>

  <p>Maintained by <a href="https://github.com/orgs/dev4harmony/teams/flutter-dev">dev4harmony/flutter-dev</a> · QQ Group: <strong>1106472996</strong></p>
</div>

## Overview & Upstream Relationship

The `ohos` branch of this repository (`dev4harmony/PiliPlus`) ports upstream [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) to HarmonyOS / OpenHarmony devices.

| Repository | Role / Relationship |
| --- | --- |
| [dev4harmony/PiliPlus](https://github.com/dev4harmony/PiliPlus) (this repo, `ohos` branch) | **HarmonyOS port of PiliPlus**; bundle name `com.example.piliplus`, dedicated to HarmonyOS / OpenHarmony platform adaptation |
| [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) | **Product upstream**: provides core features, UI, and cross-platform implementation |

> [!IMPORTANT]
> This branch focuses exclusively on **porting PiliPlus to HarmonyOS** and syncing regularly with upstream:
>
> - Almost all features, UI, and behaviors unrelated to the HarmonyOS platform are implemented upstream in [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus). This branch generally does not add platform-independent features or alter upstream behavior.
> - For **Android / iOS / Windows / Linux / macOS** builds, please visit [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus).

## Highlights

### HarmonyOS Platform Adaptation

- **Multi-form-factor support**: Adapted for HarmonyOS phones, tablets, foldables, and 2-in-1 devices (`phone` / `tablet` / `2in1`), with dedicated handling for fold state, orientation, and cutout safe areas.
- **App Cloning**: Uses bundle name `com.example.piliplus` and supports HarmonyOS app cloning (up to 5 instances).
- **Native system integration**: Supports system Picture-in-Picture (PiP), cross-device continuation, home screen service widgets, background audio playback & offline caching, and deep links (`bilibili://`, `bilibili.com`, `b23.tv`).
- **Hardware composition optimization**: Includes Flutter engine rendering patches so video and WebView platform views can enter RenderService hardware composition whenever possible (see [tool/patches/README.md](tool/patches/README.md)).

### Inherited Upstream PiliPlus Features

- **Full browsing & social features**: Recommendations, hot feeds, anime, live streams, courses, articles, and dynamics; rich-text & image comments, nested comment conversations and sorting, publishing/editing/reposting dynamics, private messages, polls, notes, batch management for favorites & watch later, plus incognito and guest modes.
- **Playback & viewing experience**: Gesture controls for brightness/volume/seeking, long-press speed boost, thumbnail scrubbing previews, high-energy progress bar, hardware acceleration & super resolution, video/audio/decoder selection, SponsorBlock, anime intro/outro skipping, interactive videos, background audio playback, and DLNA casting.
- **Danmaku, subtitles & live rooms**: Standard, advanced, member-colored, and merged danmaku; tap-to-hover danmaku actions (like/copy/report); subtitle sizing and AI original-audio translation; live danmaku, SuperChat, and Live Photo support.
- **Accounts, caching & extras**: Multi-account switching, Cookie / SMS / Geetest login, offline caching & playback, GIF capture from videos, shopping post/comment blocking & blacklist filtering, and WebDAV settings backup/restore.

For the full feature list, see upstream [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus).

## Screenshots

<div align="center">
  <img src="assets/screenshots/510shots_so.png" width="31%" alt="PiliPlus mobile screenshot 1" />
  <img src="assets/screenshots/174shots_so.png" width="31%" alt="PiliPlus mobile screenshot 2" />
  <img src="assets/screenshots/850shots_so.png" width="31%" alt="PiliPlus mobile screenshot 3" />
  <br />
  <img src="assets/screenshots/main_screen.png" width="95%" alt="PiliPlus widescreen screenshot" />
  <p><sub>Note: General UI previews; minor visual details on HarmonyOS may vary depending on device form factor and system adaptation.</sub></p>
</div>

## Download & Installation

- **Prebuilt packages**: Download from [Releases](https://github.com/dev4harmony/PiliPlus/releases), or clone the repository and build locally.
- **System requirements**: HarmonyOS **6.0.2 (API 22)** or later.
- **Installation note**: GitHub Releases distribute unsigned packages (`PiliPlus_ohos_<tag>_unsigned.hap`). Sign the package yourself before installing, or build and install locally via DevEco Studio.
- **Community**: QQ Group **1106472996**.

## Issue Reporting

Please route issues to the right repository before opening a new one:

- **HarmonyOS-specific issues** (reproducible only on the HarmonyOS build, not on upstream Android/desktop builds):
  1. Check the [Issue board](https://github.com/users/qinshah/projects/1) and search [existing dev4harmony/PiliPlus issues](https://github.com/dev4harmony/PiliPlus/issues?q=is%3Aissue) first to avoid duplicates.
  2. Verify you are on the latest release and rule out network, account, or local configuration issues.
  3. Submit using the bug report template and include your app version, HarmonyOS version, device model, and error logs when possible.
- **Platform-independent bugs or feature requests**: Please report them upstream at [bggRGjQaUbCoE/PiliPlus Issues](https://github.com/bggRGjQaUbCoE/PiliPlus/issues).

## Build & Development

> [!TIP]
> The compile target SDK has been updated to **API 26.0.0** (`targetSdkVersion: 26.0.0`). Please install the latest matching DevEco Studio and HarmonyOS SDK from Huawei's official developer portal to avoid build failures.

### 1. Set Up Environment

1. Install DevEco Studio and the HarmonyOS SDK (API 26.0.0).
2. Use the [`oh-3.47.9-dev` branch of CPF-Flutter/flutter_flutter](https://gitcode.com/CPF-Flutter/flutter_flutter/tree/oh-3.47.9-dev). Run `flutter --version` to confirm HarmonyOS Flutter **3.47.9** and Dart `>=3.13.0`.

### 2. Precache Artifacts & Apply Rendering Patches

Run once before your first build (and again after `flutter upgrade`); the script is idempotent:

```bash
flutter precache --ohos

# macOS / Linux / Git Bash
bash tool/apply_patches.sh

# Windows (PowerShell)
powershell -ExecutionPolicy Bypass -File tool\apply_patches.ps1
```

See [tool/patches/README.md](tool/patches/README.md) for technical details. The project can still compile without these patches, but video and WebView platform views will not enter hardware composition.

### 3. Run & Build

- **Option A: VS Code (Recommended)**  
  Use the included VS Code launch configuration (F5) or run the `build_hap` task. [.vscode/tasks.json](.vscode/tasks.json) automatically chains `precache_ohos → apply_patches → build_env → build_hap` so required build environment variables are injected.
- **Option B: Command Line**

  ```bash
  dart .vscode/build_env.dart
  flutter pub get
  flutter build hap --release --dart-define-from-file=.vscode/env.json
  ```

### Troubleshooting

- If `flutter pub get` fails with **`Package not available (the pubspec for image_picker 1.1.2 from git has version 1.0.2).`**, see [this Juejin guide](https://juejin.cn/post/7602936997175132212).

### Contributing

Pull requests improving HarmonyOS adaptation and fixes are very welcome! Before contributing, please read [AGENT.md](AGENT.md) for the architecture and HarmonyOS adaptation layer boundaries, core platform invariants, upstream sync workflow, and dependency rules.

## Disclaimer & License

- This project is developed for personal learning and testing purposes only. Please delete it within 24 hours of downloading.
- All APIs used are collected from publicly available sources; this project does not provide any cracked or infringing content. Please contact us for removal if any infringement exists.
- Licensed under the [GNU General Public License v3.0 (GPL-3.0)](LICENSE).

## Acknowledgements

- **Upstream projects**: [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus), [orz12/PiliPalaX](https://github.com/orz12/PiliPalaX), [guozhigq/pilipala](https://github.com/guozhigq/pilipala)
- **HarmonyOS port & community**: Members of [dev4harmony/flutter-dev](https://github.com/orgs/dev4harmony/teams/flutter-dev), [ErBW_s](https://github.com/ErBWs) (media_kit HarmonyOS adaptation), and all developers and contributors
- **Core open-source libraries & references**: [bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect), [flutter_meedu_videoplayer](https://github.com/zezo357/flutter_meedu_videoplayer), [media-kit](https://github.com/media-kit/media-kit), [dio](https://pub.dev/packages/dio), and others

## Star History

<a href="https://www.star-history.com/?repos=dev4harmony%2FPiliPlus&type=date&legend=bottom-right">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/chart?repos=dev4harmony/PiliPlus&type=date&theme=dark&legend=top-left" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/chart?repos=dev4harmony/PiliPlus&type=date&legend=top-left" />
    <img alt="Star History Chart" src="https://api.star-history.com/chart?repos=dev4harmony/PiliPlus&type=date&legend=top-left" />
  </picture>
</a>

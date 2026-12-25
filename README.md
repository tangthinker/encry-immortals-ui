<p align="center">
  <img src="docs/assets/app-icon.png" width="96" alt="Encry Immortals app icon">
</p>

<h1 align="center">Encry Immortals</h1>

<p align="center">
  <strong>Encrypted, incremental backups for macOS and Windows</strong><br>
  Browse snapshots and restore files from your own drive. No account required.
</p>

<p align="center">
  <a href="https://github.com/tangthinker/encry-immortals-ui/releases/latest"><img alt="Latest stable release" src="https://img.shields.io/github/v/release/tangthinker/encry-immortals-ui?label=release&amp;color=0969da&amp;logo=github&amp;logoColor=white"></a>
  <a href="https://github.com/tangthinker/encry-immortals-ui/actions/workflows/release.yml"><img alt="Release tests and build" src="https://img.shields.io/github/actions/workflow/status/tangthinker/encry-immortals-ui/release.yml?event=push&amp;label=tests%20%26%20build"></a>
  <a href="https://github.com/tangthinker/encry-immortals-ui/releases"><img alt="Total downloads" src="https://img.shields.io/github/downloads/tangthinker/encry-immortals-ui/total?color=0969da"></a>
  <a href=".github/workflows/release.yml"><img alt="Flutter version" src="https://img.shields.io/badge/dynamic/yaml?url=https://raw.githubusercontent.com/tangthinker/encry-immortals-ui/main/.github/workflows/release.yml&amp;query=$.env.FLUTTER_VERSION&amp;label=Flutter&amp;color=02569B&amp;logo=flutter&amp;logoColor=white"></a>
  <a href="https://github.com/tangthinker/encry-immortals"><img alt="Go version" src="https://img.shields.io/badge/dynamic/yaml?url=https://raw.githubusercontent.com/tangthinker/encry-immortals-ui/main/.github/workflows/release.yml&amp;query=$.env.GO_VERSION&amp;label=Go&amp;color=007D9C&amp;logo=go&amp;logoColor=white"></a>
  <a href="#installation"><img alt="Supported platforms" src="https://img.shields.io/badge/OS-macOS%20%7C%20Windows-24292f"></a>
</p>

<p align="center">
  <a href="https://github.com/tangthinker/encry-immortals-ui/releases/latest"><strong>Download</strong></a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <img src="docs/assets/overview-en.png" width="100%" alt="Vault health, latest backup, and source and backup folders"><br>
  <sub>The app currently uses Simplified Chinese. Screenshots and button labels here are translated into English.</sub>
</p>

## Installation

[Latest release](https://github.com/tangthinker/encry-immortals-ui/releases/latest) · [Changelog](CHANGELOG.md)

| Platform | Package |
| --- | --- |
| macOS | Choose **Universal** for Intel or Apple silicon, or **arm64** for Apple silicon only. Drag the signed and notarized app into Applications. |
| Windows&nbsp;x64 | Run the **EXE** installer or extract the **portable ZIP**. Both builds are unsigned. |

## Quick start

1. Select **New Workspace**. Choose a source folder and an empty backup folder. Neither folder can contain the other.
2. Set a master password, select **Create Vault**, and save the Armor Key.
3. Open **Backup** and select **Preview** to review changes. Select **Start Backup** to save a snapshot.
4. Inspect a snapshot in **History**. To test it, open **Restore**, choose that snapshot and a separate empty folder, then select **Start Restore**. The app verifies the backup chain before restoring files.

> [!IMPORTANT]
> Store the **Armor Key** separately from your **master password**. After reinstalling or moving to another computer, you need both to import your workspace.

<p align="center">
  <a href="docs/assets/history-en.png"><img src="docs/assets/history-en.png" width="49%" alt="History with the files changed in a snapshot"></a>
  <a href="docs/assets/schedule-en.png"><img src="docs/assets/schedule-en.png" width="49%" alt="Backup schedules and next run times for three workspaces"></a>
</p>

## Schedules and updates

Under **Schedules**, set each workspace to back up daily, weekly, monthly, or at a fixed interval. Keep the app running and the workspace unlocked. By default, closing the window leaves the app running in the menu bar or system tray.

By default, the app checks GitHub Releases at startup and every 12 hours. In [**Settings → Software Update**](docs/assets/updates-en.png), choose **Update Automatically** to download and verify updates in the background and install them when you quit. Choose **Check Manually** to disable background checks.

## Build from source

Install the Flutter and Go versions in the [release workflow](.github/workflows/release.yml). On macOS, install Xcode. On Windows, install Visual Studio with **Desktop development with C++**.

```sh
git clone --recurse-submodules https://github.com/tangthinker/encry-immortals-ui.git
cd encry-immortals-ui
flutter pub get
flutter test
```

Build with `./tool/build_macos.sh` on macOS or `.\tool\build_windows.ps1` in Windows PowerShell.

[Backup engine](https://github.com/tangthinker/encry-immortals) · [Integration contract](docs/integration-contract.md) · [macOS signing](docs/macos-signing.md)

## Feedback and license

When [reporting a bug](https://github.com/tangthinker/encry-immortals-ui/issues), include your OS, app version, and steps to reproduce. Remove passwords, Armor Keys, and private paths from logs and screenshots.

All rights reserved. Please contact the maintainer before reusing or redistributing the source.

<p align="center"><img src="docs/assets/app-icon.png" width="80" alt="Encry Immortals app icon"></p>
<h1 align="center">Encry Immortals</h1>
<p align="center"><a href="README.zh-CN.md">简体中文</a> · <strong>English</strong></p>

Encry Immortals creates encrypted, incremental backups of local folders on macOS and Windows. Browse changes in each backup and restore any snapshot to a separate folder. The interface is in Simplified Chinese.

## Download [v2.1.0](https://github.com/tangthinker/encry-immortals-ui/releases/tag/v2.1.0)

| Platform | Installer | Archive |
| --- | --- | --- |
| macOS Universal (Intel + Apple silicon) | [DMG](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-universal.dmg) | [ZIP](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-universal.zip) |
| macOS Apple silicon (arm64) | [DMG](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-arm64.dmg) | [ZIP](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-arm64.zip) |
| Windows x64 | [EXE](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-2.1.0-Windows-x64.exe) | [Portable ZIP](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-2.1.0-Windows-x64-portable.zip) |

On macOS, drag the signed and notarized app into Applications before opening it. Windows builds are unsigned.

<img src="docs/assets/overview.png" width="100%" alt="Workspace overview in Encry Immortals">

## Back up and restore

1. Select **新建工作区** (New workspace). Choose a source folder and a separate, empty backup folder. Neither folder can contain the other.
2. Set a master password and select **创建备份库**. **Store the Armor Key separately from your password.** After reinstalling or switching computers, you’ll need both to import the backup with **导入已有工作区**.
3. Open **备份** (Backup). Select **预演** to preview changes, then **开始备份** to save them.
4. Review changes in **历史** (History). To test a restore, open **恢复** (Restore), choose a snapshot and a separate empty folder, then select **开始恢复**.

Set a schedule for each workspace under **定时备份** (Scheduled backups). Keep the app running and the workspace unlocked. By default, closing the window leaves the app running in the menu bar or system tray.

<p align="center">
  <a href="docs/assets/history.png"><img src="docs/assets/history.png" width="49%" alt="Backup history and snapshot details"></a>
  <a href="docs/assets/schedule.png"><img src="docs/assets/schedule.png" width="49%" alt="Backup schedules and next run times by workspace"></a>
</p>

## Software updates

To upgrade from an earlier version, install v2.1.0 manually. Choose an update mode under [设置 → 软件更新](docs/assets/updates.png) (Settings → Software Update).

- **自动检查** (default) checks GitHub Releases for stable versions at startup and every 12 hours.
- **自动更新** also downloads and verifies updates in the background. Quit the app to install a pending update, then unlock your workspaces after restarting.
- **手动检查** checks only when you select **检查更新**.

## Build from source

Release builds use Flutter 3.47.5 and Go 1.27.1. Install Xcode on macOS or Visual Studio with the **Desktop development with C++** workload on Windows.

```sh
git clone --recurse-submodules https://github.com/tangthinker/encry-immortals-ui.git
cd encry-immortals-ui
flutter pub get
```

Run `./tool/build_macos.sh` on macOS or `.\tool\build_windows.ps1` in PowerShell on Windows.

[Changelog](CHANGELOG.md) · [Backup engine](https://github.com/tangthinker/encry-immortals) · [Integration contract](docs/integration-contract.md) · [macOS signing](docs/macos-signing.md)

All rights reserved. Please open an issue before reusing or redistributing the source.

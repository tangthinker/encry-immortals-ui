<p align="center"><img src="docs/assets/app-icon.png" width="80" alt="Encry Immortals app icon"></p>
<h1 align="center">Encry Immortals</h1>
<p align="center"><a href="README.zh-CN.md">简体中文</a> · <strong>English</strong></p>

Encry Immortals creates encrypted, incremental backups of local folders on macOS and Windows. Browse changes in each backup and restore any snapshot to a separate folder.

## [Download the latest release](https://github.com/tangthinker/encry-immortals-ui/releases/latest)

- **macOS** — Universal runs on both Intel and Apple silicon. The arm64 build is for Apple silicon only. Drag the signed and notarized app into Applications.
- **Windows x64** — Choose the EXE installer or portable ZIP. Both are unsigned.

The app currently uses Simplified Chinese. The screenshots and button labels below are translated into English for reference.

<img src="docs/assets/overview-en.png" width="100%" alt="Workspace overview in Encry Immortals">

## Back up and restore

1. Select **New Workspace**. Choose a source folder and a separate, empty backup folder. Neither folder can contain the other.
2. Set a master password and select **Create Vault**. **Store the Armor Key separately from your password.** After reinstalling or switching computers, you’ll need both to use **Import Existing Workspace**.
3. Open **Backup** and select **Preview** to see what changed. Select **Start Backup** to save the changes.
4. Review changes in **History**. To test a restore, open **Restore**, choose a snapshot and a separate empty folder, then select **Start Restore**.

Set a schedule for each workspace under **Schedules**. Keep the app running and the workspace unlocked. By default, closing the window leaves the app running in the menu bar or system tray.

<p align="center">
  <a href="docs/assets/history-en.png"><img src="docs/assets/history-en.png" width="49%" alt="Backup history and snapshot details"></a>
  <a href="docs/assets/schedule-en.png"><img src="docs/assets/schedule-en.png" width="49%" alt="Backup schedules and next run times by workspace"></a>
</p>

## Software updates

Choose an update mode under [Settings → Software Update](docs/assets/updates-en.png). If your version lacks this option, install the latest release manually.

- **Check Automatically** (default) looks for stable releases on GitHub at startup and every 12 hours.
- **Update Automatically** also downloads and verifies updates in the background. Quit the app to install a pending update, then unlock your workspaces after restarting.
- **Check Manually** turns off background checks. Select **Check for Updates** to look for a new release.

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

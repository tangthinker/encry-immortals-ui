<p align="center">
  <img src="docs/assets/app-icon.png" width="112" alt="Encry Immortals app icon">
</p>

<h1 align="center">Encry Immortals</h1>

<p align="center">
  <strong>Local-first, encrypted, incremental backups for macOS and Windows.</strong><br>
  <sub>No account. No cloud lock-in. No master password on disk.</sub>
</p>

<p align="center">
  <a href="README.zh-CN.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  <a href="https://github.com/tangthinker/encry-immortals-ui/releases"><img alt="Release" src="https://img.shields.io/github/v/release/tangthinker/encry-immortals-ui?label=release&color=005CC8"></a>
  <a href="https://github.com/tangthinker/encry-immortals-ui/actions/workflows/release.yml"><img alt="Release workflow" src="https://github.com/tangthinker/encry-immortals-ui/actions/workflows/release.yml/badge.svg"></a>
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.47.5-02569B?logo=flutter&logoColor=white">
  <img alt="Go" src="https://img.shields.io/badge/Go-1.27-00ADD8?logo=go&logoColor=white">
  <img alt="Tests" src="https://img.shields.io/badge/tests-131-167230">
  <img alt="Platforms" src="https://img.shields.io/badge/platform-macOS%20%7C%20Windows-1D1D1F">
</p>

> [!NOTE]
> **v2.1.0** adds GitHub Release updates for Windows x64, macOS Universal and Apple Silicon. Choose **设置 → 软件更新** to enable automatic downloads and installation on quit.
> macOS builds are Developer ID signed, notarized by Apple, and stapled; Windows builds are CI-produced and still require physical-host validation and Authenticode signing before broader distribution.

---

<p align="center">
  <a href="#why-encry-immortals">Why</a> ·
  <a href="#a-quick-look">Screens</a> ·
  <a href="#what-it-does">Features</a> ·
  <a href="#background-tray--scheduled-backups">Tray & Scheduling</a> ·
  <a href="#keyboard-shortcuts">Shortcuts</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#security-model">Security</a> ·
  <a href="#download--install">Download</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="#roadmap--known-limitations">Roadmap</a>
</p>

## Why Encry Immortals?

Most backup tools ask you to trust an account, a sync provider, or a proprietary blob format.
Encry Immortals takes a different route:

- **A local vault, sealed by a hash chain.** Every backup produces a verifiable commit; every restore enforces a `doctor --chain` preflight.
- **A separate Go sidecar, not a black box.** The UI speaks a typed, documented JSON contract to the `eimmortal` CLI binary — everything the GUI shows is backed by inspectable core output.
- **No password persistence.** The master password goes only through sidecar `stdin`, stays in process memory for unlocked sessions, and is wiped on lock or quit.
- **A true desktop workstation.** Apple macOS Split-View chrome, native menu bar / system tray residency, keyboard shortcuts, and offline-first operation.

The result is a small, auditable backup console for people who want their archive to outlive any service.

## A quick look

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/m1-dashboard-light.jpg" alt="Dashboard in light mode"><br>
      <sub><b>Dashboard</b> · light · chain health, latest commit, storage facts</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/m1-dashboard.jpg" alt="Dashboard in dark mode"><br>
      <sub><b>Dashboard</b> · dark · the same facts, same hierarchy</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/m1-onboarding-light.jpg" alt="Onboarding: create or join a vault"><br>
      <sub><b>Onboarding</b> · create a new vault or join an existing TargetDir</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/m1-onboarding-params-light.jpg" alt="Backup parameters during onboarding"><br>
      <sub><b>Parameter studio</b> · normal and advanced settings before the first command</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/m1-settings-schedule-light.jpg" alt="Scheduled backups settings"><br>
      <sub><b>Scheduled backups</b> · multi-workspace schedules, run history & logs</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/m1-backup.jpg" alt="Backup progress and logs"><br>
      <sub><b>Backup</b> · dry runs, live progress, logs and lock recovery</sub>
    </td>
  </tr>
</table>

More screens: **[unlock](docs/assets/m1-unlock.jpg)** · **[history](docs/assets/m1-history.jpg)** · **[restore](docs/assets/m1-restore.jpg)** · **[verify](docs/assets/m1-verify.jpg)** · **[settings](docs/assets/m1-settings-light.jpg)** · **[advanced parameters](docs/assets/m1-settings-params-light.jpg)**

## What it does

| Area | Capabilities |
|---|---|
| **Multi-workspace pool** | Create, import, and switch isolated workspaces (`profile.json`, `config.toml`, and local control plane each). Existing single-workspace installs migrate automatically; switching keeps other unlocked workspaces active in memory. |
| **Vault lifecycle** | Initialize a new TargetDir or join one from another machine with an Armor Key. Configure storage, compression, scan, and integrity options before running the first command. |
| **Incremental backups** | Scan → chunk → zstd → encrypt → pack. Dry-run preview, live progress & stderr logs, truncation alerts, continue-later, and `--break-lock` recovery. |
| **Continuous backup** | When a run hits `session_max_mib`, choose **Continue** for one more commit or **Keep backing up until complete** to repeat safely with stop and no-progress guards. |
| **History & restore** | Commit list, per-op change detail, and snapshot file tree at any `seq`. Restore enforces `doctor --chain`, checks for missing packs, and supports overwrite policies. |
| **Integrity verification** | `verify --sample N` / `--deep` and `doctor --chain` with explicit PASS/WARN/FAIL states and missing/corrupt/sample-failure reporting. |
| **Parameter studio** | Edit all supported sidecar settings: pack/slice/small-file limits, zstd level (`1–22`), exclude globs, staging directory, `xattr` policy, hardlink handling, and on-change strategy. New workspaces default to a **50 GB** per-session limit. |
| **Concurrent scheduling** | Dedicated **Scheduled backups** view managing all workspaces in one place: unlock or lock any workspace in place, edit per-workspace schedules, run due jobs serially via the global queue, and inspect the last **10 runs** with logs. |
| **Tray background residency** | Closing the main window hides the UI into the macOS menu bar or Windows taskbar tray while unlocked sessions and scheduled backups keep running. Inspect live status, restore the window, lock workspaces, or quit cleanly from the tray menu. |
| **macOS HIG desktop UX** | Transparent titlebar with traffic-light clearance & window dragging, Split-View grouped sidebar, unified toolbar, ripple-free controls, SF-style Cupertino iconography, light/system/dark appearance, native menu bar, and shortcuts. |
| **App safety guards** | Single-instance file lock, strict serial command queue, busy-close confirmation (re-shows window if quitting from tray while busy), and SHA-256 sidecar verification in release builds. |

## Background tray & scheduled backups

Encry Immortals combines an **in-app multi-workspace scheduler** with **native system tray / menu bar background residency**:

- **Schedules per workspace**: daily (`HH:mm`), weekly (weekday + time), monthly (day + time, using the last day on short months), or fixed interval (5 minutes to 30 days). Each automatic run logs status, exit code, `seq`, duration, and stderr tail to `schedule_runs.json` (`0600`).
- **Close to tray by default**: clicking the window close button (or pressing `⌘W`) hides the main window instead of quitting when **Keep running in tray on window close** is enabled in **Settings → Application**.
  - **macOS**: lives in the top menu bar with a monochrome vector seal template icon (`⌘` adaptive for light/dark menu bars); clicking either the menu bar item or the Dock icon restores the window.
  - **Windows**: lives in the taskbar notification area with left-click restore, a native Win32 context menu, Explorer-restart recovery (`TaskbarCreated`), and clean removal on exit.
  - If the tray is disabled in Settings or unavailable on the host, closing the window falls back to quitting normally so you are never stranded without a window.
- **Security boundary, honestly**: master passwords are **never** written to disk. Unlocked workspaces remain ready in process memory while minimized to the tray and can run due backups sequentially; locking from the tray menu or quitting wipes all passwords from memory immediately. If a workspace is locked when due, it waits and catches up once unlocked. This is intentionally an in-app scheduler + tray daemon, not launchd / Task Scheduler.

## Keyboard shortcuts

| Action | macOS | Windows |
|---|---|---|
| Switch sections (`Overview` .. `Scheduled backups`) | `⌘1` – `⌘6` | `Ctrl+1` – `Ctrl+6` |
| Open Backup / Restore / Verify | `⌘⇧B` / `⌘⇧R` / `⌘Y` | `Ctrl+Shift+B` / `Ctrl+Shift+R` / `Ctrl+Y` |
| Open Settings | `⌘,` | `Ctrl+,` |
| Refresh active view | `⌘R` | `Ctrl+R` |
| Lock current workspace | `⌘L` | `Ctrl+L` |
| Lock all unlocked workspaces | `⌘⇧L` | `Ctrl+Shift+L` |
| Hide window to tray (or close if tray off) | `⌘W` | `Alt+F4` / close button |
| Quit application | `⌘Q` | Tray → **Quit** / Settings |

## Architecture

<p align="center">
  <img src="docs/assets/architecture.png" alt="Encry Immortals architecture: Flutter UI, Go sidecar, control plane and TargetDir" width="100%">
</p>

```text
Flutter screens (macOS HIG Split-View)
  → AppController / AppTrayController / VaultSession pool
  → CommandQueue (strictly one eimmortal sidecar at a time)
  → eimmortal Go sidecar
  → TargetDir (ciphertext + metadata)  +  app-private control plane
```

- The UI never edits vault files directly; every mutation goes through the sidecar and its typed JSON contract.
- The sidecar reads per-workspace `config.toml` (`0600` on POSIX); the GUI writes only implemented parameters.
- The app data root keeps `preferences.json` and `workspaces.json`; each workspace isolates its `profile.json`, `config.toml`, `schedule_runs.json`, and control plane (`vault.meta`, `state.db`, `journal`). The TargetDir contains only encrypted packs and metadata.
- The Go core is pinned as the `third_party/encry-immortals` submodule at `v0.1.5`.
- Release trust chain: sign sidecar → compute SHA-256 → pin hash at build time → verify hash before launch and before unlock.

## Security model

| Boundary | Rule |
|---|---|
| **Master password** | Sent only over sidecar `stdin`. Never passed in argv, environment variables, temp files, logs, or analytics. Held in memory only while unlocked; lock/quit wipes it. |
| **Armor Key** | Displayed only when explicitly exported after password re-verification. Never written to logs. |
| **Control plane** | App-private directory, POSIX `0600` files (`preferences.json`, `profile.json`, `config.toml`, `schedule_runs.json`). |
| **TargetDir** | Ciphertext and metadata only. Forgetting a workspace locally never deletes TargetDir or remote backups. |
| **Sidecar integrity** | Release builds pin the signed sidecar SHA-256 and verify it before execution; debug builds use the Xcode-injected ad-hoc sidecar. |
| **Restore gate** | `doctor --chain` is a mandatory preflight. A failing chain is never silently bypassed. |
| **Background tray** | Closing to tray keeps in-memory keys active only until you click **Lock** or **Quit**; quitting clears keys and removes the tray icon cleanly. |

> [!IMPORTANT]
> macOS builds are **Developer ID signed, notarized by Apple, and stapled** — open the DMG, drag to Applications, and launch directly with no Gatekeeper workaround.
> CI signing and notarization setup is documented in [docs/macos-signing.md](docs/macos-signing.md).

## Download & install

Latest release (**[`v2.1.0`](https://github.com/tangthinker/encry-immortals-ui/releases/tag/v2.1.0)**):

| Platform | Variant | Artifacts | Signing status |
|---|---|---|---|
| **macOS** | Universal (`x86_64 + arm64`) | [`Encry-Immortals-v2.1.0-macOS-universal.dmg`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-universal.dmg) · [`.zip`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-universal.zip) | Developer ID signed, notarized & stapled |
| **macOS** | Apple Silicon (`arm64`) | [`Encry-Immortals-v2.1.0-macOS-arm64.dmg`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-arm64.dmg) · [`.zip`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-arm64.zip) | Developer ID signed, notarized & stapled |
| **Windows** | x64 Installer / Portable | [`Encry-Immortals-2.1.0-Windows-x64.exe`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-2.1.0-Windows-x64.exe) · [`portable.zip`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-2.1.0-Windows-x64-portable.zip) | CI-built, unsigned (Authenticode pending) |

All builds can also be browsed on the [Releases](https://github.com/tangthinker/encry-immortals-ui/releases) page.

### Software updates

If your current build predates the updater, install a release that includes it manually once. Choose an update mode under **设置 → 软件更新**. You can also check for updates from the welcome and unlock screens.

- **自动检查** (default) checks this repository's GitHub Releases at startup and every 12 hours. The request contains no workspace paths, backup data or keys.
- **自动更新** also downloads new releases in the background and installs a verified download when you quit the app. Hiding the window in the tray keeps backups running.
- **手动检查** turns off background checks. You can download an update manually and choose **安装并重启** once running tasks finish. Unlock your workspaces again after restarting to resume scheduled backups.

The client accepts newer stable `vX.Y.Z` releases only. It checks the package against GitHub's SHA-256 digest after download and again before installation. macOS also checks the app signature, bundle ID and version. Move the app from the DMG to a writable folder first. Windows uses Inno Setup for installed copies and updates portable copies in place. Windows packages currently lack an Authenticode signature, so updates rely on repository access controls and GitHub's digest.

## Build from source

### Prerequisites

- Flutter `3.47.5` / Dart `3.13.4`
- Xcode + Command Line Tools (macOS) or Visual Studio C++ toolchain + Inno Setup (Windows)
- Go `1.27+` (for building the pinned sidecar)
- Git submodules

### Run

```bash
git clone --recurse-submodules https://github.com/tangthinker/encry-immortals-ui.git
cd encry-immortals-ui
flutter --no-version-check pub get
flutter --no-version-check run -d macos
```

The Xcode **Debug/Profile Sidecar** phase compiles `eimmortal` from `third_party/encry-immortals` and embeds it inside the app bundle automatically.

### Build a release

```bash
./tool/build_macos.sh
dart run tool/verify_bundle.dart \
  "build/macos/Build/Products/Release/Encry Immortals.app" \
  "$(cat build/core/eimmortal.sha256)"
# integrity: verified
```

On Windows, run `.\tool\build_windows.ps1` in PowerShell to build the app and pin the SHA-256 of `bin\update.exe`. Debug builds support manual checks only.

### Test

```bash
flutter --no-version-check analyze
flutter --no-version-check test                     # skips tests requiring a real sidecar by default
RUN_CORE_INTEGRATION=1 \
EIMMORTAL_CORE_PATH=/path/to/eimmortal \
  flutter --no-version-check test test/integration
```

## Release automation

Before publishing, match the `vX.Y.Z` tag to the versions in `pubspec.yaml` and `lib/app/app_info.dart`. Keep the existing asset names so older clients can find updates. Pushing a `v*` tag triggers [`.github/workflows/release.yml`](.github/workflows/release.yml).

1. Check out the repo and pinned core submodule.
2. Set up Flutter `3.47.5` and Go `1.27.1`.
3. Run `flutter analyze` and the unit/widget test suite.
4. Build, sign, hash-pin, and package macOS `universal` and `arm64` `.zip` + `.dmg` (plus Apple notarization & stapling).
5. Build Windows x64, verify the sidecar hash and test updates with the packaged Inno Setup installer and portable ZIP.
6. Publish all artifacts to GitHub Releases.

## Project layout

```text
lib/
  app/                         macOS HIG screens, Split-View shell, tray controller, theme, widgets
  core/                        sidecar gateway, models, serial queue, profiles, workspace store, preferences
assets/icon/                   icon SVG sources + 1024px masters
tool/                          core/app build scripts, bundle verifier, icon tooling
macos/ · windows/              native runners (NSStatusItem / Win32 Shell_NotifyIconW tray & assets)
docs/                          architecture notes, JSON contract, devlog, screenshots
third_party/encry-immortals/   pinned Go core submodule (v0.1.5)
```

Deeper reading:

- [Technical selection](docs/tech-selection.md)
- [Client ↔ sidecar contract](docs/integration-contract.md)
- [Development log](docs/devlog.md)
- [Icon design notes](assets/icon/README.md)
- [macOS signing and notarization](docs/macos-signing.md)
- [Changelog](CHANGELOG.md)

## Design notes

- **Brand mark**: a brass wax seal pressed onto a paper inlay with a central infinity loop symbolizing permanence and the backup chain — pure vector geometry with no letters or literal keys.
- **Desktop layout** uses a collapsible sidebar and a unified toolbar. Blue highlights primary actions and selections. Fine dividers separate related settings in both appearances. The overview shows backup health, the latest commit and folder locations, with technical information available on demand.
- **Accessibility**: `Reduce Motion` is honored for transitions, and both light and dark palettes pass automated WCAG AA contrast (`≥ 4.5:1`) verification in [theme_contrast_test.dart](test/app/theme_contrast_test.dart).

<p align="center">
  <img src="docs/assets/app-icon-preview.jpg" alt="App icon across macOS and Windows surfaces" width="720">
</p>

## Roadmap / known limitations

- [x] Developer ID signing + notarization + stapling; macOS universal & arm64 builds.
- [x] In-app daily / weekly / monthly / interval scheduling with multi-workspace concurrent session pool and run logs.
- [x] Native macOS menu bar & Windows system tray background residency with close-to-tray setting.
- [x] Apple macOS HIG desktop UI redesign with full-size transparent titlebar, unified toolbar, and Split-View sidebar.
- [ ] Validate Windows packaging, Win32 tray runtime, GUI-subsystem stdio, `LockFileEx` control locks, and Authenticode signing on physical Windows hosts.
- [ ] Optional OS-level scheduling (`launchd` / Task Scheduler) with explicit Keychain opt-in so backups can run even when the app is completely quit.
- [ ] Idle auto-lock timeout and startup recovery for interrupted operations.
- [ ] Paginated snapshot browsing for massive vaults.

## Contributing

Issues and pull requests are welcome. Before opening a PR:

1. Run `flutter --no-version-check analyze` and `flutter --no-version-check test`.
2. Keep the client ↔ sidecar contract intact; see [docs/integration-contract.md](docs/integration-contract.md).
3. Never commit passwords, Armor Keys, decrypted fixtures, or machine-specific absolute paths.
4. Update [CHANGELOG.md](CHANGELOG.md) or [docs/devlog.md](docs/devlog.md) for user-visible behavior changes.

## License

No license has been declared yet. Until a license is added, the source is all rights reserved; please open an issue before redistribution or reuse.

## Acknowledgements

Built on top of [encry-immortals](https://github.com/tangthinker/encry-immortals), Flutter, Go, and the Apple Human Interface Guidelines. The seal, custom palettes, and iconography were crafted specifically for this project.

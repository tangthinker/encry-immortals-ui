<p align="center"><img src="docs/assets/app-icon.png" width="80" alt="Encry Immortals 应用图标"></p>
<h1 align="center">Encry Immortals</h1>
<p align="center"><strong>简体中文</strong> · <a href="README.md">English</a></p>

Encry Immortals 为 macOS 和 Windows 上的本地文件夹提供加密增量备份。你可以查看每次备份的变更，将任意快照恢复到独立目录。

## 下载 [v2.1.0](https://github.com/tangthinker/encry-immortals-ui/releases/tag/v2.1.0)

| 平台 | 安装包 | 压缩包 |
| --- | --- | --- |
| macOS 通用版（Intel 和 Apple 芯片） | [DMG](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-universal.dmg) | [ZIP](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-universal.zip) |
| macOS Apple 芯片版（arm64） | [DMG](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-arm64.dmg) | [ZIP](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-arm64.zip) |
| Windows x64 | [EXE](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-2.1.0-Windows-x64.exe) | [便携版 ZIP](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-2.1.0-Windows-x64-portable.zip) |

macOS 版已签名并通过 Apple 公证，请先将应用拖入「应用程序」文件夹再打开。Windows 版暂未签名。

<img src="docs/assets/overview.png" width="100%" alt="Encry Immortals 工作区概览">

## 备份与恢复

1. 选择「新建工作区」，指定源目录和一个空的备份目录。两个目录不能相同或互相包含。
2. 设置主密码，点击「创建备份库」。**请将 Armor Key 和主密码分开保存。** 重装或换机后，「导入已有工作区」需要用到两者。
3. 打开「备份」，点击「预演」查看本次变更，确认后点击「开始备份」。
4. 在「历史」中查看文件变更。首次恢复时，建议在「恢复」中选择快照和一个独立的空目录，再点击「开始恢复」。

可在「定时备份」中为每个工作区设置计划。执行时，应用需保持运行，工作区需保持解锁。默认情况下，关闭窗口后应用会在菜单栏或系统托盘中继续运行。

<p align="center">
  <a href="docs/assets/history.png"><img src="docs/assets/history.png" width="49%" alt="备份历史与快照详情"></a>
  <a href="docs/assets/schedule.png"><img src="docs/assets/schedule.png" width="49%" alt="各工作区的定时备份计划和下次执行时间"></a>
</p>

## 软件更新

从旧版升级时，请先手动安装 v2.1.0。之后可在「[设置 → 软件更新](docs/assets/updates.png)」中选择更新方式。

- **自动检查**（默认）在启动时及之后每 12 小时检查 GitHub Releases 上的正式版。
- **自动更新** 还会在后台下载并校验更新包，退出应用时自动安装。重启后请重新解锁工作区。
- **手动检查** 仅在点击「检查更新」时检查新版本。

## 从源码构建

发布版本使用 Flutter 3.47.5 和 Go 1.27.1。macOS 需安装 Xcode，Windows 需安装 Visual Studio 并勾选「使用 C++ 的桌面开发」。

```sh
git clone --recurse-submodules https://github.com/tangthinker/encry-immortals-ui.git
cd encry-immortals-ui
flutter pub get
```

macOS 运行 `./tool/build_macos.sh`，Windows 在 PowerShell 中运行 `.\tool\build_windows.ps1`。

[更新日志](CHANGELOG.md) · [备份引擎](https://github.com/tangthinker/encry-immortals) · [接口约定](docs/integration-contract.md) · [macOS 签名](docs/macos-signing.md)

源码保留所有权利。如需复用或再分发，请先提交 Issue 联系维护者。

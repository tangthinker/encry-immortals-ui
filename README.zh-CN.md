<p align="center">
  <img src="docs/assets/app-icon.png" width="96" alt="Encry Immortals 应用图标">
</p>

<h1 align="center">Encry Immortals</h1>

<p align="center">
  <strong>适用于 macOS 和 Windows 的加密增量备份工具</strong><br>
  快照保存在自己的硬盘上，随时查看变更、恢复文件。无需注册账号。
</p>

<p align="center">
  <a href="https://github.com/tangthinker/encry-immortals-ui/releases/latest"><img alt="最新正式版" src="https://img.shields.io/github/v/release/tangthinker/encry-immortals-ui?label=release&amp;color=0969da&amp;logo=github&amp;logoColor=white"></a>
  <a href="https://github.com/tangthinker/encry-immortals-ui/actions/workflows/release.yml"><img alt="发布测试与构建" src="https://img.shields.io/github/actions/workflow/status/tangthinker/encry-immortals-ui/release.yml?event=push&amp;label=tests%20%26%20build"></a>
  <a href="https://github.com/tangthinker/encry-immortals-ui/releases"><img alt="累计下载量" src="https://img.shields.io/github/downloads/tangthinker/encry-immortals-ui/total?color=0969da"></a>
  <a href=".github/workflows/release.yml"><img alt="Flutter 版本" src="https://img.shields.io/badge/dynamic/yaml?url=https://raw.githubusercontent.com/tangthinker/encry-immortals-ui/main/.github/workflows/release.yml&amp;query=$.env.FLUTTER_VERSION&amp;label=Flutter&amp;color=02569B&amp;logo=flutter&amp;logoColor=white"></a>
  <a href="https://github.com/tangthinker/encry-immortals"><img alt="Go 版本" src="https://img.shields.io/badge/dynamic/yaml?url=https://raw.githubusercontent.com/tangthinker/encry-immortals-ui/main/.github/workflows/release.yml&amp;query=$.env.GO_VERSION&amp;label=Go&amp;color=007D9C&amp;logo=go&amp;logoColor=white"></a>
  <a href="#安装"><img alt="支持平台" src="https://img.shields.io/badge/OS-macOS%20%7C%20Windows-24292f"></a>
</p>

<p align="center">
  <a href="https://github.com/tangthinker/encry-immortals-ui/releases/latest"><strong>下载最新版</strong></a> ·
  <a href="#快速上手">快速上手</a> ·
  <a href="#源码构建">源码构建</a> ·
  <a href="README.md">English</a>
</p>

<img src="docs/assets/overview.png" width="100%" alt="工作区概览，显示备份库状态、最近备份以及源目录和备份目录">

## 安装

[下载最新版](https://github.com/tangthinker/encry-immortals-ui/releases/latest) · [更新日志](CHANGELOG.md)

| 平台 | 下载与安装 |
| --- | --- |
| macOS | **通用版（Universal）** 支持 Intel 和 Apple 芯片，**arm64 版** 仅支持 Apple 芯片。两者均已签名并通过 Apple 公证，拖入「应用程序」即可使用。 |
| Windows&nbsp;x64 | 运行 **EXE 安装包**，或解压 **ZIP 便携版** 后直接使用。两者均未签名。 |

## 快速上手

1. 选择**新建工作区**，指定源目录和一个空的备份目录。两个目录不能相同或互相包含。
2. 设置主密码，点击**创建备份库**，保存生成的 Armor Key。
3. 打开**备份**，点击**预演**查看变更，确认后点击**开始备份**生成快照。
4. 在**历史**中查看快照。要验证备份能否恢复，打开**恢复**，选择该快照和一个独立的空目录，点击**开始恢复**。应用会先校验备份链。

> [!IMPORTANT]
> 请将 **Armor Key** 和**主密码**分开保存。重装或换机后，「导入已有工作区」需要同时提供两者。

<p align="center">
  <a href="docs/assets/history.png"><img src="docs/assets/history.png" width="49%" alt="历史页显示所选快照中的文件变更"></a>
  <a href="docs/assets/schedule.png"><img src="docs/assets/schedule.png" width="49%" alt="三个工作区的定时备份计划与下次执行时间"></a>
</p>

## 定时备份与更新

在**定时备份**中，可为每个工作区设置每天、每周、每月或固定间隔的计划。执行时，应用需保持运行，工作区需保持解锁。默认情况下，关闭窗口后应用会在菜单栏或系统托盘中继续运行。

应用默认在启动时及之后每 12 小时检查 GitHub 正式版。在[**设置 → 软件更新**](docs/assets/updates.png)中选择「自动更新」，应用会在后台下载并校验更新包，退出时安装。选择「手动检查」可关闭后台检查。

## 源码构建

按[发布工作流](.github/workflows/release.yml)中的版本安装 Flutter 和 Go。macOS 需安装 Xcode，Windows 需安装 Visual Studio 并勾选「使用 C++ 的桌面开发」。

```sh
git clone --recurse-submodules https://github.com/tangthinker/encry-immortals-ui.git
cd encry-immortals-ui
flutter pub get
flutter test
```

macOS 运行 `./tool/build_macos.sh`，Windows 在 PowerShell 中运行 `.\tool\build_windows.ps1`。

[备份引擎](https://github.com/tangthinker/encry-immortals) · [接口约定](docs/integration-contract.md) · [macOS 签名](docs/macos-signing.md)

## 反馈与许可

[反馈问题](https://github.com/tangthinker/encry-immortals-ui/issues)时，请附上操作系统、应用版本和复现步骤。上传日志或截图前，请隐去密码、Armor Key 和个人文件路径。

源码保留所有权利。如需复用或再分发，请先联系维护者。

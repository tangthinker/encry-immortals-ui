<p align="center">
  <img src="docs/assets/app-icon.png" width="112" alt="Encry Immortals 应用图标">
</p>

<h1 align="center">Encry Immortals</h1>

<p align="center">
  <strong>本地优先、可验证、加密的增量备份桌面端。</strong><br>
  <sub>不需要账号，不锁定云服务，不把主密码写入磁盘。</sub>
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="README.md">English</a>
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
> **v2.1.0** 新增基于 GitHub Releases 的软件更新，支持 Windows x64、macOS Universal 和 Apple Silicon。可在 **设置 → 软件更新** 开启自动下载和退出时安装。
> macOS 产物已完成 Developer ID 签名、Apple 公证与 stapling；Windows 产物由 CI 构建，仍需真实 Windows 宿主机验证及 Authenticode 签名。

---

<p align="center">
  <a href="#为什么做-encry-immortals">为什么</a> ·
  <a href="#快速预览">截图</a> ·
  <a href="#功能">功能</a> ·
  <a href="#后台托盘与定时备份">托盘与定时</a> ·
  <a href="#快捷键">快捷键</a> ·
  <a href="#架构">架构</a> ·
  <a href="#安全模型">安全</a> ·
  <a href="#下载与安装">下载</a> ·
  <a href="#从源码构建">构建</a> ·
  <a href="#路线图--已知限制">路线图</a>
</p>

## 为什么做 Encry Immortals？

大多数备份工具要求你信任一个账号、一个同步服务，或者一个无法检查的私有格式。
Encry Immortals 选择另一条路：

- **本地库，链式封印。** 每次备份生成可验证的 commit；每次恢复前强制执行 `doctor --chain` 预检。
- **独立的 Go sidecar，不是黑盒。** UI 通过有类型的 JSON 契约调用 `eimmortal` CLI；GUI 展示的全部数据事实都可由命令行核对。
- **不落盘主密码。** 主密码只经 `stdin` 传给 sidecar，已解锁会话仅驻留在进程内存中，锁定或退出应用立即清除。
- **原生桌面工作台。** Apple macOS Split-View 界面规范、透明标题栏、原生菜单栏与系统托盘驻留、全键盘快捷键，完全离线可用。

这是一个可以长期审计、迁移并由你完全掌控的备份工作台，而不是另一个绑定服务商的订阅客户端。

## 快速预览

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/m1-dashboard-light.jpg" alt="浅色概览页"><br>
      <sub><b>概览</b> · 浅色 · 链健康度、最近提交、存储事实</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/m1-dashboard.jpg" alt="深色概览页"><br>
      <sub><b>概览</b> · 深色 · 同样的信息层级</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/m1-onboarding-light.jpg" alt="创建或加入库"><br>
      <sub><b>初始化</b> · 创建新库，或使用 Armor Key 加入已有库</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/m1-onboarding-params-light.jpg" alt="初始化参数设置"><br>
      <sub><b>参数设置</b> · 在第一条命令前配置普通/高级参数</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/assets/m1-settings-schedule-light.jpg" alt="定时备份设置"><br>
      <sub><b>定时备份</b> · 多工作区定时计划、执行历史与日志</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/assets/m1-backup.jpg" alt="备份进度与日志"><br>
      <sub><b>备份</b> · dry-run、实时进度、日志与写锁恢复</sub>
    </td>
  </tr>
</table>

更多界面：**[解锁](docs/assets/m1-unlock.jpg)** · **[历史](docs/assets/m1-history.jpg)** · **[恢复](docs/assets/m1-restore.jpg)** · **[校验](docs/assets/m1-verify.jpg)** · **[设置](docs/assets/m1-settings-light.jpg)** · **[高级参数](docs/assets/m1-settings-params-light.jpg)**

## 功能

| 模块 | 内容 |
|---|---|
| **多工作区会话池** | 支持新建、导入与切换多个隔离工作区（独立 `profile.json`、`config.toml` 与控制平面）；旧单工作区数据自动迁移，切换工作区时其他已解锁会话保留在内存中。 |
| **库生命周期** | 创建新库或通过 Armor Key 加入已有 TargetDir；可在第一条命令前完成存储、压缩、扫描与完整性参数配置。 |
| **增量备份** | 扫描 → 切片 → zstd → 加密 → pack。支持 dry-run 预演、实时进度/stderr 日志、单次上限截断提示、`--break-lock` 恢复。 |
| **持续备份** | 单次触发 `session_max_mib` 上限后，可选择“继续备份”单次推进或“持续备份到所有数据备份完毕”自动连续提交（带手动停止与无进展保护）。 |
| **历史与恢复** | commit 列表、单次变更详情及任意 `seq` 文件树浏览器；恢复前强制 `doctor --chain` 预检，检测缺失 pack 并支持覆盖策略。 |
| **完整性校验** | `verify --sample N` / `--deep` 与 `doctor --chain`；明确展示 PASS / WARN / FAIL 及缺失、损坏、抽样失败明细。 |
| **参数工作室** | 集中编辑全部生效的 sidecar 参数：pack / slice / small-file 尺寸、zstd 级别（`1–22`）、排除 glob、暂存目录、xattr、硬链接与读取变化策略；新工作区默认单次上限 **50 GB**。 |
| **多工作区定时调度** | 独立「定时备份」页统一管理全部工作区：支持就地解锁/锁定任意工作区、独立配置计划、全局队列严格串行执行，并保存最近 **10 次**运行结果与日志。 |
| **系统托盘后台驻留** | 关闭主窗口时默认隐藏界面并保留 macOS 菜单栏 / Windows 任务栏托盘图标，后台继续运行已解锁工作区的定时备份；可随时查看状态、唤回窗口、一键锁定或安全退出。 |
| **macOS HIG 桌面体验** | macOS 透明标题栏与交通灯留白拖拽区、Split-View 分组侧边栏、顶部一体化工具栏、无水波纹桌面控件、Cupertino 风格图标、浅色/深色/跟随系统外观、原生菜单与快捷键。 |
| **应用保护机制** | 单实例文件锁、严格串行命令队列、命令运行中关闭保护（从托盘退出时会先唤回窗口确认）、release sidecar SHA-256 完整性校验。 |

## 后台托盘与定时备份

Encry Immortals 将**多工作区应用内调度中心**与**原生系统托盘 / 菜单栏后台驻留**结合：

- **多工作区调度**：每个工作区可独立配置每天（`HH:mm`）、每周、每月（短月份自动取月末）或固定间隔（5 分钟～30 天）计划。每次自动执行的耗时、退出码、`seq` 与 sidecar stderr 尾部日志写入该工作区的 `schedule_runs.json`（`0600`），侧边栏「定时备份」页保留最近 10 条。
- **默认关闭窗口退居后台**：在「设置 → 应用」开启**「关闭窗口时后台驻留托盘」**（默认开启）后，点击关闭按钮或按 `⌘W` 会隐藏主窗口，进程、内存密钥池与定时调度器继续在后台运行：
  - **macOS**：在顶部菜单栏显示单色矢量封印模板图标（自动适配浅色/深色菜单栏），点击菜单栏图标或程序坞（Dock）图标即可恢复主窗口。
  - **Windows**：在任务栏右下角通知区显示托盘图标，支持左键/双击唤回主窗口、右键原生菜单、Explorer 重启自动重建图标（`TaskbarCreated`）以及退出前自动销毁图标防残留。
  - 如果在设置中关闭该开关，或原生托盘未就绪，关闭窗口将直接回退为退出流程，保证不会出现界面消失又找不到入口的情况。
- **安全边界**：主密码**绝不写入磁盘**。因此只有已解锁的工作区才能在后台按计划执行备份；若到点时处于锁定状态，解锁后会自动补跑一次；在托盘点击**锁定**或**退出应用**会立即清除内存中的所有主密码。它是有意设计的应用内调度器 + 托盘常驻，而非系统级 launchd / Task Scheduler。

## 快捷键

| 操作 | macOS | Windows |
|---|---|---|
| 切换功能页面（概览 ～ 定时备份） | `⌘1` – `⌘6` | `Ctrl+1` – `Ctrl+6` |
| 快速打开 备份 / 恢复 / 校验 | `⌘⇧B` / `⌘⇧R` / `⌘Y` | `Ctrl+Shift+B` / `Ctrl+Shift+R` / `Ctrl+Y` |
| 打开设置页 | `⌘,` | `Ctrl+,` |
| 刷新当前页面 | `⌘R` | `Ctrl+R` |
| 锁定当前工作区 | `⌘L` | `Ctrl+L` |
| 锁定全部已解锁工作区 | `⌘⇧L` | `Ctrl+Shift+L` |
| 隐藏窗口到托盘（或关闭时退出） | `⌘W` | `Alt+F4` / 关闭按钮 |
| 退出应用 | `⌘Q` | 托盘菜单 → **退出** / 设置页 |

## 架构

<p align="center">
  <img src="docs/assets/architecture.png" alt="Encry Immortals 架构：Flutter UI、Go sidecar、控制平面与 TargetDir" width="100%">
</p>

```text
Flutter 桌面页面（macOS HIG Split-View）
  → AppController / AppTrayController / VaultSession 会话池
  → CommandQueue（同一时刻严格只有一个 eimmortal sidecar）
  → eimmortal Go sidecar
  → TargetDir（密文 + 元数据）  +  应用私有控制平面
```

- UI 不直接读写 vault 文件，所有数据与操作经过 sidecar 的有类型 JSON 契约。
- sidecar 读取各工作区的 `config.toml`（POSIX 权限 `0600`）；GUI 负责生成并只写入真实支持的参数。
- 应用数据根目录保存 `preferences.json` 与 `workspaces.json`；各工作区隔离存放 `profile.json`、`config.toml`、`schedule_runs.json` 及控制平面（`vault.meta`、`state.db`、`journal`）。TargetDir 仅存加密 pack 与元数据。
- 核心通过 submodule 固定在 `third_party/encry-immortals`（`v0.1.5`）。
- release 信任链：签名 sidecar → 计算 SHA-256 → 编译时固定哈希 → 启动与每次解锁前严格校验。

## 安全模型

| 边界 | 规则 |
|---|---|
| **主密码** | 仅通过 sidecar `stdin` 传入。绝不进入 argv、环境变量、临时文件、日志或埋点；只保留在进程内存中，锁定或退出立即清除。 |
| **Armor Key** | 仅在用户显式导出并再次验证主密码后展示；不落盘、不写入日志。 |
| **控制平面** | 存放在应用私有目录，POSIX `0600` 权限保护（`preferences.json`、`profile.json`、`config.toml`、`schedule_runs.json`）。 |
| **TargetDir** | 只有密文和元数据。本地忘记/移除工作区不会删除 TargetDir 或云端副本。 |
| **Sidecar 完整性** | release 构建内置并校验已签名 sidecar 的 SHA-256；debug 构建使用 Xcode phase 注入的 ad-hoc sidecar。 |
| **恢复门禁** | `doctor --chain` 为硬性前置；校验失败绝不静默跳过。 |
| **后台驻留** | 关闭窗口隐藏到托盘仅保留当前已解锁会话在内存；通过托盘点击**锁定**或**退出**会立刻销毁密钥并清理托盘图标。 |

> [!IMPORTANT]
> macOS 正式包已通过 **Developer ID 签名、Apple 公证与 stapling** —— 打开 DMG 拖入「应用程序」即可直接启动，无需右键打开或手动移除 quarantine 属性。
> CI 签名与公证配置见 [docs/macos-signing.md](docs/macos-signing.md)。

## 下载与安装

最新版本：**[`v2.1.0`](https://github.com/tangthinker/encry-immortals-ui/releases/tag/v2.1.0)**

| 平台 | 架构 / 类型 | 安装包与压缩包 | 签名状态 |
|---|---|---|---|
| **macOS** | Universal（`x86_64 + arm64`） | [`Encry-Immortals-v2.1.0-macOS-universal.dmg`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-universal.dmg) · [`.zip`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-universal.zip) | Developer ID 签名 + 公证 + stapled |
| **macOS** | Apple Silicon（`arm64`） | [`Encry-Immortals-v2.1.0-macOS-arm64.dmg`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-arm64.dmg) · [`.zip`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-v2.1.0-macOS-arm64.zip) | Developer ID 签名 + 公证 + stapled |
| **Windows** | x64 安装包 / 免安装 | [`Encry-Immortals-2.1.0-Windows-x64.exe`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-2.1.0-Windows-x64.exe) · [`portable.zip`](https://github.com/tangthinker/encry-immortals-ui/releases/download/v2.1.0/Encry-Immortals-2.1.0-Windows-x64-portable.zip) | CI 构建，未签名（Authenticode 待接入） |

历史与全部版本可在 [Releases](https://github.com/tangthinker/encry-immortals-ui/releases) 查看。

### 软件更新

旧版用户需要先手动安装一次包含更新功能的版本。之后可在 **设置 → 软件更新** 中选择更新方式，欢迎页和解锁页也有检查入口。

- **自动检查**（默认）在启动时及每 12 小时访问本仓库的 GitHub Releases，发现新版后在窗口中提醒。检查请求不包含工作区路径、备份内容或密钥。
- **自动更新** 会额外在后台下载新版，下载并校验完成后，在下次正常退出应用时安装。关闭窗口驻留托盘时仍会继续备份。
- **手动检查** 会关闭后台检查。也可以随时手动下载，等当前任务结束后点击 **安装并重启**。重启后需重新解锁工作区才能继续定时备份。

客户端只接受更高的 `vX.Y.Z` 正式版，下载后和安装前均使用 GitHub 提供的 SHA-256 校验整个包。macOS 会验证应用签名、标识和版本，请先将应用从 DMG 拖到可写目录。Windows 安装版使用 Inno Setup，便携版在原目录更新。Windows 包目前无 Authenticode 签名，更新依赖本仓库的发布权限和 GitHub 提供的校验值。

## 从源码构建

### 前置依赖

- Flutter `3.47.5` / Dart `3.13.4`
- Xcode + Command Line Tools（macOS）或 Visual Studio C++ 工具链 + Inno Setup（Windows）
- Go `1.27+`（编译 sidecar）
- Git submodule

### 运行开发版

```bash
git clone --recurse-submodules https://github.com/tangthinker/encry-immortals-ui.git
cd encry-immortals-ui
flutter --no-version-check pub get
flutter --no-version-check run -d macos
```

Xcode 的 **Debug/Profile Sidecar** 构建阶段会自动从固定 submodule 编译 `eimmortal` 并放进 app bundle；日常 `flutter run` 无需手动导出 `EIMMORTAL_CORE_PATH`。

### 构建 Release 包

```bash
./tool/build_macos.sh
dart run tool/verify_bundle.dart \
  "build/macos/Build/Products/Release/Encry Immortals.app" \
  "$(cat build/core/eimmortal.sha256)"
# integrity: verified
```

Windows 在 PowerShell 中运行 `.\tool\build_windows.ps1`，脚本会将更新助手编译到 `bin\update.exe` 并固定其 SHA-256。调试构建仅支持手动检查。

### 运行测试

```bash
flutter --no-version-check analyze
flutter --no-version-check test                     # 默认跳过需要真实核心的集成测试
RUN_CORE_INTEGRATION=1 \
EIMMORTAL_CORE_PATH=/path/to/eimmortal \
  flutter --no-version-check test test/integration
```

## GitHub Actions

正式发布前同步修改 `pubspec.yaml` 和 `lib/app/app_info.dart`，确保标签 `vX.Y.Z` 与客户端版本一致。保留工作流中的安装包命名，以便旧客户端识别新版本。推送 `v*` 标签会触发 [`.github/workflows/release.yml`](.github/workflows/release.yml)。

1. 检出主仓库与固定 Go 核心 submodule。
2. 安装 Flutter `3.47.5` 与 Go `1.27.1`。
3. 运行 `flutter analyze` 与全量测试套件。
4. 构建、签名、固定 SHA-256 并打包 macOS `universal` 与 `arm64` `.zip` / `.dmg`（含公证与 stapling）。
5. 构建 Windows x64、校验 sidecar hash 并用实际生成的 Inno Setup 安装包与便携 ZIP 测试更新。
6. 将全部产物上传并发布到 GitHub Release。

## 目录结构

```text
lib/
  app/                         macOS HIG 页面、Split-View 壳、托盘控制器、主题与组件
  core/                        sidecar 网关、模型、串行队列、profile、工作区与偏好存储
assets/icon/                   图标 SVG 源文件与 1024px masters
tool/                          构建脚本、bundle 校验、图标生成工具
macos/ · windows/              原生 runner（含 NSStatusItem / Win32 Shell_NotifyIconW 托盘）与资源
docs/                          技术说明、JSON 契约、开发日志与截图
third_party/encry-immortals/   固定的 Go 核心 submodule（v0.1.5）
```

深入阅读：

- [技术选型](docs/tech-selection.md)
- [客户端 ↔ sidecar 契约](docs/integration-contract.md)
- [开发日志](docs/devlog.md)
- [图标设计说明](assets/icon/README.md)
- [macOS 签名与公证](docs/macos-signing.md)
- [Changelog](CHANGELOG.md)

## 设计说明

- **品牌封印**：黄铜蜡封压在纸面嵌体之上，中央无穷符号代表“永续与哈希备份链”——纯矢量几何构建，没有字母、发光特效或具象钥匙。
- **桌面界面**采用可收起的侧边栏和统一工具栏。蓝色用于主要操作和当前选择，浅色与深色模式都用细分隔线区分同组内容。概览集中显示备份状态、最近一次提交和目录，技术信息可在详情中查看。
- **无障碍与可读性**：页面切换尊重系统“减少动态效果”设置，浅色与深色两套主题均由 [theme_contrast_test.dart](test/app/theme_contrast_test.dart) 自动验证 WCAG AA（`≥ 4.5:1`）对比度。

<p align="center">
  <img src="docs/assets/app-icon-preview.jpg" alt="macOS 与 Windows 上的应用图标" width="720">
</p>

## 路线图 / 已知限制

- [x] Developer ID 签名 + 公证 + stapling；macOS universal 与 arm64 构建。
- [x] 应用内每天/每周/每月/固定间隔定时备份，支持多工作区并发会话与执行日志记录。
- [x] 原生 macOS 菜单栏与 Windows 系统托盘后台驻留、关闭隐藏到托盘设置。
- [x] Apple macOS HIG 桌面界面重构：透明标题栏、统一工具栏与 Split-View 侧边栏。
- [ ] 在真实 Windows 宿主机验证打包产物、Win32 托盘、GUI 子系统 stdio、`LockFileEx` 控制锁与 Authenticode 签名。
- [ ] 可选的系统级调度（`launchd` / Task Scheduler）+ 显式 Keychain opt-in，使应用完全退出后仍可执行备份。
- [ ] 空闲自动锁定、上次中断操作的启动恢复。
- [ ] 超大快照分页浏览。

## 参与贡献

欢迎提交 issue 与 PR。提交前请确认：

1. 运行 `flutter --no-version-check analyze` 与 `flutter --no-version-check test`。
2. 保持客户端 ↔ sidecar JSON 契约兼容；见 [docs/integration-contract.md](docs/integration-contract.md)。
3. 不要提交主密码、Armor Key、解密样本或机器相关的绝对路径。
4. 涉及行为或打包变更时，同步补充 [CHANGELOG.md](CHANGELOG.md) 或 [docs/devlog.md](docs/devlog.md)。

## License

仓库目前尚未声明 License；在添加 License 之前，源码保留所有权利。如需再分发或复用，请先开 issue 联系维护者。

## 致谢

基于 [encry-immortals](https://github.com/tangthinker/encry-immortals)、Flutter、Go 与 Apple Human Interface Guidelines 构建。封印图形、定制外观色板与图标专为本项目设计。

import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../app_info.dart' as info;
import '../../core/app_preferences.dart';
import '../../core/core_locator.dart';
import '../../core/core_models.dart';
import '../../core/lock_inspector.dart';
import '../../core/vault_session.dart';
import '../../core/vault_settings.dart';
import '../theme.dart';
import '../widgets/mac_controls.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/software_update.dart';
import '../widgets/workspace_switcher.dart';
import '../widgets/vault_settings_form.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({required this.controller, this.onDone, super.key});

  final AppController controller;
  final VoidCallback? onDone;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late VaultSettings _settings;
  late GlobalKey<VaultSettingsFormState> _settingsKey;
  bool _saving = false;
  bool _savingTheme = false;
  bool _savingTray = false;
  bool _checkingLocks = false;
  String? _saveError;
  String? _themeError;
  String? _trayError;

  @override
  void initState() {
    super.initState();
    _settings = widget.controller.profile?.settings ?? const VaultSettings();
    _settingsKey = GlobalKey<VaultSettingsFormState>();
  }

  Future<void> _saveSettings() async {
    final form = _settingsKey.currentState;
    final settings = form?.read() ?? _settings;
    final error = settings.validate();
    if (error != null) {
      setState(() => _saveError = error);
      return;
    }
    final current = widget.controller.profile?.settings;
    final layoutChanged =
        current != null &&
        (current.packMaxMiB != settings.packMaxMiB ||
            current.slicePlainMiB != settings.slicePlainMiB ||
            current.smallFileMiB != settings.smallFileMiB);
    final xattrDisabled = Platform.isMacOS && settings.ignoreXattr == false;
    if (layoutChanged) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('修改存储结构参数？'),
          content: const Text(
            '这些参数只影响后续备份，已有快照仍可读取。'
            '调整 pack 大小会影响同步和校验，确定要继续吗？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认修改'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    if (xattrDisabled && current?.ignoreXattr != false) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('停止忽略扩展属性？'),
          content: const Text('检测到扩展属性时，备份会停止（E21）。扩展属性和 ACL 无法还原。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('继续忽略'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('停止忽略'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.controller.updateVaultSettings(settings);
      if (!mounted) return;
      setState(() => _settings = settings);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('参数已保存，下次备份或恢复时生效。')));
    } catch (error) {
      if (mounted) setState(() => _saveError = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setThemeMode(AppThemeMode mode) async {
    if (_savingTheme || widget.controller.themeMode == mode) return;
    setState(() {
      _savingTheme = true;
      _themeError = null;
    });
    try {
      await widget.controller.setThemeMode(mode);
    } catch (error) {
      if (mounted) setState(() => _themeError = '$error');
    } finally {
      if (mounted) setState(() => _savingTheme = false);
    }
  }

  Future<void> _setMinimizeToTrayOnClose(bool enabled) async {
    if (_savingTray || widget.controller.minimizeToTrayOnClose == enabled) {
      return;
    }
    setState(() {
      _savingTray = true;
      _trayError = null;
    });
    try {
      await widget.controller.setMinimizeToTrayOnClose(enabled);
    } catch (error) {
      if (mounted) setState(() => _trayError = '$error');
    } finally {
      if (mounted) setState(() => _savingTray = false);
    }
  }

  Future<void> _diagnoseLocks() async {
    final session = widget.controller.session;
    final profile = widget.controller.profile;
    if (session == null || profile == null || _checkingLocks) return;
    setState(() => _checkingLocks = true);
    try {
      final target = await TargetLockInfo.inspect(profile.targetDir);
      final probe = await session.probeControlLock();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => _LockDiagnosticsDialog(
          target: target,
          controlLocked: probe.exitCode == 20,
          vaultDir: profile.vaultDir,
        ),
      );
      await widget.controller.refreshTargetLock();
    } finally {
      if (mounted) setState(() => _checkingLocks = false);
    }
  }

  Future<void> _exportKey() async {
    final session = widget.controller.session;
    if (session == null) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _ExportKeyDialog(session: session),
    );
  }

  Future<void> _lock() async {
    if (!widget.controller.lock()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('命令运行中，结束后才能锁定。')));
    }
  }

  Future<void> _lockAll() async {
    if (!widget.controller.lockAll()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('命令运行中，结束后才能锁定。')));
    }
  }

  Future<void> _forgetProfile() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _ForgetProfileDialog(
        targetDir: widget.controller.profile?.targetDir ?? '',
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.controller.forgetProfile();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _quit() async {
    final busy = widget.controller.queue.isBusy;
    final unlockedCount = widget.controller.unlockedWorkspaceCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(busy ? '命令仍在运行，退出？' : '退出应用？'),
        content: Text(
          busy
              ? '退出会取消当前命令。写入被中断时可能在备份目录留下写锁。'
              : unlockedCount > 1
              ? '退出后全部 $unlockedCount 个已解锁工作区的主密码会从内存清除，后台定时备份也将停止，下次需要重新解锁。'
              : '退出后主密码会从内存清除，下次需要重新输入。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(busy ? '取消命令并退出' : '退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!busy && widget.controller.queue.isBusy) return;
    await widget.controller.quit(force: busy);
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已复制。')));
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.controller.queue.isBusy;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 44),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: '设置',
                trailing: widget.onDone == null
                    ? null
                    : TextButton(
                        onPressed: widget.onDone,
                        child: const Text('完成'),
                      ),
              ),
              const SizedBox(height: 20),
              _preferences(busy),
              const SizedBox(height: 18),
              SectionCard(
                title: '软件更新',
                child: SoftwareUpdate(controller: widget.controller),
              ),
              const SizedBox(height: 18),
              _workspace(busy),
              const SizedBox(height: 18),
              _security(busy),
              const SizedBox(height: 18),
              _backupSettings(busy),
              const SizedBox(height: 18),
              _applicationInfo(busy),
            ],
          ),
        ),
      ),
    );
  }

  Widget _preferences(bool busy) {
    final controller = widget.controller;
    return SectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ActionRow(
            icon: CupertinoIcons.circle_lefthalf_fill,
            title: '外观',
            button: MacSegmentedControl<AppThemeMode>(
              value: controller.themeMode,
              enabled: !_savingTheme && !busy,
              items: const [
                MacSegmentedItem(
                  value: AppThemeMode.light,
                  label: '浅色',
                  icon: CupertinoIcons.sun_max,
                ),
                MacSegmentedItem(
                  value: AppThemeMode.system,
                  label: '跟随系统',
                  icon: CupertinoIcons.desktopcomputer,
                ),
                MacSegmentedItem(
                  value: AppThemeMode.dark,
                  label: '深色',
                  icon: CupertinoIcons.moon,
                ),
              ],
              onChanged: _setThemeMode,
            ),
          ),
          if (_themeError != null)
            NoticeBanner(
              title: '外观未保存',
              message: _themeError!,
              color: AppColors.danger,
              icon: CupertinoIcons.exclamationmark_circle,
            ),
          const Divider(),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => _ActionRow(
              icon: CupertinoIcons.macwindow,
              title: '关闭窗口时后台驻留托盘',
              description: Platform.isMacOS
                  ? '定时备份继续运行。点按菜单栏图标可重新打开窗口，锁定或退出后清除内存中的主密码。'
                  : '定时备份继续运行。点击托盘图标可重新打开窗口，锁定或退出后清除内存中的主密码。',
              button: Semantics(
                label: '关闭窗口时后台驻留托盘',
                child: MacSwitch(
                  value: controller.minimizeToTrayOnClose,
                  onChanged: _savingTray ? null : _setMinimizeToTrayOnClose,
                ),
              ),
            ),
          ),
          if (_trayError != null)
            NoticeBanner(
              title: '托盘设置未保存',
              message: _trayError!,
              color: AppColors.danger,
              icon: CupertinoIcons.exclamationmark_circle,
            ),
        ],
      ),
    );
  }

  Widget _pathRow(String label, String? path) {
    return InfoRow(
      label: label,
      value: path ?? '—',
      mono: true,
      selectable: true,
      trailing: IconButton(
        onPressed: path == null ? null : () => _copy(path),
        icon: const Icon(CupertinoIcons.doc_on_doc, size: 15),
        color: AppColors.faint,
        tooltip: '复制$label',
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Widget _workspace(bool busy) {
    final controller = widget.controller;
    final profile = controller.profile;
    return SectionCard(
      title: '当前工作区',
      subtitle: '源目录已固定。更换源目录或备份位置时，请新建或导入工作区。',
      trailing: OutlinedButton(
        onPressed: busy
            ? null
            : () => showWorkspaceSwitcher(context, controller),
        child: const Text('管理工作区'),
      ),
      child: Column(
        children: [
          InfoRow(
            label: '名称',
            value: profile?.name ?? '—',
            trailing: StatusPill(
              label: profile?.mode.label ?? '未配置',
              color: AppColors.muted,
              dense: true,
            ),
          ),
          const Divider(),
          _pathRow('源目录', profile?.sourceRoot),
          const Divider(),
          _pathRow('备份目录', profile?.targetDir),
          const Divider(),
          _Details(
            title: '本地配置',
            children: [
              _pathRow('本地 vault', profile?.vaultDir),
              const Divider(),
              _pathRow('配置文件', profile?.configPath),
              const Divider(),
              _pathRow('工作区目录', controller.activeWorkspace?.directory),
              const Divider(),
              InfoRow(
                label: '创建时间',
                value: profile == null
                    ? '—'
                    : profile.createdAt.toLocal().toString().substring(0, 19),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _security(bool busy) {
    final count = widget.controller.unlockedWorkspaceCount;
    return SectionCard(
      title: '安全',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ActionRow(
            icon: CupertinoIcons.lock_shield,
            title: '导出 Armor Key',
            description: '在其他设备恢复数据时需要此密钥。导出前须再次验证主密码。',
            button: OutlinedButton(
              onPressed: busy ? null : _exportKey,
              child: const Text('导出'),
            ),
          ),
          const Divider(),
          _ActionRow(
            icon: CupertinoIcons.wrench,
            title: '写锁诊断',
            description: '检查备份目录写锁与本地控制锁。删除使用中的锁可能损坏数据。',
            button: OutlinedButton(
              onPressed: busy || _checkingLocks ? null : _diagnoseLocks,
              child: Text(_checkingLocks ? '检查中…' : '检查'),
            ),
          ),
          const Divider(),
          _ActionRow(
            icon: CupertinoIcons.lock,
            title: '锁定当前工作区',
            description: count > 1
                ? '清除当前工作区的主密码，其他工作区仍可定时备份。'
                : '清除内存中的主密码并返回解锁页。',
            button: OutlinedButton(
              onPressed: busy ? null : _lock,
              child: const Text('锁定'),
            ),
          ),
          if (count > 1) ...[
            const Divider(),
            _ActionRow(
              icon: CupertinoIcons.lock_rotation,
              title: '锁定全部工作区',
              description: '清除内存中 $count 个工作区的主密码，暂停所有定时备份。',
              button: OutlinedButton(
                onPressed: busy ? null : _lockAll,
                child: const Text('全部锁定'),
              ),
            ),
          ],
          const Divider(),
          _ActionRow(
            icon: CupertinoIcons.trash,
            title: '移除当前工作区配置',
            description: '删除本地配置，保留备份目录。重新导入需要 Armor Key 和主密码。',
            danger: true,
            button: OutlinedButton(
              onPressed: busy ? null : _forgetProfile,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
              ),
              child: const Text('移除'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _backupSettings(bool busy) {
    final canEdit = !busy && !_saving;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VaultSettingsForm(
            key: _settingsKey,
            title: '备份参数',
            initial: _settings,
            enabled: canEdit,
            onChanged: (value) {
              _settings = value;
              if (_saveError != null) setState(() => _saveError = null);
            },
          ),
          if (_saveError != null) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              title: '参数未保存',
              message: _saveError!,
              color: AppColors.danger,
              icon: CupertinoIcons.exclamationmark_circle,
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  '仅应用于当前工作区，下次备份或恢复时生效。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: canEdit ? _saveSettings : null,
                child: Text(_saving ? '保存中…' : '保存参数'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _applicationInfo(bool busy) {
    final controller = widget.controller;
    final runtime = controller.runtime;
    final integrity = runtime?.integrity.status;
    return SectionCard(
      title: '应用信息',
      trailing: OutlinedButton(
        onPressed: busy ? null : _quit,
        child: const Text('退出应用'),
      ),
      child: Column(
        children: [
          InfoRow(
            label: '客户端',
            value:
                'v${info.appVersion}+${info.appBuildNumber} · ${controller.platform.platformLabel}',
          ),
          const Divider(),
          InfoRow(
            label: '应用数据',
            value: controller.paths.root,
            mono: true,
            selectable: true,
            trailing: IconButton(
              onPressed: () =>
                  controller.platform.revealPath(controller.paths.root),
              icon: const Icon(CupertinoIcons.folder_open, size: 16),
              tooltip: '打开应用数据目录',
            ),
          ),
          const Divider(),
          const InfoRow(
            label: '手动操作日志',
            value: '仅保留在内存中，主密码和 Armor Key 不写入日志。',
          ),
          const Divider(),
          _Details(
            title: '核心与完整性',
            subtitle: switch (integrity) {
              CoreIntegrityStatus.verified => '已校验',
              CoreIntegrityStatus.notPinned => '开发构建 · 未固定哈希',
              CoreIntegrityStatus.mismatch => '不匹配 · 已阻止执行',
              CoreIntegrityStatus.missing => '缺失',
              null => '不可用',
            },
            warning: runtime?.integrityOk == false,
            children: [
              InfoRow(
                label: '核心版本',
                value: runtime?.version ?? '不可用',
                mono: true,
              ),
              const Divider(),
              const InfoRow(
                label: '集成契约',
                value: 'v${info.integrationContractVersion}',
              ),
              const Divider(),
              _pathRow('sidecar', runtime?.binary.path),
              const Divider(),
              _pathRow('SHA-256', runtime?.integrity.actualSha256),
            ],
          ),
        ],
      ),
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({
    required this.title,
    required this.children,
    this.subtitle,
    this.warning = false,
  });

  final String title;
  final String? subtitle;
  final bool warning;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      minTileHeight: 40,
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: AppColors.muted,
      collapsedIconColor: AppColors.muted,
      title: Row(
        children: [
          Text(title, style: Theme.of(context).textTheme.labelLarge),
          if (subtitle != null) ...[
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                subtitle!,
                style: TextStyle(
                  color: warning ? AppColors.danger : AppColors.muted,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ],
      ),
      children: children,
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.button,
    this.description,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String? description;
  final Widget button;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: danger ? AppColors.danger : AppColors.muted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.text,
                  ),
                ),
                if (description != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    description!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 14),
          button,
        ],
      ),
    );
  }
}

class _ForgetProfileDialog extends StatefulWidget {
  const _ForgetProfileDialog({required this.targetDir});

  final String targetDir;

  @override
  State<_ForgetProfileDialog> createState() => _ForgetProfileDialogState();
}

class _ForgetProfileDialogState extends State<_ForgetProfileDialog> {
  bool _confirmed = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('移除本地配置？'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '会删除当前工作区的 profile.json、config.toml 和本地控制平面（vault）。其他工作区不受影响。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '备份目录及其中的文件将保留。重新导入需要 Armor Key 和主密码。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.6,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              widget.targetDir,
              style: TextStyle(
                fontFamily: 'Menlo',
                fontSize: 11.5,
                color: AppColors.faint,
              ),
            ),
            const SizedBox(height: 10),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _confirmed,
              onChanged: (value) => setState(() => _confirmed = value ?? false),
              title: Text(
                '我知道重新导入需要 Armor Key 和主密码',
                style: TextStyle(fontSize: 12, color: AppColors.text),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _confirmed ? () => Navigator.pop(context, true) : null,
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          child: const Text('确认移除'),
        ),
      ],
    );
  }
}

class _ExportKeyDialog extends StatefulWidget {
  const _ExportKeyDialog({required this.session});

  final VaultSession session;

  @override
  State<_ExportKeyDialog> createState() => _ExportKeyDialogState();
}

class _ExportKeyDialogState extends State<_ExportKeyDialog> {
  final TextEditingController _password = TextEditingController();
  bool _loading = false;
  String? _error;
  ExportKeyInfo? _key;

  @override
  void dispose() {
    _password
      ..text = ''
      ..dispose();
    _key = null;
    super.dispose();
  }

  Future<void> _verifyAndExport() async {
    if (_loading) return;
    final password = _password.text;
    if (password.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final probe = await widget.session.verifyPassword(password);
      if (!probe.isSuccess || probe.protocolError || probe.jsonList == null) {
        setState(() {
          _loading = false;
          _error = probe.isSuccess
              ? '主密码验证返回了异常结构。'
              : '主密码错误，或 vault.meta 损坏（exit ${probe.exitCode}）。';
        });
        return;
      }
      final result = await widget.session.exportKey();
      final key = exportKeyFromResult(result);
      if (!result.isSuccess || key == null) {
        setState(() {
          _loading = false;
          _error = '导出失败：${result.errorSummary}';
        });
        return;
      }
      setState(() {
        _loading = false;
        _key = key;
        _password.clear();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已复制；注意云剪贴板与输入法可能记录。')));
  }

  @override
  Widget build(BuildContext context) {
    final key = _key;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('导出 Armor Key'),
      content: SizedBox(
        width: key == null ? 380 : 550,
        child: SingleChildScrollView(
          child: key == null
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '请再次输入主密码，验证后即可查看密钥。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.6,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      autofocus: true,
                      enabled: !_loading,
                      onSubmitted: (_) => _verifyAndExport(),
                      decoration: const InputDecoration(labelText: '主密码'),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _error!,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NoticeBanner(
                      title: '只保存在内存与剪贴板',
                      message: '不要把 Armor Key 发到聊天工具或写入明文文件；建议保存到密码管理器。',
                      color: AppColors.amber,
                      icon: CupertinoIcons.lock_shield,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '单行版',
                      style: TextStyle(fontSize: 11, color: AppColors.faint),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      key.armor,
                      style: TextStyle(
                        fontFamily: 'Menlo',
                        fontSize: 11.5,
                        height: 1.6,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '分组版（便于打印/手抄）',
                      style: TextStyle(fontSize: 11, color: AppColors.faint),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      key.grouped,
                      style: TextStyle(
                        fontFamily: 'Menlo',
                        fontSize: 11.5,
                        height: 1.6,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.pop(context),
          child: Text(key == null ? '取消' : '关闭'),
        ),
        if (key == null)
          FilledButton(
            onPressed: _loading ? null : _verifyAndExport,
            child: Text(_loading ? '验证中…' : '验证并导出'),
          )
        else
          FilledButton.icon(
            onPressed: () => _copy(key.armor),
            icon: const Icon(CupertinoIcons.doc_on_doc, size: 14.5),
            label: const Text('复制 Armor Key'),
          ),
      ],
    );
  }
}

class _LockDiagnosticsDialog extends StatefulWidget {
  const _LockDiagnosticsDialog({
    required this.target,
    required this.controlLocked,
    required this.vaultDir,
  });

  final TargetLockInfo target;
  final bool controlLocked;
  final String vaultDir;

  @override
  State<_LockDiagnosticsDialog> createState() => _LockDiagnosticsDialogState();
}

class _LockDiagnosticsDialogState extends State<_LockDiagnosticsDialog> {
  late TargetLockInfo _target = widget.target;
  late bool _controlLocked = widget.controlLocked;
  String? _message;

  Future<void> _deleteTargetLock() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('删除备份目录写锁？'),
        content: const Text(
          '只有在你确认没有其他 eimmortal/备份进程写入该目录时才应删除。'
          '删除正在使用的锁可能导致并发写入损坏数据。优先使用 backup --break-lock 重试。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await TargetLockInfo.delete(p.dirname(_target.path));
      final next = await TargetLockInfo.inspect(p.dirname(_target.path));
      setState(() {
        _target = next;
        _message = '备份目录写锁已删除。';
      });
    } catch (error) {
      setState(() => _message = '删除失败：$error');
    }
  }

  Future<void> _deleteControlMarker() async {
    if (!Platform.isWindows) return;
    try {
      await ControlLockInfo.deleteMarker(widget.vaultDir);
      setState(() {
        _controlLocked = false;
        _message = 'Windows 控制锁标记已删除。';
      });
    } catch (error) {
      setState(() => _message = '删除失败：$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('写锁诊断'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NoticeBanner(
                title: _target.locked ? '检测到备份目录写锁' : '未检测到备份目录写锁',
                message: _target.locked
                    ? '可能是上次写入被中断留下的。请先确认没有其他进程在运行。'
                    : '写入锁当前不存在。',
                color: _target.locked ? AppColors.amber : AppColors.success,
                icon: _target.locked
                    ? CupertinoIcons.exclamationmark_triangle_fill
                    : CupertinoIcons.checkmark_circle,
              ),
              const SizedBox(height: 14),
              InfoRow(
                label: '锁文件',
                value: _target.path,
                mono: true,
                selectable: true,
              ),
              if (_target.exists) ...[
                const Divider(),
                InfoRow(
                  label: 'host / pid',
                  value: '${_target.hostId ?? '?'} / ${_target.pid ?? '?'}',
                ),
                const Divider(),
                InfoRow(
                  label: '开始时间',
                  value: _target.startedAt == null
                      ? '?'
                      : _target.startedAt!.toLocal().toString().substring(
                          0,
                          19,
                        ),
                ),
                if (_target.toolVersion != null) ...[
                  const Divider(),
                  InfoRow(
                    label: 'tool',
                    value: _target.toolVersion!,
                    mono: true,
                  ),
                ],
              ],
              const Divider(),
              InfoRow(
                label: '控制锁',
                value: _controlLocked ? '被占用（命令返回 E20）' : '可获取',
                valueColor: _controlLocked
                    ? AppColors.danger
                    : AppColors.success,
              ),
              const SizedBox(height: 8),
              Text(
                Platform.isWindows
                    ? 'Windows 控制锁是 O_EXCL 标记文件；崩溃后可能残留，需要在确认没有进程后删除。'
                    : 'Unix 控制锁是 flock；文件存在不代表被占用，删除文件不会释放锁。',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  color: AppColors.faint,
                ),
              ),
              if (_message != null) ...[
                const SizedBox(height: 10),
                Text(
                  _message!,
                  style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        if (_target.locked)
          OutlinedButton(
            onPressed: _deleteTargetLock,
            child: Text('删除备份目录写锁', style: TextStyle(color: AppColors.danger)),
          ),
        if (Platform.isWindows && _controlLocked)
          FilledButton(
            onPressed: _deleteControlMarker,
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('删除控制锁标记'),
          ),
      ],
    );
  }
}

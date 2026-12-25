import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../app_controller.dart';
import '../../window_title.dart';
import '../../../core/core_models.dart';
import '../../../core/onboarding_service.dart';
import '../../../core/profile.dart';
import '../../../core/vault_settings.dart';
import '../../theme.dart';
import '../../widgets/entry_screen.dart';
import '../../widgets/page_header.dart';
import '../../widgets/vault_folder.dart';
import '../../widgets/log_panel.dart';
import '../../widgets/mac_controls.dart';
import '../../widgets/section_card.dart';
import '../../widgets/vault_settings_form.dart';

enum _Mode { choice, create, join, createSuccess, joinSuccess }

VaultSettings _defaultOnboardingSettings() {
  return VaultSettings(ignoreXattr: Platform.isMacOS);
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({required this.controller, super.key});

  final AppController controller;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  _Mode _mode = _Mode.choice;
  int _step = 0;
  VaultSettings _settings = _defaultOnboardingSettings();
  GlobalKey<VaultSettingsFormState> _settingsKey =
      GlobalKey<VaultSettingsFormState>();

  String? _sourceRoot;
  String? _targetDir;
  final TextEditingController _password = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  final TextEditingController _armorKey = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;
  List<OnboardingStepResult> _steps = [];
  List<String> _logs = [];
  Profile? _pendingProfile;
  String? _pendingPassword;
  ExportKeyInfo? _key;
  bool _keyConfirmed = false;

  @override
  void initState() {
    super.initState();
    _mode = switch (widget.controller.workspaceSetupMode) {
      WorkspaceSetupMode.create => _Mode.create,
      WorkspaceSetupMode.import => _Mode.join,
      null => _Mode.choice,
    };
    _password.addListener(_onCredentialChanged);
    _confirm.addListener(_onCredentialChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setAppWindowTitle('欢迎');
    });
  }

  void _onCredentialChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _password.removeListener(_onCredentialChanged);
    _confirm.removeListener(_onCredentialChanged);
    _password
      ..text = ''
      ..dispose();
    _confirm
      ..text = ''
      ..dispose();
    _armorKey
      ..text = ''
      ..dispose();
    super.dispose();
  }

  void _resetForm() {
    _obscure = true;
    _sourceRoot = null;
    _targetDir = null;
    _password.clear();
    _confirm.clear();
    _armorKey.clear();
    _step = 0;
    _error = null;
    _steps = [];
    _logs = [];
    _pendingProfile = null;
    _pendingPassword = null;
    _key = null;
    _keyConfirmed = false;
    _settings = _defaultOnboardingSettings();
    _settingsKey = GlobalKey<VaultSettingsFormState>();
  }

  Future<void> _pickDirectory({required bool source}) async {
    final path = await getDirectoryPath(
      confirmButtonText: source ? '选择源目录' : '选择备份目录',
    );
    if (path == null || !mounted) return;
    setState(() {
      if (source) {
        _sourceRoot = path;
      } else {
        _targetDir = path;
      }
      _error = null;
    });
  }

  String? _directoryError({required bool join}) {
    final source = _sourceRoot;
    final target = _targetDir;
    if (source == null) return '请选择要备份的源目录。';
    if (target == null) return '请选择备份目录。';
    if (!Directory(source).existsSync()) return '源目录不存在：$source';
    if (!Directory(target).existsSync()) return '备份目录不存在：$target';
    final s = p.canonicalize(source);
    final t = p.canonicalize(target);
    if (p.equals(s, t) || p.isWithin(s, t) || p.isWithin(t, s)) {
      return '源目录与备份目录不能相同或互相包含。';
    }
    if (join) {
      final hasData =
          Directory(p.join(t, 'meta')).existsSync() ||
          Directory(p.join(t, 'data')).existsSync();
      if (!hasData) {
        return '找不到 meta/ 或 data/。请选择包含已有备份的文件夹。';
      }
    } else {
      try {
        final entries = Directory(t)
            .listSync()
            .where((entry) => p.basename(entry.path) != '.DS_Store')
            .toList();
        if (entries.isNotEmpty) {
          return '新建工作区需要空的备份目录。已有备份请使用“导入已有工作区”。';
        }
      } on FileSystemException catch (error) {
        return '无法读取备份目录：$error';
      }
    }
    return null;
  }

  String? _passwordError({bool requireConfirmation = true}) {
    final password = _password.text;
    if (utf8.encode(password).length < 12) {
      return '主密码至少需要 12 个字节，推荐 4 个以上随机单词。';
    }
    if (password.contains('\n') || password.contains('\r')) {
      return '主密码不能包含换行。';
    }
    if (requireConfirmation && password != _confirm.text) {
      return '两次输入的主密码不一致。';
    }
    return null;
  }

  void _startCreate() {
    _resetForm();
    setState(() => _mode = _Mode.create);
  }

  void _startJoin() {
    _resetForm();
    setState(() => _mode = _Mode.join);
  }

  void _next() {
    if (_busy) return;
    final isJoin = _mode == _Mode.join;
    String? error;
    if (_step == 0) {
      error = _directoryError(join: isJoin);
    } else if (_step == 1) {
      error = _passwordError(requireConfirmation: !isJoin);
    } else if (_step == 2) {
      final form = _settingsKey.currentState;
      final settings = form?.read() ?? _settings;
      error = form?.validate() ?? settings.validate();
      if (error == null) _settings = settings;
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _error = null;
      _step++;
    });
  }

  Future<void> _back() async {
    if (_busy) return;
    if (_step == 0 && widget.controller.workspaceSetupMode != null) {
      try {
        await widget.controller.cancelWorkspaceSetup();
      } catch (error) {
        if (mounted) setState(() => _error = '$error');
      }
      return;
    }
    if (_step == 0) {
      setState(() {
        _mode = _Mode.choice;
        _error = null;
      });
      return;
    }
    setState(() {
      _step--;
      _error = null;
    });
  }

  Future<void> _create() async {
    final source = _sourceRoot!;
    final target = _targetDir!;
    final password = _password.text;
    setState(() {
      _busy = true;
      _error = null;
      _steps = [];
      _logs = [];
    });
    final result = await widget.controller.createVault(
      sourceRoot: source,
      targetDir: target,
      password: password,
      settings: _settings,
      onLog: _appendLog,
      onStep: _appendStep,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.success && result.profile != null && result.key != null) {
        _pendingProfile = result.profile;
        _pendingPassword = password;
        _key = result.key;
        _mode = _Mode.createSuccess;
        _step = 0;
      } else {
        _error = result.error ?? '创建失败。';
      }
    });
  }

  Future<void> _join() async {
    final source = _sourceRoot!;
    final target = _targetDir!;
    final password = _password.text;
    final armorKey = _armorKey.text.trim();
    if (!armorKey.startsWith('EIMMORTAL-KEY-V2-')) {
      setState(() => _error = 'Armor Key 格式不正确。');
      return;
    }
    final passwordError = _passwordError(requireConfirmation: false);
    if (passwordError != null) {
      setState(() => _error = passwordError);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _steps = [];
      _logs = [];
    });
    final result = await widget.controller.joinVault(
      sourceRoot: source,
      targetDir: target,
      armorKey: armorKey,
      password: password,
      settings: _settings,
      onLog: _appendLog,
      onStep: _appendStep,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.success && result.profile != null) {
        _pendingProfile = result.profile;
        _pendingPassword = password;
        _mode = _Mode.joinSuccess;
        _step = 0;
      } else {
        _error = result.error ?? '加入失败。';
      }
    });
  }

  void _appendStep(OnboardingStepResult step) {
    if (!mounted) return;
    setState(() => _steps = [..._steps, step]);
  }

  void _appendLog(String line) {
    if (!mounted) return;
    setState(() {
      _logs = [..._logs, line];
      if (_logs.length > 300) {
        _logs = _logs.sublist(_logs.length - 300);
      }
    });
  }

  Future<void> _activate() async {
    final profile = _pendingProfile;
    final password = _pendingPassword;
    if (profile == null || password == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final outcome = await widget.controller.activateProfile(profile, password);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!outcome.success) {
        _error = outcome.message ?? '进入应用失败。';
      }
    });
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('取消当前操作？'),
        content: const Text('应用会停止当前任务，并清理本次创建的本地配置。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续等待'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('取消操作'),
          ),
        ],
      ),
    );
    if (confirmed == true) await widget.controller.queue.cancelCurrent();
  }

  Future<void> _resetLocal() async {
    final reset = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重置本地配置？'),
        content: const Text('将清除当前工作区的本地配置并返回工作区选择页。备份目录中的文件会保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('重置'),
          ),
        ],
      ),
    );
    if (!mounted || reset != true) return;
    try {
      await widget.controller.resetLocalConfig();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_mode == _Mode.choice) {
      return EntryScreen(
        controller: widget.controller,
        child: Column(
          children: [
            const VaultFolder(),
            const SizedBox(height: 22),
            Text('新建或导入工作区', style: Theme.of(context).textTheme.displaySmall),
            const SizedBox(height: 10),
            Text(
              '文件在本机加密，再备份到你选择的位置。',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontSize: 15),
            ),
            const SizedBox(height: 34),
            SectionCard(
              padding: const EdgeInsets.all(5),
              child: Column(
                children: [
                  _ChoiceRow(
                    icon: CupertinoIcons.folder_badge_plus,
                    title: '新建工作区',
                    description: '选择要备份的文件夹，设置主密码',
                    onTap: _startCreate,
                  ),
                  const Divider(indent: 64, endIndent: 16),
                  _ChoiceRow(
                    icon: CupertinoIcons.tray_arrow_down,
                    title: '导入已有工作区',
                    description: '使用 Armor Key 和主密码打开已有备份',
                    onTap: _startJoin,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  CupertinoIcons.lock_shield,
                  size: 14,
                  color: AppColors.faint,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '主密码不会保存，遗失后无法找回。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: Column(
        children: [
          const MacTitlebarSpacer(),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                key: ValueKey((_mode, _step)),
                padding: const EdgeInsets.fromLTRB(36, 20, 36, 48),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 740),
                  child: switch (_mode) {
                    _Mode.createSuccess => _buildCreateSuccess(),
                    _Mode.joinSuccess => _buildJoinSuccess(),
                    _ => _buildForm(isJoin: _mode == _Mode.join),
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForm({required bool isJoin}) {
    final steps = isJoin
        ? const ['选择目录', '密码 / Key', '参数设置', '加入']
        : const ['选择目录', '主密码', '参数设置', '创建'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: isJoin ? '导入已有工作区' : '新建工作区',
          trailing: Text(
            '第 ${_step + 1} 步，共 ${steps.length} 步',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        const SizedBox(height: 20),
        _StepHeader(steps: steps, current: _step),
        const SizedBox(height: 24),
        SectionCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_step == 0) _buildDirectoryStep(isJoin: isJoin),
              if (_step == 1) _buildCredentialStep(isJoin: isJoin),
              if (_step == 2) _buildParameterStep(isJoin: isJoin),
              if (_step == 3) _buildReviewStep(isJoin: isJoin),
              if (_error != null) ...[
                const SizedBox(height: 16),
                NoticeBanner(
                  title: '无法继续',
                  message: _error!,
                  color: AppColors.danger,
                  icon: CupertinoIcons.exclamationmark_circle,
                ),
              ],
              if (_busy || _steps.isNotEmpty || _logs.isNotEmpty) ...[
                const SizedBox(height: 18),
                _ProgressPanel(
                  steps: _steps,
                  logs: _logs,
                  busy: _busy,
                  error: _error,
                  onCancel: _busy ? _cancel : null,
                ),
              ],
              if (!_busy && _error != null && _step == 3) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _resetLocal,
                    child: Text(
                      '重置本地配置后重试',
                      style: TextStyle(color: AppColors.danger, fontSize: 12),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 22),
              _buildNavButtons(isJoin: isJoin),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDirectoryStep({required bool isJoin}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _FieldLabel('源目录', '选择要备份的本地文件夹。创建后，源目录将固定。'),
        _PathPicker(
          value: _sourceRoot,
          hint: '选择要备份的源目录',
          onPick: () => _pickDirectory(source: true),
          enabled: !_busy,
        ),
        const SizedBox(height: 20),
        _FieldLabel(
          '备份目录',
          isJoin
              ? '选择已有备份的文件夹，里面应有 meta/ 或 data/。'
              : '选择空文件夹保存备份，也可以放在网盘同步目录中。',
          detail: 'TargetDir',
        ),
        _PathPicker(
          value: _targetDir,
          hint: isJoin ? '选择已有备份目录' : '选择空的备份目录',
          onPick: () => _pickDirectory(source: false),
          enabled: !_busy,
        ),
        if (isJoin) ...[
          const SizedBox(height: 16),
          NoticeBanner(
            message: '加入前请确认备份目录来自可信来源。应用不会在这里重新生成密钥。',
            color: AppColors.blue,
            icon: CupertinoIcons.info,
          ),
        ],
      ],
    );
  }

  Widget _buildCredentialStep({required bool isJoin}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isJoin) ...[
          const _FieldLabel(
            'Armor Key',
            '从原设备导出以 EIMMORTAL-KEY-V2- 开头的密钥，支持分组格式。',
          ),
          TextField(
            controller: _armorKey,
            enableSuggestions: false,
            autocorrect: false,
            enabled: !_busy,
            minLines: 2,
            maxLines: 5,
            style: const TextStyle(
              fontFamily: 'Menlo',
              fontSize: 11.5,
              height: 1.55,
            ),
            decoration: const InputDecoration(
              hintText: 'EIMMORTAL-KEY-V2-… 或分组的 5 字符块',
            ),
          ),
          const SizedBox(height: 20),
        ],
        const _FieldLabel('主密码', '至少 12 个字节。主密码不会保存，遗失后无法恢复数据。'),
        TextField(
          controller: _password,
          enabled: !_busy,
          obscureText: _obscure,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(
            hintText: isJoin ? '输入该库的主密码' : '设置主密码',
            suffixIcon: IconButton(
              tooltip: _obscure ? '显示密码' : '隐藏密码',
              onPressed: () => setState(() => _obscure = !_obscure),
              icon: Icon(
                _obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                size: 16,
                color: AppColors.faint,
              ),
            ),
          ),
        ),
        if (!isJoin) ...[
          const SizedBox(height: 16),
          const _FieldLabel('确认主密码', '请再次输入。主密码设置后无法更改。'),
          TextField(
            controller: _confirm,
            enabled: !_busy,
            obscureText: _obscure,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(hintText: '再次输入主密码'),
          ),
          const SizedBox(height: 16),
          _PasswordChecklist(password: _password.text, confirm: _confirm.text),
        ],
      ],
    );
  }

  Widget _buildParameterStep({required bool isJoin}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isJoin ? '这些参数仅影响本机，之后可在设置中调整。' : '可以直接使用推荐值，之后在设置中调整。',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 20),
        VaultSettingsForm(
          key: _settingsKey,
          initial: _settings,
          enabled: !_busy,
          onChanged: (value) {
            _settings = value;
            if (_error != null) setState(() => _error = null);
          },
        ),
      ],
    );
  }

  Widget _buildReviewStep({required bool isJoin}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '确认信息',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.text,
          ),
        ),
        const SizedBox(height: 16),
        InfoRow(
          label: '源目录',
          value: _sourceRoot ?? '—',
          mono: true,
          selectable: true,
        ),
        const Divider(),
        InfoRow(
          label: '备份目录',
          value: _targetDir ?? '—',
          mono: true,
          selectable: true,
        ),
        if (isJoin) ...[
          const Divider(),
          InfoRow(
            label: 'Armor Key',
            value: '已输入（${_armorKey.text.trim().length} 字符）',
            valueColor: AppColors.accent,
          ),
        ],
        const Divider(),
        InfoRow(
          label: '普通参数',
          value:
              '上限 ${_settings.sessionMaxMib} MiB · zstd ${_settings.zstdLevel} · '
              '${_settings.scanModeLabel} · 排除 ${_settings.excludeRules.length} 条',
        ),
        const Divider(),
        InfoRow(
          label: '高级参数',
          value:
              'pack ${_settings.packMaxMiB} MiB · slice ${_settings.slicePlainMiB} MiB · '
              'small ${_settings.smallFileMiB} MiB',
        ),
        const SizedBox(height: 16),
        NoticeBanner(
          message: '应用将创建本地配置。若操作失败，应用会清理本次创建的配置，保留备份文件。',
          color: AppColors.amber,
          icon: CupertinoIcons.exclamationmark_triangle_fill,
        ),
      ],
    );
  }

  Widget _buildNavButtons({required bool isJoin}) {
    final isLast = _step == 3;
    return Row(
      children: [
        TextButton.icon(
          onPressed: _busy ? null : _back,
          icon: const Icon(CupertinoIcons.chevron_back, size: 14),
          label: Text(
            _step == 0
                ? widget.controller.workspaceSetupMode != null
                      ? '返回工作区'
                      : '返回选择'
                : '上一步',
          ),
        ),
        const Spacer(),
        if (!isLast)
          FilledButton(
            onPressed: _busy ? null : _next,
            style: FilledButton.styleFrom(minimumSize: const Size(88, 34)),
            child: const Text('继续'),
          )
        else
          FilledButton.icon(
            onPressed: _busy
                ? null
                : isJoin
                ? _join
                : _create,
            icon: _busy
                ? MacSpinner(size: 14, color: AppColors.onAccent)
                : Icon(
                    isJoin ? CupertinoIcons.link : CupertinoIcons.plus_circle,
                    size: 15,
                  ),
            label: Text(
              _busy
                  ? (isJoin ? '正在加入…' : '正在创建…')
                  : (isJoin ? '加入备份库' : '创建备份库'),
            ),
          ),
      ],
    );
  }

  Widget _buildCreateSuccess() {
    final profile = _pendingProfile!;
    final key = _key!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: '备份库已创建',
          trailing: StatusPill(
            icon: CupertinoIcons.checkmark_circle_fill,
            label: '密钥已生成',
            color: AppColors.success,
          ),
        ),
        const SizedBox(height: 22),
        NoticeBanner(
          title: '先保存 Armor Key',
          message:
              '换机或重装时，需要 Armor Key 和主密码才能恢复数据。请分开存放。'
              '之后可在设置中使用主密码再次导出。',
          color: AppColors.amber,
          icon: CupertinoIcons.lock_shield,
        ),
        const SizedBox(height: 18),
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '单行版',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.faint,
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(
                key.armor,
                style: TextStyle(
                  fontFamily: 'Menlo',
                  fontSize: 11.5,
                  height: 1.6,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _copy(key.armor),
                    icon: const Icon(CupertinoIcons.doc_on_doc, size: 14.5),
                    label: const Text('复制单行版'),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: () => _copy(key.grouped),
                    icon: const Icon(
                      CupertinoIcons.square_on_square,
                      size: 14.5,
                    ),
                    label: const Text('复制分组版'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        CheckboxListTile(
          value: _keyConfirmed,
          onChanged: (value) => setState(() => _keyConfirmed = value ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: Text(
            '我已把 Armor Key 保存到密码管理器或离线位置',
            style: TextStyle(fontSize: 12.5, color: AppColors.text),
          ),
          subtitle: Text(
            '没有 Armor Key，重装或换机后无法恢复数据。',
            style: TextStyle(fontSize: 11, color: AppColors.faint),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          NoticeBanner(
            title: '进入应用失败',
            message: _error!,
            color: AppColors.danger,
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                '${profile.sourceRoot} → ${profile.targetDir}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(width: 20),
            FilledButton.icon(
              onPressed: _busy || !_keyConfirmed ? null : _activate,
              icon: _busy
                  ? MacSpinner(size: 14, color: AppColors.onAccent)
                  : const Icon(CupertinoIcons.arrow_right, size: 14.5),
              label: const Text('进入应用'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildJoinSuccess() {
    final profile = _pendingProfile!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: '已加入备份库',
          subtitle: '现在可以查看历史记录或恢复文件。',
          trailing: StatusPill(
            icon: CupertinoIcons.checkmark_circle_fill,
            label: '链校验通过',
            color: AppColors.success,
          ),
        ),
        const SizedBox(height: 22),
        SectionCard(
          child: Column(
            children: [
              InfoRow(
                label: '源目录',
                value: profile.sourceRoot,
                mono: true,
                selectable: true,
              ),
              const Divider(),
              InfoRow(
                label: '备份目录',
                value: profile.targetDir,
                mono: true,
                selectable: true,
              ),
              const Divider(),
              InfoRow(
                label: '本地配置目录',
                value: profile.vaultDir,
                mono: true,
                selectable: true,
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          NoticeBanner(
            title: '进入应用失败',
            message: _error!,
            color: AppColors.danger,
          ),
        ],
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _busy ? null : _activate,
            icon: _busy
                ? MacSpinner(size: 14, color: AppColors.onAccent)
                : const Icon(CupertinoIcons.arrow_right, size: 14.5),
            label: const Text('进入应用'),
          ),
        ),
      ],
    );
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已复制到剪贴板；注意云剪贴板/输入法可能记录。')));
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return MacAction(
      radius: 10,
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
        child: Row(
          children: [
            Icon(icon, size: 26, color: AppColors.accent),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: type.titleMedium?.copyWith(fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(description, style: type.bodyMedium),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              CupertinoIcons.chevron_forward,
              size: 16,
              color: AppColors.faint,
            ),
          ],
        ),
      ),
    );
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.steps, required this.current});

  final List<String> steps;
  final int current;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var index = 0; index < steps.length; index++) ...[
          if (index > 0) const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              selected: index == current,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    steps[index],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: index == current
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: index == current
                          ? AppColors.accent
                          : AppColors.faint,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Container(
                    height: 3,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      color: index <= current
                          ? AppColors.accent
                          : AppColors.border,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label, this.help, {this.detail});

  final String? detail;

  final String label;
  final String help;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label, style: Theme.of(context).textTheme.titleMedium),
              if (detail != null) ...[
                const SizedBox(width: 8),
                Text(detail!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
          const SizedBox(height: 3),
          Text(help, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _PathPicker extends StatelessWidget {
  const _PathPicker({
    required this.value,
    required this.hint,
    required this.onPick,
    required this.enabled,
  });

  final String? value;
  final String hint;
  final VoidCallback onPick;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return MacAction(
      background: AppColors.surfaceRaised,
      onPressed: enabled ? onPick : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(
              value == null
                  ? CupertinoIcons.folder
                  : CupertinoIcons.folder_fill,
              size: 15.5,
              color: value == null ? AppColors.faint : AppColors.accent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                value ?? hint,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: value == null ? null : 'Menlo',
                  fontSize: value == null ? 13 : 12,
                  color: value == null ? AppColors.faint : AppColors.text,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '选择…',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: enabled ? AppColors.accent : AppColors.faint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PasswordChecklist extends StatelessWidget {
  const _PasswordChecklist({required this.password, required this.confirm});

  final String password;
  final String confirm;

  @override
  Widget build(BuildContext context) {
    final rules = [
      ('至少 12 个字节', utf8.encode(password).length >= 12),
      ('不含换行', !password.contains('\n') && !password.contains('\r')),
      ('两次输入一致', password.isNotEmpty && password == confirm),
    ];
    return Wrap(
      spacing: 16,
      runSpacing: 8,
      children: [
        for (final rule in rules)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                rule.$2
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.circle,
                size: 13,
                color: rule.$2 ? AppColors.success : AppColors.faint,
              ),
              const SizedBox(width: 5),
              Text(
                rule.$1,
                style: TextStyle(
                  fontSize: 11,
                  color: rule.$2 ? AppColors.muted : AppColors.faint,
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _ProgressPanel extends StatelessWidget {
  const _ProgressPanel({
    required this.steps,
    required this.logs,
    required this.busy,
    required this.error,
    this.onCancel,
  });

  final List<OnboardingStepResult> steps;
  final List<String> logs;
  final bool busy;
  final String? error;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (busy)
                const MacSpinner(size: 14)
              else
                Icon(
                  error == null
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.exclamationmark_circle,
                  size: 15,
                  color: error == null ? AppColors.success : AppColors.danger,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  busy
                      ? '正在执行：${steps.isEmpty ? '准备中' : '下一步'}'
                      : error == null
                      ? '完成'
                      : '已停止',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text,
                  ),
                ),
              ),
              if (onCancel != null)
                TextButton(onPressed: onCancel, child: const Text('取消')),
            ],
          ),
          if (steps.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final step in steps)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    Icon(
                      step.ok ? CupertinoIcons.checkmark : CupertinoIcons.xmark,
                      size: 12.5,
                      color: step.ok ? AppColors.success : AppColors.danger,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '${step.label} · ${step.detail}',
                        style: TextStyle(
                          fontSize: 11,
                          color: step.ok ? AppColors.muted : AppColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (logs.isNotEmpty) ...[
            const SizedBox(height: 10),
            LogPanel(lines: logs, height: 150),
          ],
        ],
      ),
    );
  }
}

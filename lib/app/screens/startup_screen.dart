import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../window_title.dart';
import '../theme.dart';
import '../widgets/app_mark.dart';
import '../widgets/mac_controls.dart';
import '../widgets/entry_screen.dart';
import '../widgets/section_card.dart';
import '../widgets/workspace_switcher.dart';

class StartupScreen extends StatelessWidget {
  const StartupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          const MacTitlebarSpacer(),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppMark(size: 64),
                  const SizedBox(height: 18),
                  const MacSpinner(size: 18),
                  const SizedBox(height: 12),
                  Text(
                    '正在启动 Encry Immortals…',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class StartupFailureScreen extends StatefulWidget {
  const StartupFailureScreen({required this.controller, super.key});

  final AppController controller;

  @override
  State<StartupFailureScreen> createState() => _StartupFailureScreenState();
}

class _StartupFailureScreenState extends State<StartupFailureScreen> {
  bool _busy = false;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setAppWindowTitle('无法启动');
    });
  }

  Future<void> _retry() async {
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await widget.controller.retryStartup();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('重置当前工作区？'),
        content: const Text(
          '此操作将移除当前工作区的本地配置，保留备份目录和其他工作区。重新导入需要 Armor Key 和原主密码。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('确认重置'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await widget.controller.resetLocalConfig();
    } catch (error) {
      if (mounted) setState(() => _actionError = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final error = controller.startupError ?? '启动失败。';
    final type = Theme.of(context).textTheme;
    return EntryScreen(
      controller: controller,
      maxWidth: 540,
      child: Column(
        children: [
          const AppMark(size: 64),
          const SizedBox(height: 22),
          Text('无法启动', style: type.headlineSmall),
          const SizedBox(height: 12),
          SelectableText(
            error,
            textAlign: TextAlign.center,
            style: type.bodyMedium,
          ),
          if (_actionError != null) ...[
            const SizedBox(height: 14),
            NoticeBanner(message: _actionError!, color: AppColors.danger),
          ],
          const SizedBox(height: 22),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              if (controller.hasWorkspaces)
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => showWorkspaceSwitcher(context, controller),
                  child: const Text('切换工作区'),
                ),
              FilledButton.icon(
                onPressed: _busy ? null : _retry,
                icon: _busy
                    ? const MacSpinner(size: 15)
                    : const Icon(CupertinoIcons.arrow_clockwise, size: 15),
                label: const Text('重试'),
              ),
            ],
          ),
          const SizedBox(height: 24),
          SectionCard(
            padding: EdgeInsets.zero,
            child: ExpansionTile(
              title: Text('诊断与修复', style: type.titleMedium),
              shape: const Border(),
              collapsedShape: const Border(),
              childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InfoRow(
                  label: Platform.operatingSystem,
                  value: controller.paths.root,
                  mono: true,
                  selectable: true,
                ),
                if (kDebugMode &&
                    (error.contains('sidecar') || error.contains('核心')))
                  SelectableText(
                    '开发模式可用 EIMMORTAL_CORE_PATH 指向本地 sidecar。\n'
                    'EIMMORTAL_CORE_PATH=/path/to/eimmortal flutter run -d macos',
                    style: type.bodySmall?.copyWith(fontFamily: 'Menlo'),
                  ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(CupertinoIcons.folder_open, size: 15),
                      onPressed: () =>
                          controller.platform.revealPath(controller.paths.root),
                      label: const Text('打开应用数据目录'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _reset,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                      ),
                      child: const Text('重置当前工作区…'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

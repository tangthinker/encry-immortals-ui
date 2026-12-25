import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../window_title.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/entry_screen.dart';
import '../widgets/vault_folder.dart';
import '../widgets/mac_controls.dart';
import '../widgets/section_card.dart';
import '../widgets/workspace_switcher.dart';

class UnlockScreen extends StatefulWidget {
  const UnlockScreen({required this.controller, super.key});

  final AppController controller;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final TextEditingController _password = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _obscure = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setAppWindowTitle('解锁');
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _password
      ..text = ''
      ..dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_submitting || widget.controller.unlocking) return;
    final password = _password.text;
    if (password.isEmpty) return;
    setState(() => _submitting = true);
    try {
      final outcome = await widget.controller.unlock(password);
      if (outcome.success) {
        _password.clear();
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _reset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('重置当前工作区？'),
        content: const Text(
          '此操作会删除当前工作区的本地配置，保留备份文件和其他工作区。'
          '重置无法找回密码。再次导入仍需要 Armor Key 和原主密码。',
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
    try {
      await widget.controller.resetLocalConfig();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _showDetails() {
    final controller = widget.controller;
    final profile = controller.profile;
    final status = controller.previewStatus;
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('工作区详情'),
        content: SizedBox(
          width: 510,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InfoRow(
                  label: '名称',
                  value: profile?.name ?? '—',
                  trailing: StatusPill(
                    label: profile?.targetExists == true ? '目标可访问' : '目标不可访问',
                    color: profile?.targetExists == true
                        ? AppColors.success
                        : AppColors.amber,
                  ),
                ),
                const Divider(),
                InfoRow(
                  label: '源目录',
                  value: profile?.sourceRoot ?? '—',
                  selectable: true,
                ),
                const Divider(),
                InfoRow(
                  label: '备份目录',
                  value: profile?.targetDir ?? '—',
                  selectable: true,
                ),
                if (status != null) ...[
                  const Divider(),
                  InfoRow(
                    label: '最近提交',
                    value: status.lastSeq > 0 ? '#${status.lastSeq}' : '尚无备份',
                  ),
                  InfoRow(label: '本地数据包', value: '${status.localPacks}'),
                  InfoRow(
                    label: '密文大小',
                    value: formatBytes(status.packTotalBytes),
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
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final type = Theme.of(context).textTheme;
    return EntryScreen(
      controller: controller,
      maxWidth: 412,
      child: ListenableBuilder(
        listenable: Listenable.merge([controller, controller.queue]),
        builder: (context, _) {
          final profile = controller.profile;
          final busy =
              _submitting || controller.unlocking || controller.queue.isBusy;
          final warnings =
              controller.previewStatus?.warnings ?? const <String>[];
          final error = controller.unlockError;
          final count = controller.unlockedWorkspaceCount;
          final running = controller.runningScheduledWorkspaceId;
          final state = running == null
              ? null
              : controller.scheduleStateFor(running);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(child: VaultFolder(width: 132)),
              const SizedBox(height: 18),
              Center(
                child: MacAction(
                  tooltip: '工作区详情',
                  onPressed: _showDetails,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            controller.activeWorkspace?.name ??
                                profile?.name ??
                                '备份库',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type.headlineSmall,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          CupertinoIcons.info_circle,
                          size: 16,
                          color: AppColors.faint,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '输入主密码以解锁工作区。',
                textAlign: TextAlign.center,
                style: type.bodyMedium?.copyWith(fontSize: 14),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _password,
                focusNode: _focus,
                obscureText: _obscure,
                autofocus: true,
                enabled: !busy,
                autocorrect: false,
                enableSuggestions: false,
                onSubmitted: (_) => _unlock(),
                decoration: InputDecoration(
                  hintText: '主密码',
                  prefixIcon: Icon(
                    CupertinoIcons.lock,
                    size: 18,
                    color: AppColors.faint,
                  ),
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    tooltip: _obscure ? '显示密码' : '隐藏密码',
                    icon: Icon(
                      _obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                      size: 18,
                      color: AppColors.faint,
                    ),
                  ),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                NoticeBanner(
                  title: '解锁失败',
                  message: error,
                  color: AppColors.danger,
                  icon: CupertinoIcons.lock,
                ),
              ],
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                onPressed: busy ? null : _unlock,
                child: busy ? const MacSpinner() : const Text('解锁'),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => showWorkspaceSwitcher(context, controller),
                    child: const Text('切换工作区'),
                  ),
                  TextButton(
                    onPressed: busy ? null : _reset,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.muted,
                    ),
                    child: const Text('重置工作区…'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '主密码仅保留在内存中，锁定或退出后清除。',
                textAlign: TextAlign.center,
                style: type.bodySmall,
              ),
              if (profile != null && !profile.targetExists) ...[
                const SizedBox(height: 14),
                NoticeBanner(
                  title: '备份目录不可访问',
                  message: profile.targetDir,
                  icon: CupertinoIcons.folder_badge_minus,
                ),
              ],
              if (controller.targetLock?.locked == true) ...[
                const SizedBox(height: 14),
                const NoticeBanner(
                  title: '检测到写锁',
                  message: '上次写入可能被中断。请在解锁后前往设置诊断，切勿直接删除锁文件。',
                  icon: CupertinoIcons.lock,
                ),
              ],
              if (warnings.isNotEmpty) ...[
                const SizedBox(height: 14),
                NoticeBanner(message: warnings.join('\n')),
              ],
              if (count > 0 || controller.scheduledBackupRunning) ...[
                const SizedBox(height: 14),
                NoticeBanner(
                  title: state == null
                      ? '后台有 $count 个工作区已解锁'
                      : '正在备份「${state.name}」',
                  message: state == null
                      ? '这些工作区仍会按计划备份。锁定全部或退出可清除所有主密码。'
                      : '当前有 $count 个工作区已解锁。备份结束后可切换或解锁工作区。',
                  color: AppColors.blue,
                  icon: CupertinoIcons.timer,
                  action: count > 0
                      ? TextButton(
                          onPressed: busy ? null : controller.lockAll,
                          child: const Text('锁定全部'),
                        )
                      : null,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

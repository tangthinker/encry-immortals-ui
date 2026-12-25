import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../theme.dart';
import 'mac_controls.dart';
import 'section_card.dart';
import '../../core/workspace_store.dart';

/// Shared workspace picker used by the toolbar and the unlock screen.
Future<void> showWorkspaceSwitcher(
  BuildContext context,
  AppController controller,
) async {
  final busy = controller.queue.isBusy;
  final result = await showDialog<_WorkspaceChoice>(
    context: context,
    barrierDismissible: !busy,
    builder: (context) => _WorkspaceDialog(controller: controller, busy: busy),
  );
  if (result == null || !context.mounted) return;

  if (result.workspaceId != null) {
    final error = await controller.switchWorkspace(result.workspaceId!);
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
    return;
  }

  final mode = result.setupMode;
  if (mode == null) return;
  try {
    await controller.beginWorkspaceSetup(mode);
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$error')));
  }
}

class _WorkspaceDialog extends StatelessWidget {
  const _WorkspaceDialog({required this.controller, required this.busy});

  final AppController controller;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final workspaces = controller.workspaces;
    final activeId = controller.activeWorkspace?.id;
    return AlertDialog(
      title: const Text('工作区'),
      content: SizedBox(
        width: 500,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '切换工作区不会修改备份文件，已解锁的工作区仍会按计划备份。',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            if (workspaces.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  '还没有工作区。请新建或导入一个。',
                  style: TextStyle(fontSize: 12, color: AppColors.faint),
                ),
              )
            else
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: workspaces.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: AppColors.borderSoft),
                    itemBuilder: (context, index) {
                      final workspace = workspaces[index];
                      return _WorkspaceTile(
                        workspace: workspace,
                        selected: workspace.id == activeId,
                        unlocked: controller.isWorkspaceUnlocked(workspace.id),
                        scheduleState: controller.scheduleStateFor(
                          workspace.id,
                        ),
                        enabled: !busy,
                        onTap: () => Navigator.pop(
                          context,
                          _WorkspaceChoice(workspaceId: workspace.id),
                        ),
                      );
                    },
                  ),
                ),
              ),
            if (busy) ...[
              const SizedBox(height: 12),
              Text(
                '命令运行中，结束后才能切换工作区。',
                style: TextStyle(fontSize: 11, color: AppColors.amber),
              ),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => Navigator.pop(
                          context,
                          const _WorkspaceChoice(
                            setupMode: WorkspaceSetupMode.create,
                          ),
                        ),
                  icon: const Icon(CupertinoIcons.folder_badge_plus, size: 16),
                  label: const Text('新建工作区'),
                ),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => Navigator.pop(
                          context,
                          const _WorkspaceChoice(
                            setupMode: WorkspaceSetupMode.import,
                          ),
                        ),
                  icon: const Icon(CupertinoIcons.tray_arrow_down, size: 16),
                  label: const Text('导入已有工作区'),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class _WorkspaceTile extends StatelessWidget {
  const _WorkspaceTile({
    required this.workspace,
    required this.selected,
    required this.unlocked,
    required this.scheduleState,
    required this.enabled,
    required this.onTap,
  });

  final WorkspaceInfo workspace;
  final bool selected;
  final bool unlocked;
  final WorkspaceScheduleState? scheduleState;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final schedule = scheduleState?.schedule;
    final path = workspace.targetDir;
    final type = Theme.of(context).textTheme;
    return Semantics(
      selected: selected,
      child: MacAction(
        onPressed: enabled && !selected ? onTap : null,
        background: selected ? AppColors.accent.withValues(alpha: 0.09) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(
                selected ? CupertinoIcons.folder_fill : CupertinoIcons.folder,
                size: 21,
                color: selected ? AppColors.accent : AppColors.muted,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      workspace.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.titleMedium,
                    ),
                    if (path != null) ...[
                      const SizedBox(height: 3),
                      Tooltip(
                        message: path,
                        child: Text(
                          path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.bodySmall,
                        ),
                      ),
                    ],
                    if (schedule != null && schedule.isEnabled)
                      Text(schedule.description, style: type.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (unlocked)
                StatusPill(label: '已解锁', color: AppColors.success, dense: true),
              const SizedBox(width: 12),
              Icon(
                selected
                    ? CupertinoIcons.checkmark
                    : CupertinoIcons.chevron_right,
                semanticLabel: selected ? '当前工作区' : '切换到此工作区',
                size: 14,
                color: selected ? AppColors.accent : AppColors.faint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkspaceChoice {
  const _WorkspaceChoice({this.workspaceId, this.setupMode});

  final String? workspaceId;
  final WorkspaceSetupMode? setupMode;
}

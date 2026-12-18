import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../theme.dart';
import '../../core/workspace_store.dart';

/// Shared workspace picker used by the sidebar and the unlock screen.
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
        width: 580,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '每个工作区拥有独立的 profile、配置文件和本地控制平面；TargetDir 不会被切换操作修改，'
              '已解锁的工作区在切换后仍可继续执行后台定时备份。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.55,
                color: AppColors.muted,
              ),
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
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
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
                      scheduleState: controller.scheduleStateFor(workspace.id),
                      enabled: !busy,
                      onTap: () => Navigator.pop(
                        context,
                        _WorkspaceChoice(workspaceId: workspace.id),
                      ),
                    );
                  },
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
                  icon: const Icon(CupertinoIcons.plus, size: 14.5),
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
                  icon: const Icon(CupertinoIcons.arrow_down_doc, size: 14.5),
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

class _WorkspaceTile extends StatefulWidget {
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
  State<_WorkspaceTile> createState() => _WorkspaceTileState();
}

class _WorkspaceTileState extends State<_WorkspaceTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final workspace = widget.workspace;
    final selected = widget.selected;
    final unlocked = widget.unlocked;
    final scheduleState = widget.scheduleState;
    final enabled = widget.enabled;
    final scheduleDesc = scheduleState?.isEnabled == true
        ? scheduleState!.schedule.description
        : null;
    final subtitleParts = <String>[
      if (workspace.targetDir != null) workspace.targetDir!,
      if (scheduleDesc != null) '定时：$scheduleDesc',
    ];
    final clickable = enabled && !selected;
    return MouseRegion(
      cursor: clickable ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: clickable ? widget.onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.08)
                : (_hovered && clickable
                      ? AppColors.text.withValues(alpha: 0.045)
                      : Colors.transparent),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                selected ? CupertinoIcons.folder_fill : CupertinoIcons.folder,
                size: 18,
                color: selected ? AppColors.accent : AppColors.muted,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            workspace.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: enabled
                                  ? AppColors.text
                                  : AppColors.faint,
                            ),
                          ),
                        ),
                        if (unlocked) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.success.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '已解锁',
                              style: TextStyle(
                                fontSize: 10,
                                color: AppColors.success,
                              ),
                            ),
                          ),
                          if (selected) const SizedBox(width: 6),
                        ],
                        if (selected)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '当前',
                              style: TextStyle(
                                fontSize: 10,
                                color: AppColors.accent,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (subtitleParts.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitleParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Menlo',
                          fontSize: 10,
                          color: AppColors.faint,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                selected
                    ? CupertinoIcons.checkmark
                    : CupertinoIcons.chevron_right,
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

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/backup_schedule.dart';
import '../../core/schedule_run_log.dart';
import '../app_controller.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/backup_schedule_card.dart';
import '../widgets/log_panel.dart';
import '../widgets/mac_controls.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';

/// 定时备份独立页：全部工作区调度总览、单工作区计划配置、最近 10 次执行与执行日志。
class SchedulePage extends StatefulWidget {
  const SchedulePage({required this.controller, super.key});

  final AppController controller;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  String? _selectedWorkspaceId;
  String? _pickedKey;
  bool _manualPick = false;

  void _selectWorkspace(String workspaceId) {
    if (_selectedWorkspaceId == workspaceId) return;
    setState(() {
      _selectedWorkspaceId = workspaceId;
      _manualPick = false;
      _pickedKey = null;
    });
  }

  void _selectRun(String key) {
    setState(() {
      _manualPick = true;
      _pickedKey = key;
    });
  }

  Future<void> _unlockWorkspace(WorkspaceScheduleState state) async {
    final unlocked = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          _WorkspaceUnlockDialog(controller: widget.controller, state: state),
    );
    if (unlocked == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            state.isEnabled
                ? '已解锁「${state.name}」，后台定时备份已就绪。'
                : '已解锁「${state.name}」。',
          ),
        ),
      );
    }
  }

  void _lockWorkspace(WorkspaceScheduleState state) {
    if (!widget.controller.lockWorkspace(state.workspaceId)) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('命令运行中，结束后才能锁定。')));
      return;
    }
    if (!state.isActive) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            state.isEnabled
                ? '已锁定「${state.name}」，后台定时备份已暂停。'
                : '已锁定「${state.name}」。',
          ),
        ),
      );
    }
  }

  Future<void> _lockAll() async {
    final count = widget.controller.unlockedWorkspaceCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('锁定全部工作区？'),
        content: Text(
          '会清除内存中全部 $count 个已解锁工作区的主密码，所有后台定时备份将暂停，'
          '直到重新解锁对应工作区。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('锁定全部'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!widget.controller.lockAll()) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('命令运行中，结束后才能锁定。')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final states = controller.workspaceSchedules;
        final activeId = controller.activeWorkspace?.id;
        WorkspaceScheduleState? selectedState;
        for (final item in states) {
          if (item.workspaceId == _selectedWorkspaceId) {
            selectedState = item;
            break;
          }
        }
        if (selectedState == null && activeId != null) {
          for (final item in states) {
            if (item.workspaceId == activeId) {
              selectedState = item;
              break;
            }
          }
        }
        selectedState ??= states.isEmpty ? null : states.first;
        final selectedWorkspaceId = selectedState?.workspaceId;

        WorkspaceScheduleState? runningState;
        for (final item in states) {
          if (item.isRunning) {
            runningState = item;
            break;
          }
        }
        final enabledCount = controller.enabledScheduleCount;
        final armedCount = controller.armedScheduleCount;

        final runs = selectedState?.runs ?? const <ScheduledBackupRun>[];
        final running = selectedState?.isRunning ?? false;
        var selectedKey = _manualPick
            ? _pickedKey
            : (runs.isEmpty ? null : ScheduleRunsCard.keyOf(runs.first));
        ScheduledBackupRun? selectedRun;
        for (final run in runs) {
          if (ScheduleRunsCard.keyOf(run) == selectedKey) {
            selectedRun = run;
            break;
          }
        }
        if (selectedRun == null && runs.isNotEmpty) {
          selectedRun = runs.first;
          selectedKey = ScheduleRunsCard.keyOf(runs.first);
        }

        final headerStatusLabel = runningState != null
            ? '正在备份'
            : enabledCount == 0
            ? '未启用'
            : '$armedCount/$enabledCount 已就绪';
        final headerStatusColor = runningState != null
            ? AppColors.blue
            : enabledCount == 0
            ? AppColors.faint
            : armedCount == enabledCount
            ? AppColors.success
            : AppColors.amber;

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 22, 28, 44),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeader(
                    title: '定时备份',
                    subtitle: '应用运行时，已解锁的工作区会在后台依次备份。',
                    trailing: states.length < 2
                        ? null
                        : StatusPill(
                            label: headerStatusLabel,
                            color: headerStatusColor,
                            dense: true,
                          ),
                  ),
                  const SizedBox(height: 20),
                  WorkspaceScheduleOverviewCard(
                    controller: controller,
                    states: states,
                    selectedWorkspaceId: selectedWorkspaceId,
                    onSelectWorkspace: _selectWorkspace,
                    onUnlockWorkspace: _unlockWorkspace,
                    onLockWorkspace: _lockWorkspace,
                    onLockAll: _lockAll,
                  ),
                  if (selectedState != null) ...[
                    if (selectedState.loadError != null) ...[
                      const SizedBox(height: 18),
                      NoticeBanner(
                        title: '工作区配置异常',
                        message: selectedState.loadError!,
                        color: AppColors.danger,
                        icon: CupertinoIcons.exclamationmark_circle,
                      ),
                    ],
                    if (selectedState.storageError != null) ...[
                      const SizedBox(height: 18),
                      NoticeBanner(
                        title: '执行记录异常',
                        message: selectedState.storageError!,
                        color: AppColors.danger,
                        icon: CupertinoIcons.exclamationmark_circle,
                      ),
                    ],
                    if (!selectedState.isCorrupt) ...[
                      const SizedBox(height: 18),
                      BackupScheduleCard(
                        key: ValueKey(
                          'schedule-card-${selectedState.workspaceId}',
                        ),
                        controller: controller,
                        workspaceId: selectedState.workspaceId,
                        enabled: !selectedState.isRunning,
                        title: states.length > 1
                            ? '执行计划 · ${selectedState.name}'
                            : '执行计划',
                      ),
                      const SizedBox(height: 18),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final runsCard = ScheduleRunsCard(
                            runs: runs,
                            selectedKey: selectedKey,
                            running: running,
                            onSelect: _selectRun,
                          );
                          if (runs.isEmpty) return runsCard;
                          final logCard = ScheduleRunLogCard(run: selectedRun!);
                          if (constraints.maxWidth < 800) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                runsCard,
                                const SizedBox(height: 18),
                                logCard,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 320, child: runsCard),
                              const SizedBox(width: 18),
                              Expanded(child: logCard),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class WorkspaceScheduleOverviewCard extends StatelessWidget {
  const WorkspaceScheduleOverviewCard({
    required this.controller,
    required this.states,
    required this.selectedWorkspaceId,
    required this.onSelectWorkspace,
    required this.onUnlockWorkspace,
    required this.onLockWorkspace,
    required this.onLockAll,
    super.key,
  });

  final AppController controller;
  final List<WorkspaceScheduleState> states;
  final String? selectedWorkspaceId;
  final ValueChanged<String> onSelectWorkspace;
  final ValueChanged<WorkspaceScheduleState> onUnlockWorkspace;
  final ValueChanged<WorkspaceScheduleState> onLockWorkspace;
  final VoidCallback onLockAll;

  @override
  Widget build(BuildContext context) {
    final enabledCount = controller.enabledScheduleCount;
    final armedCount = controller.armedScheduleCount;
    final unlockedCount = controller.unlockedWorkspaceCount;
    final overdueLockedCount = controller.overdueLockedScheduleCount;
    final busy = controller.queue.isBusy || controller.unlocking;

    final multiple = states.length > 1;
    return SectionCard(
      title: multiple ? '全部工作区调度' : null,
      subtitle: multiple
          ? '${states.length} 个工作区，已解锁 $unlockedCount 个，已启用 $enabledCount 个计划。'
          : null,
      padding: multiple
          ? const EdgeInsets.all(20)
          : const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      trailing: unlockedCount > 1
          ? OutlinedButton.icon(
              onPressed: busy ? null : onLockAll,
              icon: const Icon(CupertinoIcons.lock, size: 14),
              label: const Text('锁定全部'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (overdueLockedCount > 0) ...[
            NoticeBanner(
              title: '$overdueLockedCount 个工作区等待解锁',
              message: '计划时间已过。解锁后将自动备份一次，无需切换工作区。',
              color: AppColors.amber,
              icon: CupertinoIcons.exclamationmark_triangle_fill,
            ),
            const SizedBox(height: 12),
          ] else if (enabledCount > armedCount) ...[
            NoticeBanner(
              title: '${enabledCount - armedCount} 个工作区已暂停定时备份',
              message: '工作区已锁定，解锁后将恢复定时备份。',
              color: AppColors.amber,
              icon: CupertinoIcons.info,
            ),
            const SizedBox(height: 12),
          ],
          if (states.isEmpty)
            const EmptyState(
              title: '还没有工作区',
              message: '先新建或导入工作区，再配置定时备份计划。',
              icon: CupertinoIcons.folder,
            )
          else
            for (var index = 0; index < states.length; index++) ...[
              if (index > 0) const SizedBox(height: 4),
              _WorkspaceScheduleTile(
                state: states[index],
                multiple: multiple,
                selected: states[index].workspaceId == selectedWorkspaceId,
                busy: busy,
                onTap: () => onSelectWorkspace(states[index].workspaceId),
                onUnlock: () => onUnlockWorkspace(states[index]),
                onLock: () => onLockWorkspace(states[index]),
              ),
            ],
        ],
      ),
    );
  }
}

class _WorkspaceScheduleTile extends StatelessWidget {
  const _WorkspaceScheduleTile({
    required this.state,
    required this.multiple,
    required this.selected,
    required this.busy,
    required this.onTap,
    required this.onUnlock,
    required this.onLock,
  });

  final WorkspaceScheduleState state;
  final bool multiple;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onUnlock;
  final VoidCallback onLock;

  @override
  Widget build(BuildContext context) {
    final pillLabel = state.isRunning
        ? '备份中'
        : state.isCorrupt
        ? '配置异常'
        : state.isUnlocked
        ? '已解锁'
        : '已锁定';
    final pillColor = state.isRunning
        ? AppColors.blue
        : state.isCorrupt
        ? AppColors.danger
        : state.isUnlocked
        ? AppColors.success
        : AppColors.faint;

    final String detail;
    if (state.isCorrupt) {
      detail = state.loadError!;
    } else if (!state.isEnabled) {
      detail = '未启用定时计划';
    } else {
      final overdueSuffix = state.isOverdueLocked() ? '（等待解锁）' : '';
      final errorSuffix = state.lastError != null ? ' · 上次失败' : '';
      detail =
          '${state.schedule.description} · 下次 ${formatScheduleDateTime(state.nextRunAt)}'
          '$overdueSuffix$errorSuffix';
    }

    return _ScheduleRow(
      selected: multiple && selected,
      onTap: multiple ? onTap : null,
      child: Row(
        children: [
          Icon(
            selected ? CupertinoIcons.folder_fill : CupertinoIcons.folder,
            size: 19,
            color: selected ? AppColors.accent : AppColors.muted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        state.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: AppColors.text,
                        ),
                      ),
                    ),
                    if (multiple && state.isActive) ...[
                      const SizedBox(width: 8),
                      Text('当前', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: state.isCorrupt
                        ? AppColors.danger
                        : state.isOverdueLocked() || state.lastError != null
                        ? AppColors.amber
                        : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          StatusPill(label: pillLabel, color: pillColor, dense: true),
          if (!state.isCorrupt) ...[
            const SizedBox(width: 12),
            if (state.isUnlocked)
              TextButton(
                onPressed: busy ? null : onLock,
                child: const Text('锁定'),
              )
            else
              OutlinedButton(
                onPressed: busy ? null : onUnlock,
                child: const Text('解锁'),
              ),
          ],
        ],
      ),
    );
  }
}

class _ScheduleRow extends StatelessWidget {
  const _ScheduleRow({
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (onTap == null) return child;
    return Semantics(
      selected: selected,
      child: MacAction(
        onPressed: onTap,
        background: selected ? AppColors.accent.withValues(alpha: 0.09) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: child,
        ),
      ),
    );
  }
}

class _WorkspaceUnlockDialog extends StatefulWidget {
  const _WorkspaceUnlockDialog({required this.controller, required this.state});

  final AppController controller;
  final WorkspaceScheduleState state;

  @override
  State<_WorkspaceUnlockDialog> createState() => _WorkspaceUnlockDialogState();
}

class _WorkspaceUnlockDialogState extends State<_WorkspaceUnlockDialog> {
  final TextEditingController _password = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _password
      ..text = ''
      ..dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final value = _password.text;
    if (value.isEmpty || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final outcome = await widget.controller.unlockWorkspace(
      widget.state.workspaceId,
      value,
    );
    if (!mounted) return;
    if (outcome.success) {
      _password.clear();
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _submitting = false;
      _error = outcome.message ?? '解锁失败。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final targetDir =
        widget.state.profile?.targetDir ??
        widget.state.workspace.targetDir ??
        '';
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('解锁工作区'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.state.name,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
            ),
            if (targetDir.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(
                targetDir,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Menlo',
                  fontSize: 11.5,
                  color: AppColors.faint,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              '主密码仅保留在内存中。已启用的计划会在后台继续执行，当前工作区保持不变。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _password,
              obscureText: _obscure,
              autofocus: true,
              enabled: !_submitting,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: '主密码',
                hintText: '输入该工作区的主密码',
                suffixIcon: IconButton(
                  onPressed: _submitting
                      ? null
                      : () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure ? CupertinoIcons.eye : CupertinoIcons.eye_slash,
                    size: 16,
                    color: AppColors.faint,
                  ),
                  tooltip: _obscure ? '显示密码' : '隐藏密码',
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              NoticeBanner(
                title: '解锁失败',
                message: _error!,
                color: AppColors.danger,
                icon: CupertinoIcons.lock,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? MacSpinner(size: 15, color: AppColors.onAccent)
              : Text(widget.state.isEnabled ? '解锁并启用定时' : '解锁'),
        ),
      ],
    );
  }
}

class ScheduleRunsCard extends StatelessWidget {
  const ScheduleRunsCard({
    required this.runs,
    required this.selectedKey,
    required this.onSelect,
    this.running = false,
    super.key,
  });

  final List<ScheduledBackupRun> runs;
  final String? selectedKey;
  final ValueChanged<String> onSelect;
  final bool running;

  static String keyOf(ScheduledBackupRun run) =>
      run.startedAt.toIso8601String();

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: '最近 10 次执行',
      subtitle: runs.isEmpty ? null : '选择记录以查看日志。',
      trailing: running
          ? StatusPill(label: '正在执行', color: AppColors.blue, dense: true)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (running)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  const MacSpinner(size: 13),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      '定时备份正在运行，完成后会出现在这里。',
                      style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                    ),
                  ),
                ],
              ),
            ),
          if (runs.isEmpty && !running)
            const EmptyState(
              title: '还没有定时备份记录',
              message: '首次定时备份完成后，可在这里查看结果和日志。',
              icon: CupertinoIcons.clock,
            )
          else
            for (var index = 0; index < runs.length; index++) ...[
              if (index > 0) const SizedBox(height: 4),
              _RunTile(
                run: runs[index],
                selected: keyOf(runs[index]) == selectedKey,
                onTap: () => onSelect(keyOf(runs[index])),
              ),
            ],
        ],
      ),
    );
  }
}

class _RunTile extends StatelessWidget {
  const _RunTile({
    required this.run,
    required this.selected,
    required this.onTap,
  });

  final ScheduledBackupRun run;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = run.isSuccess ? AppColors.success : AppColors.danger;
    return _ScheduleRow(
      selected: selected,
      onTap: onTap,
      child: Row(
        children: [
          Icon(
            run.isSuccess
                ? CupertinoIcons.checkmark_circle
                : CupertinoIcons.exclamationmark_circle,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatScheduleDateTime(run.startedAt),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  run.message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatDuration(run.duration),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class ScheduleRunLogCard extends StatelessWidget {
  const ScheduleRunLogCard({required this.run, super.key});

  final ScheduledBackupRun run;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: '执行日志',
      subtitle: run.message,
      trailing: StatusPill(
        label: run.outcome.label,
        color: run.isSuccess ? AppColors.success : AppColors.danger,
        dense: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              KeyValueChip(
                label: '开始',
                value: formatScheduleDateTime(run.startedAt),
              ),
              KeyValueChip(label: '耗时', value: formatDuration(run.duration)),
              if (run.exitCode != null)
                KeyValueChip(label: '退出码', value: '${run.exitCode}'),
              if (run.seq != null)
                KeyValueChip(label: 'seq', value: '${run.seq}'),
            ],
          ),
          if (run.detail != null) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              title: '失败原因',
              message: run.detail!,
              color: AppColors.danger,
              icon: CupertinoIcons.exclamationmark_circle,
            ),
          ],
          const SizedBox(height: 12),
          LogPanel(
            lines: run.log,
            height: 320,
            emptyText: '本次执行没有捕获到 sidecar 日志',
          ),
          const SizedBox(height: 10),
          Text(
            '工作区内保留最近 10 次记录，每次最多保存最后 ${ScheduledBackupRun.maxLogLines} 行日志。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: AppColors.faint,
            ),
          ),
        ],
      ),
    );
  }
}

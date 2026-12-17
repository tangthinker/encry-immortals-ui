import 'package:flutter/material.dart';

import '../../core/backup_schedule.dart';
import '../../core/schedule_run_log.dart';
import '../app_controller.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/backup_schedule_card.dart';
import '../widgets/log_panel.dart';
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
      builder: (context) => _WorkspaceUnlockDialog(
        controller: widget.controller,
        state: state,
      ),
    );
    if (unlocked == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已解锁「${state.name}」，后台定时备份已就绪。')),
      );
    }
  }

  void _lockWorkspace(WorkspaceScheduleState state) {
    if (!widget.controller.lockWorkspace(state.workspaceId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('命令运行中，结束后才能锁定。')),
      );
      return;
    }
    if (!state.isActive) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已锁定「${state.name}」，后台定时备份已暂停。')),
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('命令运行中，结束后才能锁定。')),
      );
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
            ? '正在备份 · ${runningState.name}'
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
          padding: const EdgeInsets.fromLTRB(32, 28, 32, 48),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeader(
                    title: '定时备份',
                    subtitle:
                        '统一管理所有工作区的定时计划；已解锁的工作区切换后仍保持后台执行，多任务按全局队列串行排队',
                    trailing: StatusPill(
                      label: headerStatusLabel,
                      color: headerStatusColor,
                      dense: true,
                    ),
                  ),
                  const SizedBox(height: 22),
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
                      const SizedBox(height: 16),
                      NoticeBanner(
                        title: '工作区配置异常',
                        message: selectedState.loadError!,
                        color: AppColors.danger,
                        icon: Icons.error_outline_rounded,
                      ),
                    ],
                    if (selectedState.storageError != null) ...[
                      const SizedBox(height: 16),
                      NoticeBanner(
                        title: '执行记录异常',
                        message: selectedState.storageError!,
                        color: AppColors.danger,
                        icon: Icons.error_outline_rounded,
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
                        subtitle: '保存后立即生效；工作区已解锁且应用运行时自动执行',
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
                          final logCard = ScheduleRunLogCard(
                            run: selectedRun!,
                          );
                          if (constraints.maxWidth < 900) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                runsCard,
                                const SizedBox(height: 16),
                                logCard,
                              ],
                            );
                          }
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 350, child: runsCard),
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

    return SectionCard(
      title: '全部工作区调度',
      subtitle:
          '共 ${states.length} 个工作区 · $enabledCount 个已启用计划 · $unlockedCount 个已解锁',
      trailing: unlockedCount > 1
          ? OutlinedButton.icon(
              onPressed: busy ? null : onLockAll,
              icon: const Icon(Icons.lock_outline_rounded, size: 15),
              label: const Text('锁定全部'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (overdueLockedCount > 0) ...[
            NoticeBanner(
              title: '有 $overdueLockedCount 个工作区已到点但处于锁定状态',
              message: '在下方列表点击对应工作区的「解锁」即可就地解锁并立即排队补跑，无需切换当前工作区。',
              color: AppColors.amber,
              icon: Icons.warning_amber_rounded,
            ),
            const SizedBox(height: 12),
          ] else if (enabledCount > armedCount) ...[
            NoticeBanner(
              title: '有 ${enabledCount - armedCount} 个已启用定时备份的工作区处于锁定状态',
              message: '主密码只留在内存中；只有处于「已解锁」状态的工作区才会按计划执行后台定时备份。',
              color: AppColors.amber,
              icon: Icons.info_outline_rounded,
            ),
            const SizedBox(height: 12),
          ],
          if (states.isEmpty)
            const EmptyState(
              title: '还没有工作区',
              message: '先新建或导入工作区，再配置定时备份计划。',
              icon: Icons.folder_off_outlined,
            )
          else
            for (var index = 0; index < states.length; index++) ...[
              if (index > 0) const SizedBox(height: 8),
              _WorkspaceScheduleTile(
                state: states[index],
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
    required this.selected,
    required this.busy,
    required this.onTap,
    required this.onUnlock,
    required this.onLock,
  });

  final WorkspaceScheduleState state;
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

    return Material(
      color: selected
          ? AppColors.accent.withValues(alpha: 0.07)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        hoverColor: AppColors.surfaceRaised,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? AppColors.accent.withValues(alpha: 0.35)
                  : AppColors.borderSoft,
            ),
          ),
          child: Row(
            children: [
              Icon(
                state.isUnlocked
                    ? Icons.lock_open_rounded
                    : Icons.lock_outline_rounded,
                size: 17,
                color: state.isCorrupt
                    ? AppColors.danger
                    : state.isUnlocked
                    ? AppColors.success
                    : AppColors.faint,
              ),
              const SizedBox(width: 11),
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
                        if (state.isActive) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              '当前',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: AppColors.accent,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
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
                const SizedBox(width: 8),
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
        ),
      ),
    );
  }
}

class _WorkspaceUnlockDialog extends StatefulWidget {
  const _WorkspaceUnlockDialog({
    required this.controller,
    required this.state,
  });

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
    final targetDir = widget.state.profile?.targetDir ??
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
                  fontSize: 10.5,
                  color: AppColors.faint,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              '解锁后该工作区将保持在进程内存中，按定时计划自动执行备份；不会切换当前活动工作区。',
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
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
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
                icon: Icons.lock_outline_rounded,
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
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.onAccent,
                  ),
                )
              : const Text('解锁并启用定时'),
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
      subtitle: runs.isEmpty ? '尚无可查看的记录' : '新的在前；选中一条查看日志',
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
                  const SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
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
            EmptyState(
              title: '还没有定时备份记录',
              message:
                  '计划到点并触发后，这里会保留最近 10 次执行结果和日志。'
                  '应用未运行或处于锁定时不会执行。',
              icon: Icons.history_toggle_off_rounded,
            )
          else
            for (var index = 0; index < runs.length; index++) ...[
              if (index > 0) const SizedBox(height: 8),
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
    return Material(
      color: selected
          ? AppColors.accent.withValues(alpha: 0.08)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        hoverColor: AppColors.surfaceRaised,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected
                  ? AppColors.accent.withValues(alpha: 0.3)
                  : AppColors.borderSoft,
            ),
          ),
          child: Row(
            children: [
              Icon(
                run.isSuccess
                    ? Icons.check_circle_outline_rounded
                    : Icons.error_outline_rounded,
                size: 16,
                color: color,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      formatScheduleDateTime(run.startedAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Menlo',
                        fontSize: 11,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      run.message,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatDuration(run.duration),
                style: TextStyle(
                  fontFamily: 'Menlo',
                  fontSize: 10,
                  color: AppColors.faint,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: selected ? AppColors.accent : AppColors.faint,
              ),
            ],
          ),
        ),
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
      subtitle: '${formatScheduleDateTime(run.startedAt)} · ${run.message}',
      accent: run.isSuccess ? AppColors.success : AppColors.danger,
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
              icon: Icons.error_outline_rounded,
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
            '只保留本次执行 stderr 的最后 ${ScheduledBackupRun.maxLogLines} 行；'
            '执行记录最多 10 条，保存在该工作区目录中（0600）。',
            style: TextStyle(
              fontSize: 10.5,
              height: 1.5,
              color: AppColors.faint,
            ),
          ),
        ],
      ),
    );
  }
}

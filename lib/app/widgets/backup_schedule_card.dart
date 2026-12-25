import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/backup_schedule.dart';
import '../app_controller.dart';
import '../theme.dart';
import 'section_card.dart';

class BackupScheduleCard extends StatefulWidget {
  const BackupScheduleCard({
    required this.controller,
    this.workspaceId,
    this.enabled = true,
    this.title = '定时备份',
    this.subtitle,
    super.key,
  });

  final AppController controller;
  final String? workspaceId;
  final bool enabled;
  final String title;
  final String? subtitle;

  @override
  State<BackupScheduleCard> createState() => _BackupScheduleCardState();
}

class _BackupScheduleCardState extends State<BackupScheduleCard> {
  late BackupScheduleMode _mode;
  late int _hour;
  late int _minute;
  late int _weekday;
  late int _dayOfMonth;
  late TextEditingController _interval;
  late String _intervalUnit;
  bool _saving = false;
  String? _error;

  String? get _workspaceId =>
      widget.workspaceId ?? widget.controller.activeWorkspace?.id;

  WorkspaceScheduleState? get _state {
    final id = _workspaceId;
    return id == null ? null : widget.controller.scheduleStateFor(id);
  }

  @override
  void initState() {
    super.initState();
    _interval = TextEditingController();
    _interval.addListener(_clearErrorOnEdit);
    _apply(_state?.schedule ?? const BackupSchedule());
  }

  @override
  void didUpdateWidget(covariant BackupScheduleCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspaceId != widget.workspaceId) {
      _apply(_state?.schedule ?? const BackupSchedule());
      _error = null;
    }
  }

  void _apply(BackupSchedule schedule) {
    _mode = schedule.mode;
    _hour = schedule.hour;
    _minute = schedule.minute;
    _weekday = schedule.weekday;
    _dayOfMonth = schedule.dayOfMonth;
    if (schedule.intervalMinutes % 1440 == 0) {
      _intervalUnit = 'days';
      _interval.text = '${schedule.intervalMinutes ~/ 1440}';
    } else if (schedule.intervalMinutes % 60 == 0) {
      _intervalUnit = 'hours';
      _interval.text = '${schedule.intervalMinutes ~/ 60}';
    } else {
      _intervalUnit = 'minutes';
      _interval.text = '${schedule.intervalMinutes}';
    }
  }

  void _clearErrorOnEdit() {
    if (_error != null && mounted) setState(() => _error = null);
  }

  @override
  void dispose() {
    _interval
      ..removeListener(_clearErrorOnEdit)
      ..dispose();
    super.dispose();
  }

  String get _timeLabel =>
      '${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')}';

  int get _intervalMinutes {
    final amount = int.tryParse(_interval.text.trim()) ?? 0;
    return switch (_intervalUnit) {
      'days' => amount * 1440,
      'hours' => amount * 60,
      _ => amount,
    };
  }

  BackupSchedule _read() {
    final current = _state?.schedule ?? const BackupSchedule();
    return BackupSchedule(
      mode: _mode,
      hour: _hour,
      minute: _minute,
      weekday: _weekday,
      dayOfMonth: _dayOfMonth,
      intervalMinutes: _mode == BackupScheduleMode.interval
          ? _intervalMinutes
          : current.intervalMinutes,
      lastRunAt: current.lastRunAt,
    );
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
      initialEntryMode: TimePickerEntryMode.input,
      helpText: '选择执行时间',
      cancelText: '取消',
      confirmText: '完成',
      hourLabelText: '时',
      minuteLabelText: '分',
      errorInvalidText: '请输入有效的 24 小时时间。',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: Theme(
          data: Theme.of(context).copyWith(
            timePickerTheme: TimePickerThemeData(
              backgroundColor: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              hourMinuteShape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          child: child!,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _hour = picked.hour;
      _minute = picked.minute;
      _error = null;
    });
  }

  Future<void> _save() async {
    final id = _workspaceId;
    if (id == null) {
      setState(() => _error = '没有可配置的工作区。');
      return;
    }
    final schedule = _read();
    final error = schedule.validate();
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller.updateBackupScheduleFor(id, schedule);
      if (!mounted) return;
      final saved = _state?.schedule ?? schedule;
      setState(() => _apply(saved));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved.isEnabled ? '定时备份已保存：${saved.description}' : '定时备份已关闭。',
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = _workspaceId;
    final state = _state;
    final current = state?.schedule ?? const BackupSchedule();
    final thisRunning =
        id != null && widget.controller.isWorkspaceScheduleRunning(id);
    final isUnlocked = id != null && widget.controller.isWorkspaceUnlocked(id);
    final canEdit =
        widget.enabled &&
        id != null &&
        !_saving &&
        !thisRunning &&
        state?.isCorrupt != true;
    final next = current.nextRunAt;
    final overdue = next != null && !next.isAfter(DateTime.now());

    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final guidance = switch (_mode) {
      BackupScheduleMode.off =>
        current.isEnabled ? '保存后将关闭此工作区的定时备份。' : '选择频率并保存，即可启用定时备份。',
      BackupScheduleMode.interval => '间隔最短 5 分钟，最长 30 天。',
      BackupScheduleMode.monthly => '按本地时间执行。若当月没有所选日期，则在月末执行。',
      _ => '按本地时间执行，使用 24 小时制。',
    };

    return SectionCard(
      title: widget.title,
      subtitle: widget.subtitle,
      trailing: FilledButton(
        onPressed: canEdit ? _save : null,
        child: Text(_saving ? '保存中…' : '保存计划'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 16,
            children: [
              _menu<BackupScheduleMode>(
                fieldKey: 'schedule-mode-$_mode',
                label: '频率',
                value: _mode,
                canEdit: canEdit,
                items: [
                  for (final mode in BackupScheduleMode.values)
                    DropdownMenuItem(value: mode, child: Text(mode.label)),
                ],
                onChanged: (mode) => _mode = mode,
              ),
              if (_mode == BackupScheduleMode.weekly)
                _menu<int>(
                  fieldKey: 'weekday-$_weekday',
                  label: '星期',
                  value: _weekday,
                  canEdit: canEdit,
                  items: [
                    for (var day = 1; day <= 7; day++)
                      DropdownMenuItem(
                        value: day,
                        child: Text(weekdays[day - 1]),
                      ),
                  ],
                  onChanged: (day) => _weekday = day,
                ),
              if (_mode == BackupScheduleMode.monthly)
                _menu<int>(
                  fieldKey: 'monthday-$_dayOfMonth',
                  label: '每月日期',
                  value: _dayOfMonth,
                  canEdit: canEdit,
                  items: [
                    for (var day = 1; day <= 31; day++)
                      DropdownMenuItem(value: day, child: Text('$day 日')),
                  ],
                  onChanged: (day) => _dayOfMonth = day,
                ),
              if (_mode == BackupScheduleMode.interval) ...[
                SizedBox(
                  width: 156,
                  child: TextField(
                    controller: _interval,
                    enabled: canEdit,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '间隔'),
                  ),
                ),
                _menu<String>(
                  fieldKey: 'interval-unit-$_intervalUnit',
                  label: '单位',
                  value: _intervalUnit,
                  canEdit: canEdit,
                  items: const [
                    DropdownMenuItem(value: 'minutes', child: Text('分钟')),
                    DropdownMenuItem(value: 'hours', child: Text('小时')),
                    DropdownMenuItem(value: 'days', child: Text('天')),
                  ],
                  onChanged: (unit) => _intervalUnit = unit,
                ),
              ] else if (_mode != BackupScheduleMode.off)
                SizedBox(
                  width: 156,
                  child: Tooltip(
                    message: '选择时间',
                    child: OutlinedButton.icon(
                      onPressed: canEdit ? _pickTime : null,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const Icon(CupertinoIcons.clock, size: 16),
                      label: Text(
                        _timeLabel,
                        semanticsLabel: '执行时间 $_timeLabel',
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: canEdit ? AppColors.text : AppColors.faint,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(guidance, style: Theme.of(context).textTheme.bodySmall),
          if (_error != null) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              title: '计划未保存',
              message: _error!,
              color: AppColors.danger,
              icon: CupertinoIcons.exclamationmark_circle,
            ),
          ],
          if (current.isEnabled ||
              current.lastRunAt != null ||
              thisRunning) ...[
            const SizedBox(height: 18),
            const Divider(),
            const SizedBox(height: 14),
            Wrap(
              spacing: 28,
              runSpacing: 12,
              children: [
                _detail('当前计划', current.description),
                if (thisRunning || next != null)
                  _detail(
                    '下次执行',
                    thisRunning ? '正在运行…' : formatScheduleDateTime(next),
                    color: thisRunning
                        ? AppColors.blue
                        : overdue
                        ? (isUnlocked ? AppColors.blue : AppColors.amber)
                        : null,
                  ),
                if (current.lastRunAt != null)
                  _detail('上次执行', formatScheduleDateTime(current.lastRunAt)),
              ],
            ),
          ],
          if (current.lastError != null) ...[
            const SizedBox(height: 14),
            NoticeBanner(
              title: '上次执行失败',
              message: current.lastError!,
              color: AppColors.danger,
              icon: CupertinoIcons.exclamationmark_circle,
            ),
          ],
          if (current.isEnabled || _mode != BackupScheduleMode.off) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  isUnlocked ? CupertinoIcons.info : CupertinoIcons.lock,
                  size: 14,
                  color: isUnlocked ? AppColors.faint : AppColors.amber,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    !isUnlocked
                        ? '请先解锁此工作区。错过的备份会在解锁后自动执行一次。'
                        : overdue && !thisRunning
                        ? '计划时间已到，正在排队等待执行。'
                        : '切换工作区后计划仍会运行。锁定或退出应用会清除内存中的主密码并暂停计划。',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _detail(String label, String value, {Color? color}) {
    final type = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: type.bodySmall),
        const SizedBox(height: 3),
        Text(value, style: type.bodyLarge?.copyWith(color: color)),
      ],
    );
  }

  Widget _menu<T>({
    required String fieldKey,
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required bool canEdit,
    required ValueChanged<T> onChanged,
  }) {
    return SizedBox(
      width: 156,
      child: DropdownButtonFormField<T>(
        key: ValueKey(fieldKey),
        initialValue: value,
        icon: const Icon(CupertinoIcons.chevron_up_chevron_down, size: 14),
        style: Theme.of(context).textTheme.bodyLarge,
        borderRadius: BorderRadius.circular(10),
        menuMaxHeight: 320,
        decoration: InputDecoration(labelText: label),
        items: items,
        onChanged: !canEdit
            ? null
            : (next) {
                if (next == null) return;
                setState(() {
                  onChanged(next);
                  _error = null;
                });
              },
      ),
    );
  }
}

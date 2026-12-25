import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../backup_continuation.dart';
import '../../core/core_exit_code.dart';
import '../../core/core_models.dart';
import '../../core/core_result.dart';
import '../../core/lock_inspector.dart';
import '../../core/progress.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/folder_row.dart';
import '../widgets/log_panel.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({required this.controller, super.key});

  final AppController controller;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final TextEditingController _message = TextEditingController();
  bool _running = false;
  bool _dryRun = false;
  BackupSummary? _summary;
  String? _error;
  CoreExitCode? _exitCode;
  CoreProgress? _progress;
  List<String> _logs = [];
  TargetLockInfo? _lockInfo;
  bool _checkingLock = false;
  String? _lockDetail;
  bool _continuous = false;
  bool _stopContinuous = false;
  bool _continuousStopped = false;
  bool _continuousNoProgress = false;
  bool _continuousLimitReached = false;
  int _continuousCommits = 0;
  int _iteration = 0;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _start({required bool dryRun, bool breakLock = false}) {
    return _runBackup(dryRun: dryRun, breakLock: breakLock);
  }

  Future<void> _startContinuous() {
    return _runBackup(dryRun: false, continuous: true);
  }

  void _requestStopContinuous() {
    if (!_continuous || _stopContinuous) return;
    setState(() => _stopContinuous = true);
  }

  Future<void> _runBackup({
    required bool dryRun,
    bool breakLock = false,
    bool continuous = false,
  }) async {
    if (_running) return;
    final session = widget.controller.session;
    final profile = widget.controller.profile;
    if (session == null || profile == null) return;
    if (!profile.sourceExists) {
      setState(() {
        _dryRun = dryRun;
        _summary = null;
        _error = '源目录不存在：${profile.sourceRoot}';
        _exitCode = null;
      });
      return;
    }
    setState(() {
      _running = true;
      _dryRun = dryRun;
      _summary = null;
      _error = null;
      _exitCode = null;
      _progress = null;
      _logs = [];
      _lockInfo = null;
      _lockDetail = null;
      _continuous = continuous;
      _stopContinuous = false;
      _continuousStopped = false;
      _continuousNoProgress = false;
      _continuousLimitReached = false;
      _continuousCommits = 0;
      _iteration = 0;
    });

    int? previousSeq;
    var iteration = 0;
    while (true) {
      iteration++;
      if (!mounted) return;
      setState(() {
        _iteration = iteration;
        _progress = null;
        _summary = null;
        if (iteration > 1) {
          _logs = [..._logs, '── 第 $iteration 次提交 ──'];
          if (_logs.length > 500) {
            _logs = _logs.sublist(_logs.length - 500);
          }
        }
      });

      void onStderr(String line) {
        if (!mounted) return;
        setState(() {
          _logs = [..._logs, line];
          if (_logs.length > 500) {
            _logs = _logs.sublist(_logs.length - 500);
          }
          final parsed = parseCoreProgress(line);
          if (parsed != null) _progress = parsed;
        });
      }

      CoreResult result;
      try {
        result = await session.backup(
          dryRun: dryRun,
          breakLock: breakLock,
          message: _message.text,
          onStderr: onStderr,
        );
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _running = false;
          _continuous = false;
          _error = _continuousCommits > 0
              ? '持续备份完成 $_continuousCommits 次提交后异常：$error'
              : '备份命令异常：$error';
          _exitCode = null;
        });
        return;
      }
      if (!mounted) return;

      await widget.controller.refreshTargetLock();
      if (!mounted) return;

      if (!result.isSuccess) {
        setState(() {
          _running = false;
          _continuous = false;
          _error = _continuousCommits > 0
              ? '持续备份完成 $_continuousCommits 次提交后失败：${_messageFor(result)}'
              : _messageFor(result);
          _exitCode = result.exit;
        });
        if (result.exit == CoreExitCode.locked ||
            result.exit == CoreExitCode.interrupted ||
            result.cancelled) {
          await _checkLocks();
        }
        return;
      }

      final summary = result.jsonMap == null
          ? null
          : BackupSummary.fromJson(result.jsonMap!);
      if (summary == null) {
        setState(() {
          _running = false;
          _continuous = false;
          _error = '备份返回成功，但 JSON 结构无法解析（协议漂移）。';
          _exitCode = null;
        });
        return;
      }

      widget.controller.markDataChanged();
      final progressed = backupHasProgress(summary, previousSeq: previousSeq);
      previousSeq = summary.seq;
      if (continuous) {
        setState(() => _continuousCommits++);
      }

      final hitIterationLimit =
          continuous && iteration >= maxContinuousBackupCommits;
      final shouldStop =
          !continuous ||
          !summary.truncated ||
          _stopContinuous ||
          !progressed ||
          hitIterationLimit;

      if (shouldStop) {
        setState(() {
          _running = false;
          _continuous = false;
          _summary = summary;
          _progress = null;
          _continuousStopped =
              continuous && summary.truncated && _stopContinuous;
          _continuousNoProgress =
              continuous && summary.truncated && !progressed;
          _continuousLimitReached =
              continuous && summary.truncated && hitIterationLimit;
        });
        return;
      }
    }
  }

  String _messageFor(CoreResult result) {
    final exit = result.exit;
    final summary = result.errorSummary;
    final extra = summary == exit.label ? '' : '\n$summary';
    return '${exit.guidance}（退出码 ${result.exitCode}）$extra';
  }

  Future<void> _checkLocks() async {
    final session = widget.controller.session;
    final profile = widget.controller.profile;
    if (session == null || profile == null) return;
    setState(() {
      _checkingLock = true;
      _lockDetail = null;
    });
    try {
      final targetLock = await TargetLockInfo.inspect(profile.targetDir);
      final probe = await session.probeControlLock();
      if (!mounted) return;
      setState(() {
        _lockInfo = targetLock;
        _lockDetail = probe.exitCode == 20
            ? '控制锁被其他进程占用：${profile.vaultDir}/lock'
            : '控制锁可获取；备份目录写锁${targetLock.locked ? '存在' : '不存在'}。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _lockDetail = '$error');
    } finally {
      if (mounted) setState(() => _checkingLock = false);
    }
  }

  Future<void> _retryWithBreakLock() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('使用 --break-lock 重试？'),
        content: const Text(
          '请先确认没有其他 eimmortal 或备份进程在写入此备份目录。'
          '该选项会删除备份目录中的 .eimmortal.lock 并继续备份。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认并重试'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _start(dryRun: false, breakLock: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final profile = controller.profile;
    final busy = _running || controller.queue.isBusy;
    final sourceMissing = profile != null && !profile.sourceExists;
    final canStart = !busy && !sourceMissing && profile != null;
    final text = Theme.of(context).textTheme;
    final limit = profile?.sessionMaxMib;
    final limitLabel = limit == null
        ? '—'
        : limit % 1024 == 0
        ? '${limit ~/ 1024} GiB'
        : '$limit MiB';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 44),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(
                title: '备份',
                subtitle: '本次改动将加密保存到备份目录。使用网盘时，云端同步由网盘客户端完成。',
              ),
              const SizedBox(height: 18),
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FolderRow(
                      icon: CupertinoIcons.folder_fill,
                      label: '源目录',
                      fixed: true,
                      path: profile?.sourceRoot,
                      missing: sourceMissing,
                      onOpen: controller.platform.revealPath,
                    ),
                    const Divider(height: 28),
                    FolderRow(
                      icon: CupertinoIcons.archivebox_fill,
                      label: '备份目录',
                      path: profile?.targetDir,
                      onOpen: controller.platform.revealPath,
                    ),
                    if (sourceMissing) ...[
                      const SizedBox(height: 16),
                      NoticeBanner(
                        message: '无法访问源目录。请确认磁盘或网络位置已挂载，或重新创建工作区。',
                        color: AppColors.danger,
                        icon: CupertinoIcons.folder_badge_minus,
                      ),
                    ],
                    const SizedBox(height: 22),
                    TextField(
                      controller: _message,
                      enabled: !busy,
                      maxLength: 200,
                      style: text.bodyLarge,
                      decoration: const InputDecoration(
                        labelText: '提交信息（可选）',
                        hintText: '简要描述本次改动',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('单次备份上限  $limitLabel', style: text.bodySmall),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.end,
                          children: [
                            Tooltip(
                              message: '查看本次改动，不写入目标目录',
                              child: OutlinedButton(
                                onPressed: canStart
                                    ? () => _start(dryRun: true)
                                    : null,
                                child: Text(
                                  _running && _dryRun ? '预演中…' : '预演',
                                ),
                              ),
                            ),
                            FilledButton(
                              onPressed: canStart
                                  ? () => _start(dryRun: false)
                                  : null,
                              child: Text(
                                _running && !_dryRun ? '备份中…' : '开始备份',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_running) ...[
                const SizedBox(height: 18),
                _ProgressCard(
                  progress: _progress,
                  dryRun: _dryRun,
                  continuous: _continuous,
                  iteration: _iteration,
                  stopRequested: _stopContinuous,
                  onStop: _requestStopContinuous,
                ),
              ],
              if (_summary != null) ...[
                const SizedBox(height: 18),
                BackupResultCard(
                  summary: _summary!,
                  dryRun: _dryRun,
                  onContinue: canStart ? () => _start(dryRun: false) : null,
                  onContinuous: canStart ? _startContinuous : null,
                  continuousCommits: _continuousCommits,
                  continuousStopped: _continuousStopped,
                  continuousNoProgress: _continuousNoProgress,
                  continuousLimitReached: _continuousLimitReached,
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 18),
                SectionCard(
                  title: _dryRun ? '预演失败' : '备份失败',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      NoticeBanner(
                        title: _exitCode?.label,
                        message: _error!,
                        color: AppColors.danger,
                        icon: CupertinoIcons.exclamationmark_circle,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          OutlinedButton.icon(
                            onPressed: busy || _checkingLock
                                ? null
                                : _checkLocks,
                            icon: const Icon(CupertinoIcons.lock, size: 14.5),
                            label: Text(_checkingLock ? '检查中…' : '检查锁'),
                          ),
                          if (_lockInfo?.locked == true)
                            FilledButton.icon(
                              onPressed: busy ? null : _retryWithBreakLock,
                              icon: const Icon(
                                CupertinoIcons.lock_open,
                                size: 14.5,
                              ),
                              label: const Text('使用 --break-lock 重试'),
                            ),
                        ],
                      ),
                      if (_lockDetail != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _lockDetail!,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.55,
                            color: AppColors.faint,
                          ),
                        ),
                      ],
                      if (_lockInfo?.locked == true) ...[
                        const SizedBox(height: 12),
                        _LockCard(info: _lockInfo!),
                      ],
                    ],
                  ),
                ),
              ],
              if (_logs.isNotEmpty) ...[
                const SizedBox(height: 18),
                LogDisclosure(lines: _logs, initiallyExpanded: _error != null),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.progress,
    required this.dryRun,
    required this.continuous,
    required this.iteration,
    required this.stopRequested,
    required this.onStop,
  });

  final CoreProgress? progress;
  final bool dryRun;
  final bool continuous;
  final int iteration;
  final bool stopRequested;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final percent = progress?.percent;
    return SectionCard(
      title: dryRun
          ? '正在预演'
          : continuous
          ? '持续备份中'
          : '正在备份',
      subtitle: continuous ? '第 $iteration 次提交 · 达到上限后自动继续' : null,
      trailing: Text(
        percent == null ? '准备中' : '$percent%',
        style: TextStyle(
          fontFamily: 'Menlo',
          fontSize: 12,
          color: AppColors.accent,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              minHeight: 5,
              value: percent == null ? null : percent / 100,
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 12),
            Text(
              '${progress!.doneFiles}/${progress!.totalFiles} 文件 · '
              '${progress!.doneText}/${progress!.totalText}'
              '${progress!.speedMibPerSecond == null ? '' : ' · ${progress!.speedMibPerSecond!.toStringAsFixed(1)} MiB/s'}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
          if (progress?.current != null) ...[
            const SizedBox(height: 4),
            Text(
              progress!.current!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Menlo',
                fontSize: 11.5,
                color: AppColors.faint,
              ),
            ),
          ],
          if (continuous) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: stopRequested ? null : onStop,
                icon: const Icon(CupertinoIcons.stop_circle, size: 14.5),
                label: Text(stopRequested ? '本次完成后停止…' : '停止持续备份'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class BackupResultCard extends StatelessWidget {
  const BackupResultCard({
    required this.summary,
    required this.dryRun,
    required this.onContinue,
    required this.onContinuous,
    required this.continuousCommits,
    required this.continuousStopped,
    required this.continuousNoProgress,
    required this.continuousLimitReached,
    super.key,
  });

  final BackupSummary summary;
  final bool dryRun;
  final VoidCallback? onContinue;
  final VoidCallback? onContinuous;
  final int continuousCommits;
  final bool continuousStopped;
  final bool continuousNoProgress;
  final bool continuousLimitReached;

  bool get _isContinuous => continuousCommits > 0;

  String get _title {
    if (dryRun) return '预演结果';
    if (_isContinuous) {
      if (continuousNoProgress || continuousLimitReached) {
        return '持续备份已停止';
      }
      if (continuousStopped || summary.truncated) {
        return '持续备份已暂停';
      }
      return '持续备份完成';
    }
    if (summary.truncated) return '备份尚未完成';
    if (!summary.changed) return '没有变化';
    return '备份完成';
  }

  String get _subtitle {
    if (dryRun) return '预演未写入目标目录。';
    if (_isContinuous) {
      if (summary.truncated) {
        return '共完成 $continuousCommits 次提交；仍有剩余数据';
      }
      return '共完成 $continuousCommits 次提交；剩余数据已全部处理';
    }
    if (summary.truncated && !summary.changed) return '本次未提交改动。';
    if (!summary.changed) return '源目录自上次提交以来没有变化';
    return '已保存到本地。云端进度请查看网盘客户端。';
  }

  String get _truncatedMessage {
    if (dryRun) return '数据量超过单次上限，需要分次备份。选择“继续备份”将写入目标目录。';
    if (continuousLimitReached) {
      return '已达到 $maxContinuousBackupCommits 次提交上限，持续备份已自动停止。';
    }
    if (continuousNoProgress || !summary.changed) {
      return '没有产生新的提交。单个文件可能超过单次备份上限，请在设置中提高上限后重试。';
    }
    return '本次只提交了部分改动。可再备份一次，或持续备份直至处理完毕。';
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: _title,
      subtitle: _subtitle,
      trailing: !dryRun && summary.changed
          ? StatusPill(
              icon: CupertinoIcons.checkmark_circle_fill,
              label: '提交 #${summary.seq}',
              color: AppColors.success,
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 10,
            children: [
              KeyValueChip(label: '新增', value: '${summary.added}'),
              KeyValueChip(label: '修改', value: '${summary.modified}'),
              KeyValueChip(label: '删除', value: '${summary.deleted}'),
              KeyValueChip(label: '目录', value: '${summary.dirs}'),
              KeyValueChip(label: '明文', value: formatBytes(summary.plainBytes)),
              KeyValueChip(label: '数据包', value: formatBytes(summary.packBytes)),
              KeyValueChip(
                label: '提交日志',
                value: formatBytes(summary.journalBytes),
              ),
            ],
          ),
          if (_isContinuous) ...[
            const SizedBox(height: 12),
            Text(
              '以上为本地备份结果，云端同步进度请查看网盘客户端。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (summary.skipped > 0) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              message: '有 ${summary.skipped} 个文件在读取期间被修改而跳过，下次备份会重试。',
              color: AppColors.amber,
            ),
          ],
          if (summary.truncated) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              title: '已达到单次备份上限',
              message: _truncatedMessage,
              color: AppColors.amber,
              icon: CupertinoIcons.exclamationmark_triangle_fill,
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: onContinue,
                  child: const Text('继续备份'),
                ),
                if (!dryRun)
                  FilledButton(
                    onPressed: onContinuous,
                    child: const Text('持续备份到所有数据备份完毕'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LockCard extends StatelessWidget {
  const _LockCard({required this.info});

  final TargetLockInfo info;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppColors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            info.path,
            style: TextStyle(
              fontFamily: 'Menlo',
              fontSize: 11.5,
              color: AppColors.faint,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'host ${info.hostId ?? '?'} · pid ${info.pid ?? '?'} · '
            'started ${info.startedAt == null ? '?' : formatDateTime(info.startedAt!)}',
            style: TextStyle(fontSize: 11, color: AppColors.muted),
          ),
          if (info.toolVersion != null)
            Text(
              'tool ${info.toolVersion}',
              style: TextStyle(fontSize: 11.5, color: AppColors.faint),
            ),
          if (info.legacyExists)
            Text(
              '检测到旧版 .apex.lock，也视为写入中。',
              style: TextStyle(fontSize: 11.5, color: AppColors.amber),
            ),
        ],
      ),
    );
  }
}

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../../core/core_exit_code.dart';
import '../../core/core_models.dart';
import '../../core/core_result.dart';
import '../../core/profile.dart';
import '../../core/progress.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/log_panel.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';

enum _MissingPacks { stop, wait, skip }

class RestorePage extends StatefulWidget {
  const RestorePage({required this.controller, super.key});

  final AppController controller;

  @override
  State<RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends State<RestorePage> {
  final TextEditingController _destination = TextEditingController();
  final TextEditingController _waitSeconds = TextEditingController(text: '120');
  List<CommitEntry> _commits = [];
  bool _loadingHistory = true;
  String? _historyError;
  int? _selectedSeq;
  String _overwrite = 'never';
  _MissingPacks _missing = _MissingPacks.stop;
  bool get _skipMissing => _missing == _MissingPacks.skip;
  bool get _waitForPacks => _missing == _MissingPacks.wait;
  bool _running = false;
  bool _dryRun = false;
  String? _error;
  CoreExitCode? _exitCode;
  List<String> _logs = [];
  CoreProgress? _progress;
  List<DoctorCheck> _doctorChecks = [];
  List<PackRef> _packs = [];
  RestoreSummary? _summary;
  int _revision = -1;
  int _refreshRevision = -1;

  @override
  void initState() {
    super.initState();
    _revision = widget.controller.dataRevision;
    _refreshRevision = widget.controller.refreshRevision;
    widget.controller.addListener(_onControllerChanged);
    _loadHistory();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _destination.dispose();
    _waitSeconds.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final dataChanged = widget.controller.dataRevision != _revision;
    final refresh = widget.controller.refreshRevision != _refreshRevision;
    if (!dataChanged && !refresh) return;
    _revision = widget.controller.dataRevision;
    _refreshRevision = widget.controller.refreshRevision;
    if (mounted) _loadHistory(keepSelection: true);
  }

  Future<void> _loadHistory({bool keepSelection = false}) async {
    final session = widget.controller.session;
    if (session == null) return;
    final previous = keepSelection ? _selectedSeq : null;
    setState(() {
      _loadingHistory = true;
      _historyError = null;
    });
    final result = await session.history();
    if (!mounted) return;
    if (!result.isSuccess || result.jsonList == null) {
      setState(() {
        _loadingHistory = false;
        _historyError =
            '${result.exit.label}（exit ${result.exitCode}）\n${result.errorSummary}';
      });
      return;
    }
    final commits =
        result.jsonList!
            .map((item) => CommitEntry.fromJson(asJsonMap(item)))
            .toList()
          ..sort((a, b) => b.seq.compareTo(a.seq));
    setState(() {
      _commits = commits;
      _loadingHistory = false;
      _historyError = null;
      _selectedSeq =
          previous != null && commits.any((commit) => commit.seq == previous)
          ? previous
          : commits.isEmpty
          ? null
          : commits.first.seq;
    });
  }

  Future<void> _pickDestination() async {
    final path = await getDirectoryPath(confirmButtonText: '选择恢复目标');
    if (path == null || !mounted) return;
    setState(() => _destination.text = path);
  }

  String? _destinationError(Profile? profile) {
    final value = _destination.text.trim();
    if (value.isEmpty) return '请选择或输入恢复目标目录。';
    if (!p.isAbsolute(value)) return '恢复目标必须是绝对路径。';
    if (profile != null) {
      final dest = p.canonicalize(value);
      final target = p.canonicalize(profile.targetDir);
      final source = p.canonicalize(profile.sourceRoot);
      if (p.equals(dest, target) ||
          p.isWithin(target, dest) ||
          p.isWithin(dest, target)) {
        return '恢复目标不能与备份目录相同或互相包含。';
      }
      if (p.equals(dest, source) ||
          p.isWithin(source, dest) ||
          p.isWithin(dest, source)) {
        return '恢复目标不能与源目录相同或互相包含。';
      }
    }
    final existing = FileSystemEntity.typeSync(value);
    if (existing == FileSystemEntityType.file) {
      return '恢复目标是一个文件，不是目录。';
    }
    if (existing == FileSystemEntityType.notFound) {
      final parent = Directory(p.dirname(value));
      if (!parent.existsSync()) return '恢复目标的父目录不存在。';
    }
    return null;
  }

  Future<void> _execute({required bool dryRun}) async {
    if (_running) return;
    final session = widget.controller.session;
    final profile = widget.controller.profile;
    final seq = _selectedSeq;
    if (session == null || profile == null || seq == null) return;
    final destError = _destinationError(profile);
    if (destError != null) {
      setState(() {
        _error = destError;
        _exitCode = null;
      });
      return;
    }
    int? waitSeconds;
    if (_waitForPacks) {
      waitSeconds = int.tryParse(_waitSeconds.text.trim());
      if (waitSeconds == null || waitSeconds < 1 || waitSeconds > 3600) {
        setState(() => _error = '等待时间必须是 1 到 3600 秒。');
        return;
      }
    }
    if (_overwrite == 'always' && !dryRun) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('确认覆盖已有文件？'),
          content: Text(
            '将覆盖以下目录中的同名文件，不保留冲突副本。请确认恢复位置。\n\n'
            '${_destination.text.trim()}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
              child: const Text('仍然恢复'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() {
      _running = true;
      _dryRun = dryRun;
      _error = null;
      _exitCode = null;
      _logs = [];
      _progress = null;
      _doctorChecks = [];
      _packs = [];
      _summary = null;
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

    try {
      final doctor = await session.doctor(chain: true, onStderr: onStderr);
      if (!mounted) return;
      final checks =
          doctor.jsonList
              ?.map((item) => DoctorCheck.fromJson(asJsonMap(item)))
              .toList() ??
          const <DoctorCheck>[];
      final doctorFailed =
          !doctor.isSuccess || checks.any((check) => check.status.isBlocking);
      setState(() => _doctorChecks = checks);
      if (doctorFailed) {
        setState(() {
          _running = false;
          _exitCode = doctor.exit;
          _error =
              '备份链校验未通过，恢复已停止。请先在“校验”页处理失败项。\n'
              '${doctor.errorSummary}';
        });
        return;
      }

      final packsResult = await session.restore(
        destination: _destination.text.trim(),
        seq: seq,
        listPacks: true,
        onStderr: onStderr,
      );
      if (!mounted) return;
      final packs =
          packsResult.jsonList
              ?.map((item) => PackRef.fromJson(asJsonMap(item)))
              .toList() ??
          const <PackRef>[];
      setState(() => _packs = packs);
      if (!packsResult.isSuccess) {
        setState(() {
          _running = false;
          _exitCode = packsResult.exit;
          _error = '无法读取所需的数据包：${packsResult.errorSummary}';
        });
        return;
      }
      final missing = packs.where((pack) => !pack.present).toList();
      if (missing.isNotEmpty && !_skipMissing && !_waitForPacks) {
        setState(() {
          _running = false;
          _error = '缺少 ${missing.length} 个数据包。请先完成网盘同步，也可在“缺失数据包”中选择等待或跳过。';
        });
        return;
      }

      final result = await session.restore(
        destination: _destination.text.trim(),
        seq: seq,
        overwrite: _overwrite,
        dryRun: dryRun,
        skipMissingPacks: _skipMissing,
        waitForPacks: waitSeconds == null
            ? null
            : Duration(seconds: waitSeconds),
        onStderr: onStderr,
      );
      if (!mounted) return;
      final summary = result.jsonMap == null
          ? null
          : RestoreSummary.fromJson(result.jsonMap!);
      if (result.isSuccess && summary == null) {
        setState(() {
          _running = false;
          _progress = null;
          _error = '恢复返回成功，但 JSON 结构无法解析（协议漂移）。';
        });
        return;
      }
      if (summary != null) {
        setState(() {
          _running = false;
          _summary = summary;
          _progress = null;
          if (!result.isSuccess) {
            _exitCode = result.exit;
            _error = _messageFor(result);
          }
        });
        return;
      }
      setState(() {
        _running = false;
        _progress = null;
        _exitCode = result.exit;
        _error = _messageFor(result);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _progress = null;
        _error = '$error';
      });
    }
  }

  String _messageFor(CoreResult result) {
    final summary = result.errorSummary;
    final extra = summary == result.exit.label ? '' : '\n$summary';
    return '${result.exit.label}（exit ${result.exitCode}）· '
        '${result.exit.guidance}$extra';
  }

  @override
  Widget build(BuildContext context) {
    final busy = _running || widget.controller.queue.isBusy;
    final canRestore = !busy && _commits.isNotEmpty && _selectedSeq != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 44),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(
                title: '恢复',
                subtitle: '恢复前会自动校验备份链和所需数据包。使用网盘时，请先确认云端数据未回滚。',
              ),
              const SizedBox(height: 18),
              if (_historyError != null) ...[
                NoticeBanner(
                  title: '读取历史失败',
                  message: _historyError!,
                  color: AppColors.danger,
                  action: TextButton(
                    onPressed: busy ? null : _loadHistory,
                    child: const Text('重试'),
                  ),
                ),
                const SizedBox(height: 18),
              ],
              _buildLocation(context, busy),
              const SizedBox(height: 18),
              _buildOptions(context, busy, canRestore),
              if (_running) ...[
                const SizedBox(height: 18),
                _buildProgress(context),
              ],
              if (_error != null) ...[
                const SizedBox(height: 18),
                NoticeBanner(
                  title: _exitCode?.label ?? '恢复未完成',
                  message: _error!,
                  color: AppColors.danger,
                  icon: CupertinoIcons.exclamationmark_circle,
                ),
              ],
              if (_summary != null) ...[
                const SizedBox(height: 18),
                _RestoreResultCard(summary: _summary!),
              ],
              if (_doctorChecks.isNotEmpty) ...[
                const SizedBox(height: 18),
                _DoctorCard(checks: _doctorChecks),
              ],
              if (_packs.isNotEmpty) ...[
                const SizedBox(height: 18),
                _PacksCard(packs: _packs),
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

  Widget _buildLocation(BuildContext context, bool busy) {
    final profile = widget.controller.profile;
    final type = Theme.of(context).textTheme;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('快照', style: type.labelLarge),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            initialValue: _selectedSeq,
            isExpanded: true,
            menuMaxHeight: 320,
            borderRadius: BorderRadius.circular(10),
            icon: const Icon(CupertinoIcons.chevron_up_chevron_down, size: 15),
            style: type.bodyLarge,
            items: [
              for (final commit in _commits)
                DropdownMenuItem(
                  value: commit.seq,
                  child: Text(
                    '#${commit.seq}  ·  ${formatDateTime(commit.timestamp)}'
                    '${commit.message.isEmpty ? '' : '  ·  ${commit.message}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: busy || _commits.isEmpty
                ? null
                : (value) => setState(() => _selectedSeq = value),
            decoration: InputDecoration(
              hintText: _loadingHistory
                  ? '正在读取历史…'
                  : _commits.isEmpty
                  ? '还没有可恢复的提交'
                  : '选择快照',
              prefixIcon: const Icon(CupertinoIcons.clock, size: 16),
              prefixIconConstraints: const BoxConstraints(minWidth: 36),
            ),
          ),
          const SizedBox(height: 18),
          Text('恢复到', style: type.labelLarge),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _destination,
                  enabled: !busy,
                  style: type.bodyLarge,
                  decoration: const InputDecoration(
                    hintText: '输入目标目录的绝对路径，也可以使用新目录',
                    prefixIcon: Icon(CupertinoIcons.folder, size: 16),
                    prefixIconConstraints: BoxConstraints(minWidth: 36),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: busy ? null : _pickDestination,
                child: const Text('选择…'),
              ),
            ],
          ),
          if (profile != null) ...[
            const SizedBox(height: 8),
            Text(
              '请选择与源目录和备份目录（${profile.targetDir}）互不包含的位置。',
              style: type.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOptions(BuildContext context, bool busy, bool canRestore) {
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _OptionRow(
            title: '已有文件',
            description: switch (_overwrite) {
              'always' => '覆盖所有同名文件，不保留冲突副本。',
              'if-changed' => '内容相同的文件会保留。',
              _ => '保留目标目录中的同名文件。',
            },
            control: DropdownButtonFormField<String>(
              initialValue: _overwrite,
              isExpanded: true,
              icon: const Icon(
                CupertinoIcons.chevron_up_chevron_down,
                size: 15,
              ),
              borderRadius: BorderRadius.circular(10),
              style: Theme.of(context).textTheme.bodyLarge,
              items: const [
                DropdownMenuItem(value: 'never', child: Text('跳过（默认）')),
                DropdownMenuItem(value: 'if-changed', child: Text('内容不同才覆盖')),
                DropdownMenuItem(value: 'always', child: Text('全部覆盖（危险）')),
              ],
              onChanged: busy
                  ? null
                  : (value) => setState(() => _overwrite = value ?? 'never'),
            ),
          ),
          const Divider(height: 28),
          _OptionRow(
            title: '缺失数据包',
            description: switch (_missing) {
              _MissingPacks.stop => '数据包未同步完整时停止恢复。',
              _MissingPacks.wait => '等待网盘同步，超时后结束操作。',
              _MissingPacks.skip => '只恢复已同步的部分，可能缺少文件。',
            },
            control: DropdownButtonFormField<_MissingPacks>(
              initialValue: _missing,
              isExpanded: true,
              icon: const Icon(
                CupertinoIcons.chevron_up_chevron_down,
                size: 15,
              ),
              borderRadius: BorderRadius.circular(10),
              style: Theme.of(context).textTheme.bodyLarge,
              items: const [
                DropdownMenuItem(
                  value: _MissingPacks.stop,
                  child: Text('停止恢复（默认）'),
                ),
                DropdownMenuItem(
                  value: _MissingPacks.wait,
                  child: Text('等待同步'),
                ),
                DropdownMenuItem(
                  value: _MissingPacks.skip,
                  child: Text('跳过缺失的数据包'),
                ),
              ],
              onChanged: busy
                  ? null
                  : (value) =>
                        setState(() => _missing = value ?? _MissingPacks.stop),
            ),
          ),
          if (_waitForPacks) ...[
            const Divider(height: 28),
            _OptionRow(
              title: '最长等待时间',
              description: '可设置为 1 到 3600 秒。',
              control: TextField(
                controller: _waitSeconds,
                enabled: !busy,
                keyboardType: TextInputType.number,
                style: Theme.of(context).textTheme.bodyLarge,
                decoration: const InputDecoration(suffixText: '秒'),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '恢复不会清空目标目录。预演不会写入文件。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Wrap(
                spacing: 10,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: canRestore ? () => _execute(dryRun: true) : null,
                    child: Text(_running && _dryRun ? '预演中…' : '预演'),
                  ),
                  FilledButton(
                    onPressed: canRestore
                        ? () => _execute(dryRun: false)
                        : null,
                    child: Text(_running && !_dryRun ? '恢复中…' : '开始恢复'),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProgress(BuildContext context) {
    final progress = _progress;
    return SectionCard(
      title: _dryRun ? '正在预演恢复' : '正在恢复',
      trailing: Text(
        progress == null
            ? '正在预检…'
            : '${progress.doneFiles}/${progress.totalFiles} 个文件 · ${progress.percent}%',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            minHeight: 5,
            borderRadius: BorderRadius.circular(99),
            value: progress == null ? null : progress.percent / 100,
          ),
          if (progress?.current != null) ...[
            const SizedBox(height: 8),
            Text(
              progress!.current!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.title,
    required this.description,
    required this.control,
  });

  final String title;
  final String description;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: type.labelLarge),
              const SizedBox(height: 3),
              Text(description, style: type.bodySmall),
            ],
          ),
        ),
        const SizedBox(width: 18),
        SizedBox(
          width: 236,
          child: Semantics(label: title, child: control),
        ),
      ],
    );
  }
}

class _DoctorCard extends StatelessWidget {
  const _DoctorCard({required this.checks});

  final List<DoctorCheck> checks;

  @override
  Widget build(BuildContext context) {
    final fail = checks.where((check) => check.status.isBlocking).length;
    return SectionCard(
      title: '备份链校验',
      trailing: StatusPill(
        label: fail == 0 ? '通过' : '$fail 项失败',
        color: fail == 0 ? AppColors.success : AppColors.danger,
        dense: true,
      ),
      child: Column(
        children: [
          for (var index = 0; index < checks.length; index++) ...[
            if (index > 0) const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    checks[index].status == DoctorStatus.pass
                        ? CupertinoIcons.checkmark_circle
                        : checks[index].status == DoctorStatus.fail
                        ? CupertinoIcons.exclamationmark_circle
                        : CupertinoIcons.info,
                    size: 14,
                    color: checks[index].status == DoctorStatus.pass
                        ? AppColors.success
                        : checks[index].status == DoctorStatus.fail
                        ? AppColors.danger
                        : AppColors.amber,
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 110,
                    child: Text(
                      checks[index].name,
                      style: TextStyle(fontSize: 13, color: AppColors.text),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      checks[index].detail,
                      style: TextStyle(fontSize: 12, color: AppColors.faint),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PacksCard extends StatelessWidget {
  const _PacksCard({required this.packs});

  final List<PackRef> packs;

  @override
  Widget build(BuildContext context) {
    final missing = packs.where((pack) => !pack.present).toList();
    return SectionCard(
      title: '所需数据包',
      trailing: StatusPill(
        label: missing.isEmpty ? '齐全' : '缺失 ${missing.length}',
        color: missing.isEmpty ? AppColors.success : AppColors.danger,
        dense: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${packs.length} 个数据包 · '
            '${formatBytes(packs.fold(0, (sum, pack) => sum + pack.size))}',
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final pack in missing)
              Text(
                pack.path.isEmpty ? pack.name : pack.path,
                style: TextStyle(
                  fontFamily: 'Menlo',
                  fontSize: 12,
                  color: AppColors.danger,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _RestoreResultCard extends StatelessWidget {
  const _RestoreResultCard({required this.summary});

  final RestoreSummary summary;

  @override
  Widget build(BuildContext context) {
    final corrupt = summary.corrupt ?? const <String>[];
    final missingPacks = summary.missingPacks ?? const <String>[];
    final missingFiles = summary.missingFiles ?? const <String>[];
    final incomplete =
        summary.incomplete ||
        missingPacks.isNotEmpty ||
        missingFiles.isNotEmpty;
    return SectionCard(
      title: summary.dryRun ? '预演结果' : '恢复结果',
      subtitle: summary.dryRun ? '未写入目标目录' : null,
      accent: corrupt.isNotEmpty
          ? AppColors.danger
          : incomplete
          ? AppColors.amber
          : AppColors.success,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              KeyValueChip(label: '快照', value: '#${summary.seq}'),
              KeyValueChip(label: '文件', value: '${summary.files}'),
              KeyValueChip(label: '目录', value: '${summary.dirs}'),
              KeyValueChip(label: '链接', value: '${summary.links}'),
              KeyValueChip(label: '大小', value: formatBytes(summary.bytes)),
              if ((summary.skipped ?? []).isNotEmpty)
                KeyValueChip(label: '跳过', value: '${summary.skipped!.length}'),
            ],
          ),
          if (incomplete) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              title: '恢复不完整',
              message: '只能恢复部分内容。请核对缺失项，等待数据包同步后重试。',
              color: AppColors.amber,
              icon: CupertinoIcons.exclamationmark_triangle_fill,
            ),
          ],
          if (corrupt.isNotEmpty) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              title: '检测到损坏文件',
              message: corrupt.join('\n'),
              color: AppColors.danger,
              icon: CupertinoIcons.exclamationmark_circle,
            ),
          ],
          if (missingPacks.isNotEmpty) ...[
            const SizedBox(height: 10),
            SelectableText(
              '缺失数据包  ${missingPacks.join('、')}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
          if (missingFiles.isNotEmpty) ...[
            const SizedBox(height: 10),
            SelectableText(
              '缺失文件  ${missingFiles.join('、')}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ],
      ),
    );
  }
}

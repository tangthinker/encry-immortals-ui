import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../../core/core_exit_code.dart';
import '../../core/core_models.dart';
import '../../core/core_result.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/mac_controls.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';

class VerifyPage extends StatefulWidget {
  const VerifyPage({required this.controller, super.key});

  final AppController controller;

  @override
  State<VerifyPage> createState() => _VerifyPageState();
}

class _VerifyPageState extends State<VerifyPage> {
  final TextEditingController _sample = TextEditingController(text: '10');
  bool _deep = false;
  bool _invalidSample = false;
  bool _runningVerify = false;
  bool _runningDoctor = false;
  VerifySummary? _verify;
  List<DoctorCheck> _checks = [];
  String? _verifyError;
  String? _doctorError;
  CoreExitCode? _verifyExit;
  CoreExitCode? _doctorExit;

  @override
  void dispose() {
    _sample.dispose();
    super.dispose();
  }

  Future<void> _runVerify() async {
    final session = widget.controller.session;
    if (session == null || _runningVerify) return;
    final sample = int.tryParse(_sample.text.trim());
    if (sample == null || sample < 1 || sample > 10000) {
      setState(() => _invalidSample = true);
      return;
    }
    setState(() {
      _invalidSample = false;
      _runningVerify = true;
      _verifyError = null;
      _verifyExit = null;
      _verify = null;
    });
    try {
      final result = await session.verify(sample: sample, deep: _deep);
      if (!mounted) return;
      final summary = result.jsonMap == null
          ? null
          : VerifySummary.fromJson(result.jsonMap!);
      setState(() {
        _runningVerify = false;
        _verify = summary;
        if (!result.isSuccess) {
          _verifyExit = result.exit;
          _verifyError = _messageFor(result);
        } else if (summary == null) {
          _verifyError = '无法读取校验结果，请重试。';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _runningVerify = false;
        _verifyError = '$error';
      });
    }
  }

  Future<void> _runDoctor() async {
    final session = widget.controller.session;
    if (session == null || _runningDoctor) return;
    setState(() {
      _runningDoctor = true;
      _doctorError = null;
      _doctorExit = null;
      _checks = [];
    });
    try {
      final result = await session.doctor(chain: true);
      if (!mounted) return;
      final checks =
          result.jsonList
              ?.map((item) => DoctorCheck.fromJson(asJsonMap(item)))
              .toList() ??
          const <DoctorCheck>[];
      final failed = checks.any((check) => check.status.isBlocking);
      setState(() {
        _runningDoctor = false;
        _checks = checks;
        if (!result.isSuccess) {
          _doctorExit = result.exit;
          _doctorError = _messageFor(result);
        } else if (failed) {
          _doctorError = '部分检查未通过，请查看下方的失败项目。';
        } else if (checks.isEmpty) {
          _doctorError = '未返回自检结果，请重试。';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _runningDoctor = false;
        _doctorError = '$error';
      });
    }
  }

  String _messageFor(CoreResult result) {
    final summary = result.errorSummary;
    final extra = summary == result.exit.label ? '' : '\n$summary';
    return '${result.exit.guidance}（退出码 ${result.exitCode}）$extra';
  }

  Widget _sampleRow(BuildContext context, bool busy) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('抽样数量', style: text.bodyLarge),
              const SizedBox(height: 2),
              Semantics(
                liveRegion: _invalidSample,
                child: Text(
                  _invalidSample
                      ? '请输入 1 到 10000 之间的整数。'
                      : '抽取 1 到 10000 个数据包检查内容。',
                  style: _invalidSample
                      ? text.bodySmall?.copyWith(color: AppColors.danger)
                      : text.bodySmall,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        SizedBox(
          width: 102,
          child: Semantics(
            label: '抽样数量',
            child: TextField(
              controller: _sample,
              enabled: !busy,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.end,
              style: text.bodyLarge,
              onChanged: (_) {
                if (_invalidSample) {
                  setState(() => _invalidSample = false);
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy =
        _runningVerify || _runningDoctor || widget.controller.queue.isBusy;
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 44),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: '校验', subtitle: '检查本地备份数据与提交记录。'),
              const SizedBox(height: 18),
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _CheckHeader(
                      icon: CupertinoIcons.checkmark_shield,
                      title: '完整性校验',
                      detail: '检查数据包是否缺失、大小不符或内容损坏。',
                      action: Tooltip(
                        message: 'verify --sample N${_deep ? ' --deep' : ''}',
                        child: FilledButton(
                          onPressed: busy ? null : _runVerify,
                          child: _runningVerify
                              ? const _RunningLabel('校验中…')
                              : const Text('开始校验'),
                        ),
                      ),
                    ),
                    const Divider(height: 30),
                    _sampleRow(context, busy),
                    const Divider(height: 24),
                    MacSwitchRow(
                      value: _deep,
                      onChanged: busy
                          ? null
                          : (value) => setState(() => _deep = value),
                      title: Text('深度校验', style: text.bodyLarge),
                      subtitle: Text(
                        '解密并逐片检查全部文件，不写入磁盘，耗时较长。',
                        style: text.bodySmall,
                      ),
                    ),
                    if (_verifyError != null) ...[
                      const SizedBox(height: 16),
                      NoticeBanner(
                        title: _verifyExit?.label ?? '校验未通过',
                        message: _verifyError!,
                        color: AppColors.danger,
                        icon: CupertinoIcons.exclamationmark_circle,
                      ),
                    ],
                    if (_verify != null) ...[
                      const Divider(height: 28),
                      _VerifyResult(summary: _verify!, exitCode: _verifyExit),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _CheckHeader(
                      icon: CupertinoIcons.link,
                      title: '一致性自检',
                      detail: '检查哈希链、本地锚点、目录布局、暂存区和未引用的数据包。',
                      action: Tooltip(
                        message: 'doctor --chain',
                        child: OutlinedButton(
                          onPressed: busy ? null : _runDoctor,
                          child: _runningDoctor
                              ? const _RunningLabel('自检中…')
                              : const Text('运行自检'),
                        ),
                      ),
                    ),
                    if (_doctorError != null) ...[
                      const SizedBox(height: 16),
                      NoticeBanner(
                        title: _doctorExit?.label ?? '自检未通过',
                        message: _doctorError!,
                        color: AppColors.danger,
                        icon: CupertinoIcons.exclamationmark_circle,
                      ),
                    ],
                    if (_checks.isNotEmpty) ...[
                      const Divider(height: 28),
                      _DoctorResult(checks: _checks),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckHeader extends StatelessWidget {
  const _CheckHeader({
    required this.icon,
    required this.title,
    required this.detail,
    required this.action,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Icon(icon, size: 22, color: AppColors.accent),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: text.titleMedium),
              ),
              const SizedBox(height: 3),
              Text(detail, style: text.bodyMedium),
            ],
          ),
        ),
        const SizedBox(width: 16),
        action,
      ],
    );
  }
}

class _RunningLabel extends StatelessWidget {
  const _RunningLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const MacSpinner(size: 14),
        const SizedBox(width: 8),
        Text(label),
      ],
    );
  }
}

class _VerifyResult extends StatelessWidget {
  const _VerifyResult({required this.summary, required this.exitCode});

  final VerifySummary summary;
  final CoreExitCode? exitCode;

  @override
  Widget build(BuildContext context) {
    final clean = summary.isClean && exitCode == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatusPill(
          icon: clean
              ? CupertinoIcons.checkmark_circle_fill
              : CupertinoIcons.exclamationmark_circle_fill,
          label: clean ? '校验通过' : '发现问题，请保留结果并排查',
          color: clean ? AppColors.success : AppColors.danger,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            KeyValueChip(label: '本地数据包', value: '${summary.localPacks}'),
            KeyValueChip(label: '已引用', value: '${summary.referencedPacks}'),
            KeyValueChip(label: '抽样', value: '${summary.sampled}'),
            KeyValueChip(
              label: '未引用',
              value: '${summary.orphans}',
              color: summary.orphans > 0 ? AppColors.amber : null,
            ),
            KeyValueChip(label: '深度校验文件', value: '${summary.deepFiles}'),
            KeyValueChip(
              label: '深度校验数据量',
              value: formatBytes(summary.deepBytes),
            ),
          ],
        ),
        for (final (title, items) in [
          ('缺少数据包', summary.missing),
          ('大小不匹配', summary.sizeMismatch),
          ('抽样失败', summary.sampleFailures),
          ('深度校验失败', summary.deepFailures),
        ])
          if (items != null && items.isNotEmpty) ...[
            const SizedBox(height: 12),
            _IssueList(title: title, items: items, color: AppColors.danger),
          ],
        if (clean) ...[
          const SizedBox(height: 12),
          Text(
            '校验仅覆盖本地数据。排查云端回滚时，请查看一致性自检中的锚点结果。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

class _DoctorResult extends StatelessWidget {
  const _DoctorResult({required this.checks});

  final List<DoctorCheck> checks;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final passed = checks
        .where((check) => check.status == DoctorStatus.pass)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('共 ${checks.length} 项检查，$passed 项通过', style: text.labelLarge),
        const SizedBox(height: 6),
        for (final (index, check) in checks.indexed) ...[
          if (index > 0) const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CheckStatus(status: check.status),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    check.name,
                    style: text.bodyMedium?.copyWith(color: AppColors.text),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Text(check.detail, style: text.bodyMedium),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CheckStatus extends StatelessWidget {
  const _CheckStatus({required this.status});

  final DoctorStatus status;

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = switch (status) {
      DoctorStatus.pass => (
        CupertinoIcons.checkmark_circle_fill,
        AppColors.success,
        '通过',
      ),
      DoctorStatus.warn => (
        CupertinoIcons.exclamationmark_triangle_fill,
        AppColors.amber,
        '警告',
      ),
      DoctorStatus.fail => (
        CupertinoIcons.xmark_circle_fill,
        AppColors.danger,
        '失败',
      ),
      DoctorStatus.skip => (
        CupertinoIcons.minus_circle,
        AppColors.faint,
        '已跳过',
      ),
      DoctorStatus.unknown => (
        CupertinoIcons.question_circle,
        AppColors.faint,
        '未知',
      ),
    };
    return Tooltip(
      message: '$label（${status.label}）',
      child: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 15, color: color),
      ),
    );
  }
}

class _IssueList extends StatelessWidget {
  const _IssueList({
    required this.title,
    required this.items,
    required this.color,
  });

  final String title;
  final List<String> items;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title（${items.length}）',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        for (final item in items.take(20))
          Text(
            item,
            style: TextStyle(
              fontFamily: 'Menlo',
              fontSize: 12,
              height: 1.5,
              color: AppColors.faint,
            ),
          ),
        if (items.length > 20)
          Text(
            '… 还有 ${items.length - 20} 项',
            style: TextStyle(fontSize: 12, color: AppColors.faint),
          ),
      ],
    );
  }
}

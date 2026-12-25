import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../../core/core_models.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/chain_seal.dart';
import '../widgets/folder_row.dart';
import '../widgets/mac_controls.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/vault_folder.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    required this.controller,
    required this.onNavigate,
    super.key,
  });

  final AppController controller;
  final ValueChanged<int> onNavigate;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  VaultStatus? _status;
  List<CommitEntry> _commits = [];
  bool _loading = true;
  String? _error;
  int _revision = -1;
  int _refreshRevision = -1;

  @override
  void initState() {
    super.initState();
    _revision = widget.controller.dataRevision;
    _refreshRevision = widget.controller.refreshRevision;
    widget.controller.addListener(_onControllerChanged);
    _load();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    final dataChanged = widget.controller.dataRevision != _revision;
    final refresh = widget.controller.refreshRevision != _refreshRevision;
    if (!dataChanged && !refresh) return;
    _revision = widget.controller.dataRevision;
    _refreshRevision = widget.controller.refreshRevision;
    if (mounted) _load(quiet: true);
  }

  Future<void> _load({bool quiet = false}) async {
    final session = widget.controller.session;
    if (session == null) return;
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final statusResult = await session.status(chain: true);
      if (!mounted) return;
      if (!statusResult.isSuccess || statusResult.jsonMap == null) {
        setState(() {
          _loading = false;
          _error =
              '${statusResult.exit.label}（exit ${statusResult.exitCode}）\n'
              '${statusResult.exit.guidance}\n${statusResult.errorSummary}';
        });
        return;
      }
      final status = VaultStatus.fromJson(statusResult.jsonMap!);
      await widget.controller.refreshTargetLock();
      if (!mounted) return;
      final historyResult = await session.history();
      if (!mounted) return;
      final commits =
          historyResult.jsonList
              ?.map((item) => CommitEntry.fromJson(asJsonMap(item)))
              .toList() ??
          <CommitEntry>[];
      commits.sort((a, b) => b.seq.compareTo(a.seq));
      setState(() {
        _status = status;
        _commits = commits;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.controller.profile;
    final status = _status;
    final latest = _commits.isEmpty ? null : _commits.first;
    final targetMissing = profile != null && !profile.targetExists;
    final sourceMissing = profile != null && !profile.sourceExists;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 44),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: '概览',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton(
                      onPressed: () => widget.onNavigate(3),
                      child: const Text('恢复…'),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: () => widget.onNavigate(1),
                      icon: const Icon(CupertinoIcons.cloud_upload, size: 16),
                      label: const Text('备份…'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (targetMissing || sourceMissing) ...[
                NoticeBanner(
                  title: '目录不可访问',
                  message: [
                    if (sourceMissing) '源目录不存在：${profile.sourceRoot}',
                    if (targetMissing) '备份目录不存在：${profile.targetDir}',
                  ].join('\n'),
                  color: AppColors.danger,
                  icon: CupertinoIcons.folder_badge_minus,
                ),
                const SizedBox(height: 16),
              ],
              if (_error != null) ...[
                NoticeBanner(
                  title: '读取状态失败',
                  message: _error!,
                  color: AppColors.danger,
                  icon: CupertinoIcons.exclamationmark_circle,
                  action: TextButton(
                    onPressed: _loading ? null : () => _load(),
                    child: const Text('重试'),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (_loading && status == null)
                const _LoadingCard()
              else if (status != null) ...[
                _Summary(
                  status: status,
                  localVault: profile?.vaultDir,
                  unavailable: sourceMissing || targetMissing || _error != null,
                  onVerify: () => widget.onNavigate(4),
                ),
                const SizedBox(height: 18),
                _LastBackup(
                  commit: latest,
                  hasBackups: status.lastSeq > 0,
                  onHistory: () => widget.onNavigate(2),
                ),
                const SizedBox(height: 18),
                SectionCard(
                  child: Column(
                    children: [
                      FolderRow(
                        icon: CupertinoIcons.folder_fill,
                        label: '源目录',
                        fixed: true,
                        path: profile?.sourceRoot,
                        missing: sourceMissing,
                        onOpen: widget.controller.platform.revealPath,
                      ),
                      const Divider(height: 28),
                      FolderRow(
                        icon: CupertinoIcons.archivebox_fill,
                        label: '备份目录',
                        path: profile?.targetDir,
                        missing: targetMissing,
                        onOpen: widget.controller.platform.revealPath,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  const _LoadingCard();

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: Column(
            children: [
              const MacSpinner(size: 18),
              const SizedBox(height: 12),
              Text(
                '正在读取状态与历史…',
                style: TextStyle(fontSize: 12, color: AppColors.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.status,
    required this.localVault,
    required this.unavailable,
    required this.onVerify,
  });

  final VaultStatus status;
  final String? localVault;
  final bool unavailable;
  final VoidCallback onVerify;

  Future<void> _showDetails(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('备份库详情'),
      content: SizedBox(
        width: 510,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ChainSeal(
                anchor: status.anchorShort,
                verified: status.verified && !status.hasUnlockWarning,
              ),
              const SizedBox(height: 16),
              InfoRow(
                label: '备份库 ID',
                value: status.vaultId.isEmpty ? '—' : status.vaultId,
                mono: true,
                selectable: true,
              ),
              const Divider(),
              InfoRow(
                label: '本地配置目录',
                value: localVault ?? '—',
                mono: true,
                selectable: true,
              ),
              const Divider(),
              InfoRow(
                label: '数据包',
                value:
                    '本地 ${status.localPacks} · 引用 ${status.referencedPacks} · 未引用 ${status.orphanPacks} · 缺失 ${status.missingPacks}',
              ),
              const Divider(),
              InfoRow(label: '临时文件', value: '${status.tmpEntries}'),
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

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final healthy = status.isHealthy && !unavailable;
    final verified = status.verified && !status.hasUnlockWarning;
    final metrics = [
      ('最新提交', status.lastSeq == 0 ? '—' : '#${status.lastSeq}'),
      ('本地数据包', '${status.localPacks}'),
      ('源文件大小', formatBytes(status.logicalSourceBytes)),
      ('密文大小', formatBytes(status.packTotalBytes)),
    ];
    return SectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const VaultFolder(width: 86),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            unavailable
                                ? '备份状态待确认'
                                : healthy
                                ? '备份库正常'
                                : '备份库需要检查',
                            style: type.headlineSmall?.copyWith(fontSize: 20),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          healthy
                              ? CupertinoIcons.checkmark_circle_fill
                              : CupertinoIcons.exclamationmark_triangle_fill,
                          color: healthy ? AppColors.success : AppColors.amber,
                          size: 18,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      children: [
                        Text(
                          verified ? '备份链已验证' : '备份链未验证',
                          style: type.bodyMedium,
                        ),
                        MacAction(
                          onPressed: () => _showDetails(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 3,
                            ),
                            child: Text(
                              '查看详情',
                              style: type.bodyMedium?.copyWith(
                                color: AppColors.accent,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(CupertinoIcons.checkmark_shield, size: 15),
                onPressed: onVerify,
                label: const Text('运行校验'),
              ),
            ],
          ),
          const Divider(height: 36),
          Row(
            children: [
              for (final metric in metrics)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(metric.$1, style: type.bodyMedium),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          metric.$2,
                          style: type.headlineSmall?.copyWith(
                            fontSize: 21,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (status.warnings.isNotEmpty) ...[
            const SizedBox(height: 18),
            NoticeBanner(
              message: status.warnings.join('\n'),
              color: status.hasUnlockWarning
                  ? AppColors.danger
                  : AppColors.amber,
            ),
          ],
        ],
      ),
    );
  }
}

class _LastBackup extends StatelessWidget {
  const _LastBackup({
    required this.commit,
    required this.hasBackups,
    required this.onHistory,
  });

  final CommitEntry? commit;
  final bool hasBackups;
  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context) {
    final latest = commit;
    final type = Theme.of(context).textTheme;
    return SectionCard(
      child: Row(
        children: [
          Icon(CupertinoIcons.clock, size: 22, color: AppColors.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('最近备份', style: type.titleMedium),
                const SizedBox(height: 4),
                if (latest == null)
                  Text(
                    hasBackups ? '未能读取最近的备份记录。' : '完成首次备份后，你可以在这里查看记录。',
                    style: type.bodyMedium,
                  )
                else ...[
                  Text(
                    [
                      formatDateTime(latest.timestamp),
                      if (latest.message.isNotEmpty) latest.message,
                    ].join('  ·  '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodyMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${latest.ops} 项操作   ·   ${latest.dirs} 个目录   ·   ${latest.packs} 个数据包',
                    style: type.bodySmall,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          TextButton(onPressed: onHistory, child: const Text('查看历史')),
        ],
      ),
    );
  }
}

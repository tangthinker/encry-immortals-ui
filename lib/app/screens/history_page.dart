import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../../core/core_models.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/mac_controls.dart';
import '../widgets/page_header.dart';
import '../widgets/section_card.dart';
import '../widgets/snapshot_tree.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({required this.controller, super.key});

  final AppController controller;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  List<CommitEntry> _commits = [];
  bool _loading = true;
  String? _error;
  int? _selectedSeq;
  CommitDetail? _detail;
  bool _detailLoading = false;
  String? _detailError;
  int _tab = 0;
  List<FileEntry>? _entries;
  bool _treeLoading = false;
  String? _treeError;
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
      _loading = _commits.isEmpty;
      _error = null;
    });
    try {
      final result = await session.history();
      if (!mounted) return;
      if (!result.isSuccess || result.jsonList == null) {
        setState(() {
          _loading = false;
          _error =
              '${result.exit.label}（exit ${result.exitCode}）\n'
              '${result.exit.guidance}\n${result.errorSummary}';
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
        _loading = false;
        _error = null;
      });
      if (commits.isEmpty) {
        setState(() {
          _selectedSeq = null;
          _detail = null;
          _entries = null;
        });
        return;
      }
      final target =
          previous != null && commits.any((commit) => commit.seq == previous)
          ? previous
          : commits.first.seq;
      if (_selectedSeq != target || _detail == null) {
        await _select(target);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _select(int seq) async {
    final session = widget.controller.session;
    if (session == null) return;
    setState(() {
      _selectedSeq = seq;
      _detail = null;
      _detailError = null;
      _detailLoading = true;
      _entries = null;
      _treeLoading = false;
      _treeError = null;
    });
    final result = await session.show(seq);
    if (!mounted || _selectedSeq != seq) return;
    if (!result.isSuccess || result.jsonMap == null) {
      setState(() {
        _detailLoading = false;
        _detailError =
            '${result.exit.label}（exit ${result.exitCode}）\n${result.errorSummary}';
      });
      return;
    }
    setState(() {
      _detail = CommitDetail.fromJson(result.jsonMap!);
      _detailLoading = false;
      _detailError = null;
    });
    if (_tab == 1) await _loadTree();
  }

  Future<void> _loadTree() async {
    final seq = _selectedSeq;
    final session = widget.controller.session;
    if (seq == null || session == null) return;
    setState(() {
      _treeLoading = true;
      _treeError = null;
    });
    final result = await session.listSnapshot(seq);
    if (!mounted || _selectedSeq != seq) return;
    if (!result.isSuccess || result.jsonList == null) {
      setState(() {
        _treeLoading = false;
        _treeError =
            '${result.exit.label}（exit ${result.exitCode}）\n${result.errorSummary}';
      });
      return;
    }
    setState(() {
      _entries = result.jsonList!
          .map((item) => FileEntry.fromJson(asJsonMap(item)))
          .toList();
      _treeLoading = false;
      _treeError = null;
    });
  }

  void _switchTab(int tab) {
    setState(() => _tab = tab);
    if (tab == 1 && _entries == null && !_treeLoading) {
      _loadTree();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHeader(title: '历史', subtitle: '查看每次备份的变更和文件快照。'),
          const SizedBox(height: 18),
          if (_error != null) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 128),
              child: SingleChildScrollView(
                child: NoticeBanner(
                  title: '读取历史失败',
                  message: _error!,
                  color: AppColors.danger,
                  icon: CupertinoIcons.exclamationmark_circle,
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Expanded(child: _buildBrowser()),
        ],
      ),
    );
  }

  Widget _buildBrowser() {
    if (_commits.isEmpty) {
      if (_loading) return const Center(child: MacSpinner(size: 18));
      if (_error != null) {
        return Center(
          child: OutlinedButton(
            onPressed: _loadHistory,
            child: const Text('重试'),
          ),
        );
      }
      return const _CenteredMessage(
        child: EmptyState(
          icon: CupertinoIcons.clock,
          title: '还没有提交',
          message: '完成第一次备份后，提交记录会显示在这里。',
        ),
      );
    }
    return Material(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: AppColors.borderSoft, width: 0.7),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: (constraints.maxWidth * 0.33).clamp(212.0, 336.0),
              child: _CommitList(
                commits: _commits,
                selectedSeq: _selectedSeq,
                onSelect: _select,
              ),
            ),
            VerticalDivider(width: 1, color: AppColors.borderSoft),
            Expanded(child: _buildDetail()),
          ],
        ),
      ),
    );
  }

  Widget _buildDetail() {
    final detail = _detail;
    if (_detailLoading) return const Center(child: MacSpinner(size: 18));
    if (detail == null) {
      return _CenteredMessage(
        child: EmptyState(
          icon: CupertinoIcons.doc_text,
          title: _detailError == null ? '选择一个提交' : '读取详情失败',
          message: _detailError ?? '从左侧列表选择要查看的备份。',
          action: _selectedSeq == null
              ? null
              : OutlinedButton(
                  onPressed: () => _select(_selectedSeq!),
                  child: const Text('重试'),
                ),
        ),
      );
    }

    final kind = switch (detail.kind) {
      'commit' => '备份',
      'note' => '备注',
      _ => detail.kind,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                detail.message.isEmpty ? '提交 #${detail.seq}' : detail.message,
                minLines: 1,
                maxLines: 3,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${formatDateTime(detail.timestamp)}'
                '${detail.message.isEmpty ? '' : '  ·  #${detail.seq}'}'
                '${kind.isEmpty ? '' : '  ·  $kind'}'
                '  ·  ${detail.dirs} 个目录  ·  ${detail.packs} 个数据包',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              MacSegmentedControl<int>(
                value: _tab,
                items: [
                  MacSegmentedItem(
                    value: 0,
                    label: '变更 (${detail.ops.length})',
                  ),
                  const MacSegmentedItem(value: 1, label: '文件树'),
                ],
                onChanged: _switchTab,
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(child: _tab == 0 ? _OpsList(ops: detail.ops) : _buildTree()),
      ],
    );
  }

  Widget _buildTree() {
    if (_treeLoading) return const Center(child: MacSpinner(size: 18));
    if (_treeError != null) {
      return _CenteredMessage(
        child: EmptyState(
          icon: CupertinoIcons.folder_badge_minus,
          title: '读取文件树失败',
          message: _treeError!,
          action: OutlinedButton(onPressed: _loadTree, child: const Text('重试')),
        ),
      );
    }
    final entries = _entries;
    if (entries == null || entries.isEmpty) {
      return Center(child: Text(entries == null ? '文件树未加载' : '快照为空'));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: SnapshotTree(entries: entries),
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Center(child: SingleChildScrollView(child: child));
  }
}

class _CommitList extends StatelessWidget {
  const _CommitList({
    required this.commits,
    required this.selectedSeq,
    required this.onSelect,
  });

  final List<CommitEntry> commits;
  final int? selectedSeq;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '提交记录',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(
                '${commits.length}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            itemCount: commits.length,
            itemBuilder: (context, index) {
              final commit = commits[index];
              return _CommitRow(
                commit: commit,
                selected: commit.seq == selectedSeq,
                onTap: () => onSelect(commit.seq),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CommitRow extends StatelessWidget {
  const _CommitRow({
    required this.commit,
    required this.selected,
    required this.onTap,
  });

  final CommitEntry commit;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: MacAction(
          radius: 9,
          onPressed: onTap,
          tooltip: '${commit.ops} 项变更 · ${commit.packs} 个数据包',
          background: selected
              ? AppColors.accent.withValues(
                  alpha: AppColors.isDark ? 0.19 : 0.10,
                )
              : null,
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  commit.message.isEmpty ? '未填写提交信息' : commit.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppColors.text,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        formatDateTime(commit.timestamp),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '#${commit.seq}',
                      style: TextStyle(
                        color: selected ? AppColors.accent : AppColors.faint,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OpsList extends StatelessWidget {
  const _OpsList({required this.ops});

  final List<CommitOp> ops;

  @override
  Widget build(BuildContext context) {
    if (ops.isEmpty) {
      return const Center(child: Text('这次提交没有文件变更'));
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      itemCount: ops.length,
      separatorBuilder: (_, _) => const Divider(indent: 26),
      itemBuilder: (context, index) {
        final op = ops[index];
        final (icon, label, color) = switch (op.type) {
          'add' => (CupertinoIcons.plus_circle, '新增', AppColors.success),
          'delete' => (CupertinoIcons.minus_circle, '删除', AppColors.danger),
          'mkdir' => (
            CupertinoIcons.folder_badge_plus,
            '新建目录',
            AppColors.success,
          ),
          'rmdir' => (
            CupertinoIcons.folder_badge_minus,
            '删除目录',
            AppColors.danger,
          ),
          'link' => (CupertinoIcons.link, '链接', AppColors.blue),
          _ => (CupertinoIcons.pencil, '修改', AppColors.blue),
        };
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      op.path,
                      style: TextStyle(fontSize: 13, color: AppColors.text),
                    ),
                    if (op.extra != null)
                      Text(
                        '→ ${op.extra}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              if (!op.isDir) ...[
                const SizedBox(width: 12),
                Text(
                  formatBytes(op.size),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              SizedBox(
                width: 64,
                child: Text(
                  label,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 12, color: color),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

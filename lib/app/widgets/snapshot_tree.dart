import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/core_models.dart';
import '../format.dart';
import '../theme.dart';

class SnapshotTree extends StatefulWidget {
  const SnapshotTree({required this.entries, super.key});

  final List<FileEntry> entries;

  @override
  State<SnapshotTree> createState() => _SnapshotTreeState();
}

class _SnapshotTreeState extends State<SnapshotTree> {
  final TextEditingController _search = TextEditingController();
  final Set<String> _expanded = {};
  late _TreeNode _root;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _buildTree();
    _search.addListener(() {
      setState(() => _query = _search.text.trim().toLowerCase());
    });
  }

  @override
  void didUpdateWidget(SnapshotTree oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entries != widget.entries) _buildTree();
  }

  void _buildTree() {
    _root = _TreeNode(path: '/', name: '/', isDir: true);
    for (final entry in widget.entries) {
      _insert(_root, entry);
    }
    _sort(_root);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(String path) {
    setState(() {
      if (!_expanded.remove(path)) _expanded.add(path);
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtering = _query.isNotEmpty;
    final rows = filtering ? _searchRows(_root) : _flatten(_root);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                style: TextStyle(fontSize: 13, color: AppColors.text),
                decoration: InputDecoration(
                  hintText: '按路径过滤…',
                  fillColor: AppColors.surfaceRaised,
                  prefixIcon: Icon(
                    CupertinoIcons.search,
                    size: 15,
                    color: AppColors.faint,
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 34),
                  suffixIconConstraints: const BoxConstraints(maxHeight: 32),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(
                            CupertinoIcons.xmark_circle_fill,
                            size: 15,
                          ),
                          color: AppColors.faint,
                          tooltip: '清除搜索',
                          onPressed: _search.clear,
                        ),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              filtering ? '${rows.length} 项匹配' : '${widget.entries.length} 个条目',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        if (!filtering && widget.entries.length > 5000) ...[
          const SizedBox(height: 8),
          Text('快照较大，可按路径过滤。', style: Theme.of(context).textTheme.bodySmall),
        ],
        const SizedBox(height: 8),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('没有匹配的文件'))
              : LayoutBuilder(
                  builder: (context, constraints) => ListView.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      final node = row.node;
                      return _TreeRow(
                        key: ValueKey(node.path),
                        node: node,
                        indent: math.min(
                          row.depth * 16.0,
                          constraints.maxWidth * .35,
                        ),
                        expanded: _expanded.contains(node.path),
                        showPath: filtering,
                        onTap: !filtering && node.sortedChildren.isNotEmpty
                            ? () => _toggle(node.path)
                            : null,
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  void _insert(_TreeNode root, FileEntry entry) {
    final parts = entry.path.split('/').where((part) => part.isNotEmpty);
    var current = root;
    for (final part in parts) {
      current = current.children.putIfAbsent(
        part,
        () => _TreeNode(
          path: current.path == '/' ? part : '${current.path}/$part',
          name: part,
          isDir: true,
        ),
      );
    }
    current.isDir = entry.isDir;
    current.size = entry.size;
    current.target = entry.target;
  }

  void _sort(_TreeNode node) {
    final children = node.children.values.toList()
      ..sort((a, b) {
        if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    node.sortedChildren = children;
    for (final child in children) {
      _sort(child);
    }
  }

  List<_FlatRow> _flatten(_TreeNode root) {
    final rows = <_FlatRow>[];
    void visit(_TreeNode node, int depth) {
      for (final child in node.sortedChildren) {
        rows.add(_FlatRow(node: child, depth: depth));
        if (child.isDir && _expanded.contains(child.path)) {
          visit(child, depth + 1);
        }
      }
    }

    visit(root, 0);
    return rows;
  }

  List<_FlatRow> _searchRows(_TreeNode root) {
    final rows = <_FlatRow>[];
    void visit(_TreeNode node) {
      for (final child in node.sortedChildren) {
        if (child.path.toLowerCase().contains(_query)) {
          rows.add(_FlatRow(node: child, depth: 0));
        }
        visit(child);
      }
    }

    visit(root);
    rows.sort((a, b) => a.node.path.compareTo(b.node.path));
    return rows;
  }
}

class _TreeNode {
  _TreeNode({required this.path, required this.name, required this.isDir});

  final String path;
  final String name;
  bool isDir;
  int size = 0;
  String? target;
  final Map<String, _TreeNode> children = {};
  List<_TreeNode> sortedChildren = [];
}

class _FlatRow {
  const _FlatRow({required this.node, required this.depth});

  final _TreeNode node;
  final int depth;
}

class _TreeRow extends StatelessWidget {
  const _TreeRow({
    required this.node,
    required this.indent,
    required this.expanded,
    required this.showPath,
    this.onTap,
    super.key,
  });

  final _TreeNode node;
  final double indent;
  final bool expanded;
  final bool showPath;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      expanded: onTap != null ? expanded : null,
      child: Tooltip(
        message: node.target == null
            ? node.path
            : '${node.path} → ${node.target}',
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(4 + indent, 6, 6, 6),
            child: Row(
              children: [
                if (!showPath)
                  SizedBox(
                    width: 18,
                    child: onTap == null
                        ? null
                        : Icon(
                            expanded
                                ? CupertinoIcons.chevron_down
                                : CupertinoIcons.chevron_right,
                            size: 11,
                            color: AppColors.faint,
                          ),
                  ),
                Icon(
                  node.isDir
                      ? CupertinoIcons.folder_fill
                      : node.target != null
                      ? CupertinoIcons.link
                      : CupertinoIcons.doc_text,
                  size: 16,
                  color: node.isDir ? AppColors.accent : AppColors.faint,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        showPath ? node.path : node.name,
                        maxLines: showPath ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: AppColors.text),
                      ),
                      if (node.target != null)
                        Text(
                          '→ ${node.target}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (!node.isDir) ...[
                  const SizedBox(width: 10),
                  Text(
                    formatBytes(node.size),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

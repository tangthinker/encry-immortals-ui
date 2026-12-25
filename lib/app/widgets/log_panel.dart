import 'dart:io';

import 'package:flutter/material.dart';

import '../theme.dart';
import 'section_card.dart';

/// 用于只保留在内存中的手动备份、恢复日志。
class LogDisclosure extends StatelessWidget {
  const LogDisclosure({
    required this.lines,
    this.initiallyExpanded = false,
    super.key,
  });

  final List<String> lines;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SectionCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        key: ValueKey(initiallyExpanded),
        initiallyExpanded: initiallyExpanded,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 3),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        iconColor: AppColors.muted,
        collapsedIconColor: AppColors.muted,
        title: Text('运行日志', style: text.titleMedium),
        subtitle: Text('含本地路径，仅保留在内存中。', style: text.bodySmall),
        children: [LogPanel(lines: lines, height: 220)],
      ),
    );
  }
}

class LogPanel extends StatefulWidget {
  const LogPanel({
    required this.lines,
    this.height = 300,
    this.emptyText = '暂无日志',
    super.key,
  });

  final List<String> lines;
  final double height;
  final String emptyText;

  @override
  State<LogPanel> createState() => _LogPanelState();
}

class _LogPanelState extends State<LogPanel> {
  final ScrollController _controller = ScrollController();
  bool _stickToBottom = true;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_controller.hasClients) return;
    _stickToBottom = _controller.position.extentAfter < 48;
  }

  // 监听实际滚动范围，兼顾长路径换行、窗口缩放和固定行数的滚动日志。
  bool _followLatest(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    if (_stickToBottom && metrics.extentAfter > 0 && _controller.hasClients) {
      _controller.jumpTo(metrics.maxScrollExtent);
    }
    return false;
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lineStyle = TextStyle(
      fontFamily: Platform.isMacOS ? 'Menlo' : 'Consolas',
      fontFamilyFallback: const [
        'Courier New',
        'PingFang SC',
        'Microsoft YaHei',
      ],
      fontSize: 12,
      height: 1.6,
    );
    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: widget.height),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.logBackground,
        borderRadius: BorderRadius.circular(9),
      ),
      child: widget.lines.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                widget.emptyText,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          : NotificationListener<ScrollMetricsNotification>(
              onNotification: _followLatest,
              child: ListView.builder(
                controller: _controller,
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                itemCount: widget.lines.length,
                itemBuilder: (context, index) {
                  final line = widget.lines[index];
                  final color = line.contains('✗')
                      ? AppColors.danger
                      : line.contains('✓')
                      ? AppColors.success
                      : line.contains('▶')
                      ? AppColors.accent
                      : AppColors.muted;
                  return Text(line, style: lineStyle.copyWith(color: color));
                },
              ),
            ),
    );
  }
}

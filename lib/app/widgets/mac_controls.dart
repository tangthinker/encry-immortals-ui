import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../theme.dart';
import '../window_title.dart';

/// 让区域成为 macOS 窗口标题栏可拖拽区，并支持双击最大化/还原。
class MacWindowDragBar extends StatelessWidget {
  const MacWindowDragBar({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!Platform.isMacOS) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: toggleAppWindowMaximize,
      child: DragToMoveArea(child: child),
    );
  }
}

/// 独立页面顶部（启动、解锁、向导等）的 macOS 隐藏标题栏占位与可拖拽区。
class MacTitlebarSpacer extends StatelessWidget {
  const MacTitlebarSpacer({this.height = 38, super.key});

  final double height;

  @override
  Widget build(BuildContext context) {
    if (!Platform.isMacOS) return const SizedBox.shrink();
    return MacWindowDragBar(
      child: SizedBox(height: height, width: double.infinity),
    );
  }
}

/// 替代 Android 环形菊花图的 macOS 风格加载指示器。
class MacSpinner extends StatelessWidget {
  const MacSpinner({this.size = 16, this.color, super.key});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return CupertinoActivityIndicator(
      radius: size / 2,
      color: color,
    );
  }
}

class MacSegmentedItem<T> {
  const MacSegmentedItem({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// 苹果 macOS 风格分段控件：浅凹槽背景 + 浮起高亮选中胶囊。
class MacSegmentedControl<T> extends StatelessWidget {
  const MacSegmentedControl({
    required this.items,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.expand = false,
    super.key,
  });

  final List<MacSegmentedItem<T>> items;
  final T value;
  final ValueChanged<T>? onChanged;
  final bool enabled;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final track = Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(7.5),
        border: Border.all(color: AppColors.borderSoft, width: 0.7),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            if (expand)
              Expanded(
                child: _MacSegmentTile<T>(
                  item: items[i],
                  selected: items[i].value == value,
                  enabled: enabled && onChanged != null,
                  onTap: () => onChanged?.call(items[i].value),
                ),
              )
            else
              _MacSegmentTile<T>(
                item: items[i],
                selected: items[i].value == value,
                enabled: enabled && onChanged != null,
                onTap: () => onChanged?.call(items[i].value),
              ),
          ],
        ],
      ),
    );

    if (expand) return track;
    return Align(alignment: Alignment.centerLeft, child: track);
  }
}

class _MacSegmentTile<T> extends StatefulWidget {
  const _MacSegmentTile({
    required this.item,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final MacSegmentedItem<T> item;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_MacSegmentTile<T>> createState() => _MacSegmentTileState<T>();
}

class _MacSegmentTileState<T> extends State<_MacSegmentTile<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final enabled = widget.enabled;
    final textColor = !enabled
        ? AppColors.faint
        : selected
        ? AppColors.text
        : AppColors.muted;

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled && !selected ? widget.onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5.5),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.controlSurface
                  : (_hovered && enabled
                        ? AppColors.text.withValues(alpha: 0.04)
                        : Colors.transparent),
              borderRadius: BorderRadius.circular(5.5),
              border: Border.all(
                color: selected
                    ? AppColors.border.withValues(alpha: 0.85)
                    : Colors.transparent,
                width: 0.6,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: AppColors.controlShadow,
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.item.icon != null) ...[
                  Icon(
                    widget.item.icon,
                    size: 13.5,
                    color: selected && enabled ? AppColors.accent : textColor,
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  widget.item.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: textColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 顶部 macOS 工具栏轻量按钮（支持仅图标或图标+文字）。
class MacToolbarButton extends StatefulWidget {
  const MacToolbarButton({
    required this.icon,
    this.label,
    this.tooltip,
    this.onPressed,
    this.iconSize = 15,
    super.key,
  });

  final IconData icon;
  final String? label;
  final String? tooltip;
  final VoidCallback? onPressed;
  final double iconSize;

  @override
  State<MacToolbarButton> createState() => _MacToolbarButtonState();
}

class _MacToolbarButtonState extends State<MacToolbarButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        child: Container(
          height: 28,
          padding: EdgeInsets.symmetric(
            horizontal: widget.label == null ? 7 : 9,
          ),
          decoration: BoxDecoration(
            color: _hovered && enabled
                ? AppColors.text.withValues(alpha: 0.06)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: widget.iconSize,
                color: enabled ? AppColors.muted : AppColors.faint,
              ),
              if (widget.label != null) ...[
                const SizedBox(width: 5),
                Text(
                  widget.label!,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: enabled ? AppColors.text : AppColors.faint,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (widget.tooltip == null) return button;
    return Tooltip(message: widget.tooltip!, child: button);
  }
}

/// 侧边栏分组小标题（macOS System Settings / Finder 样式）。
class MacSidebarSectionHeader extends StatelessWidget {
  const MacSidebarSectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 14, 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: AppColors.faint,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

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
    return CupertinoActivityIndicator(radius: size / 2, color: color);
  }
}

/// 保留平台开关的键盘和拖动操作，尺寸与桌面表单行对齐。
class MacSwitch extends StatelessWidget {
  const MacSwitch({required this.value, required this.onChanged, super.key});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 40,
      child: FittedBox(
        child: Switch.adaptive(
          value: value,
          activeTrackColor: AppColors.accent,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class MacSwitchRow extends StatelessWidget {
  const MacSwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final Widget title;
  final Widget subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        title: title,
        subtitle: subtitle,
        enabled: onChanged != null,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        trailing: ExcludeFocus(
          child: MacSwitch(value: value, onChanged: onChanged),
        ),
      ),
    );
  }
}

class MacSegmentedItem<T> {
  const MacSegmentedItem({required this.value, required this.label, this.icon});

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
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(9),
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

class _MacSegmentTile<T> extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final color = !enabled
        ? AppColors.faint
        : selected
        ? AppColors.text
        : AppColors.muted;
    return Semantics(
      selected: selected,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: AppColors.controlShadow,
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: MacAction(
          radius: 6,
          background: selected ? AppColors.controlSurface : null,
          onPressed: enabled
              ? () {
                  if (!selected) onTap();
                }
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (item.icon != null) ...[
                  Icon(
                    item.icon,
                    size: 14,
                    color: selected && enabled ? AppColors.accent : color,
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: color,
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

/// 使用同一套悬停、键盘焦点和按压反馈，保留子控件的排版。
class MacAction extends StatelessWidget {
  const MacAction({
    required this.child,
    required this.onPressed,
    this.radius = 8,
    this.background,
    this.tooltip,
    super.key,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final double radius;
  final Color? background;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    final action = Semantics(
      button: true,
      enabled: onPressed != null,
      child: Material(
        color: background ?? Colors.transparent,
        borderRadius: shape,
        child: InkWell(
          onTap: onPressed,
          borderRadius: shape,
          focusColor: AppColors.accent.withValues(alpha: 0.16),
          child: child,
        ),
      ),
    );
    return tooltip == null ? action : Tooltip(message: tooltip!, child: action);
  }
}

class MacToolbarButton extends StatelessWidget {
  const MacToolbarButton({
    required this.icon,
    this.label,
    this.tooltip,
    this.onPressed,
    this.iconSize = 17,
    super.key,
  });

  final IconData icon;
  final String? label;
  final String? tooltip;
  final VoidCallback? onPressed;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return MacAction(
      tooltip: tooltip,
      onPressed: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: iconSize,
              color: onPressed != null ? AppColors.muted : AppColors.faint,
            ),
            if (label != null) ...[
              const SizedBox(width: 6),
              Text(
                label!,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: onPressed != null ? AppColors.text : AppColors.faint,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class MacSidebarSectionHeader extends StatelessWidget {
  const MacSidebarSectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 24, 14, 6),
      child: Text(
        title,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

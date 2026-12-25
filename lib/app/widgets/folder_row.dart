import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../theme.dart';

class FolderRow extends StatelessWidget {
  const FolderRow({
    required this.icon,
    required this.label,
    required this.path,
    required this.onOpen,
    this.fixed = false,
    this.missing = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final String? path;
  final ValueChanged<String> onOpen;
  final bool fixed;
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Icon(
          icon,
          size: 22,
          color: missing ? AppColors.danger : AppColors.accent,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(label, style: text.titleMedium),
                  if (fixed) ...[
                    const SizedBox(width: 6),
                    Tooltip(
                      message: '工作区创建后，源目录无法更改',
                      child: Icon(
                        CupertinoIcons.lock_fill,
                        size: 12,
                        color: AppColors.faint,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              SelectableText(
                path ?? '—',
                style: text.bodyMedium?.copyWith(
                  color: missing ? AppColors.danger : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        IconButton(
          onPressed: path == null || missing ? null : () => onOpen(path!),
          icon: const Icon(CupertinoIcons.arrow_up_right_square, size: 17),
          color: AppColors.muted,
          tooltip: '在文件管理器中打开$label',
        ),
      ],
    );
  }
}

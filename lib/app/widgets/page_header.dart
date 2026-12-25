import 'package:flutter/material.dart';

/// Keep the page's primary action aligned with its title, even with no caption.
class PageHeader extends StatelessWidget {
  const PageHeader({
    required this.title,
    this.subtitle = '',
    this.trailing,
    this.leading,
    super.key,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 14)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: type.headlineSmall),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(subtitle, style: type.bodyMedium),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 16), trailing!],
      ],
    );
  }
}

import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../app_info.dart';
import '../theme.dart';
import 'app_mark.dart';
import 'mac_controls.dart';
import 'section_card.dart';
import 'software_update.dart';

/// 在首屏和解锁页保留原生窗口拖动区，将诊断信息留在「关于」里。
class EntryScreen extends StatelessWidget {
  const EntryScreen({
    required this.controller,
    required this.child,
    this.maxWidth = 472,
    super.key,
  });

  final AppController controller;
  final Widget child;
  final double maxWidth;

  Future<void> _about(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Row(
        children: [AppMark(size: 32), SizedBox(width: 10), Text(appName)],
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('每个工作区都有独立的备份目录和本地配置。切换工作区不会更改备份文件。'),
              const SizedBox(height: 14),
              const Text('主密码无法更改或找回。换机或重装时还需要 Armor Key，请将两者分开保管。'),
              if (Platform.isMacOS) ...[
                const SizedBox(height: 14),
                const Text('首次备份桌面、文稿等受保护目录时，macOS 可能会要求授予完全磁盘访问权限。'),
              ],
              const SizedBox(height: 18),
              const Divider(),
              const InfoRow(label: '应用版本', value: appVersion),
              InfoRow(
                label: '核心版本',
                value: controller.runtime?.version ?? '不可用',
              ),
              InfoRow(
                label: '应用数据目录',
                value: controller.paths.root,
                selectable: true,
              ),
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
    return Scaffold(
      body: Column(
        children: [
          const MacTitlebarSpacer(),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28,
                  vertical: 24,
                ),
                child: SizedBox(width: maxWidth, child: child),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Row(
              children: [
                MacAction(
                  onPressed: () => _about(context),
                  tooltip: '关于 $appName',
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        const AppMark(size: 20),
                        const SizedBox(width: 8),
                        Text(
                          appName,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          CupertinoIcons.info_circle,
                          size: 14,
                          color: AppColors.faint,
                        ),
                      ],
                    ),
                  ),
                ),
                UpdateButton(controller: controller),
                const Spacer(),
                TextButton(
                  onPressed: () => controller.quit(),
                  style: TextButton.styleFrom(foregroundColor: AppColors.muted),
                  child: const Text('退出'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

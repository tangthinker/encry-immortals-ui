import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/app_preferences.dart';
import '../app_controller.dart';
import '../app_info.dart';
import '../app_updates.dart';
import '../format.dart';
import '../theme.dart';
import 'mac_controls.dart';
import 'section_card.dart';

Future<void> showSoftwareUpdate(
  BuildContext context,
  AppController controller,
) {
  final updates = controller.updates;
  if (updates.release == null) unawaited(updates.check());
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('软件更新'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: SoftwareUpdate(controller: controller),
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
}

/// 首屏可手动检查。解锁后有新版才在侧栏显示，不打断正在进行的操作。
class UpdateButton extends StatelessWidget {
  const UpdateButton({
    required this.controller,
    this.onlyWhenAvailable = false,
    super.key,
  });

  final AppController controller;
  final bool onlyWhenAvailable;

  @override
  Widget build(BuildContext context) {
    final updates = controller.updates;
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        final version = updates.release?.version;
        if (onlyWhenAvailable && version == null) {
          return const SizedBox.shrink();
        }
        final label = switch (updates.stage) {
          UpdateStage.downloading =>
            '正在下载 ${(updates.progress * 100).floor()}%',
          UpdateStage.ready => 'v$version 已就绪',
          UpdateStage.failed when version != null => '更新失败，查看详情',
          _ => version == null ? '检查更新' : '发现 v$version',
        };
        return TextButton.icon(
          onPressed: () => showSoftwareUpdate(context, controller),
          icon: const Icon(CupertinoIcons.arrow_down_circle, size: 16),
          label: Text(label, overflow: TextOverflow.ellipsis),
        );
      },
    );
  }
}

class SoftwareUpdate extends StatefulWidget {
  const SoftwareUpdate({required this.controller, super.key});

  final AppController controller;

  @override
  State<SoftwareUpdate> createState() => _SoftwareUpdateState();
}

class _SoftwareUpdateState extends State<SoftwareUpdate> {
  bool _saving = false;
  String? _error;

  Future<void> _changeMode(UpdateMode mode) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller.setUpdateMode(mode);
    } catch (_) {
      _error = '未能保存更新设置，请检查应用数据目录的写入权限。';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _restart() async {
    final controller = widget.controller;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('安装 v${controller.updates.release!.version} 并重启？'),
        content: const Text('应用将关闭并重新打开。所有工作区都会锁定，重新解锁后定时备份才能继续。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('稍后'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('安装并重启'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await controller.quit(restartForUpdate: true);
    }
  }

  Future<void> _openRelease() async {
    const base = 'https://github.com/tangthinker/encry-immortals-ui/releases';
    final version = widget.controller.updates.release?.version;
    try {
      await widget.controller.platform.openUrl(
        version == null ? base : '$base/tag/v$version',
      );
    } catch (_) {
      if (mounted) setState(() => _error = '无法打开浏览器，请访问 $base。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final updates = controller.updates;
    return ListenableBuilder(
      listenable: Listenable.merge([updates, controller, controller.queue]),
      builder: (context, _) {
        final release = updates.release;
        final stage = updates.stage;
        final type = Theme.of(context).textTheme;
        final status = switch (stage) {
          UpdateStage.idle => '从 GitHub Releases 获取正式版',
          UpdateStage.checking => '正在检查更新…',
          UpdateStage.current => '已是最新版本',
          UpdateStage.available =>
            '发现 v${release!.version} · ${formatBytes(release.size)}',
          UpdateStage.downloading =>
            updates.progress == 1
                ? '正在校验更新包…'
                : '正在下载 v${release!.version} · ${(updates.progress * 100).floor()}%',
          UpdateStage.ready =>
            !controller.canRestartForUpdate
                ? 'v${release!.version} 已就绪，任务结束后可安装'
                : 'v${release!.version} 已校验${updates.installOnQuit ? '，退出应用时自动安装' : ''}',
          UpdateStage.installing => '正在准备安装…',
          UpdateStage.failed => updates.error!,
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('当前版本 v$appVersion', style: type.labelLarge),
                      const SizedBox(height: 4),
                      Text(
                        status,
                        style: type.bodySmall?.copyWith(
                          color: stage == UpdateStage.failed
                              ? AppColors.danger
                              : AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (release != null || stage == UpdateStage.failed)
                  TextButton(
                    onPressed: _openRelease,
                    child: const Text('发布详情'),
                  ),
                if (stage == UpdateStage.checking ||
                    stage == UpdateStage.installing)
                  const MacSpinner()
                else if (stage == UpdateStage.downloading)
                  OutlinedButton(
                    onPressed: updates.cancelDownload,
                    child: const Text('取消下载'),
                  )
                else if (updates.ready)
                  FilledButton(
                    onPressed: controller.canRestartForUpdate && !_saving
                        ? _restart
                        : null,
                    child: const Text('安装并重启'),
                  )
                else if (stage == UpdateStage.available &&
                    updates.installer != null)
                  FilledButton(
                    onPressed: updates.download,
                    child: const Text('下载更新'),
                  )
                else
                  OutlinedButton(
                    onPressed: updates.check,
                    child: Text(stage == UpdateStage.failed ? '重新检查' : '检查更新'),
                  ),
              ],
            ),
            if (stage == UpdateStage.downloading) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(value: updates.progress),
            ],
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 12),
            MacSegmentedControl<UpdateMode>(
              value: updates.installer == null
                  ? UpdateMode.manual
                  : updates.mode,
              enabled:
                  !_saving &&
                  stage != UpdateStage.installing &&
                  updates.installer != null,
              items: const [
                MacSegmentedItem(value: UpdateMode.manual, label: '手动检查'),
                MacSegmentedItem(value: UpdateMode.notify, label: '自动检查'),
                MacSegmentedItem(value: UpdateMode.automatic, label: '自动更新'),
              ],
              onChanged: _changeMode,
            ),
            const SizedBox(height: 8),
            Text(
              updates.installer == null
                  ? '开发构建仅支持手动检查更新。'
                  : switch (updates.mode) {
                      UpdateMode.manual => '仅在点击“检查更新”时访问 GitHub。',
                      UpdateMode.notify =>
                        '启动时及每 12 小时检查一次 GitHub 正式版，发现新版本时提醒你。',
                      UpdateMode.automatic =>
                        '启动时及每 12 小时检查并下载新版本，退出应用时自动安装。隐藏到托盘不会安装。',
                    },
              style: type.bodySmall,
            ),
            if (_error != null)
              NoticeBanner(message: _error!, color: AppColors.danger),
          ],
        );
      },
    );
  }
}

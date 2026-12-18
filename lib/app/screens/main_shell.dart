import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../app_controller.dart';
import '../app_info.dart';
import '../theme.dart';
import '../widgets/app_mark.dart';
import '../widgets/mac_controls.dart';
import '../widgets/workspace_switcher.dart';
import '../window_title.dart';
import 'backup_page.dart';
import 'dashboard_page.dart';
import 'history_page.dart';
import 'restore_page.dart';
import 'schedule_page.dart';
import 'settings_page.dart';
import 'verify_page.dart';

class MainShell extends StatefulWidget {
  const MainShell({required this.controller, super.key});

  final AppController controller;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  final Set<int> _visited = {0};
  late int _seenScheduledRevision;
  static const int _settingsIndex = 6;
  static const _sectionTitles = ['概览', '备份', '历史', '恢复', '校验', '定时备份', '设置'];

  @override
  void initState() {
    super.initState();
    _seenScheduledRevision = widget.controller.scheduledBackupRevision;
    widget.controller.addListener(_onScheduledNotice);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setAppWindowTitle(_sectionTitles[_index]);
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScheduledNotice);
    super.dispose();
  }

  void _onScheduledNotice() {
    final revision = widget.controller.scheduledBackupRevision;
    if (revision == _seenScheduledRevision) return;
    _seenScheduledRevision = revision;
    final message = widget.controller.lastScheduledBackupMessage;
    if (message == null || message.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));
    });
  }

  Future<void> _openWorkspaceSwitcher() {
    return showWorkspaceSwitcher(context, widget.controller);
  }

  void _navigate(int index) {
    setState(() {
      _index = index;
      _visited.add(index);
    });
    setAppWindowTitle(_sectionTitles[index]);
  }

  Future<void> _quitApp() async {
    final busy = widget.controller.queue.isBusy;
    final unlockedCount = widget.controller.unlockedWorkspaceCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(busy ? '命令仍在运行，退出？' : '退出 $appName？'),
        content: Text(
          busy
              ? '退出会取消当前命令。写入被中断时可能留下 TargetDir 写锁。'
              : unlockedCount > 1
              ? '退出后全部 $unlockedCount 个已解锁工作区的主密码会从内存清除，后台定时备份也将停止，下次需要重新解锁。'
              : '退出后主密码会从内存清除，下次需要重新输入。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(busy ? '取消命令并退出' : '退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (busy) await widget.controller.queue.cancelCurrent();
    await widget.controller.quit(force: true);
  }

  void _invokeTextIntent(Intent intent) {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return;
    Actions.maybeInvoke(focusContext, intent);
  }

  List<PlatformMenuItem> _buildMenus(bool busy) {
    final controller = widget.controller;
    final nav = <PlatformMenuItem>[
      for (var index = 0; index < _sectionTitles.length - 1; index++)
        PlatformMenuItem(
          label: _sectionTitles[index],
          shortcut: SingleActivator(
            LogicalKeyboardKey(0x00000000030 + index + 1),
            meta: true,
          ),
          onSelected: () => _navigate(index),
        ),
    ];
    return <PlatformMenuItem>[
      PlatformMenu(
        label: appName,
        menus: <PlatformMenuItem>[
          const PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.about,
          ),
          PlatformMenuItem(
            label: '设置…',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.comma,
              meta: true,
            ),
            onSelected: () => _navigate(_settingsIndex),
          ),
          const PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.servicesSubmenu,
          ),
          const PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.hide,
          ),
          const PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.hideOtherApplications,
          ),
          const PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.showAllApplications,
          ),
          PlatformMenuItem(
            label: '退出 $appName',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyQ,
              meta: true,
            ),
            onSelected: () => _quitApp(),
          ),
        ],
      ),
      PlatformMenu(
        label: '文件',
        menus: <PlatformMenuItem>[
          PlatformMenuItem(
            label: '备份…',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyB,
              meta: true,
              shift: true,
            ),
            onSelected: () => _navigate(1),
          ),
          PlatformMenuItem(
            label: '恢复…',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyR,
              meta: true,
              shift: true,
            ),
            onSelected: () => _navigate(3),
          ),
          PlatformMenuItem(
            label: '校验…',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyY,
              meta: true,
            ),
            onSelected: () => _navigate(4),
          ),
          PlatformMenuItem(
            label: '关闭窗口',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyW,
              meta: true,
            ),
            onSelected: () => closeAppWindow(),
          ),
        ],
      ),
      PlatformMenu(
        label: '编辑',
        menus: <PlatformMenuItem>[
          PlatformMenuItem(
            label: '撤销',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyZ,
              meta: true,
            ),
            onSelected: () => _invokeTextIntent(
              const UndoTextIntent(SelectionChangedCause.keyboard),
            ),
          ),
          PlatformMenuItem(
            label: '重做',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyZ,
              meta: true,
              shift: true,
            ),
            onSelected: () => _invokeTextIntent(
              const RedoTextIntent(SelectionChangedCause.keyboard),
            ),
          ),
          PlatformMenuItem(
            label: '剪切',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyX,
              meta: true,
            ),
            onSelected: () => _invokeTextIntent(
              CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
            ),
          ),
          PlatformMenuItem(
            label: '拷贝',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyC,
              meta: true,
            ),
            onSelected: () => _invokeTextIntent(CopySelectionTextIntent.copy),
          ),
          PlatformMenuItem(
            label: '粘贴',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyV,
              meta: true,
            ),
            onSelected: () => _invokeTextIntent(
              const PasteTextIntent(SelectionChangedCause.keyboard),
            ),
          ),
          PlatformMenuItem(
            label: '全选',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyA,
              meta: true,
            ),
            onSelected: () => _invokeTextIntent(
              const SelectAllTextIntent(SelectionChangedCause.keyboard),
            ),
          ),
        ],
      ),
      PlatformMenu(
        label: '显示',
        menus: <PlatformMenuItem>[
          ...nav,
          PlatformMenuItem(
            label: '刷新',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyR,
              meta: true,
            ),
            onSelected: controller.requestRefresh,
          ),
          const PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.toggleFullScreen,
          ),
        ],
      ),
      PlatformMenu(
        label: '操作',
        menus: <PlatformMenuItem>[
          PlatformMenuItem(
            label: '锁定当前工作区',
            shortcut: const SingleActivator(
              LogicalKeyboardKey.keyL,
              meta: true,
            ),
            onSelected: busy ? null : () => _lock(),
          ),
          if (controller.unlockedWorkspaceCount > 1)
            PlatformMenuItem(
              label: '锁定全部工作区',
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyL,
                meta: true,
                shift: true,
              ),
              onSelected: busy ? null : () => _lockAll(),
            ),
        ],
      ),
      PlatformMenu(
        label: '窗口',
        menus: const <PlatformMenuItem>[
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.minimizeWindow,
          ),
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.zoomWindow,
          ),
          PlatformProvidedMenuItem(
            type: PlatformProvidedMenuItemType.arrangeWindowsInFront,
          ),
        ],
      ),
      PlatformMenu(
        label: '帮助',
        menus: <PlatformMenuItem>[
          PlatformMenuItem(
            label: '打开项目文档',
            onSelected: () => controller.platform.openUrl(
              'https://github.com/tangthinker/encry-immortals',
            ),
          ),
          PlatformMenuItem(
            label: '报告问题',
            onSelected: () => controller.platform.openUrl(
              'https://github.com/tangthinker/encry-immortals/issues',
            ),
          ),
        ],
      ),
    ];
  }

  Widget _pageAt(int index) {
    if (!_visited.contains(index)) return const SizedBox.shrink();
    return switch (index) {
      0 => DashboardPage(controller: widget.controller, onNavigate: _navigate),
      1 => BackupPage(controller: widget.controller),
      2 => HistoryPage(controller: widget.controller),
      3 => RestorePage(controller: widget.controller),
      4 => VerifyPage(controller: widget.controller),
      5 => SchedulePage(controller: widget.controller),
      _ => SettingsPage(
        controller: widget.controller,
        onDone: () => _navigate(0),
      ),
    };
  }

  Future<void> _confirmCancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('取消正在运行的操作？'),
        content: const Text(
          '会向 sidecar 发送终止信号。写入被中断时可能留下 TargetDir 写锁；'
          '下次备份应使用“--break-lock 重试”或先检查锁。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续等待'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('取消操作'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.queue.cancelCurrent();
    }
  }

  void _lock() {
    if (!widget.controller.lock()) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('命令运行中，结束后才能锁定。')));
    }
  }

  void _lockAll() {
    if (!widget.controller.lockAll()) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('命令运行中，结束后才能锁定。')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([controller, controller.queue]),
      builder: (context, _) {
        final busy = controller.queue.isBusy;
        final profile = controller.profile;
        final workspaceName =
            controller.activeWorkspace?.name ??
            profile?.name ??
            (profile == null ? '未配置' : p.basename(profile.targetDir));
        final scaffold = Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Sidebar(
                controller: controller,
                index: _index,
                busy: busy,
                onSelect: _navigate,
                onWorkspace: _openWorkspaceSwitcher,
              ),
              Expanded(
                child: Column(
                  children: [
                    _MacToolbar(
                      title: _sectionTitles[_index],
                      workspaceName: workspaceName,
                      busy: busy,
                      unlockedCount: controller.unlockedWorkspaceCount,
                      onRefresh: controller.requestRefresh,
                      onLock: _lock,
                      onLockAll: _lockAll,
                    ),
                    if (busy)
                      _BusyBar(
                        label: controller.queue.currentLabel ?? '正在运行',
                        onCancel: _confirmCancel,
                      ),
                    if (controller.targetLock?.locked == true && !busy)
                      _TargetLockBanner(
                        onDiagnose: () => _navigate(_settingsIndex),
                      ),
                    Expanded(
                      child: IndexedStack(
                        index: _index,
                        children: [
                          for (var page = 0; page < 7; page++) _pageAt(page),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
        Widget content = scaffold;
        if (Platform.isMacOS) {
          content = PlatformMenuBar(menus: _buildMenus(busy), child: content);
        } else {
          content = CallbackShortcuts(
            bindings: {
              for (var index = 0; index < _sectionTitles.length - 1; index++)
                SingleActivator(
                  LogicalKeyboardKey(0x00000000030 + index + 1),
                  control: true,
                ): () =>
                    _navigate(index),
              const SingleActivator(
                LogicalKeyboardKey.keyB,
                control: true,
                shift: true,
              ): () =>
                  _navigate(1),
              const SingleActivator(
                LogicalKeyboardKey.keyR,
                control: true,
                shift: true,
              ): () =>
                  _navigate(3),
              const SingleActivator(
                LogicalKeyboardKey.keyY,
                control: true,
              ): () =>
                  _navigate(4),
              const SingleActivator(LogicalKeyboardKey.keyR, control: true):
                  controller.requestRefresh,
              const SingleActivator(
                LogicalKeyboardKey.keyL,
                control: true,
              ): () {
                if (!busy) _lock();
              },
              const SingleActivator(
                LogicalKeyboardKey.keyL,
                control: true,
                shift: true,
              ): () {
                if (!busy) _lockAll();
              },
              const SingleActivator(
                LogicalKeyboardKey.comma,
                control: true,
              ): () =>
                  _navigate(_settingsIndex),
            },
            child: content,
          );
        }
        return content;
      },
    );
  }
}

class _Sidebar extends StatefulWidget {
  const _Sidebar({
    required this.controller,
    required this.index,
    required this.busy,
    required this.onSelect,
    required this.onWorkspace,
  });

  final AppController controller;
  final int index;
  final bool busy;
  final ValueChanged<int> onSelect;
  final VoidCallback onWorkspace;

  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  bool _workspaceHovered = false;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final profile = controller.profile;
    final targetName = profile == null ? '未配置' : p.basename(profile.targetDir);
    final workspaceName =
        controller.activeWorkspace?.name ?? profile?.name ?? targetName;
    final busy = widget.busy;

    return Container(
      width: 226,
      decoration: BoxDecoration(
        color: AppColors.sidebar,
        border: Border(
          right: BorderSide(color: AppColors.borderSoft, width: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MacWindowDragBar(
            child: SizedBox(height: Platform.isMacOS ? 44 : 12),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
            child: Tooltip(
              message: '切换或管理工作区',
              child: MouseRegion(
                cursor: busy
                    ? SystemMouseCursors.basic
                    : SystemMouseCursors.click,
                onEnter: (_) => setState(() => _workspaceHovered = true),
                onExit: (_) => setState(() => _workspaceHovered = false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: busy ? null : widget.onWorkspace,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _workspaceHovered && !busy
                          ? AppColors.text.withValues(alpha: 0.055)
                          : AppColors.surface.withValues(
                              alpha: AppColors.isDark ? 0.45 : 0.65,
                            ),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: AppColors.borderSoft,
                        width: 0.6,
                      ),
                    ),
                    child: Row(
                      children: [
                        const AppMark(size: 26),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                workspaceName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: busy
                                      ? AppColors.faint
                                      : AppColors.text,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                targetName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.faint,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          CupertinoIcons.chevron_up_chevron_down,
                          size: 13,
                          color: AppColors.faint,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const MacSidebarSectionHeader('备份库'),
          _NavItem(
            selected: widget.index == 0,
            icon: CupertinoIcons.square_grid_2x2,
            selectedIcon: CupertinoIcons.square_grid_2x2_fill,
            label: '概览',
            onTap: () => widget.onSelect(0),
          ),
          _NavItem(
            selected: widget.index == 1,
            icon: CupertinoIcons.cloud_upload,
            selectedIcon: CupertinoIcons.cloud_upload_fill,
            label: '备份',
            onTap: () => widget.onSelect(1),
          ),
          _NavItem(
            selected: widget.index == 2,
            icon: CupertinoIcons.clock,
            selectedIcon: CupertinoIcons.clock_fill,
            label: '历史',
            onTap: () => widget.onSelect(2),
          ),
          _NavItem(
            selected: widget.index == 3,
            icon: CupertinoIcons.arrow_counterclockwise,
            selectedIcon: CupertinoIcons.arrow_counterclockwise_circle_fill,
            label: '恢复',
            onTap: () => widget.onSelect(3),
          ),
          const MacSidebarSectionHeader('调度与维护'),
          _NavItem(
            selected: widget.index == 4,
            icon: CupertinoIcons.checkmark_shield,
            selectedIcon: CupertinoIcons.checkmark_shield_fill,
            label: '校验',
            onTap: () => widget.onSelect(4),
          ),
          _NavItem(
            selected: widget.index == 5,
            icon: CupertinoIcons.timer,
            selectedIcon: CupertinoIcons.timer_fill,
            label: '定时备份',
            badge: _ScheduleNavBadge(
              controller: controller,
              selected: widget.index == 5,
            ),
            onTap: () => widget.onSelect(5),
          ),
          _NavItem(
            selected: widget.index == 6,
            icon: CupertinoIcons.gear_alt,
            selectedIcon: CupertinoIcons.gear_alt_fill,
            label: '设置',
            onTap: () => widget.onSelect(6),
          ),
          const Spacer(),
          Divider(color: AppColors.borderSoft, height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 13),
            child: Row(
              children: [
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    color: AppColors.success,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'core ${controller.coreVersion ?? '—'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Menlo',
                      fontSize: 10,
                      color: AppColors.faint,
                    ),
                  ),
                ),
                Text(
                  'v$appVersion',
                  style: TextStyle(fontSize: 10, color: AppColors.faint),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MacToolbar extends StatelessWidget {
  const _MacToolbar({
    required this.title,
    required this.workspaceName,
    required this.busy,
    required this.unlockedCount,
    required this.onRefresh,
    required this.onLock,
    required this.onLockAll,
  });

  final String title;
  final String workspaceName;
  final bool busy;
  final int unlockedCount;
  final VoidCallback onRefresh;
  final VoidCallback onLock;
  final VoidCallback onLockAll;

  @override
  Widget build(BuildContext context) {
    return MacWindowDragBar(
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.toolbar,
          border: Border(
            bottom: BorderSide(color: AppColors.borderSoft, width: 0.6),
          ),
        ),
        child: Row(
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                '· $workspaceName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: AppColors.faint),
              ),
            ),
            const SizedBox(width: 12),
            MacToolbarButton(
              icon: CupertinoIcons.arrow_clockwise,
              tooltip: '刷新数据（⌘R）',
              onPressed: onRefresh,
            ),
            const SizedBox(width: 4),
            if (unlockedCount > 1)
              PopupMenuButton<String>(
                tooltip: busy
                    ? '命令运行中，暂不能锁定'
                    : '锁定（已有 $unlockedCount 个工作区解锁）',
                enabled: !busy,
                padding: EdgeInsets.zero,
                position: PopupMenuPosition.under,
                onSelected: (value) {
                  if (value == 'current') {
                    onLock();
                  } else if (value == 'all') {
                    onLockAll();
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'current',
                    child: Text('锁定当前工作区'),
                  ),
                  PopupMenuItem(
                    value: 'all',
                    child: Text('锁定全部工作区（$unlockedCount）'),
                  ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.lock,
                        size: 14.5,
                        color: busy ? AppColors.faint : AppColors.muted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '锁定',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: busy ? AppColors.faint : AppColors.text,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        CupertinoIcons.chevron_down,
                        size: 11,
                        color: AppColors.faint,
                      ),
                    ],
                  ),
                ),
              )
            else
              MacToolbarButton(
                icon: CupertinoIcons.lock,
                label: '锁定',
                tooltip: busy ? '命令运行中，暂不能锁定' : '锁定工作区',
                onPressed: busy ? null : onLock,
              ),
          ],
        ),
      ),
    );
  }
}

class _ScheduleNavBadge extends StatelessWidget {
  const _ScheduleNavBadge({
    required this.controller,
    this.selected = false,
  });

  final AppController controller;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    if (controller.scheduledBackupRunning) {
      return Container(
        width: 6.5,
        height: 6.5,
        decoration: BoxDecoration(
          color: selected ? AppColors.onAccent : AppColors.blue,
          shape: BoxShape.circle,
        ),
      );
    }
    final enabledCount = controller.enabledScheduleCount;
    if (enabledCount == 0) return const SizedBox.shrink();
    final armedCount = controller.armedScheduleCount;
    if (enabledCount > armedCount) {
      return _countBadge(
        '$armedCount/$enabledCount',
        selected ? AppColors.onAccent : AppColors.amber,
      );
    }
    if (controller.workspaces.length > 1) {
      return _countBadge(
        '$armedCount/$enabledCount',
        selected ? AppColors.onAccent : AppColors.success,
      );
    }
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(
        color: selected ? AppColors.onAccent : AppColors.success,
        shape: BoxShape.circle,
      ),
    );
  }

  Widget _countBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: selected
            ? AppColors.onAccent.withValues(alpha: 0.18)
            : color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.selected,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.onTap,
    this.badge,
  });

  final bool selected;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 32,
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.accent
                : (_hovered
                      ? AppColors.text.withValues(alpha: 0.05)
                      : Colors.transparent),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              Icon(
                selected ? widget.selectedIcon : widget.icon,
                size: 15.5,
                color: selected ? AppColors.onAccent : AppColors.muted,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? AppColors.onAccent : AppColors.text,
                  ),
                ),
              ),
              ?widget.badge,
            ],
          ),
        ),
      ),
    );
  }
}

class _TargetLockBanner extends StatelessWidget {
  const _TargetLockBanner({required this.onDiagnose});

  final VoidCallback onDiagnose;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.warningSurface,
        border: Border(
          bottom: BorderSide(color: AppColors.warningBorder, width: 0.6),
        ),
      ),
      child: Row(
        children: [
          Icon(
            CupertinoIcons.exclamationmark_triangle_fill,
            size: 14,
            color: AppColors.amber,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '检测到 TargetDir 写锁：上次写入可能被中断。确认没有其他进程后，在设置中诊断。',
              style: TextStyle(fontSize: 11.5, color: AppColors.amber),
            ),
          ),
          TextButton(onPressed: onDiagnose, child: const Text('诊断')),
        ],
      ),
    );
  }
}

class _BusyBar extends StatelessWidget {
  const _BusyBar({required this.label, required this.onCancel});

  final String label;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        border: Border(
          bottom: BorderSide(color: AppColors.borderSoft, width: 0.6),
        ),
      ),
      child: Row(
        children: [
          const MacSpinner(size: 14),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              '$label · 所有命令严格串行',
              style: TextStyle(fontSize: 11.5, color: AppColors.muted),
            ),
          ),
          TextButton(onPressed: onCancel, child: const Text('取消')),
        ],
      ),
    );
  }
}

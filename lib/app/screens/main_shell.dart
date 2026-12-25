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
import '../widgets/software_update.dart';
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
  bool _sidebarVisible = true;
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
              ? '退出会取消当前命令。写入被中断时可能在备份目录留下写锁。'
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
    if (!busy && widget.controller.queue.isBusy) return;
    await widget.controller.quit(force: busy);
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
            label: '检查更新…',
            onSelected: () => showSoftwareUpdate(context, controller),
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
          '应用会停止当前任务。写入被中断时可能在备份目录留下写锁；'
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
              if (_sidebarVisible)
                _Sidebar(
                  controller: controller,
                  index: _index,
                  onSelect: _navigate,
                ),
              Expanded(
                child: Column(
                  children: [
                    _MacToolbar(
                      sidebarVisible: _sidebarVisible,
                      onToggleSidebar: () =>
                          setState(() => _sidebarVisible = !_sidebarVisible),
                      onWorkspace: _openWorkspaceSwitcher,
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

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.controller,
    required this.index,
    required this.onSelect,
  });

  final AppController controller;
  final int index;
  final ValueChanged<int> onSelect;

  static const _icons = [
    (CupertinoIcons.square_grid_2x2, CupertinoIcons.square_grid_2x2_fill),
    (CupertinoIcons.cloud_upload, CupertinoIcons.cloud_upload_fill),
    (CupertinoIcons.clock, CupertinoIcons.clock_fill),
    (
      CupertinoIcons.arrow_counterclockwise,
      CupertinoIcons.arrow_counterclockwise_circle_fill,
    ),
    (CupertinoIcons.checkmark_shield, CupertinoIcons.checkmark_shield_fill),
    (CupertinoIcons.timer, CupertinoIcons.timer_fill),
    (CupertinoIcons.gear_alt, CupertinoIcons.gear_alt_fill),
  ];

  Widget _item(int i) {
    final selected = i == index;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Semantics(
        selected: selected,
        child: MacAction(
          onPressed: () => onSelect(i),
          background: selected
              ? AppColors.accent.withValues(
                  alpha: AppColors.isDark ? 0.18 : 0.1,
                )
              : null,
          radius: 9,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(
                  selected ? _icons[i].$2 : _icons[i].$1,
                  size: 17,
                  color: selected ? AppColors.accent : AppColors.muted,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    _MainShellState._sectionTitles[i],
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: selected
                          ? (AppColors.isDark
                                ? AppColors.accent
                                : AppColors.accentDeep)
                          : AppColors.text,
                    ),
                  ),
                ),
                if (i == 5) _ScheduleNavBadge(controller: controller),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 212,
      decoration: BoxDecoration(
        color: AppColors.sidebar,
        border: Border(
          right: BorderSide(color: AppColors.borderSoft, width: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MacWindowDragBar(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                Platform.isMacOS ? 50 : 22,
                12,
                8,
              ),
              child: Tooltip(
                message: 'v$appVersion · core ${controller.coreVersion ?? '—'}',
                child: Row(
                  children: [
                    const AppMark(size: 30),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        appName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              primary: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const MacSidebarSectionHeader('备份库'),
                  for (var i = 0; i < 4; i++) _item(i),
                  const MacSidebarSectionHeader('维护'),
                  _item(4),
                  _item(5),
                ],
              ),
            ),
          ),
          UpdateButton(controller: controller, onlyWhenAvailable: true),
          const Divider(indent: 20, endIndent: 20),
          const SizedBox(height: 8),
          _item(6),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _MacToolbar extends StatelessWidget {
  const _MacToolbar({
    required this.sidebarVisible,
    required this.onToggleSidebar,
    required this.onWorkspace,
    required this.workspaceName,
    required this.busy,
    required this.unlockedCount,
    required this.onRefresh,
    required this.onLock,
    required this.onLockAll,
  });

  final bool sidebarVisible;
  final VoidCallback onToggleSidebar;
  final VoidCallback onWorkspace;
  final String workspaceName;
  final bool busy;
  final int unlockedCount;
  final VoidCallback onRefresh;
  final VoidCallback onLock;
  final VoidCallback onLockAll;

  @override
  Widget build(BuildContext context) {
    return MacWindowDragBar(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          !sidebarVisible && Platform.isMacOS ? 84 : 18,
          10,
          20,
          4,
        ),
        child: Row(
          children: [
            MacToolbarButton(
              icon: CupertinoIcons.sidebar_left,
              iconSize: 19,
              tooltip: sidebarVisible ? '隐藏侧边栏' : '显示侧边栏',
              onPressed: onToggleSidebar,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: MacAction(
                  onPressed: busy ? null : onWorkspace,
                  tooltip: '切换或管理工作区',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 7,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.folder_fill,
                          size: 17,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            workspaceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          CupertinoIcons.chevron_down,
                          size: 12,
                          color: AppColors.faint,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            MacToolbarButton(
              icon: CupertinoIcons.arrow_clockwise,
              tooltip: Platform.isMacOS ? '刷新数据（⌘R）' : '刷新数据（Ctrl+R）',
              onPressed: onRefresh,
            ),
            const SizedBox(width: 6),
            const SizedBox(height: 16, child: VerticalDivider(width: 1)),
            const SizedBox(width: 6),
            if (unlockedCount > 1)
              PopupMenuButton<String>(
                tooltip: busy ? '命令运行中，暂不能锁定' : '锁定（已有 $unlockedCount 个工作区解锁）',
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
                  const PopupMenuItem(value: 'current', child: Text('锁定当前工作区')),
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
  const _ScheduleNavBadge({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final total = controller.enabledScheduleCount;
    final armed = controller.armedScheduleCount;
    if (controller.scheduledBackupRunning) return const MacSpinner(size: 13);
    if (total == 0) return const SizedBox.shrink();
    final color = total > armed ? AppColors.amber : AppColors.success;
    if (total > armed || controller.workspaces.length > 1) {
      return Text(
        '$armed/$total',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: color,
        ),
      );
    }
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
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
              '检测到备份目录写锁：上次写入可能被中断。确认没有其他进程后，在设置中诊断。',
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
              label,
              style: TextStyle(fontSize: 11.5, color: AppColors.muted),
            ),
          ),
          TextButton(onPressed: onCancel, child: const Text('取消')),
        ],
      ),
    );
  }
}

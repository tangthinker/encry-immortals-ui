import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'app_controller.dart';
import 'app_info.dart';

const String trayChannelName = 'dev.tangthinker.encry_immortals/tray';

abstract final class TrayMenuAction {
  static const String show = 'show';
  static const String toggleDockIcon = 'toggle_dock_icon';
  static const String status = 'status';
  static const String lockAll = 'lock_all';
  static const String quit = 'quit';
}

class TrayMenuItem {
  const TrayMenuItem.action({
    required this.id,
    required this.label,
    this.enabled = true,
  }) : isSeparator = false;

  const TrayMenuItem.status({
    required this.id,
    required this.label,
  }) : enabled = false,
       isSeparator = false;

  const TrayMenuItem.separator()
    : id = '',
      label = '',
      enabled = false,
      isSeparator = true;

  final String id;
  final String label;
  final bool enabled;
  final bool isSeparator;

  Map<String, Object?> toMap() {
    if (isSeparator) {
      return const {'type': 'separator'};
    }
    return {
      'type': 'item',
      'id': id,
      'label': label,
      'enabled': enabled,
    };
  }
}

class TrayViewState {
  const TrayViewState({
    required this.visible,
    required this.tooltip,
    required this.items,
    this.showDockIcon = true,
  });

  final bool visible;
  final String tooltip;
  final List<TrayMenuItem> items;
  final bool showDockIcon;

  Map<String, Object?> toMap() => {
    'visible': visible,
    'tooltip': tooltip,
    'items': [for (final item in items) item.toMap()],
    'showDockIcon': showDockIcon,
  };
}

String _resolveStatusText(AppController controller) {
  if (controller.scheduledBackupRunning) {
    final runningId = controller.runningScheduledWorkspaceId;
    final wsName = runningId == null
        ? null
        : controller.scheduleStateFor(runningId)?.name;
    return wsName == null ? '正在执行定时备份…' : '正在定时备份 · $wsName';
  }
  if (controller.queue.isBusy) {
    final label = controller.queue.currentLabel;
    return (label == null || label.isEmpty) ? '正在执行命令…' : '执行中 · $label';
  }
  if (controller.phase == AppPhase.failed) {
    return '启动异常 · 请打开主窗口查看';
  }
  if (controller.phase == AppPhase.onboarding) {
    return '尚未配置工作区';
  }
  final unlocked = controller.unlockedWorkspaceCount;
  final armed = controller.armedScheduleCount;
  final enabled = controller.enabledScheduleCount;
  if (unlocked > 0) {
    if (armed > 0) {
      return enabled > armed
          ? '已解锁 $unlocked 个工作区 · $armed/$enabled 个定时待命'
          : '已解锁 $unlocked 个工作区 · $armed 个定时待命';
    }
    if (enabled > 0) {
      return '已解锁 $unlocked 个工作区 · $enabled 个定时待解锁';
    }
    return '已解锁 $unlocked 个工作区 · 后台待命';
  }
  return enabled > 0 ? '全部已锁定 · $enabled 个定时待解锁' : '已锁定 · 后台待命';
}

TrayViewState buildTrayViewState(
  AppController controller, {
  bool? supportsDockToggle,
}) {
  final includeDockToggle = supportsDockToggle ?? Platform.isMacOS;
  final visible =
      controller.minimizeToTrayOnClose &&
      controller.phase != AppPhase.starting &&
      controller.phase != AppPhase.alreadyRunning;
  final effectiveShowDockIcon =
      !includeDockToggle || !visible || controller.showDockIcon;
  final statusText = _resolveStatusText(controller);
  final unlocked = controller.unlockedWorkspaceCount;
  final items = <TrayMenuItem>[
    const TrayMenuItem.action(id: TrayMenuAction.show, label: '显示主窗口'),
    if (includeDockToggle)
      TrayMenuItem.action(
        id: TrayMenuAction.toggleDockIcon,
        label: controller.showDockIcon ? '隐藏任务栏图标' : '显示任务栏图标',
      ),
    const TrayMenuItem.separator(),
    TrayMenuItem.status(id: TrayMenuAction.status, label: statusText),
    if (unlocked > 0) ...[
      const TrayMenuItem.separator(),
      TrayMenuItem.action(
        id: TrayMenuAction.lockAll,
        label: unlocked > 1 ? '锁定全部工作区（$unlocked）' : '锁定当前工作区',
        enabled: !controller.queue.isBusy,
      ),
    ],
    const TrayMenuItem.separator(),
    TrayMenuItem.action(
      id: TrayMenuAction.quit,
      label: controller.updates.installOnQuit && controller.canRestartForUpdate
          ? '退出并安装 v${controller.updates.release!.version}'
          : '退出 $appName',
    ),
  ];
  return TrayViewState(
    visible: visible,
    tooltip: '$appName · $statusText',
    items: List.unmodifiable(items),
    showDockIcon: effectiveShowDockIcon,
  );
}

/// 同步应用状态到系统托盘/菜单栏图标，并分派托盘点击与菜单动作。
class AppTrayController {
  AppTrayController({
    required this.controller,
    required this.onShowWindow,
    required this.onQuitRequested,
    MethodChannel? channel,
    bool? supported,
    bool? supportsDockToggle,
  }) : _channel = channel ?? const MethodChannel(trayChannelName),
       _supported = supported ?? (Platform.isMacOS || Platform.isWindows),
       _supportsDockToggle = supportsDockToggle ?? Platform.isMacOS;

  final AppController controller;
  final Future<void> Function() onShowWindow;
  final Future<void> Function() onQuitRequested;
  final MethodChannel _channel;
  final bool _supported;
  final bool _supportsDockToggle;

  bool _initialized = false;
  bool _disposed = false;
  bool _unsupported = false;
  bool _isAvailable = false;
  bool _syncRequested = false;
  Future<void>? _activeSync;
  String? _lastPayloadJson;

  /// 原生托盘图标当前是否已成功注册且可见。
  bool get isAvailable => _isAvailable;

  Future<void> initialize() async {
    if (!_supported || _initialized || _disposed) return;
    _initialized = true;
    _channel.setMethodCallHandler(_handleMethodCall);
    controller.addListener(_scheduleSync);
    controller.queue.addListener(_scheduleSync);
    controller.updates.addListener(_scheduleSync);
    await syncNow();
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    if (_disposed) return;
    switch (call.method) {
      case 'onTrayClick':
        await onShowWindow();
      case 'onMenuItemClick':
        switch (call.arguments) {
          case TrayMenuAction.show:
            await onShowWindow();
          case TrayMenuAction.toggleDockIcon:
            try {
              await controller.setShowDockIcon(!controller.showDockIcon);
            } catch (_) {
              // 保存失败时 AppController 已回滚内存状态并触发重新同步。
            }
          case TrayMenuAction.lockAll:
            controller.lockAll();
          case TrayMenuAction.quit:
            await onQuitRequested();
        }
    }
  }

  void _scheduleSync() {
    unawaited(syncNow());
  }

  Future<void> syncNow() {
    if (!_initialized || _disposed || _unsupported) {
      return Future<void>.value();
    }
    _syncRequested = true;
    final active = _activeSync;
    if (active != null) {
      return active;
    }
    final completer = Completer<void>();
    _activeSync = completer.future;
    Future<void>.microtask(() async {
      try {
        await _drainSync();
      } finally {
        _activeSync = null;
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });
    return completer.future;
  }

  Future<void> _drainSync() async {
    while (_syncRequested && !_disposed && !_unsupported) {
      _syncRequested = false;
      final state = buildTrayViewState(
        controller,
        supportsDockToggle: _supportsDockToggle,
      );
      final payload = state.toMap();
      final encoded = jsonEncode(payload);
      if (encoded == _lastPayloadJson) continue;
      try {
        final ok = await _channel.invokeMethod<bool>('configure', payload);
        if (_disposed) break;
        _lastPayloadJson = encoded;
        _isAvailable = state.visible && (ok ?? true);
      } on MissingPluginException {
        _unsupported = true;
        _isAvailable = false;
        break;
      } catch (_) {
        _isAvailable = false;
      }
    }
  }

  Future<void> disposeTray() async {
    if (_disposed) return;
    _disposed = true;
    _isAvailable = false;
    if (_initialized) {
      controller.removeListener(_scheduleSync);
      controller.queue.removeListener(_scheduleSync);
      controller.updates.removeListener(_scheduleSync);
      _channel.setMethodCallHandler(null);
    }
    await _activeSync?.timeout(const Duration(milliseconds: 500), onTimeout: () {});
    if (_supported && _initialized && !_unsupported) {
      try {
        await _channel
            .invokeMethod<void>('dispose')
            .timeout(const Duration(milliseconds: 500));
      } catch (_) {
        // 退出时原生通道可能已卸载，忽略清理错误。
      }
    }
  }
}

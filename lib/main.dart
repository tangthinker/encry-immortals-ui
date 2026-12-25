import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'app/app_controller.dart';
import 'app/app_tray.dart';
import 'app/app_updates.dart';
import 'app/theme.dart';
import 'app/window_title.dart';
import 'core/app_paths.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final paths = AppPaths.resolve();
  final controller = AppController(paths: paths);
  final navigatorKey = GlobalKey<NavigatorState>();
  final quitCoordinator = _QuitCoordinator(controller, navigatorKey);
  if (Platform.isMacOS) WidgetsBinding.instance.addObserver(quitCoordinator);
  final tray = AppTrayController(
    controller: controller,
    onShowWindow: showAppWindow,
    onQuitRequested: () => quitCoordinator.requestQuit(fromTray: true),
  );
  controller.onBeforeQuit = tray.disposeTray;
  controller.onAutomaticUpdateError = quitCoordinator.showUpdateError;
  runApp(EncryImmortalsApp(controller: controller, navigatorKey: navigatorKey));
  unawaited(controller.initialize());
  unawaited(tray.initialize());
  unawaited(_configureWindow(controller, tray, quitCoordinator));
}

Future<void> _configureWindow(
  AppController controller,
  AppTrayController tray,
  _QuitCoordinator quitCoordinator,
) async {
  try {
    await initAppWindow();
    final options = WindowOptions(
      size: const Size(1240, 840),
      minimumSize: const Size(1000, 680),
      center: true,
      title: 'Encry Immortals',
      titleBarStyle: Platform.isMacOS
          ? TitleBarStyle.hidden
          : TitleBarStyle.normal,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    await windowManager.setPreventClose(true);
    windowManager.addListener(_CloseGuard(controller, tray, quitCoordinator));
  } catch (_) {
    // 窗口插件不可用时仍可运行；单实例锁仍由 AppController 保证。
  }
}

class _CloseGuard extends WindowListener {
  _CloseGuard(this.controller, this.tray, this.quitCoordinator);

  final AppController controller;
  final AppTrayController tray;
  final _QuitCoordinator quitCoordinator;

  @override
  void onWindowClose() async {
    if (controller.updates.stage == UpdateStage.installing) return;
    if (controller.phase != AppPhase.starting &&
        controller.phase != AppPhase.alreadyRunning &&
        controller.minimizeToTrayOnClose &&
        tray.isAvailable) {
      await hideAppWindow();
      return;
    }
    await quitCoordinator.requestQuit();
  }
}

class _QuitCoordinator with WidgetsBindingObserver {
  _QuitCoordinator(this.controller, this.navigatorKey);

  final AppController controller;
  final GlobalKey<NavigatorState> navigatorKey;
  bool _dialogOpen = false;

  // 例如 macOS 程序坞的“退出”，不会经过窗口的关闭回调。
  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await requestQuit(fromTray: true);
    return AppExitResponse.cancel;
  }

  Future<void> showUpdateError(String message) async {
    await showAppWindow();
    final context = navigatorKey.currentState?.overlay?.context;
    if (context == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('未能安装更新'),
        content: Text('$message\n当前版本已保留，下次启动时将重新检查。'),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('退出应用'),
          ),
        ],
      ),
    );
  }

  Future<void> requestQuit({bool fromTray = false}) async {
    if (controller.updates.stage == UpdateStage.installing) return;
    if (!controller.queue.isBusy) {
      await controller.quit();
      return;
    }
    if (fromTray) {
      await showAppWindow();
    }
    if (_dialogOpen) return;
    final context = navigatorKey.currentState?.overlay?.context;
    if (context == null || !context.mounted) return;
    _dialogOpen = true;
    try {
      final quit = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('命令仍在运行，退出？'),
          content: const Text(
            '退出会取消当前 sidecar。写入被中断时可能留下 TargetDir 写锁，'
            '下次备份可能需要 --break-lock。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('继续等待'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('取消并退出'),
            ),
          ],
        ),
      );
      if (quit == true) {
        await controller.quit(force: true);
      }
    } finally {
      _dialogOpen = false;
    }
  }
}

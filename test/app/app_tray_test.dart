import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:encry_immortals_ui/app/app_controller.dart';
import 'package:encry_immortals_ui/app/app_info.dart';
import 'package:encry_immortals_ui/app/app_tray.dart';
import 'package:encry_immortals_ui/app/screens/settings_page.dart';
import 'package:encry_immortals_ui/app/theme.dart';
import 'package:encry_immortals_ui/core/app_paths.dart';
import 'package:encry_immortals_ui/core/app_preferences.dart';
import 'package:encry_immortals_ui/core/backup_schedule.dart';
import 'package:encry_immortals_ui/core/core_gateway.dart';
import 'package:encry_immortals_ui/core/core_locator.dart';
import 'package:encry_immortals_ui/core/core_process.dart';
import 'package:encry_immortals_ui/core/core_runtime.dart';
import 'package:encry_immortals_ui/core/profile.dart';
import 'package:encry_immortals_ui/core/profile_store.dart';
import 'package:encry_immortals_ui/core/workspace_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../core/support/fake_core_process.dart';

class _HookedProcess extends FakeCoreProcess {
  _HookedProcess(this._onClosed);

  final Future<void> Function() _onClosed;

  @override
  Future<void> closeStdin() async {
    await super.closeStdin();
    await _onClosed();
  }
}

class _TrayFakeLauncher implements CoreProcessLauncher {
  Completer<void>? backupBlocker;

  @override
  Future<CoreProcess> launch(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    late _HookedProcess process;
    process = _HookedProcess(() async {
      if (arguments.contains('status')) {
        process.emitStdout(
          jsonEncode({
            'schema': 1,
            'vault_id': 'v1',
            'last_seq': 0,
            'packs': {'local': 0, 'referenced': 0, 'orphan': 0, 'missing': 0},
            'bytes': {'pack_total': 0, 'logical_source': 0},
            'verified': true,
            'warnings': const <String>[],
          }),
        );
        await process.finish(0);
        return;
      }
      if (arguments.contains('log')) {
        process.emitStdout('[]');
        await process.finish(0);
        return;
      }
      if (arguments.contains('backup')) {
        final blocker = backupBlocker;
        if (blocker != null) {
          await blocker.future;
        }
        process.emitStdout(
          jsonEncode({
            'seq': 1,
            'changed': true,
            'dry_run': false,
            'plain_bytes': 128,
            'pack_bytes': 64,
          }),
        );
        await process.finish(0);
        return;
      }
      await process.finish(0);
    });
    return process;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late AppPaths paths;
  late _TrayFakeLauncher launcher;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('eimmortal_tray_test_');
    paths = AppPaths(root: p.join(temp.path, 'app'));
    await paths.ensure();
    launcher = _TrayFakeLauncher();
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  CoreRuntime makeRuntime() {
    final binary = CoreBinary(
      path: p.join(temp.path, 'eimmortal'),
      source: CoreBinarySource.development,
    );
    File(binary.path).writeAsStringSync('');
    return CoreRuntime(
      binary: binary,
      integrity: const CoreIntegrityResult(
        status: CoreIntegrityStatus.notPinned,
        actualSha256: 'deadbeef',
        expectedSha256: null,
      ),
      version: '0.1.0-dev',
      gateway: CoreGateway(binary: binary, launcher: launcher),
    );
  }

  Future<WorkspaceInfo> addWorkspace(
    WorkspaceStore store,
    String id,
    String name, {
    BackupSchedule schedule = const BackupSchedule(),
  }) async {
    if (store.workspaces.isNotEmpty) {
      await store.beginDraft();
    }
    final wsPaths = store.activePaths!;
    Directory(wsPaths.vaultDir).createSync(recursive: true);
    File(p.join(wsPaths.vaultDir, 'vault.meta')).writeAsStringSync('{}');
    final source = Directory(p.join(temp.path, 'src_$id'))..createSync();
    final target = Directory(p.join(temp.path, 'dst_$id'))..createSync();
    final profile = Profile(
      id: id,
      name: name,
      mode: ProfileMode.created,
      sourceRoot: source.path,
      targetDir: target.path,
      vaultDir: wsPaths.vaultDir,
      configPath: wsPaths.configFile,
      createdAt: DateTime.utc(2026, 1, 1),
      schedule: schedule,
    );
    await ProfileStore(wsPaths).saveWithConfig(profile);
    await store.commitDraft(profile);
    return store.activeWorkspace!;
  }

  test('buildTrayViewState 根据运行阶段与工作区状态生成菜单', () async {
    var fakeNow = DateTime(2026, 10, 24, 9, 0);
    final store = WorkspaceStore(paths);
    await store.initialize();
    final wsAlpha = await addWorkspace(
      store,
      'ws-alpha',
      '工作区 Alpha',
      schedule: BackupSchedule(
        mode: BackupScheduleMode.daily,
        hour: 10,
        minute: 0,
        nextRunAt: fakeNow.add(const Duration(hours: 1)),
      ),
    );
    final wsBeta = await addWorkspace(store, 'ws-beta', '工作区 Beta');
    await store.switchTo(wsBeta.id);

    final controller = AppController(
      paths: paths,
      runtimeLoader: () async => makeRuntime(),
      clock: () => fakeNow,
      acquireInstanceLock: false,
    );
    addTearDown(controller.dispose);

    // starting 阶段不显示托盘
    var view = buildTrayViewState(controller);
    expect(view.visible, isFalse);

    await controller.initialize();
    // locked 阶段显示托盘与定时待解锁计数，不含锁定按钮
    view = buildTrayViewState(controller);
    expect(view.visible, isTrue);
    expect(view.tooltip, '$appName · 全部已锁定 · 1 个定时待解锁');
    expect(
      view.items.any((item) => item.id == TrayMenuAction.lockAll),
      isFalse,
    );
    expect(
      view.items.firstWhere((item) => item.id == TrayMenuAction.status).label,
      '全部已锁定 · 1 个定时待解锁',
    );

    // 解锁 1 个工作区
    await controller.unlock('pw-1');
    view = buildTrayViewState(controller);
    expect(
      view.items.firstWhere((item) => item.id == TrayMenuAction.status).label,
      '已解锁 1 个工作区 · 1 个定时待解锁',
    );
    final lockOne = view.items.firstWhere(
      (item) => item.id == TrayMenuAction.lockAll,
    );
    expect(lockOne.label, '锁定当前工作区');
    expect(lockOne.enabled, isTrue);

    // 解锁第 2 个（带定时）工作区
    await controller.switchWorkspace(wsAlpha.id);
    await controller.unlock('pw-2');
    view = buildTrayViewState(controller);
    expect(
      view.items.firstWhere((item) => item.id == TrayMenuAction.status).label,
      '已解锁 2 个工作区 · 1 个定时待命',
    );
    final lockTwo = view.items.firstWhere(
      (item) => item.id == TrayMenuAction.lockAll,
    );
    expect(lockTwo.label, '锁定全部工作区（2）');
    expect(lockTwo.enabled, isTrue);

    // 队列忙碌时锁定按钮禁用且状态展示当前任务
    final gate = Completer<void>();
    launcher.backupBlocker = gate;
    final backupFuture = controller.session!.backup(queueLabel: '立即备份 · Alpha');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    view = buildTrayViewState(controller);
    expect(
      view.items.firstWhere((item) => item.id == TrayMenuAction.status).label,
      '执行中 · 立即备份 · Alpha',
    );
    expect(
      view.items.firstWhere((item) => item.id == TrayMenuAction.lockAll).enabled,
      isFalse,
    );
    gate.complete();
    await backupFuture;

    // 正在执行定时备份时优先展示定时备份状态
    await controller.updateBackupScheduleFor(
      wsAlpha.id,
      const BackupSchedule(
        mode: BackupScheduleMode.interval,
        intervalMinutes: 10,
      ),
    );
    final scheduleGate = Completer<void>();
    launcher.backupBlocker = scheduleGate;
    fakeNow = fakeNow.add(const Duration(minutes: 15));
    final scheduleFuture = controller.checkScheduledBackupsNow();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    view = buildTrayViewState(controller);
    expect(
      view.items.firstWhere((item) => item.id == TrayMenuAction.status).label,
      '正在定时备份 · 工作区 Alpha',
    );
    expect(
      view.items.firstWhere((item) => item.id == TrayMenuAction.lockAll).enabled,
      isFalse,
    );
    scheduleGate.complete();
    launcher.backupBlocker = null;
    await scheduleFuture;

    // 关闭托盘开关后 visible 为 false
    await controller.setMinimizeToTrayOnClose(false);
    expect(buildTrayViewState(controller).visible, isFalse);
  });

  test('buildTrayViewState 在 macOS 模式下提供任务栏图标切换与安全兜底', () async {
    final store = WorkspaceStore(paths);
    await store.initialize();
    await addWorkspace(store, 'ws-dock', '主库');

    final controller = AppController(
      paths: paths,
      runtimeLoader: () async => makeRuntime(),
      acquireInstanceLock: false,
    );
    addTearDown(controller.dispose);

    // starting 阶段托盘不可见，强制显示任务栏图标
    var macView = buildTrayViewState(controller, supportsDockToggle: true);
    expect(macView.visible, isFalse);
    expect(macView.showDockIcon, isTrue);

    await controller.initialize();
    macView = buildTrayViewState(controller, supportsDockToggle: true);
    expect(macView.visible, isTrue);
    expect(macView.showDockIcon, isTrue);
    final hideItem = macView.items.firstWhere(
      (item) => item.id == TrayMenuAction.toggleDockIcon,
    );
    expect(hideItem.label, '隐藏任务栏图标');
    expect(hideItem.enabled, isTrue);

    // 隐藏任务栏图标后文案切换为“显示任务栏图标”，且队列忙碌时仍可操作
    await controller.setShowDockIcon(false);
    final gate = Completer<void>();
    launcher.backupBlocker = gate;
    await controller.unlock('pw');
    final backupFuture = controller.session!.backup(queueLabel: '备份中');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    macView = buildTrayViewState(controller, supportsDockToggle: true);
    expect(macView.showDockIcon, isFalse);
    final showItem = macView.items.firstWhere(
      (item) => item.id == TrayMenuAction.toggleDockIcon,
    );
    expect(showItem.label, '显示任务栏图标');
    expect(showItem.enabled, isTrue);
    gate.complete();
    launcher.backupBlocker = null;
    await backupFuture;

    // 非 macOS 模式不显示任务栏切换项，且 showDockIcon 保持为 true
    final nonMacView = buildTrayViewState(controller, supportsDockToggle: false);
    expect(
      nonMacView.items.any((item) => item.id == TrayMenuAction.toggleDockIcon),
      isFalse,
    );
    expect(nonMacView.showDockIcon, isTrue);

    // 关闭托盘驻留时即使偏好为隐藏，也必须强制显示任务栏图标避免无入口
    await controller.setMinimizeToTrayOnClose(false);
    macView = buildTrayViewState(controller, supportsDockToggle: true);
    expect(macView.visible, isFalse);
    expect(macView.showDockIcon, isTrue);
  });

  test('AppTrayController 响应任务栏图标菜单切换并持久化', () async {
    final store = WorkspaceStore(paths);
    await store.initialize();
    await addWorkspace(store, 'ws-dock-ctrl', '主库');

    final controller = AppController(
      paths: paths,
      runtimeLoader: () async => makeRuntime(),
      acquireInstanceLock: false,
    );
    addTearDown(controller.dispose);
    await controller.initialize();

    const channel = MethodChannel(trayChannelName);
    final configurePayloads = <Map<Object?, Object?>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'configure') {
            configurePayloads.add(call.arguments as Map<Object?, Object?>);
          }
          return true;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final tray = AppTrayController(
      controller: controller,
      channel: channel,
      supported: true,
      supportsDockToggle: true,
      onShowWindow: () async {},
      onQuitRequested: () async {},
    );
    await tray.initialize();
    expect(configurePayloads.last['showDockIcon'], isTrue);

    // 隐藏任务栏图标
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          trayChannelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onMenuItemClick', TrayMenuAction.toggleDockIcon),
          ),
          (_) {},
        );
    await tray.syncNow();
    expect(controller.showDockIcon, isFalse);
    expect((await AppPreferencesStore(paths).load()).showDockIcon, isFalse);
    expect(configurePayloads.last['showDockIcon'], isFalse);
    final hiddenItems = (configurePayloads.last['items'] as List<Object?>)
        .cast<Map<Object?, Object?>>();
    expect(
      hiddenItems.firstWhere(
        (item) => item['id'] == TrayMenuAction.toggleDockIcon,
      )['label'],
      '显示任务栏图标',
    );

    // 再次点击恢复显示
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          trayChannelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onMenuItemClick', TrayMenuAction.toggleDockIcon),
          ),
          (_) {},
        );
    await tray.syncNow();
    expect(controller.showDockIcon, isTrue);
    expect((await AppPreferencesStore(paths).load()).showDockIcon, isTrue);
    expect(configurePayloads.last['showDockIcon'], isTrue);
    final shownItems = (configurePayloads.last['items'] as List<Object?>)
        .cast<Map<Object?, Object?>>();
    expect(
      shownItems.firstWhere(
        (item) => item['id'] == TrayMenuAction.toggleDockIcon,
      )['label'],
      '隐藏任务栏图标',
    );

    // 在隐藏状态下关闭托盘驻留，原生必须收到 visible=false 且 showDockIcon=true
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          trayChannelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onMenuItemClick', TrayMenuAction.toggleDockIcon),
          ),
          (_) {},
        );
    await tray.syncNow();
    expect(controller.showDockIcon, isFalse);
    await controller.setMinimizeToTrayOnClose(false);
    await tray.syncNow();
    expect(configurePayloads.last['visible'], isFalse);
    expect(configurePayloads.last['showDockIcon'], isTrue);

    await tray.disposeTray();
  });

  test('AppTrayController 同步状态、去重、响应原生事件并安全释放', () async {
    final store = WorkspaceStore(paths);
    await store.initialize();
    await addWorkspace(store, 'ws-1', '主库');

    final controller = AppController(
      paths: paths,
      runtimeLoader: () async => makeRuntime(),
      acquireInstanceLock: false,
    );
    addTearDown(controller.dispose);
    await controller.initialize();
    final outcome = await controller.unlock('pw');
    expect(outcome.success, isTrue, reason: outcome.message);
    expect(controller.phase, AppPhase.unlocked);
    expect(controller.unlockedWorkspaceCount, 1);

    const channel = MethodChannel(trayChannelName);
    final recordedCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          recordedCalls.add(call);
          return true;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    var shownCount = 0;
    var quitCount = 0;
    final tray = AppTrayController(
      controller: controller,
      channel: channel,
      supported: true,
      onShowWindow: () async => shownCount++,
      onQuitRequested: () async => quitCount++,
    );
    await tray.initialize();
    expect(tray.isAvailable, isTrue);
    expect(
      recordedCalls.where((c) => c.method == 'configure'),
      hasLength(1),
    );

    // 相同状态触发 syncNow 不应重复调用原生 configure
    await tray.syncNow();
    expect(
      recordedCalls.where((c) => c.method == 'configure'),
      hasLength(1),
    );

    // 模拟原生托盘单击
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          trayChannelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onTrayClick'),
          ),
          (_) {},
        );
    expect(shownCount, 1);

    // 模拟菜单项点击：显示主窗口
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          trayChannelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onMenuItemClick', TrayMenuAction.show),
          ),
          (_) {},
        );
    expect(shownCount, 2);

    // 模拟菜单项点击：锁定工作区，触发状态变更重新 configure
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          trayChannelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onMenuItemClick', TrayMenuAction.lockAll),
          ),
          (_) {},
        );
    await tray.syncNow();
    expect(controller.unlockedWorkspaceCount, 0);
    expect(controller.phase, AppPhase.locked);
    expect(
      recordedCalls.where((c) => c.method == 'configure').length,
      greaterThanOrEqualTo(2),
    );

    // 模拟菜单项点击：退出
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          trayChannelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onMenuItemClick', TrayMenuAction.quit),
          ),
          (_) {},
        );
    expect(quitCount, 1);

    // 关闭偏好时 isAvailable 变为 false
    await controller.setMinimizeToTrayOnClose(false);
    await tray.syncNow();
    expect(tray.isAvailable, isFalse);

    // 释放托盘应触发原生 dispose，此后不再向原生发送 configure
    final countBeforeDispose = recordedCalls.length;
    await tray.disposeTray();
    expect(recordedCalls.last.method, 'dispose');
    expect(recordedCalls.length, countBeforeDispose + 1);

    await controller.setMinimizeToTrayOnClose(true);
    await tray.syncNow();
    expect(recordedCalls.length, countBeforeDispose + 1);
  });

  test('AppTrayController 遇到 MissingPluginException 时安全降级', () async {
    final controller = AppController(
      paths: paths,
      runtimeLoader: () async => makeRuntime(),
      acquireInstanceLock: false,
    );
    addTearDown(controller.dispose);
    await controller.initialize();

    const channel = MethodChannel('dev.tangthinker.encry_immortals/tray_missing');
    final tray = AppTrayController(
      controller: controller,
      channel: channel,
      supported: true,
      onShowWindow: () async {},
      onQuitRequested: () async {},
    );
    await tray.initialize();
    expect(tray.isAvailable, isFalse);
    await tray.disposeTray();
  });

  testWidgets('设置页可切换关闭窗口驻留托盘并持久化', (tester) async {
    final controller = (await tester.runAsync(() async {
      final store = WorkspaceStore(paths);
      await store.initialize();
      await addWorkspace(store, 'ws-settings', '设置库');
      final c = AppController(
        paths: paths,
        runtimeLoader: () async => makeRuntime(),
        acquireInstanceLock: false,
      );
      await c.initialize();
      await c.unlock('pw');
      return c;
    }))!;
    addTearDown(() async {
      await tester.runAsync(() async => controller.dispose());
    });

    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    AppColors.apply(Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: SettingsPage(controller: controller)),
      ),
    );
    await tester.pump();

    final titleFinder = find.text('关闭窗口时后台驻留托盘');
    await tester.ensureVisible(titleFinder);
    await tester.pump();
    expect(titleFinder, findsOneWidget);

    final switchFinder = find.byType(Switch);
    expect(switchFinder, findsOneWidget);
    await tester.ensureVisible(switchFinder);
    await tester.pump();
    expect(tester.widget<Switch>(switchFinder).value, isTrue);

    await tester.tap(switchFinder);
    await tester.pump();
    final saveDeadline = DateTime.now().add(const Duration(seconds: 5));
    var savedFalse = false;
    while (DateTime.now().isBefore(saveDeadline)) {
      await tester.runAsync(() async {
        final prefs = await AppPreferencesStore(paths).load();
        savedFalse = !prefs.minimizeToTrayOnClose;
        if (!savedFalse) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pump(const Duration(milliseconds: 10));
      if (savedFalse) break;
    }
    await tester.pump();

    expect(controller.minimizeToTrayOnClose, isFalse);
    expect(tester.widget<Switch>(switchFinder).value, isFalse);

    final saved = (await tester.runAsync(
      () => AppPreferencesStore(paths).load(),
    ))!;
    expect(saved.minimizeToTrayOnClose, isFalse);
  });
}

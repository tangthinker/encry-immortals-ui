import 'dart:convert';
import 'dart:io';

import 'package:encry_immortals_ui/app/app_controller.dart';
import 'package:encry_immortals_ui/app/screens/schedule_page.dart';
import 'package:encry_immortals_ui/app/theme.dart';
import 'package:encry_immortals_ui/core/app_paths.dart';
import 'package:encry_immortals_ui/core/backup_schedule.dart';
import 'package:encry_immortals_ui/core/core_gateway.dart';
import 'package:encry_immortals_ui/core/core_locator.dart';
import 'package:encry_immortals_ui/core/core_process.dart';
import 'package:encry_immortals_ui/core/core_runtime.dart';
import 'package:encry_immortals_ui/core/profile.dart';
import 'package:encry_immortals_ui/core/profile_store.dart';
import 'package:encry_immortals_ui/core/schedule_run_log.dart';
import 'package:encry_immortals_ui/core/workspace_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../core/support/fake_core_process.dart';

ScheduledBackupRun run({
  required int minute,
  ScheduledBackupOutcome outcome = ScheduledBackupOutcome.success,
  String message = '定时备份完成',
  String? detail,
  List<String> log = const [],
  int? exitCode,
  int? seq,
}) {
  final startedAt = DateTime(2026, 10, 24, 12, minute);
  return ScheduledBackupRun(
    startedAt: startedAt,
    finishedAt: startedAt.add(const Duration(seconds: 94)),
    outcome: outcome,
    message: message,
    detail: detail,
    log: log,
    exitCode: exitCode,
    seq: seq,
  );
}

Future<void> pumpCard(WidgetTester tester, Widget child) async {
  AppColors.apply(Brightness.light);
  await tester.binding.setSurfaceSize(const Size(1100, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: child,
        ),
      ),
    ),
  );
}

class _HookedProcess extends FakeCoreProcess {
  _HookedProcess(this._onClosed);

  final Future<void> Function(String stdinText) _onClosed;

  @override
  Future<void> closeStdin() async {
    await super.closeStdin();
    await _onClosed(utf8.decode(stdinBytes.toBytes()).trim());
  }
}

class _WidgetScheduleLauncher implements CoreProcessLauncher {
  _WidgetScheduleLauncher(this.passwordsByConfig);

  final Map<String, String> passwordsByConfig;

  @override
  Future<CoreProcess> launch(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    final idx = arguments.indexOf('--config');
    final config = idx >= 0 && idx + 1 < arguments.length
        ? arguments[idx + 1]
        : '';
    late _HookedProcess process;
    process = _HookedProcess((stdinText) async {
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
      if (passwordsByConfig[config] != stdinText) {
        process.emitStderrLine('密码错误');
        await process.finish(10);
        return;
      }
      if (arguments.contains('log')) {
        process.emitStdout('[]');
        await process.finish(0);
        return;
      }
      if (arguments.contains('backup')) {
        process.emitStderrLine('progress 100%');
        process.emitStdout(
          jsonEncode({
            'seq': 1,
            'changed': true,
            'dry_run': false,
            'plain_bytes': 1024,
            'pack_bytes': 512,
          }),
        );
        await process.finish(0);
        return;
      }
      process.emitStdout('{}');
      await process.finish(0);
    });
    return process;
  }
}

void main() {
  testWidgets('执行记录按最新在前展示，点击可切换选中', (tester) async {
    final newest = run(minute: 10, message: '定时备份完成 · seq 12', seq: 12);
    final failure = run(
      minute: 0,
      outcome: ScheduledBackupOutcome.failure,
      message: '定时备份失败 · 校验失败',
      detail: '校验失败（exit 12）',
      exitCode: 12,
      log: const ['▶ 定时备份开始', '✗ 校验失败'],
    );
    String? selected;
    await pumpCard(
      tester,
      ScheduleRunsCard(
        runs: [newest, failure],
        selectedKey: ScheduleRunsCard.keyOf(newest),
        onSelect: (key) => selected = key,
      ),
    );

    expect(find.text('最近 10 次执行'), findsOneWidget);
    expect(find.text('定时备份完成 · seq 12'), findsOneWidget);
    expect(find.text('定时备份失败 · 校验失败'), findsOneWidget);

    await tester.tap(find.text('定时备份失败 · 校验失败'));
    expect(selected, ScheduleRunsCard.keyOf(failure));
  });

  testWidgets('没有记录时展示空状态', (tester) async {
    await pumpCard(
      tester,
      ScheduleRunsCard(runs: const [], selectedKey: null, onSelect: (_) {}),
    );
    expect(find.text('还没有定时备份记录'), findsOneWidget);
  });

  testWidgets('运行中在执行记录顶部提示', (tester) async {
    await pumpCard(
      tester,
      ScheduleRunsCard(
        runs: const [],
        selectedKey: null,
        running: true,
        onSelect: (_) {},
      ),
    );
    expect(find.text('正在执行'), findsOneWidget);
    expect(find.textContaining('完成后会出现在这里'), findsOneWidget);
  });

  testWidgets('执行日志展示状态、失败原因与日志行', (tester) async {
    final failure = run(
      minute: 0,
      outcome: ScheduledBackupOutcome.failure,
      message: '定时备份失败 · 校验失败',
      detail: '校验失败（exit 12）',
      exitCode: 12,
      log: const ['▶ 定时备份开始', 'progress 42%', '✗ 校验失败'],
    );
    await pumpCard(tester, ScheduleRunLogCard(run: failure));

    expect(find.text('执行日志'), findsOneWidget);
    expect(find.text('失败原因'), findsOneWidget);
    expect(find.text('校验失败（exit 12）'), findsOneWidget);
    expect(find.text('▶ 定时备份开始'), findsOneWidget);
    expect(find.text('progress 42%'), findsOneWidget);
    expect(find.text('✗ 校验失败'), findsOneWidget);
  });

  testWidgets('多工作区定时页展示总览、切换编辑目标并支持就地解锁', (tester) async {
    late Directory temp;
    late AppController controller;
    late String idA;
    late String idB;
    late AppPaths pathsB;

    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('eimmortal_sched_page_');
      final root = AppPaths(root: p.join(temp.path, 'app'));
      await root.ensure();
      final srcA = Directory(p.join(temp.path, 'src-a'))..createSync();
      final srcB = Directory(p.join(temp.path, 'src-b'))..createSync();
      final tgtA = Directory(p.join(temp.path, 'tgt-a'))..createSync();
      final tgtB = Directory(p.join(temp.path, 'tgt-b'))..createSync();

      final store = WorkspaceStore(root);
      await store.initialize();

      final pathsA = store.activePaths!;
      Directory(pathsA.vaultDir).createSync(recursive: true);
      File(p.join(pathsA.vaultDir, 'vault.meta')).writeAsStringSync('{}');
      final profileA = Profile(
        id: 'pa',
        name: '工作区 A',
        vaultDir: pathsA.vaultDir,
        targetDir: tgtA.path,
        configPath: pathsA.configFile,
        sourceRoot: srcA.path,
        mode: ProfileMode.created,
        createdAt: DateTime.utc(2026, 10, 24, 1),
      );
      await ProfileStore(pathsA).saveWithConfig(profileA);
      await store.commitDraft(profileA);
      idA = store.activeWorkspace!.id;

      await store.beginDraft();
      pathsB = store.activePaths!;
      Directory(pathsB.vaultDir).createSync(recursive: true);
      File(p.join(pathsB.vaultDir, 'vault.meta')).writeAsStringSync('{}');
      final profileB = Profile(
        id: 'pb',
        name: '工作区 B',
        vaultDir: pathsB.vaultDir,
        targetDir: tgtB.path,
        configPath: pathsB.configFile,
        sourceRoot: srcB.path,
        mode: ProfileMode.created,
        createdAt: DateTime.utc(2026, 10, 24, 2),
        schedule: BackupSchedule(
          mode: BackupScheduleMode.daily,
          hour: 2,
          nextRunAt: DateTime.now().subtract(const Duration(minutes: 2)),
        ),
      );
      await ProfileStore(pathsB).saveWithConfig(profileB);
      await store.commitDraft(profileB);
      idB = store.activeWorkspace!.id;

      await store.switchTo(idA);

      final binary = CoreBinary(
        path: p.join(temp.path, 'eimmortal'),
        source: CoreBinarySource.development,
      );
      File(binary.path).writeAsStringSync('');
      final launcher = _WidgetScheduleLauncher({
        pathsA.configFile: 'pass-a',
        pathsB.configFile: 'pass-b',
      });
      final runtime = CoreRuntime(
        binary: binary,
        integrity: const CoreIntegrityResult(
          status: CoreIntegrityStatus.notPinned,
          actualSha256: 'deadbeef',
          expectedSha256: null,
        ),
        version: '0.1.0-dev',
        gateway: CoreGateway(binary: binary, launcher: launcher),
      );

      controller = AppController(
        paths: root,
        runtimeLoader: () async => runtime,
        acquireInstanceLock: false,
      );
      await controller.initialize();
      await controller.unlock('pass-a');
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        controller.dispose();
        if (temp.existsSync()) await temp.delete(recursive: true);
      });
    });

    AppColors.apply(Brightness.light);
    await tester.binding.setSurfaceSize(const Size(1000, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: SchedulePage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('全部工作区调度'), findsOneWidget);
    expect(find.text('工作区 A'), findsOneWidget);
    expect(find.text('工作区 B'), findsOneWidget);
    expect(find.text('已解锁'), findsOneWidget);
    expect(find.text('已锁定'), findsOneWidget);
    expect(find.text('当前'), findsOneWidget);
    expect(find.text('执行计划 · 工作区 A'), findsOneWidget);

    // 点击工作区 B 行，切换下方计划编辑卡到工作区 B。
    await tester.tap(find.text('工作区 B'));
    await tester.pumpAndSettle();
    expect(find.text('执行计划 · 工作区 B'), findsOneWidget);

    // 点击工作区 B 的“解锁”按钮，先验证错误密码报错，再输入正确密码就地解锁。
    await tester.tap(find.widgetWithText(OutlinedButton, '解锁'));
    await tester.pumpAndSettle();
    expect(find.text('解锁工作区'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'wrong-pass');
    await tester.tap(find.widgetWithText(FilledButton, '解锁并启用定时'));
    await tester.pump();
    final wrongDeadline = DateTime.now().add(const Duration(seconds: 15));
    while (controller.unlocking && DateTime.now().isBefore(wrongDeadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();
    expect(find.text('解锁失败'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'pass-b');
    await tester.tap(find.widgetWithText(FilledButton, '解锁并启用定时'));
    await tester.pump();
    final okDeadline = DateTime.now().add(const Duration(seconds: 15));
    while ((controller.unlocking ||
            !controller.isWorkspaceUnlocked(idB) ||
            controller.scheduleStateFor(idB)!.runs.isEmpty ||
            controller.scheduledBackupRunning) &&
        DateTime.now().isBefore(okDeadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();

    expect(controller.activeWorkspace?.id, idA);
    expect(controller.isWorkspaceUnlocked(idB), isTrue);
    expect(find.text('已解锁'), findsNWidgets(2));
    expect(find.text('定时备份完成 · seq 1'), findsWidgets);

    // 在工作区 B 的编辑卡修改频率并保存，应写回工作区 B 的 profile.json。
    final modeField = find.byKey(
      const ValueKey('schedule-mode-BackupScheduleMode.daily'),
    );
    await tester.ensureVisible(modeField);
    await tester.pumpAndSettle();
    await tester.tap(modeField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('每周').last);
    await tester.pumpAndSettle();
    final saveButton = find.widgetWithText(FilledButton, '保存计划');
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pump();
    final saveDeadline = DateTime.now().add(const Duration(seconds: 15));
    while (controller.scheduleStateFor(idB)!.schedule.mode !=
            BackupScheduleMode.weekly &&
        DateTime.now().isBefore(saveDeadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();

    late Profile? reloadedB;
    await tester.runAsync(() async {
      reloadedB = await ProfileStore(pathsB).load();
    });
    expect(reloadedB!.schedule.mode, BackupScheduleMode.weekly);
    expect(controller.backupSchedule.isEnabled, isFalse);
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:encry_immortals_ui/app/app_controller.dart';
import 'package:encry_immortals_ui/core/app_paths.dart';
import 'package:encry_immortals_ui/core/backup_schedule.dart';
import 'package:encry_immortals_ui/core/core_gateway.dart';
import 'package:encry_immortals_ui/core/core_locator.dart';
import 'package:encry_immortals_ui/core/core_process.dart';
import 'package:encry_immortals_ui/core/core_runtime.dart';
import 'package:encry_immortals_ui/core/profile.dart';
import 'package:encry_immortals_ui/core/profile_store.dart';
import 'package:encry_immortals_ui/core/schedule_run_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../core/support/fake_core_process.dart';

/// 按命令返回脚本化输出；每次启动都换一个新的 FakeCoreProcess。
class ScriptedCoreLauncher implements CoreProcessLauncher {
  ScriptedCoreLauncher({this.backupExitCode = 0});

  final int backupExitCode;
  final List<List<String>> calls = <List<String>>[];

  @override
  Future<CoreProcess> launch(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    calls.add(List<String>.unmodifiable(arguments));
    final process = FakeCoreProcess();
    scheduleMicrotask(() async {
      if (arguments.contains('log')) {
        process.emitStdout('[]');
        await process.finish(0);
        return;
      }
      if (arguments.contains('backup')) {
        process.emitStderrLine('progress 50%');
        if (backupExitCode == 0) {
          process.emitStdout(
            jsonEncode({
              'seq': 7,
              'changed': true,
              'dry_run': false,
              'plain_bytes': 4096,
              'pack_bytes': 2048,
            }),
          );
        } else {
          process.emitStderrLine('校验失败（exit 12）');
        }
        await process.finish(backupExitCode);
        return;
      }
      process.emitStdout('{}');
      await process.finish(0);
    });
    return process;
  }
}

class Harness {
  Harness({
    required this.temp,
    required this.paths,
    required this.controller,
    required this.launcher,
    required this.workspacePaths,
  });

  final Directory temp;
  final AppPaths paths;
  final AppController controller;
  final ScriptedCoreLauncher launcher;
  final AppPaths workspacePaths;

  Future<void> dispose() async {
    controller.dispose();
    await temp.delete(recursive: true);
  }
}

Future<Harness> startHarness({int backupExitCode = 0}) async {
  final temp = await Directory.systemTemp.createTemp('eimmortal_schedule_run_');
  final paths = AppPaths(root: p.join(temp.path, 'app'));
  await paths.ensure();
  final binary = CoreBinary(
    path: p.join(temp.path, 'eimmortal'),
    source: CoreBinarySource.development,
  );
  File(binary.path).writeAsStringSync('');
  final launcher = ScriptedCoreLauncher(backupExitCode: backupExitCode);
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
  final controller = AppController(
    paths: paths,
    runtimeLoader: () async => runtime,
    acquireInstanceLock: false,
  );
  await controller.initialize();
  final workspacePaths = controller.activeWorkspacePaths!;
  final profile = Profile(
    id: 'scheduled',
    name: '定时备份测试',
    vaultDir: workspacePaths.vaultDir,
    targetDir: p.join(temp.path, 'target'),
    configPath: workspacePaths.configFile,
    sourceRoot: p.join(temp.path, 'source'),
    mode: ProfileMode.created,
    createdAt: DateTime(2026, 10, 1),
    schedule: BackupSchedule(
      mode: BackupScheduleMode.daily,
      hour: 2,
      nextRunAt: DateTime.now().subtract(const Duration(minutes: 1)),
    ),
  );
  await ProfileStore(workspacePaths).save(profile);
  final outcome = await controller.activateProfile(profile, 'correct-password');
  expect(outcome.success, isTrue, reason: outcome.message);
  return Harness(
    temp: temp,
    paths: paths,
    controller: controller,
    launcher: launcher,
    workspacePaths: workspacePaths,
  );
}

Future<void> waitForRun(Harness harness) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while ((harness.controller.scheduledBackupRuns.isEmpty ||
          harness.controller.scheduledBackupRunning) &&
      DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(harness.controller.scheduledBackupRuns, isNotEmpty);
  expect(harness.controller.scheduledBackupRunning, isFalse);
}

void main() {
  test('定时备份执行成功后写入结果、seq 与 stderr 日志', () async {
    final harness = await startHarness();
    addTearDown(harness.dispose);
    await waitForRun(harness);

    final run = harness.controller.scheduledBackupRuns.single;
    expect(run.isSuccess, isTrue);
    expect(run.seq, 7);
    expect(run.exitCode, 0);
    expect(run.message, '定时备份完成 · seq 7');
    expect(run.log, contains('progress 50%'));
    expect(run.log.last, '✓ 定时备份完成 · seq 7');
    expect(
      run.startedAt.isAfter(
        DateTime.now().subtract(const Duration(minutes: 2)),
      ),
      isTrue,
    );

    final persisted = await ScheduleRunLogStore(harness.workspacePaths).load();
    expect(persisted.runs, hasLength(1));
    expect(persisted.runs.single.seq, 7);
    expect(harness.controller.profile!.schedule.lastRunAt, isNotNull);
    expect(harness.controller.profile!.schedule.lastError, isNull);
    expect(
      harness.launcher.calls.any((args) => args.contains('backup')),
      isTrue,
    );
  });

  test('定时备份失败后记录退出码、诊断与失败日志', () async {
    final harness = await startHarness(backupExitCode: 12);
    addTearDown(harness.dispose);
    await waitForRun(harness);

    final run = harness.controller.scheduledBackupRuns.single;
    expect(run.isSuccess, isFalse);
    expect(run.exitCode, 12);
    expect(run.message, contains('定时备份失败'));
    expect(run.detail, contains('校验失败'));
    expect(run.log, contains('校验失败（exit 12）'));
    expect(run.log.any((line) => line.startsWith('✗')), isTrue);
    expect(harness.controller.profile!.schedule.lastError, contains('校验失败'));

    final persisted = await ScheduleRunLogStore(harness.workspacePaths).load();
    expect(persisted.runs.single.isSuccess, isFalse);
    expect(persisted.runs.single.exitCode, 12);
  });
}

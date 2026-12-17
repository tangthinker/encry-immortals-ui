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
import 'package:encry_immortals_ui/core/workspace_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../core/support/fake_core_process.dart';

class _RecordedCall {
  _RecordedCall({
    required this.configPath,
    required this.command,
    required this.password,
  });

  final String configPath;
  final String command;
  final String password;
}

class _HookedFakeCoreProcess extends FakeCoreProcess {
  _HookedFakeCoreProcess(this._onStdinClosed);

  final Future<void> Function(String stdinText) _onStdinClosed;

  @override
  Future<void> closeStdin() async {
    await super.closeStdin();
    final stdinText = utf8.decode(stdinBytes.toBytes()).trim();
    await _onStdinClosed(stdinText);
  }
}

class _MultiWorkspaceLauncher implements CoreProcessLauncher {
  _MultiWorkspaceLauncher({
    required this.passwordsByConfig,
    this.backupExitCodes = const {},
    this.backupDelay = Duration.zero,
  });

  final Map<String, String> passwordsByConfig;
  final Map<String, int> backupExitCodes;
  final Duration backupDelay;

  final List<_RecordedCall> calls = <_RecordedCall>[];
  final Map<String, int> _seqByConfig = <String, int>{};
  int activeProcesses = 0;
  int maxConcurrentProcesses = 0;

  @override
  Future<CoreProcess> launch(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    activeProcesses++;
    if (activeProcesses > maxConcurrentProcesses) {
      maxConcurrentProcesses = activeProcesses;
    }

    final configIdx = arguments.indexOf('--config');
    final configPath = configIdx >= 0 && configIdx + 1 < arguments.length
        ? arguments[configIdx + 1]
        : '';
    final command = _extractCommand(arguments);

    late _HookedFakeCoreProcess process;
    process = _HookedFakeCoreProcess((stdinText) async {
      calls.add(
        _RecordedCall(
          configPath: configPath,
          command: command,
          password: stdinText,
        ),
      );
      try {
        if (command == 'status') {
          process.emitStdout(
            jsonEncode({
              'schema': 1,
              'vault_id': 'vault-${p.basename(p.dirname(configPath))}',
              'last_seq': _seqByConfig[configPath] ?? 0,
              'packs': {'local': 0, 'referenced': 0, 'orphan': 0, 'missing': 0},
              'bytes': {'pack_total': 0, 'logical_source': 0},
              'verified': true,
              'warnings': const <String>[],
            }),
          );
          await process.finish(0);
          return;
        }

        final expectedPassword = passwordsByConfig[configPath];
        if (expectedPassword != null && stdinText != expectedPassword) {
          process.emitStderrLine('密码错误');
          await process.finish(10);
          return;
        }

        if (command == 'log') {
          process.emitStdout('[]');
          await process.finish(0);
          return;
        }

        if (command == 'backup') {
          if (backupDelay > Duration.zero) {
            await Future<void>.delayed(backupDelay);
          }
          final exitCode = backupExitCodes[configPath] ?? 0;
          process.emitStderrLine('progress 50% ($configPath)');
          if (exitCode == 0) {
            final seq = (_seqByConfig[configPath] ?? 0) + 1;
            _seqByConfig[configPath] = seq;
            process.emitStdout(
              jsonEncode({
                'seq': seq,
                'changed': true,
                'dry_run': false,
                'plain_bytes': 1024,
                'pack_bytes': 512,
              }),
            );
          } else {
            process.emitStderrLine('模拟失败（exit $exitCode）');
          }
          await process.finish(exitCode);
          return;
        }

        process.emitStdout('{}');
        await process.finish(0);
      } finally {
        activeProcesses--;
      }
    });
    return process;
  }

  String _extractCommand(List<String> args) {
    for (var i = 0; i < args.length; i++) {
      final token = args[i];
      if (token == '--config' ||
          token == '--vault' ||
          token == '--password-fd') {
        i++;
        continue;
      }
      if (token.startsWith('--')) continue;
      return token;
    }
    return '';
  }
}

class _Harness {
  _Harness._({
    required this.temp,
    required this.paths,
    required this.controller,
    required this.launcher,
    required this.idA,
    required this.idB,
    required this.pathsA,
    required this.pathsB,
  });

  final Directory temp;
  final AppPaths paths;
  final AppController controller;
  final _MultiWorkspaceLauncher launcher;
  final String idA;
  final String idB;
  final AppPaths pathsA;
  final AppPaths pathsB;

  Future<void> dispose() async {
    controller.dispose();
    if (temp.existsSync()) await temp.delete(recursive: true);
  }
}

Future<_Harness> _createHarness({
  BackupSchedule scheduleA = const BackupSchedule(),
  BackupSchedule scheduleB = const BackupSchedule(),
  String passwordA = 'pass-a',
  String passwordB = 'pass-b',
  Map<String, int> backupExitCodes = const {},
  Duration backupDelay = Duration.zero,
  bool corruptB = false,
  DateTime Function()? clock,
}) async {
  final temp = await Directory.systemTemp.createTemp('eimmortal_multi_ws_');
  final paths = AppPaths(root: p.join(temp.path, 'app'));
  await paths.ensure();

  final sourceA = Directory(p.join(temp.path, 'src-a'))..createSync();
  final sourceB = Directory(p.join(temp.path, 'src-b'))..createSync();
  final targetA = Directory(p.join(temp.path, 'tgt-a'))..createSync();
  final targetB = Directory(p.join(temp.path, 'tgt-b'))..createSync();

  final store = WorkspaceStore(paths);
  await store.initialize();

  final pathsA = store.activePaths!;
  Directory(pathsA.vaultDir).createSync(recursive: true);
  File(p.join(pathsA.vaultDir, 'vault.meta')).writeAsStringSync('{}');
  final profileA = Profile(
    id: 'ws-profile-a',
    name: '工作区 A',
    vaultDir: pathsA.vaultDir,
    targetDir: targetA.path,
    configPath: pathsA.configFile,
    sourceRoot: sourceA.path,
    mode: ProfileMode.created,
    createdAt: DateTime.utc(2026, 10, 24, 1),
    schedule: scheduleA,
  );
  await ProfileStore(pathsA).saveWithConfig(profileA);
  await store.commitDraft(profileA);
  final idA = store.activeWorkspace!.id;

  await store.beginDraft();
  final pathsB = store.activePaths!;
  Directory(pathsB.vaultDir).createSync(recursive: true);
  File(p.join(pathsB.vaultDir, 'vault.meta')).writeAsStringSync('{}');
  final profileB = Profile(
    id: 'ws-profile-b',
    name: '工作区 B',
    vaultDir: pathsB.vaultDir,
    targetDir: targetB.path,
    configPath: pathsB.configFile,
    sourceRoot: sourceB.path,
    mode: ProfileMode.created,
    createdAt: DateTime.utc(2026, 10, 24, 2),
    schedule: scheduleB,
  );
  await ProfileStore(pathsB).saveWithConfig(profileB);
  await store.commitDraft(profileB);
  final idB = store.activeWorkspace!.id;

  if (corruptB) {
    File(pathsB.configFile).deleteSync();
  }

  await store.switchTo(idA);

  final binary = CoreBinary(
    path: p.join(temp.path, 'eimmortal'),
    source: CoreBinarySource.development,
  );
  File(binary.path).writeAsStringSync('');

  final launcher = _MultiWorkspaceLauncher(
    passwordsByConfig: {
      pathsA.configFile: passwordA,
      pathsB.configFile: passwordB,
    },
    backupExitCodes: backupExitCodes,
    backupDelay: backupDelay,
  );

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
    clock: clock,
    acquireInstanceLock: false,
  );
  await controller.initialize();

  return _Harness._(
    temp: temp,
    paths: paths,
    controller: controller,
    launcher: launcher,
    idA: idA,
    idB: idB,
    pathsA: pathsA,
    pathsB: pathsB,
  );
}

Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}

void main() {
  test('切换工作区保持已解锁状态，切回无需重新输入密码', () async {
    final harness = await _createHarness();
    addTearDown(harness.dispose);
    final c = harness.controller;

    expect(c.activeWorkspace?.id, harness.idA);
    expect(c.phase, AppPhase.locked);

    final unlockA = await c.unlock('pass-a');
    expect(unlockA.success, isTrue);
    expect(c.phase, AppPhase.unlocked);
    expect(c.isWorkspaceUnlocked(harness.idA), isTrue);
    expect(c.isWorkspaceUnlocked(harness.idB), isFalse);
    expect(c.unlockedWorkspaceCount, 1);

    expect(await c.switchWorkspace(harness.idB), isNull);
    expect(c.activeWorkspace?.id, harness.idB);
    expect(c.phase, AppPhase.locked);
    expect(c.isWorkspaceUnlocked(harness.idA), isTrue);
    expect(c.isWorkspaceUnlocked(harness.idB), isFalse);

    final unlockB = await c.unlock('pass-b');
    expect(unlockB.success, isTrue);
    expect(c.phase, AppPhase.unlocked);
    expect(c.unlockedWorkspaceCount, 2);

    expect(await c.switchWorkspace(harness.idA), isNull);
    expect(c.activeWorkspace?.id, harness.idA);
    expect(c.phase, AppPhase.unlocked);
    expect(c.unlockedWorkspaceCount, 2);
  });

  test('新建工作区向导取消后恢复原有已解锁工作区状态', () async {
    final harness = await _createHarness();
    addTearDown(harness.dispose);
    final c = harness.controller;

    expect((await c.unlock('pass-a')).success, isTrue);
    expect(c.phase, AppPhase.unlocked);

    await c.beginWorkspaceSetup(WorkspaceSetupMode.create);
    expect(c.phase, AppPhase.onboarding);
    expect(c.isWorkspaceUnlocked(harness.idA), isTrue);

    await c.cancelWorkspaceSetup();
    expect(c.phase, AppPhase.unlocked);
    expect(c.activeWorkspace?.id, harness.idA);
    expect(c.isWorkspaceUnlocked(harness.idA), isTrue);
  });

  test('后台已解锁工作区在另一工作区激活或处于锁屏页时都能正常执行定时备份', () async {
    var now = DateTime(2026, 10, 25, 1, 59, 0);
    final scheduleA = BackupSchedule(
      mode: BackupScheduleMode.daily,
      hour: 2,
      nextRunAt: DateTime(2026, 10, 25, 2, 0, 0),
    );
    final harness = await _createHarness(
      scheduleA: scheduleA,
      clock: () => now,
    );
    addTearDown(harness.dispose);
    final c = harness.controller;

    expect((await c.unlock('pass-a')).success, isTrue);
    expect(await c.switchWorkspace(harness.idB), isNull);
    expect(c.phase, AppPhase.locked);
    expect(c.activeWorkspace?.id, harness.idB);
    final initialRevB = c.dataRevision;

    now = DateTime(2026, 10, 25, 2, 1, 0);
    await c.checkScheduledBackupsNow();

    final stateA = c.scheduleStateFor(harness.idA)!;
    expect(stateA.runs, hasLength(1));
    expect(stateA.runs.single.isSuccess, isTrue);
    expect(stateA.runs.single.seq, 1);
    expect(c.dataRevision, initialRevB);

    // 解锁 B 后，后台 A 仍可独立调度，且不污染 B 的 dataRevision。
    expect((await c.unlock('pass-b')).success, isTrue);
    expect(c.phase, AppPhase.unlocked);
    final revAfterUnlockB = c.dataRevision;

    now = DateTime(2026, 10, 26, 2, 1, 0);
    await c.checkScheduledBackupsNow();

    final stateAAfter = c.scheduleStateFor(harness.idA)!;
    expect(stateAAfter.runs, hasLength(2));
    expect(stateAAfter.runs.first.seq, 2);
    expect(
      harness.launcher.calls.where(
        (call) =>
            call.command == 'backup' &&
            call.configPath == harness.pathsA.configFile,
      ),
      hasLength(2),
    );
    expect(c.dataRevision, revAfterUnlockB);
  });

  test('单轮调度扫描可将多个同时到点且已解锁的工作区严格串行排空', () async {
    var now = DateTime(2026, 10, 25, 1, 59, 0);
    final harness = await _createHarness(
      scheduleA: BackupSchedule(
        mode: BackupScheduleMode.daily,
        hour: 2,
        nextRunAt: DateTime(2026, 10, 25, 2, 0, 0),
      ),
      scheduleB: BackupSchedule(
        mode: BackupScheduleMode.daily,
        hour: 3,
        nextRunAt: DateTime(2026, 10, 25, 2, 0, 10),
      ),
      backupDelay: const Duration(milliseconds: 25),
      clock: () => now,
    );
    addTearDown(harness.dispose);
    final c = harness.controller;

    expect((await c.unlockWorkspace(harness.idA, 'pass-a')).success, isTrue);
    expect((await c.unlockWorkspace(harness.idB, 'pass-b')).success, isTrue);
    expect(c.unlockedWorkspaceCount, 2);
    expect(c.armedScheduleCount, 2);

    now = DateTime(2026, 10, 25, 2, 1, 0);
    await c.checkScheduledBackupsNow();

    expect(harness.launcher.maxConcurrentProcesses, 1);

    final backupCalls = harness.launcher.calls
        .where((call) => call.command == 'backup')
        .toList();
    expect(backupCalls, hasLength(2));
    expect(backupCalls[0].configPath, harness.pathsA.configFile);
    expect(backupCalls[0].password, 'pass-a');
    expect(backupCalls[1].configPath, harness.pathsB.configFile);
    expect(backupCalls[1].password, 'pass-b');

    final stateA = c.scheduleStateFor(harness.idA)!;
    final stateB = c.scheduleStateFor(harness.idB)!;
    expect(stateA.runs, hasLength(1));
    expect(stateB.runs, hasLength(1));
    expect(stateA.runs.single.seq, 1);
    expect(stateB.runs.single.seq, 1);
    expect(stateA.nextRunAt!.isAfter(now), isTrue);
    expect(stateB.nextRunAt!.isAfter(now), isTrue);
    expect(stateA.lastRunAt, isNotNull);
    expect(stateB.lastRunAt, isNotNull);

    final persistedA = await ScheduleRunLogStore(harness.pathsA).load();
    final persistedB = await ScheduleRunLogStore(harness.pathsB).load();
    expect(persistedA.runs, hasLength(1));
    expect(persistedB.runs, hasLength(1));
    expect(c.lastScheduledBackupMessage, startsWith('工作区 B · '));
  });

  test('到点但锁定的工作区不执行，就地解锁后无需切换立即排队补跑', () async {
    final now = DateTime(2026, 10, 25, 2, 1, 0);
    final duePast = BackupSchedule(
      mode: BackupScheduleMode.daily,
      hour: 2,
      nextRunAt: DateTime(2026, 10, 25, 2, 0, 0),
    );
    final harness = await _createHarness(
      scheduleB: duePast,
      clock: () => now,
    );
    addTearDown(harness.dispose);
    final c = harness.controller;

    expect((await c.unlock('pass-a')).success, isTrue);
    await c.checkScheduledBackupsNow();

    final stateBBefore = c.scheduleStateFor(harness.idB)!;
    expect(stateBBefore.isOverdueLocked(now), isTrue);
    expect(stateBBefore.runs, isEmpty);
    expect(c.overdueLockedScheduleCount, 1);

    final unlockB = await c.unlockWorkspace(harness.idB, 'pass-b');
    expect(unlockB.success, isTrue);
    expect(c.activeWorkspace?.id, harness.idA);

    await _waitUntil(
      () =>
          c.scheduleStateFor(harness.idB)!.runs.isNotEmpty &&
          !c.scheduledBackupRunning,
    );

    final stateBAfter = c.scheduleStateFor(harness.idB)!;
    expect(stateBAfter.isUnlocked, isTrue);
    expect(stateBAfter.isOverdueLocked(now), isFalse);
    expect(stateBAfter.runs.single.isSuccess, isTrue);
    expect(c.activeWorkspace?.id, harness.idA);
    expect(c.overdueLockedScheduleCount, 0);
  });

  test('lock() 仅锁定当前工作区，lockWorkspace() 锁定指定工作区，lockAll() 锁定全部', () async {
    final harness = await _createHarness();
    addTearDown(harness.dispose);
    final c = harness.controller;

    expect((await c.unlockWorkspace(harness.idA, 'pass-a')).success, isTrue);
    expect((await c.unlockWorkspace(harness.idB, 'pass-b')).success, isTrue);
    expect(c.unlockedWorkspaceCount, 2);

    // 锁定非当前工作区 B：当前仍保持解锁且留在 MainShell。
    expect(c.lockWorkspace(harness.idB), isTrue);
    expect(c.phase, AppPhase.unlocked);
    expect(c.isWorkspaceUnlocked(harness.idA), isTrue);
    expect(c.isWorkspaceUnlocked(harness.idB), isFalse);
    expect(c.unlockedWorkspaceCount, 1);

    // 重新解锁 B，然后调用 lock()：只锁定当前工作区 A，B 保持解锁。
    expect((await c.unlockWorkspace(harness.idB, 'pass-b')).success, isTrue);
    expect(c.lock(), isTrue);
    expect(c.phase, AppPhase.locked);
    expect(c.isWorkspaceUnlocked(harness.idA), isFalse);
    expect(c.isWorkspaceUnlocked(harness.idB), isTrue);
    expect(c.unlockedWorkspaceCount, 1);

    // 调用 lockAll()：全部锁定。
    expect(c.lockAll(), isTrue);
    expect(c.phase, AppPhase.locked);
    expect(c.isWorkspaceUnlocked(harness.idA), isFalse);
    expect(c.isWorkspaceUnlocked(harness.idB), isFalse);
    expect(c.unlockedWorkspaceCount, 0);
  });

  test('updateBackupScheduleFor 可直接修改后台工作区计划并持久化到对应 profile.json', () async {
    final harness = await _createHarness();
    addTearDown(harness.dispose);
    final c = harness.controller;

    expect((await c.unlock('pass-a')).success, isTrue);
    expect(c.activeWorkspace?.id, harness.idA);

    await c.updateBackupScheduleFor(
      harness.idB,
      const BackupSchedule(
        mode: BackupScheduleMode.weekly,
        weekday: DateTime.wednesday,
        hour: 4,
        minute: 15,
      ),
    );

    final stateB = c.scheduleStateFor(harness.idB)!;
    expect(stateB.isEnabled, isTrue);
    expect(stateB.schedule.mode, BackupScheduleMode.weekly);
    expect(stateB.schedule.weekday, DateTime.wednesday);
    expect(stateB.nextRunAt, isNotNull);

    final reloadedB = await ProfileStore(harness.pathsB).load();
    expect(reloadedB!.schedule.mode, BackupScheduleMode.weekly);
    expect(reloadedB.schedule.hour, 4);
    expect(reloadedB.schedule.minute, 15);
    expect(c.backupSchedule.isEnabled, isFalse);
  });

  test('非当前工作区配置损坏时不阻塞初始化，并在总览状态中标出异常', () async {
    final now = DateTime(2026, 10, 25, 2, 1, 0);
    final duePastA = BackupSchedule(
      mode: BackupScheduleMode.daily,
      hour: 2,
      nextRunAt: DateTime(2026, 10, 25, 2, 0, 0),
    );
    final harness = await _createHarness(
      scheduleA: duePastA,
      corruptB: true,
      clock: () => now,
    );
    addTearDown(harness.dispose);
    final c = harness.controller;

    expect(c.phase, AppPhase.locked);
    final stateB = c.scheduleStateFor(harness.idB)!;
    expect(stateB.isCorrupt, isTrue);
    expect(stateB.loadError, contains('配置文件缺失'));

    expect((await c.unlock('pass-a')).success, isTrue);
    await _waitUntil(
      () =>
          c.scheduleStateFor(harness.idA)!.runs.isNotEmpty &&
          !c.scheduledBackupRunning,
    );
    expect(c.scheduleStateFor(harness.idA)!.runs.single.isSuccess, isTrue);
  });
}

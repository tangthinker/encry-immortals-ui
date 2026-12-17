import 'dart:convert';
import 'dart:io';

import 'package:encry_immortals_ui/core/app_paths.dart';
import 'package:encry_immortals_ui/core/schedule_run_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

ScheduledBackupRun run({
  int minute = 0,
  ScheduledBackupOutcome outcome = ScheduledBackupOutcome.success,
  String? message,
  String? detail,
  List<String> log = const [],
  int? seq,
  int? exitCode,
}) {
  final startedAt = DateTime(2026, 10, 24, 12, minute);
  return ScheduledBackupRun(
    startedAt: startedAt,
    finishedAt: startedAt.add(const Duration(minutes: 3, seconds: 20)),
    outcome: outcome,
    message:
        message ??
        (outcome == ScheduledBackupOutcome.success ? '定时备份完成' : '定时备份失败'),
    detail: detail,
    log: log,
    seq: seq,
    exitCode: exitCode,
  );
}

void main() {
  test('执行记录按时间倒序，只保留最近 10 条', () {
    var log = const ScheduleRunLog();
    for (var index = 0; index < 12; index++) {
      log = log.add(run(minute: index));
    }
    expect(log.runs, hasLength(ScheduleRunLog.maxRuns));
    expect(log.runs.first.startedAt, DateTime(2026, 10, 24, 12, 11));
    expect(log.runs.last.startedAt, DateTime(2026, 10, 24, 12, 2));
  });

  test('执行记录 JSON 往返保留结果、序号与日志', () {
    final source = run(
      minute: 5,
      message: '定时备份完成 · seq 12',
      seq: 12,
      exitCode: 0,
      log: const ['▶ 定时备份开始', '✓ 定时备份完成'],
    );
    final decoded = ScheduledBackupRun.fromJson(source.toJson());
    expect(decoded.message, source.message);
    expect(decoded.outcome, ScheduledBackupOutcome.success);
    expect(decoded.seq, 12);
    expect(decoded.exitCode, 0);
    expect(decoded.startedAt, source.startedAt);
    expect(decoded.finishedAt, source.finishedAt);
    expect(decoded.log, source.log);
    expect(decoded.duration, const Duration(minutes: 3, seconds: 20));
  });

  test('失败记录保留诊断与退出码', () {
    final source = run(
      outcome: ScheduledBackupOutcome.failure,
      message: '定时备份失败 · 校验失败',
      detail: '校验失败（exit 12）',
      exitCode: 12,
      log: const ['✗ 校验失败'],
    );
    final decoded = ScheduledBackupRun.fromJson(source.toJson());
    expect(decoded.isSuccess, isFalse);
    expect(decoded.detail, '校验失败（exit 12）');
    expect(decoded.exitCode, 12);
    expect(decoded.log, const ['✗ 校验失败']);
  });

  test('日志只保留尾部，并限制单行与总长度', () {
    final lines = [
      for (var index = 0; index < 300; index++) 'line-$index-${'x' * 100}',
    ];
    final clamped = ScheduledBackupRun.clampLog(lines);
    expect(clamped.length, lessThanOrEqualTo(ScheduledBackupRun.maxLogLines));
    expect(clamped.last, startsWith('line-299-'));
    final chars = clamped.fold<int>(0, (sum, line) => sum + line.length + 1);
    expect(chars, lessThanOrEqualTo(ScheduledBackupRun.maxLogChars));

    final longLine = ScheduledBackupRun.clampLog(['a' * 5000]);
    expect(longLine.single.length, ScheduledBackupRun.maxLineChars + 1);
    expect(longLine.single, endsWith('…'));
  });

  test('损坏的单条记录被跳过，其余记录仍可读取', () {
    final decoded = ScheduleRunLog.fromJson({
      'runs': [
        {'started_at': 'not-a-date'},
        run(minute: 7).toJson(),
        'junk',
      ],
    });
    expect(decoded.runs, hasLength(1));
    expect(decoded.runs.single.startedAt, DateTime(2026, 10, 24, 12, 7));
  });

  group('ScheduleRunLogStore', () {
    late Directory temp;
    late AppPaths paths;
    late ScheduleRunLogStore store;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('eimmortal_runs_');
      paths = AppPaths(root: p.join(temp.path, 'app'));
      await paths.ensure();
      store = ScheduleRunLogStore(paths);
    });

    tearDown(() async {
      await temp.delete(recursive: true);
    });

    test('保存并读取记录，文件权限为 0600', () async {
      final log = const ScheduleRunLog().add(
        run(minute: 3, message: '定时备份完成 · seq 3', seq: 3),
      );
      await store.save(log);
      expect(File(paths.scheduleRunsFile).existsSync(), isTrue);
      if (!Platform.isWindows) {
        expect(File(paths.scheduleRunsFile).statSync().mode & 0x1FF, 0x180);
      }
      final loaded = await store.load();
      expect(loaded.runs, hasLength(1));
      expect(loaded.runs.single.seq, 3);
    });

    test('缺失或损坏的文件返回空记录', () async {
      expect((await store.load()).isEmpty, isTrue);
      await File(paths.scheduleRunsFile).writeAsString('{oops');
      expect((await store.load()).isEmpty, isTrue);
      await File(paths.scheduleRunsFile).writeAsString('[1, 2]');
      expect((await store.load()).isEmpty, isTrue);
    });

    test('读取时最多保留 10 条', () async {
      final runs = [
        for (var index = 0; index < 12; index++) run(minute: index).toJson(),
      ];
      await File(paths.scheduleRunsFile)
          .writeAsString(jsonEncode({'schema': 1, 'runs': runs}));
      final loaded = await store.load();
      expect(loaded.runs, hasLength(ScheduleRunLog.maxRuns));
      expect(loaded.runs.first.startedAt, DateTime(2026, 10, 24, 12, 11));
    });
  });
}

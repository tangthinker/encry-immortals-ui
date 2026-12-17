import 'dart:convert';
import 'dart:io';

import 'app_paths.dart';
import 'private_file.dart';

/// 定时备份一次执行的结果。定时任务没有界面，执行记录是唯一的排查入口。
enum ScheduledBackupOutcome {
  success,
  failure;

  String get label => this == ScheduledBackupOutcome.success ? '完成' : '失败';

  static ScheduledBackupOutcome parse(Object? value) {
    return value == 'success'
        ? ScheduledBackupOutcome.success
        : ScheduledBackupOutcome.failure;
  }
}

/// 应用内定时计划触发的一次备份。
///
/// 只保留摘要和截断后的 stderr 日志：足以定位失败原因，又不会把完整
/// sidecar 输出无限写进磁盘。日志可能包含源目录中的文件名，因此记录文件
/// 与 profile 一样按 0600 保存。
class ScheduledBackupRun {
  const ScheduledBackupRun({
    required this.startedAt,
    required this.finishedAt,
    required this.outcome,
    required this.message,
    this.exitCode,
    this.seq,
    this.detail,
    this.log = const [],
  });

  static const int maxLogLines = 240;
  static const int maxLogChars = 32000;
  static const int maxLineChars = 2000;

  final DateTime startedAt;
  final DateTime finishedAt;
  final ScheduledBackupOutcome outcome;

  /// 一行结果，例如“定时备份完成 · seq 12”或“定时备份失败 · 校验失败”。
  final String message;

  final int? exitCode;
  final int? seq;

  /// 失败时的完整诊断（可含换行）。
  final String? detail;

  /// sidecar stderr 的最后若干行，按发生顺序排列。
  final List<String> log;

  bool get isSuccess => outcome == ScheduledBackupOutcome.success;

  Duration get duration => finishedAt.difference(startedAt);

  /// 从尾部保留最多 [maxLogLines] 行、[maxLogChars] 个字符。
  static List<String> clampLog(Iterable<String> lines) {
    final clamped = <String>[
      for (final line in lines)
        line.length <= maxLineChars
            ? line
            : '${line.substring(0, maxLineChars)}…',
    ];
    final tail = clamped.length > maxLogLines
        ? clamped.sublist(clamped.length - maxLogLines)
        : clamped;
    var total = tail.fold<int>(0, (sum, line) => sum + line.length + 1);
    var start = 0;
    while (total > maxLogChars && start < tail.length - 1) {
      total -= tail[start].length + 1;
      start++;
    }
    return List<String>.unmodifiable(tail.sublist(start));
  }

  Map<String, Object?> toJson() => {
    'started_at': startedAt.toUtc().toIso8601String(),
    'finished_at': finishedAt.toUtc().toIso8601String(),
    'outcome': outcome.name,
    'message': message,
    'exit_code': exitCode,
    'seq': seq,
    'detail': detail,
    'log': log,
  };

  factory ScheduledBackupRun.fromJson(Map<String, Object?> json) {
    DateTime date(String key) {
      final raw = json[key];
      final value = raw is String ? DateTime.tryParse(raw) : null;
      if (value == null) {
        throw FormatException('定时备份记录缺少合法时间：$key');
      }
      return value.toLocal();
    }

    int? integer(String key) {
      final value = json[key];
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse('$value');
    }

    final rawLog = json['log'];
    final log = rawLog is List
        ? <String>[
            for (final line in rawLog)
              if (line is String) line,
          ]
        : const <String>[];
    final rawMessage = json['message'];
    final rawDetail = json['detail'];
    final outcome = ScheduledBackupOutcome.parse(json['outcome']);
    return ScheduledBackupRun(
      startedAt: date('started_at'),
      finishedAt: date('finished_at'),
      outcome: outcome,
      message: rawMessage is String && rawMessage.trim().isNotEmpty
          ? rawMessage
          : outcome.label,
      exitCode: integer('exit_code'),
      seq: integer('seq'),
      detail: rawDetail is String && rawDetail.trim().isNotEmpty
          ? rawDetail
          : null,
      log: clampLog(log),
    );
  }
}

/// 最近若干次定时备份，新的在前。
class ScheduleRunLog {
  const ScheduleRunLog({this.runs = const []});

  static const int currentSchema = 1;
  static const int maxRuns = 10;

  final List<ScheduledBackupRun> runs;

  bool get isEmpty => runs.isEmpty;

  /// 追加一条记录并按时间倒序保留最近 [maxRuns] 条。
  ScheduleRunLog add(ScheduledBackupRun run) {
    final next = [...runs, run]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return ScheduleRunLog(
      runs: List<ScheduledBackupRun>.unmodifiable(next.take(maxRuns)),
    );
  }

  Map<String, Object?> toJson() => {
    'schema': currentSchema,
    'runs': [for (final run in runs) run.toJson()],
  };

  factory ScheduleRunLog.fromJson(Map<String, Object?> json) {
    final raw = json['runs'];
    if (raw is! List) return const ScheduleRunLog();
    final runs = <ScheduledBackupRun>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      try {
        runs.add(
          ScheduledBackupRun.fromJson(
            entry.map((key, value) => MapEntry('$key', value)),
          ),
        );
      } on FormatException {
        // 单条记录损坏不影响其余记录；下次保存会丢弃它。
      }
    }
    runs.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return ScheduleRunLog(
      runs: List<ScheduledBackupRun>.unmodifiable(runs.take(maxRuns)),
    );
  }
}

/// 每个工作区独立的定时备份执行记录（`schedule_runs.json`，0600）。
class ScheduleRunLogStore {
  ScheduleRunLogStore(this.paths);

  final AppPaths paths;

  String get filePath => paths.scheduleRunsFile;

  Future<ScheduleRunLog> load() async {
    final file = File(filePath);
    if (!await file.exists()) return const ScheduleRunLog();
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return const ScheduleRunLog();
      return ScheduleRunLog.fromJson(
        decoded.map((key, value) => MapEntry('$key', value)),
      );
    } on FormatException {
      // 记录损坏只影响历史展示，不应阻止应用启动或定时计划继续执行。
      return const ScheduleRunLog();
    }
  }

  Future<void> save(ScheduleRunLog log) async {
    final tmp = File('$filePath.tmp');
    await tmp.parent.create(recursive: true);
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(log.toJson()),
      flush: true,
    );
    await makePrivateFile(tmp.path);
    if (Platform.isWindows && await File(filePath).exists()) {
      await File(filePath).delete();
    }
    await tmp.rename(filePath);
  }
}

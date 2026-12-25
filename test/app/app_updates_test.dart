import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:encry_immortals_ui/app/app_controller.dart';
import 'package:encry_immortals_ui/app/app_info.dart';
import 'package:encry_immortals_ui/app/app_tray.dart';
import 'package:encry_immortals_ui/app/app_updates.dart';
import 'package:encry_immortals_ui/app/theme.dart';
import 'package:encry_immortals_ui/app/widgets/software_update.dart';
import 'package:encry_immortals_ui/core/app_paths.dart';
import 'package:encry_immortals_ui/core/app_preferences.dart';
import 'package:encry_immortals_ui/core/updates/github_releases.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _target = UpdateTarget.windowsInstaller;
final _release = AppRelease(
  version: '2.10.0',
  fileName: _target.fileName('2.10.0'),
  size: 3,
  sha256: sha256.convert([1, 2, 3]).toString(),
);

class _Releases extends GitHubReleases {
  int checks = 0;
  int downloads = 0;
  (String, UpdateTarget)? lastCheck;
  AppRelease? latest = _release;
  ReleaseException? error;
  Completer<void>? pause;
  late File archive;

  @override
  Future<AppRelease?> check(String currentVersion, UpdateTarget target) async {
    checks++;
    lastCheck = (currentVersion, target);
    if (error != null) throw error!;
    return latest;
  }

  @override
  Future<File> download(
    AppRelease release,
    void Function(double) onProgress,
  ) async {
    downloads++;
    onProgress(0.5);
    await pause?.future;
    onProgress(1);
    return archive;
  }
}

void main() {
  test('更新检测版本与 pubspec 及正式版发布标签一致', () {
    final spec = File('pubspec.yaml').readAsLinesSync();
    expect(spec, contains('version: $appVersion+$appBuildNumber'));
    final tag = Platform.environment['GITHUB_REF_NAME'] ?? '';
    if (Platform.environment['GITHUB_REF_TYPE'] == 'tag' &&
        RegExp(r'^v\d+\.\d+\.\d+$').hasMatch(tag)) {
      expect(tag, 'v$appVersion', reason: '版本号不一致会导致客户端反复更新。');
    }
  });

  late _Releases releases;
  late AppUpdates updates;
  late AppController app;
  late Directory root;
  late List<String> events;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('test-updates-');
    releases = _Releases();
    releases.archive = File(p.join(root.path, 'download', _release.fileName));
    await releases.archive.parent.create();
    await releases.archive.writeAsBytes([1, 2, 3]);
    events = [];
    updates = AppUpdates(
      target: _target,
      releases: releases,
      installer: (file, release, {required relaunch}) async {
        expect(app.queue.isBusy, isTrue);
        expect(release, _release);
        expect(file, releases.archive);
        events.add(relaunch ? 'restart' : 'install');
      },
    );
    app = AppController(
      paths: AppPaths(root: root.path),
      updates: updates,
      exitProcess: (code) => events.add('exit $code'),
    )..onBeforeQuit = () async => events.add('cleanup');
  });

  tearDown(() async {
    await updates.close();
    app.dispose();
    await root.delete(recursive: true);
  });

  Future<void> ready({UpdateMode mode = UpdateMode.automatic}) async {
    updates.configure(mode);
    await Future<void>.delayed(Duration.zero);
    if (mode == UpdateMode.notify) await updates.download();
    expect(updates.ready, isTrue);
  }

  testWidgets('自动检查立即执行并每 12 小时检查，手动模式停止定时器', (tester) async {
    updates.configure(UpdateMode.notify);
    await tester.pump();
    expect(releases.lastCheck, (appVersion, _target));
    expect(updates.stage, UpdateStage.available);
    expect(releases.downloads, 0);
    releases.latest = null;
    await tester.pump(const Duration(hours: 12));
    expect(updates.stage, UpdateStage.current);
    expect(releases.checks, 2);
    updates.configure(UpdateMode.manual);
    await tester.pump(const Duration(days: 1));
    expect(releases.checks, 2);
    await updates.check();
    expect(releases.checks, 3);
  });

  test('自动更新仅在退出时交接安装，退出后不强制重启', () async {
    await ready();
    expect(events, isEmpty);
    expect(updates.installOnQuit, isTrue);
    expect(buildTrayViewState(app).items.last.label, '退出并安装 v2.10.0');
    await Future.wait([app.quit(), app.quit()]);
    expect(events, ['install', 'cleanup', 'exit 0']);
  });

  test('关闭自动更新后，退出只清理已下载的包', () async {
    await ready();
    await app.setUpdateMode(UpdateMode.manual);
    await app.setThemeMode(AppThemeMode.dark);
    expect((await app.preferencesStore.load()).updateMode, UpdateMode.manual);
    await app.quit();
    expect(events, ['cleanup', 'exit 0']);
    expect(await releases.archive.exists(), isFalse);
  });

  test('下载期间禁止重入，取消后不会接受迟到的下载结果', () async {
    updates.configure(UpdateMode.manual);
    await updates.check();
    releases.pause = Completer<void>();
    final first = updates.download();
    await updates.download();
    await updates.check();
    expect(releases.checks, 1);
    expect(releases.downloads, 1);
    expect(updates.progress, 0.5);
    updates.cancelDownload();
    releases.pause!.complete();
    await first;
    expect(updates.stage, UpdateStage.available);
    expect(await releases.archive.exists(), isFalse);
  });

  test('忙碌时不取消命令或安装，空闲后才允许安装并重启', () async {
    await ready(mode: UpdateMode.notify);
    final finish = Completer<void>();
    final backup = app.queue.run('备份', (ticket) => finish.future);
    await app.quit(restartForUpdate: true);
    expect(events, isEmpty);
    expect(app.queue.isBusy, isTrue);
    finish.complete();
    await backup;
    await app.quit(restartForUpdate: true);
    expect(events, ['restart', 'cleanup', 'exit 0']);
  });

  test('安装前再次校验，篡改的包不会启动或导致应用退出', () async {
    await ready();
    await releases.archive.writeAsBytes([1, 2, 4]);
    await app.quit(restartForUpdate: true);
    expect(updates.error, contains('校验失败'));
    expect(events, isEmpty);
    expect(app.queue.isBusy, isFalse);
    expect(await releases.archive.exists(), isFalse);
  });

  test('用户强制取消命令退出时不交接更新', () async {
    await ready();
    final started = Completer<void>();
    final finish = Completer<void>();
    final backup = app.queue.run('备份', (ticket) {
      ticket.attach(() async => finish.complete());
      started.complete();
      return finish.future;
    });
    await started.future;
    await app.quit(force: true);
    await backup;
    expect(events, ['cleanup', 'exit 0']);
  });

  test('自动更新包丢失时提示并继续正常退出', () async {
    await ready();
    await releases.archive.delete();
    app.onAutomaticUpdateError = (message) async => events.add('notice');
    await app.quit();
    expect(events, ['notice', 'cleanup', 'exit 0']);
  });

  testWidgets('手动检查可重试、下载并推迟重启', (tester) async {
    updates.configure(UpdateMode.manual);
    releases.error = const ReleaseException('网络不可用');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: UpdateButton(controller: app)),
      ),
    );
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(find.text('网络不可用'), findsOneWidget);
    releases.error = null;
    await tester.tap(find.text('重新检查'));
    await tester.pumpAndSettle();
    expect(find.text('发布详情'), findsOneWidget);
    await tester.tap(find.text('下载更新'));
    await tester.pumpAndSettle();
    expect(find.text('v2.10.0 已校验'), findsOneWidget);
    await tester.tap(find.text('安装并重启'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    expect(events, isEmpty);
    expect(updates.ready, isTrue);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('v2.10.0 已就绪'), findsOneWidget);
  });
}

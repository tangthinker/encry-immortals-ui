import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/app_preferences.dart';
import '../core/updates/github_releases.dart';
import '../core/updates/macos_installer.dart';
import '../core/updates/windows_installer.dart';
import 'app_info.dart';

enum UpdateStage {
  idle,
  checking,
  current,
  available,
  downloading,
  ready,
  installing,
  failed,
}

typedef UpdateInstaller = Future<void> Function(
  File file,
  AppRelease release, {
  required bool relaunch,
});

/// 独立于工作区与解锁会话。只有 AppController 能决定何时可以退出并交接安装。
class AppUpdates extends ChangeNotifier {
  AppUpdates({
    required this.target,
    required this.releases,
    required this.installer,
  });

  factory AppUpdates.desktop() {
    // 保持原安装包的架构，Apple Silicon 上的 Universal 版也继续下载 Universal。
    const arch = String.fromEnvironment('EIMMORTAL_MACOS_ARCH');
    final target = Platform.isWindows
        ? (isWindowsPortable()
              ? UpdateTarget.windowsPortable
              : UpdateTarget.windowsInstaller)
        : (arch == 'arm64'
              ? UpdateTarget.macosArm64
              : UpdateTarget.macosUniversal);
    return AppUpdates(
      target: target,
      releases: GitHubReleases(),
      installer: kReleaseMode && (Platform.isMacOS || Platform.isWindows)
          ? _launch
          : null,
    );
  }

  static Future<void> _launch(
    File file,
    AppRelease release, {
    required bool relaunch,
  }) {
    if (Platform.isWindows) {
      return launchWindowsUpdate(
        file,
        release.version,
        sha256: release.sha256,
        relaunch: relaunch,
      );
    }
    return launchMacOSUpdate(file, release.version, relaunch: relaunch);
  }

  final UpdateTarget target;
  final GitHubReleases releases;
  final UpdateInstaller? installer;

  UpdateMode _mode = UpdateMode.notify;
  UpdateMode get mode => _mode;
  UpdateStage _stage = UpdateStage.idle;
  UpdateStage get stage => _stage;
  AppRelease? _release;
  AppRelease? get release => _release;
  double _progress = 0;
  double get progress => _progress;
  String? _error;
  String? get error => _error;
  File? _archive;
  Timer? _timer;
  int _generation = 0;
  bool _closed = false;

  bool get ready => stage == UpdateStage.ready;
  bool get installOnQuit => ready && mode == UpdateMode.automatic;
  bool get canCheck =>
      !_closed &&
      !ready &&
      stage != UpdateStage.checking &&
      stage != UpdateStage.downloading &&
      stage != UpdateStage.installing;

  void configure(UpdateMode mode) {
    if (_closed) return;
    _timer?.cancel();
    if (_mode == UpdateMode.automatic && mode != _mode) cancelDownload();
    _mode = mode;
    notifyListeners();
    // 开发构建只允许手动检查，避免替换本地调试程序。
    if (installer == null || mode == UpdateMode.manual) return;
    _timer = Timer.periodic(
      const Duration(hours: 12),
      (_) => unawaited(check()),
    );
    if (stage == UpdateStage.available) {
      if (mode == UpdateMode.automatic) unawaited(download());
    } else {
      unawaited(check());
    }
  }

  Future<void> check() async {
    if (!canCheck) return;
    final generation = _generation;
    _release = null;
    _setStage(UpdateStage.checking);
    try {
      final next = await releases.check(appVersion, target);
      if (generation != _generation) return;
      _release = next;
      _setStage(next == null ? UpdateStage.current : UpdateStage.available);
      if (next != null && mode == UpdateMode.automatic) await download();
    } catch (error) {
      if (generation == _generation) _fail(error, '无法检查更新，请稍后重试。');
    }
  }

  Future<void> download() async {
    final next = release;
    if (installer == null || next == null || !canCheck) return;
    final generation = _generation;
    _progress = 0;
    _setStage(UpdateStage.downloading);
    try {
      final file = await releases.download(next, (fraction) {
        if (generation != _generation) return;
        _progress = fraction;
        notifyListeners();
      });
      if (generation != _generation) {
        await _remove(file);
        return;
      }
      _archive = file;
      _setStage(UpdateStage.ready);
    } catch (error) {
      if (generation == _generation) _fail(error, '下载失败，请稍后重试。');
    }
  }

  void cancelDownload() {
    if (_closed || stage != UpdateStage.downloading) return;
    _generation++;
    unawaited(releases.close());
    _setStage(UpdateStage.available);
  }

  /// 调用方在命令队列空闲时独占队列，直到退出或交接失败。
  Future<bool> launchInstaller({required bool relaunch}) async {
    if (_closed || !ready) return false;
    final file = _archive!;
    final next = release!;
    _setStage(UpdateStage.installing);
    try {
      // 在托盘中可能已驻留数天，不能沿用下载时的校验结果。
      await next.verify(file);
      await installer!(file, next, relaunch: relaunch);
      _archive = null; // 文件清理由独立安装助手接管。
      return true;
    } catch (error) {
      _archive = null;
      await _remove(file);
      _fail(error, '无法启动更新，请从 GitHub Releases 手动安装。');
      return false;
    }
  }

  void _setStage(UpdateStage value) {
    _stage = value;
    if (value != UpdateStage.failed) _error = null;
    if (!_closed) notifyListeners();
  }

  void _fail(Object error, String fallback) {
    _error = error is ReleaseException ? error.message : fallback;
    _setStage(UpdateStage.failed);
  }

  static Future<void> _remove(File file) async {
    try {
      await file.delete();
      await file.parent.delete();
    } on FileSystemException {
      // 系统可能已经清理临时文件。
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _generation++;
    _timer?.cancel();
    await releases.close();
    final file = _archive;
    if (file != null) await _remove(file);
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

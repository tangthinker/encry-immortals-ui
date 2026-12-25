import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;

import 'github_releases.dart';

/// Inno Setup 在安装目录创建同名的 uninsNNN.exe 和 uninsNNN.dat。
bool isWindowsPortable({Directory? applicationDirectory}) {
  final directory =
      applicationDirectory ?? File(Platform.resolvedExecutable).parent;
  final uninstaller = RegExp(r'^unins\d{3}\.exe$', caseSensitive: false);
  try {
    return !directory
        .listSync(followLinks: false)
        .whereType<File>()
        .any(
          (file) =>
              uninstaller.hasMatch(p.basename(file.path)) &&
              File(p.setExtension(file.path, '.dat')).existsSync(),
        );
  } on FileSystemException {
    // 受限目录不能阻止启动。安装前会再次核对包类型。
    return true;
  }
}

Future<void> launchWindowsUpdate(
  File archive,
  String version, {
  required bool relaunch,
  required String sha256,
}) async {
  final executable = File(Platform.resolvedExecutable);
  final local = Platform.environment['LOCALAPPDATA'];
  if (!Platform.isWindows ||
      local == null ||
      !p.isAbsolute(local) ||
      p.basename(executable.path) != 'encry_immortals_ui.exe') {
    throw const ReleaseException('请在正式版 Windows 应用中安装更新。');
  }
  final target = isWindowsPortable()
      ? UpdateTarget.windowsPortable
      : UpdateTarget.windowsInstaller;
  if (p.basename(archive.path) != target.fileName(version) ||
      !RegExp(r'^[a-f0-9]{64}$').hasMatch(sha256) ||
      !await archive.exists()) {
    throw const ReleaseException('更新包缺失或与当前安装方式不匹配，请重新检查更新。');
  }

  // 不能从安装目录直接运行助手，否则助手自身也会被 Windows 锁定。
  final helper = File(p.join(executable.parent.path, 'bin', 'update.exe'));
  final cache = Directory(p.join(local, 'EncryImmortals', 'Updater'));
  await cache.create(recursive: true);
  final copy = await helper.copy(p.join(cache.path, 'update.exe'));
  const expected = String.fromEnvironment('EIMMORTAL_UPDATER_SHA256');
  if (expected.isEmpty ||
      (await crypto.sha256.bind(copy.openRead()).first).toString() !=
          expected) {
    throw const ReleaseException('更新助手校验失败，请从 GitHub Releases 手动安装。');
  }
  await Process.start(
    copy.path,
    ['$pid', executable.path, archive.absolute.path, sha256, '$relaunch'],
    mode: ProcessStartMode.detached,
    workingDirectory: cache.path,
  );
}

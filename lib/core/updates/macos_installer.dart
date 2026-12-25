import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;

import 'github_releases.dart';

/// [archive] 来自经过 SHA-256 校验的 GitHub Release，放在独立临时目录中。
Future<void> launchMacOSUpdate(
  File archive,
  String version, {
  required bool relaunch,
}) => prepareMacOSUpdate(
  archive,
  version,
  current: File(Platform.resolvedExecutable).parent.parent.parent,
  parentPid: pid,
  relaunch: relaunch,
);

@visibleForTesting
Future<void> prepareMacOSUpdate(
  File archive,
  String version, {
  required Directory current,
  required int parentPid,
  required bool relaunch,
}) async {
  if (!current.path.endsWith('.app') ||
      current.path.contains('/AppTranslocation/')) {
    throw const ReleaseException('请将应用移至“应用程序”文件夹后重新打开，再进行更新。');
  }
  if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) {
    throw const ReleaseException('无效的更新版本号。');
  }

  // 复用当前应用的指定要求（包含 Apple 证书链和 Team ID）。仅 ad-hoc
  // 构建的要求是每次构建都会变化的 cdhash，不能用来验证下一版。
  final signature = await Process.run('/usr/bin/codesign', [
    '-d',
    '-r-',
    current.path,
  ]);
  final requirement = signature.stdout.toString().trim();
  const prefix = 'designated => ';
  if (signature.exitCode != 0 ||
      !(requirement.startsWith(prefix) ||
          requirement.startsWith('# designated => cdhash '))) {
    throw const ReleaseException('无法确认当前应用的代码签名，请手动更新。');
  }
  final signer = requirement.startsWith(prefix)
      ? ' and (${requirement.substring(prefix.length)})'
      : '';
  const id = 'dev.tangthinker.encryimmortals';

  // 放在原应用所在文件系统，以便退出后原子交换新旧 bundle。
  final Directory stage;
  try {
    stage = await current.parent.createTemp('.encry-immortals-update-');
  } on FileSystemException {
    throw const ReleaseException('应用所在目录不可写。请从磁盘映像移至可写的“应用程序”文件夹后重试。');
  }
  try {
    final unpack = await Process.run('/usr/bin/ditto', [
      '-x',
      '-k',
      archive.path,
      stage.path,
    ]);
    final app = p.join(stage.path, 'Encry Immortals.app');
    if (unpack.exitCode != 0 ||
        await FileSystemEntity.type(app, followLinks: false) !=
            FileSystemEntityType.directory ||
        !await File(p.join(app, 'Contents', 'Resources', 'bin', 'eimmortal'))
            .exists()) {
      throw const ReleaseException('无法解压 macOS 更新包或应用不完整。');
    }
    final verified = await Process.run('/usr/bin/codesign', [
      '--verify',
      '--deep',
      '--strict',
      '-R=identifier "$id" and info[CFBundleIdentifier] = "$id" '
          'and info[CFBundleShortVersionString] = "$version"$signer',
      app,
    ]);
    if (verified.exitCode != 0) {
      throw const ReleaseException('更新包的代码签名、应用标识或版本不匹配，已停止更新。');
    }

    final helper = await Process.start(
      '/usr/bin/osascript',
      [
        '-l',
        'JavaScript',
        '-e',
        _installer,
        '$parentPid',
        current.path,
        app,
        '$relaunch',
      ],
      mode: ProcessStartMode.detachedWithStdio,
      workingDirectory: '/',
    );
    try {
      // 等到助手完成初始化才允许主进程退出。
      await helper.stdout.first.timeout(const Duration(seconds: 10));
    } catch (_) {
      helper.kill();
      throw const ReleaseException('无法启动 macOS 更新助手。');
    }
  } catch (_) {
    await stage.delete(recursive: true);
    rethrow;
  }
  try {
    await archive.delete();
    await archive.parent.delete();
  } on FileSystemException {
    // 已交给助手，临时文件清理失败不应中断退出。
  }
}

// 系统自带的 JavaScript for Automation 可在客户端退出后继续执行。
// renamex_np(RENAME_SWAP) 保证原路径始终有完整的应用，重启失败时再交换回来。
const _installer = r'''
ObjC.import('AppKit')
ObjC.bindFunction('renamex_np', ['int', ['string', 'string', 'unsigned int']])
ObjC.bindFunction('kill', ['int', ['int', 'int']])
function run([pid, current, staged, relaunch]) {
  const swap = () => $.renamex_np(current, staged, 2 /* RENAME_SWAP */) === 0
  const clean = () => $.NSFileManager.defaultManager.removeItemAtPathError(
      $(staged).stringByDeletingLastPathComponent, null)
  const open = () => {
    try {
      return $.NSWorkspace.sharedWorkspace.openURL($.NSURL.fileURLWithPath(current))
    } catch (_) {
      return false
    }
  }
  $.NSFileHandle.fileHandleWithStandardOutput.writeData($('ready').dataUsingEncoding($.NSUTF8StringEncoding))

  let remaining = 600
  while ($.kill(+pid, 0) === 0 && remaining-- > 0) $.NSThread.sleepForTimeInterval(0.1)
  let restored = true
  if (remaining >= 0 && swap()) {
    if (relaunch !== 'true' || open()) {
      clean()
      return
    }
    restored = swap()
  }
  if (restored) clean()
  const alert = $.NSAlert.alloc.init
  alert.messageText = 'Encry Immortals 更新失败'
  alert.informativeText = restored
    ? '原版本已保留，请检查应用目录的写入权限或手动更新。'
    : '请手动恢复原版本：' + staged
  alert.runModal
}
''';

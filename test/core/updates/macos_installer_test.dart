import 'dart:io';

import 'package:encry_immortals_ui/core/updates/github_releases.dart';
import 'package:encry_immortals_ui/core/updates/macos_installer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  if (!Platform.isMacOS) return;

  late Directory root;
  late Directory current;
  late File archive;

  Future<void> run(String program, List<String> args) async {
    final result = await Process.run(program, args);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  }

  Future<void> fixture(Directory app, String version) async {
    final contents = p.join(app.path, 'Contents');
    final main = File(p.join(contents, 'MacOS', 'Encry Immortals'));
    final sidecar = File(p.join(contents, 'Resources', 'bin', 'eimmortal'));
    for (final target in [main, sidecar]) {
      await target.parent.create(recursive: true);
      await File('/usr/bin/true').copy(target.path);
    }
    await File(p.join(contents, 'Info.plist')).writeAsString('''
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>dev.tangthinker.encryimmortals</string>
  <key>CFBundleExecutable</key><string>Encry Immortals</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
</dict>
</plist>
''');
    await run('/usr/bin/codesign', ['--force', '-s', '-', app.path]);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp("更新测试 ' & ");
    current = Directory(p.join(root.path, "用户重命名的 ' app.app"));
    await fixture(current, '1.0.0');
    final next = Directory(p.join(root.path, 'Encry Immortals.app'));
    await fixture(next, '2.1.0');
    archive = File(p.join(root.path, 'downloads', 'app.zip'));
    await archive.parent.create();
    await run('/usr/bin/ditto', [
      '-c',
      '-k',
      '--sequesterRsrc',
      '--keepParent',
      next.path,
      archive.path,
    ]);
    await next.delete(recursive: true);
  });

  tearDown(() => root.delete(recursive: true));

  Future<String> plist() =>
      File(p.join(current.path, 'Contents', 'Info.plist')).readAsString();

  Future<void> expectRejected(String version) async {
    await expectLater(
      prepareMacOSUpdate(
        archive,
        version,
        current: current,
        parentPid: pid,
        relaunch: false,
      ),
      throwsA(
        isA<ReleaseException>().having(
          (error) => error.message,
          'message',
          contains('版本不匹配'),
        ),
      ),
    );
    expect(await plist(), contains('1.0.0'));
    expect(root.listSync(), hasLength(2));
  }

  test('macOS 拒绝与 tag 版本不符的更新并清理暂存目录', () => expectRejected('2.2.0'));

  test('macOS 拒绝不满足现有应用指定签名要求的更新', () async {
    // 用本地 ad-hoc 签名嵌入额外的指定要求，无需开发者证书。
    await run('/usr/bin/codesign', [
      '--force',
      '-s',
      '-',
      '-r=designated => identifier "dev.tangthinker.encryimmortals" '
          'and info[CFBundleShortVersionString] = "1.0.0"',
      current.path,
    ]);
    await expectRejected('2.1.0');
  });

  test('macOS 助手等待原进程退出，原位交换应用并清理文件', () async {
    final parent = await Process.start('/bin/sleep', ['30']);
    try {
      await prepareMacOSUpdate(
        archive,
        '2.1.0',
        current: current,
        parentPid: parent.pid,
        relaunch: false,
      );
      expect(await plist(), contains('1.0.0'));
      expect(await archive.exists(), isFalse);
    } finally {
      parent.kill();
      await parent.exitCode;
    }
    for (var i = 0; i < 100 && root.listSync().length > 1; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(await plist(), contains('2.1.0'));
    expect(root.listSync(), hasLength(1));
  });
}

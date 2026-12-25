import 'dart:io';

import 'package:encry_immortals_ui/core/updates/windows_installer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('仅配套的 Inno Setup 卸载程序和数据文件标记安装版', () async {
    final dir = await Directory.systemTemp.createTemp('Encry Immortals 测试 & ');
    addTearDown(() => dir.delete(recursive: true));
    bool portable() => isWindowsPortable(applicationDirectory: dir);

    expect(portable(), isTrue);
    await File(p.join(dir.path, 'unins001.exe')).create();
    await File(p.join(dir.path, 'unins000.dat')).create();
    expect(portable(), isTrue);
    await File(p.join(dir.path, 'unins001.dat')).create();
    expect(portable(), isFalse);
  });

  test('无法列出应用目录时检查更新不阻塞启动', () {
    expect(
      isWindowsPortable(applicationDirectory: Directory('test/missing/app')),
      isTrue,
    );
  });
}

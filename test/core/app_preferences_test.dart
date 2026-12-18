import 'dart:io';

import 'package:encry_immortals_ui/core/app_paths.dart';
import 'package:encry_immortals_ui/core/app_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late AppPaths paths;
  late AppPreferencesStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('eimmortal_prefs_');
    paths = AppPaths(root: p.join(temp.path, 'app'));
    await paths.ensure();
    store = AppPreferencesStore(paths);
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('缺少偏好文件时默认浅色与开启托盘驻留', () async {
    final prefs = await store.load();
    expect(prefs.themeMode, AppThemeMode.light);
    expect(prefs.minimizeToTrayOnClose, isTrue);
  });

  test('保存并恢复主题与托盘开关，文件权限为 0600', () async {
    await store.save(
      const AppPreferences(
        themeMode: AppThemeMode.dark,
        minimizeToTrayOnClose: false,
      ),
    );
    final loadedDark = await store.load();
    expect(loadedDark.themeMode, AppThemeMode.dark);
    expect(loadedDark.minimizeToTrayOnClose, isFalse);
    if (!Platform.isWindows) {
      final mode = File(paths.preferencesFile).statSync().mode & 0x1FF;
      expect(mode, 0x180);
    }
    await store.save(
      loadedDark.copyWith(themeMode: AppThemeMode.system, minimizeToTrayOnClose: true),
    );
    final loadedSystem = await store.load();
    expect(loadedSystem.themeMode, AppThemeMode.system);
    expect(loadedSystem.minimizeToTrayOnClose, isTrue);
  });

  test('旧版 JSON 缺少托盘字段或类型非法时默认开启', () async {
    await File(paths.preferencesFile).writeAsString('{"theme_mode":"dark"}');
    var loaded = await store.load();
    expect(loaded.themeMode, AppThemeMode.dark);
    expect(loaded.minimizeToTrayOnClose, isTrue);

    await File(
      paths.preferencesFile,
    ).writeAsString('{"theme_mode":"light","minimize_to_tray_on_close":"yes"}');
    loaded = await store.load();
    expect(loaded.minimizeToTrayOnClose, isTrue);
  });

  test('损坏的偏好文件回退浅色', () async {
    await File(paths.preferencesFile).writeAsString('not json');
    final prefs = await store.load();
    expect(prefs.themeMode, AppThemeMode.light);
    expect(prefs.minimizeToTrayOnClose, isTrue);
    await File(paths.preferencesFile).writeAsString('{"theme_mode":"neon"}');
    expect((await store.load()).themeMode, AppThemeMode.light);
  });
}

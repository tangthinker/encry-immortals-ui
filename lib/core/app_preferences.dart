import 'dart:convert';
import 'dart:io';

import 'app_paths.dart';
import 'private_file.dart';

/// 首次启动默认浅色；用户可在设置页改为跟随系统或固定深色。
enum AppThemeMode {
  light,
  system,
  dark;

  String get label => switch (this) {
    AppThemeMode.light => '浅色',
    AppThemeMode.system => '跟随系统',
    AppThemeMode.dark => '深色',
  };

  static AppThemeMode parse(Object? value) {
    return switch (value) {
      'light' => AppThemeMode.light,
      'system' => AppThemeMode.system,
      'dark' => AppThemeMode.dark,
      _ => AppThemeMode.light,
    };
  }
}

enum UpdateMode { manual, notify, automatic }

class AppPreferences {
  const AppPreferences({
    this.themeMode = AppThemeMode.light,
    this.minimizeToTrayOnClose = true,
    this.showDockIcon = true,
    this.updateMode = UpdateMode.notify,
  });

  static const int currentSchema = 1;

  final AppThemeMode themeMode;
  final bool minimizeToTrayOnClose;
  final bool showDockIcon;
  final UpdateMode updateMode;

  AppPreferences copyWith({
    AppThemeMode? themeMode,
    bool? minimizeToTrayOnClose,
    bool? showDockIcon,
    UpdateMode? updateMode,
  }) {
    return AppPreferences(
      themeMode: themeMode ?? this.themeMode,
      minimizeToTrayOnClose:
          minimizeToTrayOnClose ?? this.minimizeToTrayOnClose,
      showDockIcon: showDockIcon ?? this.showDockIcon,
      updateMode: updateMode ?? this.updateMode,
    );
  }

  Map<String, Object?> toJson() => {
    'schema': currentSchema,
    'theme_mode': themeMode.name,
    'minimize_to_tray_on_close': minimizeToTrayOnClose,
    'show_dock_icon': showDockIcon,
    'update_mode': updateMode.name,
  };

  factory AppPreferences.fromJson(Map<String, Object?> json) {
    final rawTray = json['minimize_to_tray_on_close'];
    final rawDock = json['show_dock_icon'];
    return AppPreferences(
      themeMode: AppThemeMode.parse(json['theme_mode']),
      minimizeToTrayOnClose: rawTray is bool ? rawTray : true,
      showDockIcon: rawDock is bool ? rawDock : true,
      updateMode: switch (json['update_mode']) {
        'manual' => UpdateMode.manual,
        'automatic' => UpdateMode.automatic,
        _ => UpdateMode.notify,
      },
    );
  }
}

/// 应用级偏好（外观、托盘驻留等），独立于 vault profile；移除本地配置不会重置。
class AppPreferencesStore {
  AppPreferencesStore(this.paths);

  final AppPaths paths;

  Future<AppPreferences> load() async {
    final file = File(paths.preferencesFile);
    if (!await file.exists()) return const AppPreferences();
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return const AppPreferences();
      return AppPreferences.fromJson(
        decoded.map((key, value) => MapEntry('$key', value)),
      );
    } catch (_) {
      // 外观偏好损坏不应阻止应用启动；回退到默认浅色。
      return const AppPreferences();
    }
  }

  Future<void> save(AppPreferences preferences) async {
    final tmp = File('${paths.preferencesFile}.tmp');
    await tmp.parent.create(recursive: true);
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(preferences.toJson()),
      flush: true,
    );
    await makePrivateFile(tmp.path);
    if (Platform.isWindows && await File(paths.preferencesFile).exists()) {
      await File(paths.preferencesFile).delete();
    }
    await tmp.rename(paths.preferencesFile);
  }
}

import 'dart:io';

import 'package:encry_immortals_ui/app.dart';
import 'package:encry_immortals_ui/app/app_controller.dart';
import 'package:encry_immortals_ui/app/screens/main_shell.dart';
import 'package:encry_immortals_ui/app/screens/unlock_screen.dart';
import 'package:encry_immortals_ui/app/theme.dart';
import 'package:encry_immortals_ui/core/app_paths.dart';
import 'package:encry_immortals_ui/core/core_command.dart';
import 'package:encry_immortals_ui/core/core_result.dart';
import 'package:encry_immortals_ui/core/profile.dart';
import 'package:encry_immortals_ui/core/vault_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_app.dart';

class _PreviewSession implements VaultSession {
  CoreResult _result(CoreCommand command, Object data) => CoreResult(
    command: command,
    arguments: const [],
    exitCode: 0,
    stdout: '',
    stderr: '',
    json: data,
    jsonParsed: true,
    duration: Duration.zero,
    startedAt: DateTime.utc(2026),
  );

  @override
  Future<CoreResult> status({
    bool chain = false,
    void Function(String)? onStderr,
  }) async => _result(CoreCommand.status, {
    'vault_id': 'demo-id',
    'verified': true,
    'warnings': ['演练提醒'],
  });

  @override
  Future<CoreResult> history({void Function(String)? onStderr}) async =>
      _result(CoreCommand.log, []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PreviewController extends AppController {
  _PreviewController()
    : super(
        paths: AppPaths(root: Directory.systemTemp.path),
        acquireInstanceLock: false,
      );

  @override
  final VaultSession session = _PreviewSession();

  @override
  late final Profile profile = Profile(
    id: 'demo',
    name: '工作文稿',
    sourceRoot: paths.root,
    targetDir: paths.root,
    vaultDir: paths.vaultDir,
    configPath: paths.configFile,
    mode: ProfileMode.created,
    createdAt: DateTime.utc(2026),
  );

  @override
  Future<void> refreshTargetLock() async {}
}

void main() {
  Future<void> pumpScreen(WidgetTester tester, Widget home) async {
    await tester.binding.setSurfaceSize(const Size(1000, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    AppColors.apply(Brightness.light);
    await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: home));
    await tester.pumpAndSettle();
  }

  testWidgets(
    '概览保留提醒，可查看详情；切换侧栏和页面不会清空备份备注',
    (tester) async {
      final controller = _PreviewController();
      addTearDown(controller.dispose);
      await pumpScreen(tester, MainShell(controller: controller));

      expect(find.text('演练提醒'), findsOneWidget);
      expect(find.text('demo-id'), findsNothing);
      await tester.tap(find.text('查看详情'));
      await tester.pumpAndSettle();
      expect(find.text('demo-id'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('备份'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '尚未提交的备注');
      await tester.tap(find.byTooltip('隐藏侧边栏'));
      await tester.pumpAndSettle();
      expect(find.text('历史'), findsNothing);
      await tester.tap(find.byTooltip('显示侧边栏'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('概览'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('备份…'));
      await tester.pumpAndSettle();
      expect(find.text('尚未提交的备注'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(
      Platform.isMacOS ? TargetPlatform.macOS : TargetPlatform.windows,
    ),
  );

  testWidgets('解锁时可查看工作区目录，关闭详情后密码保持隐藏', (tester) async {
    final controller = _PreviewController();
    addTearDown(controller.dispose);
    await pumpScreen(tester, UnlockScreen(controller: controller));
    expect(find.text('备份目录'), findsNothing);
    await tester.enterText(find.byType(TextField), 'example');
    await tester.tap(find.byTooltip('工作区详情'));
    await tester.pumpAndSettle();
    expect(find.text('备份目录'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.obscureText, isTrue);
    expect(field.controller!.text, 'example');
  });

  testWidgets('欢迎页可打开关于信息，并从导入向导返回', (tester) async {
    final app = (await tester.runAsync(FakeApp.create))!;
    addTearDown(app.dispose);
    await tester.binding.setSurfaceSize(const Size(1000, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(EncryImmortalsApp(controller: app.controller));
    await tester.pumpAndSettle();
    expect(find.text('应用数据目录'), findsNothing);
    await tester.tap(find.byTooltip('关于 Encry Immortals'));
    await tester.pumpAndSettle();
    expect(find.text('应用数据目录'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入已有工作区'));
    await tester.pumpAndSettle();
    expect(find.text('选择已有备份目录'), findsOneWidget);
    await tester.tap(find.text('返回选择'));
    await tester.pumpAndSettle();
    expect(find.text('新建或导入工作区'), findsOneWidget);
  });
}

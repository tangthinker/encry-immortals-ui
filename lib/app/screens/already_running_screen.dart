import 'dart:io';

import 'package:flutter/material.dart';

import '../widgets/app_mark.dart';
import '../widgets/mac_controls.dart';

class AlreadyRunningScreen extends StatelessWidget {
  const AlreadyRunningScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Scaffold(
      body: Column(
        children: [
          const MacTitlebarSpacer(),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(28),
                child: SizedBox(
                  width: 390,
                  child: Column(
                    children: [
                      const AppMark(size: 64),
                      const SizedBox(height: 22),
                      Text('应用已经在运行', style: type.headlineSmall),
                      const SizedBox(height: 10),
                      Text(
                        '为避免同时写入备份库，请切换到已打开的窗口。',
                        textAlign: TextAlign.center,
                        style: type.bodyMedium,
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: () => exit(0),
                        child: const Text('关闭此窗口'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

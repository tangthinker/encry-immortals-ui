import 'dart:io';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/app_mark.dart';
import '../widgets/mac_controls.dart';

class AlreadyRunningScreen extends StatelessWidget {
  const AlreadyRunningScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          const MacTitlebarSpacer(),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Container(
                  width: 500,
                  padding: const EdgeInsets.all(26),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.borderSoft,
                      width: 0.6,
                    ),
                    boxShadow: AppColors.isDark
                        ? null
                        : [
                            BoxShadow(
                              color: AppColors.controlShadow,
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AppMark(size: 42),
                      const SizedBox(height: 18),
                      Text(
                        '应用已经在运行',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '同一时间只允许一个实例操作备份库，避免控制锁与写入冲突。请切换到已打开的窗口。',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.55,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton(
                          onPressed: () => exit(0),
                          child: const Text('退出'),
                        ),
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

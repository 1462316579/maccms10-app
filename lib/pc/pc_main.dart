import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:window_manager/legacy.dart';

import '../mobile/core/app_config.dart';
import '../mobile/core/session.dart';
import 'pc_app.dart';

/// PC 端启动入口。
Future<void> runPcApp() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 复用移动端核心：本地存储、登录态、API 地址。
  await Session.instance.init();

  // 自定义窗口：隐藏系统标题栏，使用 PC 端自绘窗口控制。
  try {
    await windowManager.ensureInitialized();
    final options = WindowOptions(
      size: const ui.Size(1440, 900),
      minimumSize: const ui.Size(1180, 720),
      center: true,
      backgroundColor: Colors.transparent,
      title: AppConfig.appName,
      titleBarStyle: TitleBarStyle.hidden,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      if (Platform.isWindows) {
        await windowManager.setAsFrameless();
      } else {
        await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
      }
      await windowManager.show();
      await windowManager.focus();
    });
  } catch (_) {
    // 非桌面或插件未就绪时不阻断启动。
  }

  runApp(const PcApp());
}

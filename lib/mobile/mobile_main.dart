import 'package:idsfun/mobile/core/app_log.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/session.dart';
import 'core/vpn_guard.dart';
import 'reference/models/ads_model.dart';
import 'reference/models/user_model.dart';
import 'widgets/default_avatar_image.dart';

/// 移动端启动入口，由根目录 `lib/main.dart` 在 Android / iOS 上调用。
Future<void> runMobileApp() async {
  WidgetsFlutterBinding.ensureInitialized();

  final platformDark =
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
      Brightness.dark;
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: platformDark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: platformDark
          ? Brightness.light
          : Brightness.dark,
    ),
  );
  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  } catch (_) {}

  ErrorWidget.builder = (details) {
    return Material(
      color: const Color(0xFF070B18),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '启动异常: ${details.exception}',
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ),
      ),
    );
  };

  runApp(const VpnGuard(child: MobileApp()));

  // Bootstrap 初始化不再阻塞首帧：Session / UserStore / 广告 / 默认头像
  // 在后台异步完成，避免启动阶段主线程长时间忙碌导致 ANR。
  unawaited(() async {
    try {
      await Session.instance.init();
    } catch (e, st) {
      appLog('Session init failed: $e\n$st');
    }
    try {
      await UserStore().init();
    } catch (e, st) {
      appLog('UserStore init failed: $e\n$st');
    }
    unawaited(AdsManager.instance.init());
    unawaited(AppDefaultAvatar.instance.refresh());
  }());
}

// Windows 桌面窗口初始化（从 `main.dart` 搬出来，只为守住 300 行红线）。
//
// 行为一字未改：初始 1280×800（≥1040 可见三栏形态），最小 720×480。
library;

import 'dart:io' show Platform;

import 'package:flutter/widgets.dart' show Size;
import 'package:window_manager/window_manager.dart';

/// 非 Windows 平台直接返回（桌面窗口 API 在移动端不存在）。
Future<void> setupDesktopWindow() async {
  if (!Platform.isWindows) return;
  await windowManager.ensureInitialized();
  const WindowOptions options = WindowOptions(
    size: Size(1280, 800),
    minimumSize: Size(720, 480),
    title: 'qingdan',
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });
}

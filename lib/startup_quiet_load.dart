/// 启动时那几件「读不到就用默认值」的活。
///
/// 主题、界面偏好、通知服务、通知设置——四件都是同一个脾气：**失败只打日志，
/// 不许阻塞启动**。以前它们挤在 `main()` 里，每加一处偏好 `main` 就长一截；
/// 收进这里，`main` 只负责装配与 `runApp`。
library;

import 'package:flutter/foundation.dart';

import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/settings/settings_model.dart';
import 'package:qingdan/notify/notification_service.dart';
import 'package:qingdan/notify/notify_settings.dart';
import 'package:qingdan/theme/theme_mode_model.dart';

/// 依次恢复四份本地状态；任一失败都不抛。
///
/// [onPayload] 收到的是通知的 payload 原文（点通知时触发）。调用方从 `main`
/// 里传一个捕获局部路由器的闭包——回调真正执行时装配早已完成。
Future<void> loadStartupStateQuietly({
  required ThemeModeModel themeModel,
  required SettingsModel settingsModel,
  required NotificationService notifications,
  required NotifySettingsStore notifySettings,
  required void Function(String? payload) onPayload,
  PickupModel? pickupModel,
}) async {
  // 主题持久化：启动时恢复上次选择（失败仅回退跟随系统，不阻塞启动）。
  try {
    await themeModel.loadPersisted();
  } catch (e) {
    debugPrint('主题持久化读取失败，回退跟随系统：$e');
  }

  // 界面偏好（默认页签 / 角标开关，M5 定案第 2、10 条）：同样是「读不到就用默认值」。
  try {
    await settingsModel.load();
  } catch (e) {
    debugPrint('界面偏好读取失败，用默认值：$e');
  }

  // 通知（M6-C2）：只在 Android 生效（§0.1）。Windows 上 initialize() 走不通、
  // 插件通道缺失，都只打一行日志。
  try {
    await notifications.initialize(
        onResponse: (response) => onPayload(response.payload));
  } catch (e) {
    // 打全文而不是 runtimeType：1.0.20 就是靠这条日志才发现 `invalid_icon`
    // （R8 删了通知小图标，initialize 直接抛，通道一个都没建出来）。
    debugPrint('通知初始化失败，提醒功能本次会话不可用：$e');
  }

  try {
    await notifySettings.load();
  } catch (e) {
    debugPrint('通知设置读取失败，用默认值：${e.runtimeType}');
  }

  // 取件码的打开策略与自定义站点（v1.1.1）：同样是读不到就用内置 7 条 + 自动档。
  final PickupModel? pickup = pickupModel;
  if (pickup != null) {
    try {
      await pickup.load();
    } catch (e) {
      debugPrint('取件码设置读取失败，用内置站点与自动策略：${e.runtimeType}');
    }
  }
}

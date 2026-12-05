/// 真机实现：把 [NotificationSink] / [NotificationShower] 转发到
/// `flutter_local_notifications` 插件（v1.0.20 从 `notification_service.dart` 拆出，
/// 让引擎本体保持在 300 行以内）。
///
/// 插件 API 签名全部核对过 pub 缓存源码（本机 `F:/Code/AndroidStudio-Cache/
/// hosted/pub.dev/`：flutter_local_notifications **22.3.1** + platform_interface
/// **12.2.0**），逐条写在调用点注释里——网上大量 9.x/16.x 教程的参数名与此不同。
library;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:qingdan/notify/notification_service.dart';
import 'package:qingdan/notify/reminder_plan.dart';

/// 真机用的 [NotificationSink]：转发到 `flutter_local_notifications` 插件。
class PluginNotificationSink implements NotificationSink, NotificationShower {
  PluginNotificationSink([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();
  final FlutterLocalNotificationsPlugin _plugin;

  /// 非 Android 返回 null（`T? resolvePlatformSpecificImplementation<T>()`）。
  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> initialize(
      {DidReceiveNotificationResponseCallback? onResponse}) async {
    tzdata.initializeTimeZones(); // 只装载时区数据库；不调 setLocalLocation（§0.2）
    // **先建通道，再 initialize**：两者互不依赖（`createNotificationChannel`
    // 走的是平台实例，不需要先 initialize），而 initialize 会因为资源缺失等
    // 原因抛异常。1.0.20 的故障就是顺序反了——initialize 抛 invalid_icon，
    // 后面两个 createNotificationChannel 一行都没跑，通道根本不存在。
    // 通道先建出来，即使初始化失败，用户也能在系统设置里看见并调整它。
    await _createChannels();
    // 22.3.1: `Future<bool?> initialize({required InitializationSettings settings,
    //   DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    //   DidReceiveBackgroundNotificationResponseCallback? ...})`
    await _plugin.initialize(
      settings: const InitializationSettings(
          android: AndroidInitializationSettings(kNotificationIcon)),
      onDidReceiveNotificationResponse: onResponse,
    );
  }

  /// 22.x 只有单数版 `createNotificationChannel(AndroidNotificationChannel)`；
  /// AndroidNotificationChannel(this.id, this.name, {description, importance, …})
  ///
  /// 通道已存在时系统**不会**用新参数覆盖 importance/描述——这是 Android 的设计
  /// （用户可以自己改，应用不许回滚），所以这里重复调用是幂等的。
  Future<void> _createChannels() async {
    final AndroidFlutterLocalNotificationsPlugin? a = _android;
    await a?.createNotificationChannel(const AndroidNotificationChannel(
        kTaskChannelId, kTaskChannelName,
        description: '清单任务的到期与提前提醒', importance: Importance.high));
    await a?.createNotificationChannel(const AndroidNotificationChannel(
        kChaoxingChannelId, kChaoxingChannelName,
        description: '学习通作业与课堂活动的截止提醒', importance: Importance.high));
  }

  @override
  Future<bool> requestPermission() async =>
      // `requestNotificationsPermission()` → `Future<bool?>`：API 33+ 要
      // POST_NOTIFICATIONS，更旧的版本是 no-op。
      await _android?.requestNotificationsPermission() ?? false;

  @override
  Future<bool> isEnabled() async =>
      // `areNotificationsEnabled()` → `Future<bool?>`：系统总开关与权限的综合结果。
      await _android?.areNotificationsEnabled() ?? false;

  @override
  Future<void> cancelAll() => _plugin.cancelAll(); // `Future<void> cancelAll()`

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? subtext,
    required String channelId,
    required String channelName,
  }) =>
      // 22.3.1: `Future<void> show({required int id, String? title, String? body,
      //   NotificationDetails? notificationDetails, String? payload})`
      _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(channelId, channelName,
                importance: Importance.high,
                priority: Priority.high,
                subText: subtext)),
      );

  @override
  Future<void> schedule(ScheduledReminder item) async {
    final Reminder r = item.reminder;
    final bool fromChaoxing = r.kind == kChaoxingReminderKind;
    // 22.3.1: `Future<void> zonedSchedule({required int id, required TZDateTime
    //   scheduledDate, required NotificationDetails notificationDetails,
    //   required AndroidScheduleMode androidScheduleMode, String? title,
    //   String? body, String? payload, DateTimeComponents? matchDateTimeComponents})`
    //   —— 前四个都是 **required 命名参数**（Android 实现里那个叫 scheduleMode）。
    await _plugin.zonedSchedule(
      id: item.id,
      scheduledDate: tz.TZDateTime.from(r.at.toUtc(), tz.UTC), // §0.2 绝对时刻
      notificationDetails: NotificationDetails(
          // AndroidNotificationDetails(this.channelId, this.channelName, {...})：
          // 通道 id/名仍是位置参数；子文本字段名是 `subText`（不是 `subtext`）。
          android: AndroidNotificationDetails(
              fromChaoxing ? kChaoxingChannelId : kTaskChannelId,
              fromChaoxing ? kChaoxingChannelName : kTaskChannelName,
              importance: Importance.high,
              priority: Priority.high,
              subText: r.subtext)),
      androidScheduleMode: kAndroidScheduleMode,
      title: r.title,
      body: r.body,
      payload: r.payload,
    );
  }
}

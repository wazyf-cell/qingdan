/// 通知引擎层（M6-C2）：初始化 / 权限查询 / 「先 cancelAll 再全量重排」。
///
/// 插件 API 签名全部核对过 pub 缓存源码（本机 `F:/Code/AndroidStudio-Cache/
/// hosted/pub.dev/`：flutter_local_notifications **22.3.1** + platform_interface
/// **12.2.0**），逐条写在调用点注释里——网上大量 9.x/16.x 教程的参数名与此不同。
/// 时区（§0.2）：`initializeTimeZones()` 后**不设 local location**，排程用绝对时刻
/// `tz.TZDateTime.from(at.toUtc(), tz.UTC)`；跨夏令时会偏一小时，中国不实行夏令时、
/// 对本用户无影响，**不要为此引入 `flutter_timezone`**。闹钟用非精确模式
/// `inexactAllowWhileIdle`（§0.2.4），故不需要 `SCHEDULE_EXACT_ALARM` 权限。
/// 任何一次插件调用失败都只 `debugPrint` 不外抛：通知是增强功能，不能拖垮启动。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:qingdan/notify/notification_diagnostics.dart';
import 'package:qingdan/notify/notify_send_result.dart';
import 'package:qingdan/notify/plugin_notification_sink.dart';
import 'package:qingdan/notify/reminder_plan.dart';

/// Android 通道。创建后**不要改 id**（改了旧通道会残留在系统通知设置里）。
const String kTaskChannelId = 'qingdan_task', kTaskChannelName = '清单提醒';
const String kChaoxingChannelId = 'qingdan_chaoxing',
    kChaoxingChannelName = '学习通提醒';

/// 非精确闹钟：不要换成 `exact` / `alarmClock`，那需要额外的精确闹钟权限。
const AndroidScheduleMode kAndroidScheduleMode =
    AndroidScheduleMode.inexactAllowWhileIdle;

/// 通知小图标名。插件按 **drawable/** 解析它（`...Plugin.java:855` →
/// `getIdentifier(name, DRAWABLE, packageName)`），`@mipmap/ic_launcher` 不在这个
/// 命名空间里，早前写 'ic_launcher' 的结果是通知照发、小图标空白。
/// 资源在 `res/drawable/ic_stat_qingdan.xml`（纯白剪影，Android 只认 alpha）。
const String kNotificationIcon = 'ic_stat_qingdan';

/// 通知只在 Android 生效（§0.1）。补充实测：22.3.1 带了 windows 子包，但
/// `initialize()` 在 windows 分支要求 `settings.windows != null` 否则抛
/// `ArgumentError`（L186-191），排程路径也不完整——仍按「仅 Android」接线。
bool notificationPlatformSupported() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// 排下去的一条通知：[id] = 过滤后列表的下标（每次都全量重排，下标足够稳定，
/// 也不会像 hash 那样碰撞到让两条提醒互相顶掉）。
class ScheduledReminder {
  const ScheduledReminder(this.id, this.reminder);
  final int id;
  final Reminder reminder;
}

/// 引擎依赖的最小能力面：真实实现碰插件，测试装假的来断言调用序列与 id。
abstract class NotificationSink {
  Future<void> initialize({DidReceiveNotificationResponseCallback? onResponse});
  Future<bool> requestPermission();
  Future<bool> isEnabled();
  Future<void> cancelAll();
  Future<void> schedule(ScheduledReminder item);
}

/// 「立刻弹一条」的独立能力面（设置页的测试通知用）。
///
/// 不与 [NotificationSink] 合并：已有测试里的假 sink 是 `implements
/// NotificationSink`，往那个接口上加方法会让它们全部编译失败；拆成独立接口后，
/// 真插件同时实现两者，假 sink 不实现就只是「测试通知不可用」，排程测试不受影响。
abstract interface class NotificationShower {
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? subtext,
    required String channelId,
    required String channelName,
  });
}

/// 排程策略：一律全量重排，不做增量 diff（通知只有几十条，全量更不容易出错）。
class NotificationService {
  NotificationService({
    NotificationSink? sink,
    bool Function()? supported,
    this.receiptDelay = kNotifyReceiptDelay,
    Future<NotifyDiagnostics?> Function({String? channelId})? diagnostics,
  })  : _sink = sink ?? PluginNotificationSink(),
        _supported = supported ?? notificationPlatformSupported,
        _diagnostics = diagnostics ?? NotificationDiagnosticsReader.read;
  final NotificationSink _sink;
  final bool Function() _supported;

  /// 系统侧诊断读取（发前自检 / 发后回执）。可注入：widget 测试里没有原生通道，
  /// 只有换掉它才能覆盖「被拦」与「弹出来了」两条路径。
  final Future<NotifyDiagnostics?> Function({String? channelId}) _diagnostics;

  /// 发完到读回执之间的等待；测试传 [Duration.zero] 免得真的等。
  final Duration receiptDelay;
  bool get supported => _supported();

  /// 返回通知功能是否可用；异常（Windows / 平台不支持 / 权限被拒）都吞掉。
  Future<bool> initialize({DidReceiveNotificationResponseCallback? onResponse}) =>
      _bool(() async {
        await _sink.initialize(onResponse: onResponse);
        return true;
      }, '通知初始化');

  /// 系统侧四层诊断（权限 / 应用级 / 通道 / 电池优化）。拿不到返回 null。
  Future<NotifyDiagnostics?> diagnose({String? channelId}) =>
      _diagnostics(channelId: channelId ?? kTaskChannelId);

  /// 权限请求时机：首次进入「通知」二级页时调，不在应用启动时调（§C2.5）。
  Future<bool> requestPermission() =>
      _bool(() => _sink.requestPermission(), '通知权限请求');

  Future<bool> notificationsEnabled() =>
      _bool(() => _sink.isEnabled(), '通知状态查询');

  /// 立刻弹一条测试通知，并**用系统回执确认它真的进了通知栏**（v1.0.20）。
  ///
  /// **不经过 `rescheduleAll`**：那条路径会先 `cancelAll()`，点一下测试就会把
  /// 所有已排的提醒清空。这里只调插件的一次性 `show`，不碰排程表。
  /// [kind] 决定用哪个通道（清单 / 学习通），与真实提醒的通道保持一致。
  ///
  /// 三步：
  ///  1. 发前读诊断，有一层在拦就**根本不发**，直接回 [NotifySendOutcome.blocked]
  ///     ——发出去也会被系统静默丢掉，那是自欺；
  ///  2. `show()` 抛异常 → [NotifySendOutcome.failed]；
  ///  3. 发后 300ms 再读一次诊断，回执里有这条 id 才算 [NotifySendOutcome.shown]。
  ///     读不到系统状态（非 Android）回 [NotifySendOutcome.unverified]，不当成功。
  Future<NotifySendResult> showNow({
    required String title,
    required String body,
    String subtext = '',
    String kind = kTaskReminderKind,
  }) async {
    if (!supported) {
      return const NotifySendResult(
          outcome: NotifySendOutcome.unsupported,
          message: '当前平台不支持系统通知。');
    }
    final bool task = kind != kChaoxingReminderKind;
    final String channelId = task ? kTaskChannelId : kChaoxingChannelId;
    final String channelName = task ? kTaskChannelName : kChaoxingChannelName;

    final NotifyDiagnostics? before = await _diagnostics(channelId: channelId);
    if (before != null && before.blocked) {
      return NotifySendResult(
        outcome: NotifySendOutcome.blocked,
        message: '发不出去，${before.reason}',
        before: before,
      );
    }

    final NotificationSink sink = _sink;
    if (sink is! NotificationShower) {
      return NotifySendResult(
        outcome: NotifySendOutcome.failed,
        message: '通知服务未装配，发不出去。',
        before: before,
      );
    }
    try {
      await (sink as NotificationShower).show(
        id: kTestNotificationId,
        title: title,
        body: body,
        subtext: subtext,
        channelId: channelId,
        channelName: channelName,
      );
    } catch (e) {
      debugPrint('测试通知失败：$e');
      return NotifySendResult(
        outcome: NotifySendOutcome.failed,
        // 给用户看的是插件自己的错误码（invalid_icon / invalid_sound 之类），
        // 不含任何用户数据，且比「PlatformException」有用得多。
        // 异常类型一并带上：`$e` 对 StateError 只会打出「Bad state: …」，
        // 光看这行分不清是插件拒收还是参数类型写错了。
        message: '发送失败（${e.runtimeType}）：$e',
        before: before,
      );
    }

    // 系统把通知挂到通知栏不是同步完成的，给一点时间再读回执。
    await Future<void>.delayed(receiptDelay);
    final NotifyDiagnostics? after = await _diagnostics(channelId: channelId);
    if (after == null) {
      return NotifySendResult(
        outcome: NotifySendOutcome.unverified,
        message: '已提交给系统，但读不到通知栏回执（这个平台不支持查询）。',
        before: before,
      );
    }
    if (after.hasActive(kTestNotificationId)) {
      return NotifySendResult(
        outcome: NotifySendOutcome.shown,
        message: '已弹出：通知栏里能读到这条（id $kTestNotificationId）。',
        before: before,
        after: after,
      );
    }
    return NotifySendResult(
      outcome: NotifySendOutcome.failed,
      message: '提交了，但通知栏里读不到这条。'
          '${after.blocked ? after.reason : '可能是厂商省电策略把它拦下了。'}',
      before: before,
      after: after,
    );
  }

  Future<void> cancelAll() async {
    if (!supported) return;
    try {
      await _sink.cancelAll();
    } catch (e) {
      debugPrint('取消全部通知失败：${e.runtimeType}');
    }
  }

  /// 一律先 `cancelAll()` 再逐条重排，返回真正排下去的条数。下标即 id，所以必须
  /// **先滤掉已过去的**（插件 `validateDateIsInTheFuture` 对过去时刻抛异常），
  /// 再取前 [kMaxScheduledReminders] 条，id 才连续。
  Future<int> rescheduleAll(List<Reminder> reminders) async {
    if (!supported) return 0;
    final DateTime now = DateTime.now();
    final List<Reminder> upcoming = <Reminder>[
      for (final Reminder r in reminders)
        if (r.at.isAfter(now)) r,
    ].take(kMaxScheduledReminders).toList(growable: false);
    await cancelAll();
    int ok = 0;
    for (int i = 0; i < upcoming.length; i++) {
      try {
        await _sink.schedule(ScheduledReminder(i, upcoming[i]));
        ok++;
      } catch (e) {
        debugPrint('第 $i 条提醒排程失败：${e.runtimeType}');
      }
    }
    return ok;
  }

  /// 唯一的异常出口：不支持就返回 false。
  ///
  /// **必须打全文，不能只打 runtimeType**：1.0.20 排查「通道建不出来」时，
  /// 日志里只有 `通知初始化 失败：PlatformException`，看不出是哪个 code
  /// （实际是 `invalid_icon`——R8 把通知小图标当不可达资源删了），白查一轮。
  /// `PlatformException` 的 code/message 是插件自己写的枚举式字符串，不含用户数据；
  /// 其它异常同样只来自插件初始化，不涉及任务内容。
  Future<bool> _bool(Future<bool> Function() body, String what) async {
    if (!supported) return false;
    try {
      return await body();
    } catch (e) {
      debugPrint('$what 失败：$e');
      return false;
    }
  }
}

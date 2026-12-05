/// 一次测试通知的结论类型（v1.0.20）。
///
/// 从 `notification_service.dart` 拆出，让引擎本体保持在 300 行以内。
library;

import 'package:flutter/foundation.dart';

import 'package:qingdan/notify/notification_diagnostics.dart';

/// 测试通知固定 id：与提醒的连续下标（0…199）错开，不会互相顶掉。
const int kTestNotificationId = 9001;

/// 发完等多久再读回执。系统把通知挂到通知栏要一点时间；测试里可以覆盖成
/// `Duration.zero`，避免 `pumpAndSettle` 真的等 300ms。
const Duration kNotifyReceiptDelay = Duration(milliseconds: 300);

/// 一条测试通知的最终结论。
///
/// **为什么不是 bool**：`show()` 不抛异常只说明「请求交出去了」，权限被拒 / 应用级
/// 被关 / 通道 importance=NONE 时系统会静默丢掉它。把「交出去了」和「系统里真的
/// 有这条」混成同一个 true，就是 1.0.19 那个假成功的来源。
enum NotifySendOutcome {
  /// 系统回执里读到了这条 id —— 真的弹出来了。
  shown,

  /// 交出去了，但读不到系统状态（非 Android / 通道没注册），无法确认。
  /// **不许当成成功**，UI 要如实说「读不到回执」。
  unverified,

  /// 发之前就知道有一层在拦，根本没发。
  blocked,

  /// 发了但系统回执里没有，或插件抛了异常。
  failed,

  /// 当前平台不支持系统通知。
  unsupported,
}

/// 一次测试通知的完整结果：结论 + 系统侧前后快照。
@immutable
class NotifySendResult {
  const NotifySendResult({
    required this.outcome,
    required this.message,
    this.before,
    this.after,
  });

  final NotifySendOutcome outcome;

  /// 给 UI 的一句话。已点名卡在哪一层，不写「可能是权限被拒」。
  final String message;

  final NotifyDiagnostics? before;
  final NotifyDiagnostics? after;

  bool get shown => outcome == NotifySendOutcome.shown;
}

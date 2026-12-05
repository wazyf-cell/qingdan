/// 通知能不能弹：系统侧四层状态的读取与「卡在哪一层」的判定（v1.0.20）。
///
/// 为什么需要这一层：`flutter_local_notifications` 的 `show()` 在
/// **权限被拒 / 应用级通知被关 / 通道 importance=NONE** 三种情况下都**不抛异常**
/// ——它只是把请求交给系统，系统悄悄丢掉。于是 UI 报「已发送」，通知栏空无一物。
/// 2026-12-01 在 Redmi 上抓到的就是这一组：
///
/// ```
/// POST_NOTIFICATIONS: granted=false
/// AppSettings: com.qingdan.qingdan (10419) importance=NONE userSet=false
/// dumpsys notification: 查不到 qingdan_task / qingdan_chaoxing 两个通道
/// ```
///
/// 结论：判定「发出去了」不能靠插件不抛异常，要靠**系统侧回执**（`activeIds`
/// 里能读到这条 id）。本文件把原生 `notificationDiagnostics` 通道包成类型，
/// 并把四层拦截翻译成一句人话。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 四层拦截，各自可独立成立（可能同时成立多条）。
enum NotifyBlocker {
  /// 应用根本没拿到 POST_NOTIFICATIONS（Android 13+）。
  permission,

  /// 应用级通知被关：`NotificationManager.getImportance() == 0`。
  appLevel,

  /// 目标通道没建出来，或通道 importance == 0（用户单独关了这个通道）。
  channel,

  /// 平台不支持（Windows）——不属于系统拦截，单独一档。
  platform,
}

/// 一次诊断的结果。所有字段都来自系统侧，不是推测。
@immutable
class NotifyDiagnostics {
  const NotifyDiagnostics({
    required this.granted,
    required this.appImportance,
    required this.channelExists,
    required this.channelImportance,
    required this.batteryWhitelisted,
    required this.activeIds,
  });

  /// 拿不到系统状态时的兜底：全部按「未知 → 当作被拦」处理，宁可多提示一句，
  /// 也不要在真的弹不出来时说「已发送」。
  const NotifyDiagnostics.unknown()
      : granted = false,
        appImportance = 0,
        channelExists = false,
        channelImportance = -1,
        batteryWhitelisted = true,
        activeIds = const <int>[];

  final bool granted;

  /// `NotificationManager.getImportance()`：0 = IMPORTANCE_NONE（应用级关）。
  final int appImportance;

  final bool channelExists;

  /// 通道 importance：-1 = 查不到；0 = NONE（用户单独关了这个通道）。
  final int channelImportance;

  /// 是否已加入电池优化白名单。false 时厂商 ROM 可能在后台静默丢通知。
  final bool batteryWhitelisted;

  /// 当前通知栏里本应用的通知 id（`getActiveNotifications()`）。
  final List<int> activeIds;

  bool get appLevelOn => appImportance > 0;
  bool get channelOn => channelExists && channelImportance > 0;

  /// 有没有哪一层明确拦着。true 就说明「现在发不出去」。
  bool get blocked => blockers.isNotEmpty;

  List<NotifyBlocker> get blockers => <NotifyBlocker>[
        if (!granted) NotifyBlocker.permission,
        if (!appLevelOn) NotifyBlocker.appLevel,
        if (!channelOn) NotifyBlocker.channel,
      ];

  /// 通知栏里现在有没有这条（发后回执用）。
  bool hasActive(int id) => activeIds.contains(id);

  /// 一句人话，点名卡在哪一层。UI 直接显示这句，不再写「可能是权限被拒」。
  String get reason {
    final List<NotifyBlocker> bs = blockers;
    if (bs.isEmpty) return '';
    if (bs.contains(NotifyBlocker.permission) && bs.contains(NotifyBlocker.appLevel)) {
      return '原因：应用没有通知权限，且系统里本应用的通知总开关也关着。';
    }
    if (bs.contains(NotifyBlocker.permission)) {
      return '原因：应用没有通知权限（Android 13+ 要在系统弹窗里允许）。';
    }
    if (bs.contains(NotifyBlocker.appLevel)) {
      return '原因：系统里本应用的通知总开关被关闭（或厂商通知管理拦截）。';
    }
    return channelExists
        ? '原因：通知通道「$kChannelLabelFallback」被单独关闭。'
        : '原因：通知通道还没建出来（应用刚装/刚升级，或系统清理过通道）。';
  }

  /// 通道没建时给个中性说法，避免把内部 id 抛给用户。
  static const String kChannelLabelFallback = '提醒';

  /// 从原生返回的 Map 解析；形状不对（旧 APK / 假实现）返回 null。
  static NotifyDiagnostics? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final Object? granted = raw['granted'];
    final Object? appImportance = raw['appImportance'];
    final Object? channelExists = raw['channelExists'];
    final Object? channelImportance = raw['channelImportance'];
    final Object? battery = raw['batteryWhitelisted'];
    if (granted is! bool ||
        appImportance is! int ||
        channelExists is! bool ||
        channelImportance is! int) {
      return null;
    }
    final Object? ids = raw['activeIds'];
    return NotifyDiagnostics(
      granted: granted,
      appImportance: appImportance,
      channelExists: channelExists,
      channelImportance: channelImportance,
      batteryWhitelisted: battery is bool ? battery : true,
      activeIds: <int>[
        if (ids is List)
          for (final Object? id in ids)
            if (id is int) id,
      ],
    );
  }

  /// 测试与日志用的紧凑串（不含用户数据）。
  @override
  String toString() => 'NotifyDiagnostics(granted=$granted, '
      'appImportance=$appImportance, channel=$channelExists/$channelImportance, '
      'battery=$batteryWhitelisted, active=$activeIds)';
}

/// 原生 `qingdan/system` 通道的 `notificationDiagnostics`。
///
/// 与 [SystemIntents] 同一个通道，但**单独放这里**：通知子系统只依赖这一条，
/// 不必为了读诊断把整个系统 Intent 门面拖进来。
class NotificationDiagnosticsReader {
  NotificationDiagnosticsReader._();

  static const MethodChannel _ch = MethodChannel('qingdan/system');

  /// 读诊断最多等多久。**必须设**：通道没有 handler 时（widget 测试、旧 APK、
  /// 原生侧还没注册）`invokeMethod` 既不返回也不抛，整个发送流程会永久挂住。
  /// 真机上也不该为了一次状态查询卡住 UI。
  static const Duration kReadTimeout = Duration(seconds: 2);

  static bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  /// 读一次系统侧状态。非 Android、通道没注册、超时、返回形状不对，一律返回 null
  /// ——调用方按「读不到」处理，不许在这里抛、也不许在这里挂。
  static Future<NotifyDiagnostics?> read({String? channelId}) async {
    if (!_isAndroid) return null;
    try {
      final Object? raw = await _ch
          .invokeMethod<Object?>(
              'notificationDiagnostics', <String, String?>{'channelId': channelId})
          .timeout(kReadTimeout);
      return NotifyDiagnostics.fromMap(raw);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } on TimeoutException {
      return null;
    }
  }
}

/// 设置 ·「通知与提醒」顶部的系统通知权限状态卡（v1.0.20 拆分并加强）。
///
/// 从 `notify_section.dart` 拆出来：那一节已经 294 行，再往里加诊断会超 300。
///
/// **为什么不能只看两个 bool**：1.0.19 只读「权限授权结果」+「areNotificationsEnabled」，
/// 于是 `importance=NONE` 这种**应用级被关**、以及**通道被单独关**的情况都说成
/// 「系统通知总开关被关闭」，用户照着提示去开权限页，回来还是弹不出来。
/// 现在读原生四层（权限 / 应用级 / 通道 / 电池优化），逐层点名。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/notify/notification_diagnostics.dart';
import 'package:qingdan/notify/notification_service.dart';
import 'package:qingdan/platform/system_intents.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

const String kNotifyPermStatusKey = 'notify-perm-status';
const String kNotifyPermOpenKey = 'notify-perm-open';
const String kNotifyPermReasonKey = 'notify-perm-reason';
const String kNotifyPermBatteryKey = 'notify-perm-battery';
const String kNotifyPermLayerKey = 'notify-perm-layer';

/// 系统通知权限状态卡：**首次进入本页才请求权限**，不在启动时请求。
/// 未开启时下方开关仍可操作（用户可以预设），只给一条橙色提示。
class NotifyPermCard extends StatefulWidget {
  const NotifyPermCard({super.key, required this.service});

  final NotificationService service;

  @override
  State<NotifyPermCard> createState() => _NotifyPermCardState();
}

class _NotifyPermCardState extends State<NotifyPermCard> {
  bool? _enabled;
  bool _granted = false;
  bool _systemOn = false;
  NotifyDiagnostics? _diag;
  String? _hint;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  Future<void> _ask() async {
    // 两个信号都要看：requestPermission 只反映授权框的结果，notificationsEnabled
    // 还包含系统里那条「通知总开关」是否被关掉。分开存才能说清是哪一层拦了。
    final bool granted = await widget.service.requestPermission();
    final bool systemOn = await widget.service.notificationsEnabled();
    if (!mounted) return;
    setState(() {
      _granted = granted;
      _systemOn = systemOn;
      _enabled = granted && systemOn;
    });
    // 原生四层诊断**不阻塞主状态**：它是增强信息，读不到就保持 null（回落两个
    // bool 的说法）。放在同一个 await 链里会让「已开启/未开启」也跟着它一起
    // 挂住——测试环境没有原生通道，真机上通道慢也是同理。
    final NotifyDiagnostics? diag = await widget.service.diagnose();
    if (!mounted || diag == null) return;
    setState(() => _diag = diag);
  }

  /// 被禁用时点名原因（用户要能判断去哪个系统页面改）。
  ///
  /// 有原生诊断就按四层说；没有（Windows / 读不到）才回落到两个 bool 的说法。
  String get _reason {
    if (_enabled == null) return '';
    final NotifyDiagnostics? d = _diag;
    if (d != null) return d.reason;
    if (!_granted && !_systemOn) {
      return '原因：应用没有获得通知权限，系统通知总开关也关着。';
    }
    if (!_granted) {
      return '原因：应用没有获得通知权限（Android 13+ 需要在系统弹窗里允许）。';
    }
    return '原因：系统通知总开关被关闭，或被厂商的省电 / 通知管理拦截。';
  }

  /// 分层明细：只列**明确拦着**的层，不列正常层（省得用户去改好的地方）。
  String get _layerDetail {
    final NotifyDiagnostics? d = _diag;
    if (d == null || !d.blocked) return '';
    final List<String> parts = <String>[];
    if (d.blockers.contains(NotifyBlocker.permission)) {
      parts.add('应用通知权限：未授予');
    }
    if (d.blockers.contains(NotifyBlocker.appLevel)) {
      parts.add('应用级通知：关闭（importance=NONE）');
    }
    if (d.blockers.contains(NotifyBlocker.channel)) {
      parts.add(d.channelExists
          ? '通知通道「提醒」：被单独关闭'
          : '通知通道：尚未创建');
    }
    if (parts.isEmpty) return '';
    return parts.join(' · ');
  }

  Future<void> _openSettings() async {
    // 走 C3 的深链；两条路都失败才给手动路径文案（不猜原生行为，失败就是失败）。
    final bool ok = await SystemIntents.openAppNotificationSettings() ||
        await SystemIntents.openAppDetails();
    if (!mounted) return;
    setState(() => _hint = ok ? null : '打不开，请手动到 系统设置 → 应用 → 清单 里找');
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool on = _enabled ?? true;
    final String detail = _layerDetail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(children: <Widget>[
          Flexible(
            child: Text('系统通知权限：${on ? '已开启' : '未开启'}',
                key: const ValueKey<String>(kNotifyPermStatusKey),
                style: AppTypography.body
                    .copyWith(color: on ? colors.success : colors.textPrimary)),
          ),
          const SizedBox(width: AppDimens.s12),
          TextButton(
            key: const ValueKey<String>(kNotifyPermOpenKey),
            onPressed: _openSettings,
            child: const Text('去开启'),
          ),
        ]),
        if (!on)
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimens.s8),
            // 橙色用 priorityMedium token（浅 #F5A524 / 深 #FFB224），不是 overdue 红。
            child: Text(_reason,
                key: const ValueKey<String>(kNotifyPermReasonKey),
                style: AppTypography.meta.copyWith(color: colors.priorityMedium)),
          ),
        if (!on && detail.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimens.s8),
            child: Text(detail,
                key: const ValueKey<String>(kNotifyPermLayerKey),
                style: AppTypography.meta.copyWith(color: colors.textSecondary)),
          ),
        if (!on)
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimens.s8),
            child: Row(
              children: <Widget>[
                Text('电池优化',
                    style:
                        AppTypography.meta.copyWith(color: colors.textSecondary)),
                TextButton(
                  key: const ValueKey<String>(kNotifyPermBatteryKey),
                  onPressed: () => SystemIntents.openBatteryOptimizationSettings(),
                  child: const Text('去设置'),
                ),
                // 诊断里能读到白名单状态，就直说；读不到才让用户自己去系统页看。
                Flexible(
                  child: Text(
                      _diag == null
                          ? '（是否已加入需在系统页里看）'
                          : _diag!.batteryWhitelisted
                              ? '已加入白名单'
                              : '未加入白名单，厂商可能在后台静默丢弃通知',
                      style:
                          AppTypography.meta.copyWith(color: colors.textFaint)),
                ),
              ],
            ),
          ),
        if (_hint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimens.s8),
            child: Text(_hint!,
                style: AppTypography.meta.copyWith(color: colors.textFaint)),
          ),
      ],
    );
  }
}

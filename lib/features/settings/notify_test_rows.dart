import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/notify/notification_service.dart';
import 'package:qingdan/notify/notify_send_result.dart';
import 'package:qingdan/notify/notify_settings.dart';
import 'package:qingdan/platform/widget_bridge.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 设置 ·「通知与提醒」页底部的三类提醒实测（v1.0.19，待做清单第 6 条）。
///
/// 三类在设置里都能看见、都能点：
///  - **作业到期提醒**：走清单通道发一条测试通知，验证系统能不能弹；
///  - **课表提醒**：本版本没有独立的课表提醒调度，按钮只验证通知通道；
///  - **小组件刷新**：没有通知，用「立即刷新一次」让桌面卡片重画。
///
/// 测试通知走 [NotificationService.showNow]，**不经过全量重排**，不会清掉
/// 已经排好的提醒。发不出去时只给一行本地回执，不弹 SnackBar（设置页可能是
/// 对话框里的一栏，弹层关掉后 SnackBar 会画在没人看的那一层）。
const String kNotifyTestTaskKey = 'notify-test-task';
const String kNotifyTestCourseKey = 'notify-test-course';
const String kNotifyTestWidgetKey = 'notify-test-widget';

class NotifyTestRows extends StatefulWidget {
  const NotifyTestRows({super.key});

  @override
  State<NotifyTestRows> createState() => _NotifyTestRowsState();
}

class _NotifyTestRowsState extends State<NotifyTestRows> {
  bool _busy = false;
  String? _taskResult;
  String? _courseResult;
  String? _widgetResult;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final NotificationService? service = _maybe<NotificationService>(context);
    final NotifySettings? settings = _maybe<NotifySettingsStore>(context)?.value;
    final bool canNotify =
        service != null && service.supported && !_busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: AppDimens.s16),
        Text('三类提醒实测',
            style:
                AppTypography.groupHeader.copyWith(color: colors.textSecondary)),
        const SizedBox(height: AppDimens.s4),
        Text('测试通知只立刻弹一次，不会改动已排的提醒。',
            style: AppTypography.meta.copyWith(color: colors.textFaint)),
        _block(
          colors,
          key: kNotifyTestTaskKey,
          icon: Icons.alarm,
          title: '作业到期提醒',
          status: _taskStatus(settings),
          action: '发一条测试通知',
          enabled: canNotify,
          onTap: () => _sendTask(),
          result: _taskResult,
        ),
        _block(
          colors,
          key: kNotifyTestCourseKey,
          icon: Icons.calendar_today_outlined,
          title: '课表提醒',
          // 不假装有课表调度：本版本提醒只有清单与学习通两路。
          status: '本版本没有独立的课表提醒调度；这条只验证通知能否弹出。'
              '课表内容通过桌面「课表」小组件查看。',
          action: '发一条测试通知',
          enabled: canNotify,
          onTap: () => _sendCourse(),
          result: _courseResult,
        ),
        _block(
          colors,
          key: kNotifyTestWidgetKey,
          icon: Icons.widgets_outlined,
          title: '小组件刷新',
          status: '小组件没有独立通知。点一下让桌面卡片按最近一次快照重画；'
              '数据变化时快照本来也会自动重建。',
          action: '立即刷新一次',
          enabled: !_busy,
          onTap: () => _refreshWidget(),
          result: _widgetResult,
        ),
        if (service != null && !service.supported)
          Padding(
            padding: const EdgeInsets.only(top: AppDimens.s8),
            child: Text('当前平台不支持系统通知：测试按钮只在 Android 上可用。',
                style: AppTypography.meta.copyWith(color: colors.textFaint)),
          ),
      ],
    );
  }

  String _taskStatus(NotifySettings? s) {
    if (s == null) return '通知设置尚未装配，测试按钮仍可单独验证通知通道。';
    if (!s.enabled) return '提醒总开关已关；测试按钮仍可单独验证通知通道。';
    final List<String> on = <String>[
      if (s.taskLeadEnabled) '提前 ${s.taskLeadMinutes} 分钟',
      if (s.taskDueEnabled) '到期时刻',
    ];
    return on.isEmpty ? '两项清单提醒都关着；测试按钮不受影响。' : '已排：${on.join(' · ')}';
  }

  Future<void> _sendTask() => _send(
        title: '待办提醒（测试）',
        body: '这是一条测试通知：清单到期提醒能正常弹出。',
        write: (String text) => _taskResult = text,
      );

  Future<void> _sendCourse() => _send(
        title: '课表提醒（测试）',
        body: '当前版本没有独立课表提醒，这条只确认通知通道正常。',
        write: (String text) => _courseResult = text,
      );

  Future<void> _send({
    required String title,
    required String body,
    required void Function(String text) write,
  }) async {
    if (_busy) return;
    // 回调里不能用 listen: true（Provider 断言只允许在 build 内订阅），否则
    // 会抛错被 _maybe 吞掉，看起来像「通知服务未装配」。
    final NotificationService? service =
        _maybe<NotificationService>(context, listen: false);
    setState(() => _busy = true);
    NotifySendResult? result;
    if (service != null && service.supported) {
      result = await service.showNow(
          title: title, body: body, subtext: '设置 · 测试通知');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      // v1.0.20：不再靠「插件没抛异常」报成功。showNow 会读系统回执，
      // 只有回执里真读到这条 id 才说「已弹出」，否则点名卡在哪一层。
      write(result?.message ?? '通知服务未装配，发不出去。');
    });
  }

  Future<void> _refreshWidget() async {
    if (_busy) return;
    setState(() => _busy = true);
    await WidgetBridge.refresh();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _widgetResult = '已请求桌面重画。桌面卡片只在 Android 上存在，其他平台不会变化。';
    });
  }

  Widget _block(
    AppColors colors, {
    required String key,
    required IconData icon,
    required String title,
    required String status,
    required String action,
    required bool enabled,
    required VoidCallback onTap,
    required String? result,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ListTile(
          key: ValueKey<String>(key),
          contentPadding: const EdgeInsets.symmetric(horizontal: AppDimens.s4),
          dense: true,
          leading: Icon(icon, size: 20),
          title: Text(title,
              style: AppTypography.body.copyWith(color: colors.textPrimary)),
          subtitle: Text(status, style: AppTypography.meta),
          trailing: TextButton(
            key: ValueKey<String>('$key-action'),
            onPressed: enabled ? onTap : null,
            child: Text(action),
          ),
        ),
        if (result != null)
          Padding(
            padding: const EdgeInsets.only(
                left: AppDimens.s4, bottom: AppDimens.s8),
            child: Text(result,
                key: ValueKey<String>('$key-result'),
                style: AppTypography.meta.copyWith(
                    color: enabled ? colors.textSecondary : colors.textFaint)),
          ),
      ],
    );
  }

  /// Provider 缺失时返回 null，不让整页红屏。
  static T? _maybe<T>(BuildContext context, {bool listen = true}) {
    try {
      return Provider.of<T>(context, listen: listen);
    } catch (_) {
      return null;
    }
  }
}

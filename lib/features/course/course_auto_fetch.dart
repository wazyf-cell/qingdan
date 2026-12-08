/// 「自动更新课表」的执行入口：开关 → 冷却 → 凭据 → 拉一次 → 指纹比对。
///
/// 只在用户动作时被调用（进入课表页），没有定时器。开关默认关；关着时这个
/// 函数连凭据库都不碰。
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/import/course/schedule_file.dart';
import 'package:qingdan/import/jiaowu/jiaowu_fetch.dart';
import 'package:qingdan/import/jiaowu/jiaowu_session.dart';
import 'package:qingdan/sync/secure_store.dart';

enum CourseAutoFetchStatus {
  /// 开关没开：什么都不做。
  disabled,

  /// 开关开了，但离上次请求不到冷却时间。
  cooling,

  /// 没有可用凭据：用户还没在抓取页登录过，或服务端已让会话失效。
  notLoggedIn,

  /// 拉到了，和上次一样。
  unchanged,

  /// 拉到了，和上次不一样。
  changed,

  /// 请求或解析失败（网络、HTTP 状态、页面不对）。
  failed,
}

class CourseAutoFetchOutcome {
  const CourseAutoFetchOutcome(this.status, {this.table, this.message});

  final CourseAutoFetchStatus status;
  final ScheduleTable? table;
  final String? message;
}

/// 装配点：`main.dart` 启动时指向 [runCourseAutoFetch]；纯 UI 测试里保持 null，
/// 课表面板就不会碰平台通道（与 `chaoxingLoginLauncher` 同一套走法）。
typedef CourseAutoFetchRunner = Future<CourseAutoFetchOutcome> Function();

CourseAutoFetchRunner? courseAutoFetchRunner;

/// 跑一次自动更新。所有依赖都可注入，便于离线单测。
Future<CourseAutoFetchOutcome> runCourseAutoFetch({
  SharedPreferences? prefs,
  SecureStore? secure,
  JiaowuHttpGet? get,
  DateTime? now,
}) async {
  final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
  final bool enabled = await loadAutoFetchEnabled(prefs: p);
  if (!enabled) return const CourseAutoFetchOutcome(CourseAutoFetchStatus.disabled);

  final DateTime at = now ?? DateTime.now();
  final DateTime? last = await loadLastFetchAt(prefs: p);
  if (!shouldFetchNow(enabled: enabled, now: at, lastFetchAt: last)) {
    return const CourseAutoFetchOutcome(CourseAutoFetchStatus.cooling);
  }

  final JiaowuSession? session = await loadJiaowuSession(secure: secure);
  if (session == null) {
    return const CourseAutoFetchOutcome(CourseAutoFetchStatus.notLoggedIn);
  }

  final String url = await loadJiaowuStartUrl(prefs: p);
  final JiaowuFetchResult res =
      await fetchJiaowuTimetable(session: session, url: url, get: get);

  // 服务端轮换过会话就把新的写回去，否则下次还是带旧的那份。
  if (res.cookie != null && res.cookie != session.cookie) {
    await saveJiaowuSession(
        cookie: res.cookie!, userAgent: session.userAgent, secure: secure);
  }
  if (res.status == JiaowuFetchStatus.failed) {
    return CourseAutoFetchOutcome(CourseAutoFetchStatus.failed,
        message: res.message);
  }
  await saveLastFetchAt(at, prefs: p);
  if (res.status == JiaowuFetchStatus.loggedOut) {
    // 会话已死：把死凭据删掉，免得每次都拿它去撞一遍。
    await clearJiaowuSession(secure: secure);
    return const CourseAutoFetchOutcome(CourseAutoFetchStatus.notLoggedIn);
  }

  final String fingerprint = jiaowuFingerprint(res.table!);
  final String? previous = await loadFingerprint(prefs: p);
  if (previous == null) {
    // 第一次只种基线：没有可比的对象，提示「有更新」等于凭空打扰。
    await saveFingerprint(fingerprint, prefs: p);
    return const CourseAutoFetchOutcome(CourseAutoFetchStatus.unchanged);
  }
  if (previous == fingerprint) {
    return const CourseAutoFetchOutcome(CourseAutoFetchStatus.unchanged);
  }
  // changed 时**不落指纹**：用户还没处理这次更新。若此时落盘，他切走页签回来
  // 就再也看不到提示了，而课表其实仍未导入。
  return CourseAutoFetchOutcome(CourseAutoFetchStatus.changed, table: res.table);
}

/// 用户处理过这次更新（导入或「这次先不看」）之后调用：记下指纹，同样的内容
/// 不再重复提醒。没调用前每次过了冷却都会再提示一次。
Future<void> markCourseUpdateSeen(ScheduleTable table,
    {SharedPreferences? prefs}) async {
  await saveFingerprint(jiaowuFingerprint(table), prefs: prefs);
}

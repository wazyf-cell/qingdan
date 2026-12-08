// 「自动更新课表」的编排层：开关 → 冷却 → 凭据 → 拉取 → 指纹比对。
// 全部依赖注入，离线跑；不触平台通道、不起网络。

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/features/course/course_auto_fetch.dart';
import 'package:qingdan/import/jiaowu/jiaowu_fetch.dart';
import 'package:qingdan/import/jiaowu/jiaowu_session.dart';
import 'package:qingdan/sync/secure_store.dart';

const String _tableHtml = '''
<table id="timetable">
<tr><th>节次</th><th>星期一</th></tr>
<tr><th>第一二节</th><td><font>课程甲</font><br><font title="周次(节次)">1-8(周)</font><br></td></tr>
</table>
''';

const String _loginHtml =
    '<html><body><input type="password"></body></html>';

JiaowuHttpGet _get({required String body}) => (Uri url, _) async {
      return JiaowuHttpResponse(
          statusCode: 200, body: body, finalUrl: url.toString());
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final DateTime now = DateTime(2026, 12, 8, 10);

  Future<InMemorySecureStore> seededSession() async {
    final InMemorySecureStore secure = InMemorySecureStore();
    await saveJiaowuSession(cookie: 'u=1; sid=old', secure: secure);
    return secure;
  }

  test('开关默认关：什么都不做，连凭据库都不碰', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final InMemorySecureStore secure = await seededSession();
    var called = false;
    final CourseAutoFetchOutcome out = await runCourseAutoFetch(
      secure: secure,
      now: now,
      get: (Uri u, Map<String, String> h) async {
        called = true;
        return const JiaowuHttpResponse(
            statusCode: 200, body: _tableHtml, finalUrl: '');
      },
    );
    expect(out.status, CourseAutoFetchStatus.disabled);
    expect(called, isFalse);
  });

  test('开了但没登录过 → notLoggedIn，不发请求', () async {
    SharedPreferences.setMockInitialValues(
        <String, Object>{kAutoFetchEnabledKey: true});
    var called = false;
    final CourseAutoFetchOutcome out = await runCourseAutoFetch(
      secure: InMemorySecureStore(),
      now: now,
      get: (Uri u, Map<String, String> h) async {
        called = true;
        return const JiaowuHttpResponse(
            statusCode: 200, body: _tableHtml, finalUrl: '');
      },
    );
    expect(out.status, CourseAutoFetchStatus.notLoggedIn);
    expect(called, isFalse);
  });

  test('离上次不到 6 小时 → cooling，不发请求', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      kAutoFetchEnabledKey: true,
      kJiaowuLastFetchAtKey: now
          .subtract(const Duration(hours: 5))
          .millisecondsSinceEpoch,
    });
    final InMemorySecureStore secure = await seededSession();
    var called = false;
    final CourseAutoFetchOutcome out = await runCourseAutoFetch(
      secure: secure,
      now: now,
      get: (Uri u, Map<String, String> h) async {
        called = true;
        return const JiaowuHttpResponse(
            statusCode: 200, body: _tableHtml, finalUrl: '');
      },
    );
    expect(out.status, CourseAutoFetchStatus.cooling);
    expect(called, isFalse);
  });

  test('首次拉取只种基线：unchanged，但指纹与时间都落盘', () async {
    SharedPreferences.setMockInitialValues(
        <String, Object>{kAutoFetchEnabledKey: true});
    final InMemorySecureStore secure = await seededSession();
    final CourseAutoFetchOutcome out = await runCourseAutoFetch(
        secure: secure, now: now, get: _get(body: _tableHtml));
    expect(out.status, CourseAutoFetchStatus.unchanged);
    final SharedPreferences p = await SharedPreferences.getInstance();
    expect(p.getString(kJiaowuFingerprintKey), isNotNull);
    expect(p.getInt(kJiaowuLastFetchAtKey), now.millisecondsSinceEpoch);
  });

  test('和上次不一样 → changed，带解析出的表', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      kAutoFetchEnabledKey: true,
      kJiaowuFingerprintKey: 'stale-fingerprint',
    });
    final InMemorySecureStore secure = await seededSession();
    final CourseAutoFetchOutcome out = await runCourseAutoFetch(
        secure: secure, now: now, get: _get(body: _tableHtml));
    expect(out.status, CourseAutoFetchStatus.changed);
    expect(out.table!.isEmpty, isFalse);
    // 还没导入就不落指纹：切走页签再回来还得能看到同一条提示。
    final SharedPreferences p = await SharedPreferences.getInstance();
    expect(p.getString(kJiaowuFingerprintKey), 'stale-fingerprint');

    await markCourseUpdateSeen(out.table!);
    expect(p.getString(kJiaowuFingerprintKey),
        isNot('stale-fingerprint'), reason: '处理过就不该再提醒同一份');
  });

  test('落到登录页 → notLoggedIn，并删掉死凭据', () async {
    SharedPreferences.setMockInitialValues(
        <String, Object>{kAutoFetchEnabledKey: true});
    final InMemorySecureStore secure = await seededSession();
    final CourseAutoFetchOutcome out = await runCourseAutoFetch(
        secure: secure, now: now, get: _get(body: _loginHtml));
    expect(out.status, CourseAutoFetchStatus.notLoggedIn);
    expect(secure.entries.containsKey(kJiaowuCookieKey), isFalse);
  });

  test('网络失败 → failed，不写时间戳（下一轮还会重试）', () async {
    SharedPreferences.setMockInitialValues(
        <String, Object>{kAutoFetchEnabledKey: true});
    final InMemorySecureStore secure = await seededSession();
    final CourseAutoFetchOutcome out = await runCourseAutoFetch(
      secure: secure,
      now: now,
      get: (Uri u, Map<String, String> h) async => throw StateError('断网'),
    );
    expect(out.status, CourseAutoFetchStatus.failed);
    final SharedPreferences p = await SharedPreferences.getInstance();
    expect(p.getInt(kJiaowuLastFetchAtKey), isNull);
  });

  test('服务端轮换 cookie 后写回凭据库', () async {
    SharedPreferences.setMockInitialValues(
        <String, Object>{kAutoFetchEnabledKey: true});
    final InMemorySecureStore secure = await seededSession();
    await runCourseAutoFetch(
      secure: secure,
      now: now,
      get: (Uri u, Map<String, String> h) async => JiaowuHttpResponse(
        statusCode: 200,
        body: _tableHtml,
        finalUrl: u.toString(),
        setCookies: <String>['JSESSIONID=fresh; Path=/'],
      ),
    );
    expect(secure.entries[kJiaowuCookieKey], contains('JSESSIONID=fresh'));
    expect(secure.entries[kJiaowuCookieKey], contains('u=1'));
  });
}

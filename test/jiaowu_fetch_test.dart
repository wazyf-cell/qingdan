// 教务课表页后台拉取：只测「发请求 → 判登录 → 解码 → 解析 → 指纹」这一层，
// 用注入的假 GET，不起真网络。

import 'dart:convert';

import 'package:enough_convert/gbk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/import/jiaowu/jiaowu_fetch.dart';
import 'package:qingdan/import/jiaowu/jiaowu_session.dart';

const String _tableHtml = '''
<html><head><title>学生课表查询</title></head><body>
<table id="timetable">
<tr><th>节次</th><th>星期一</th></tr>
<tr><th>第一二节</th><td><font>课程甲</font><br><font title="周次(节次)">1-8(周)</font><br><font title="教室">A101</font><br></td></tr>
</table></body></html>
''';

const String _loginHtml = '''
<html><head><title>统一身份认证</title></head><body>
<form><input type="password" name="pwd"><button>登录</button></form>
</body></html>
''';

JiaowuHttpGet _fake({
  required String body,
  int status = 200,
  String? finalUrl,
  List<String> setCookies = const <String>[],
  void Function(Map<String, String> headers)? onHeaders,
}) =>
    (Uri url, Map<String, String> headers) async {
      onHeaders?.call(headers);
      return JiaowuHttpResponse(
        statusCode: status,
        body: body,
        finalUrl: finalUrl ?? url.toString(),
        setCookies: setCookies,
      );
    };

void main() {
  const JiaowuSession session =
      JiaowuSession(cookie: '_uid=1; JSESSIONID=old', userAgent: 'Mozilla/5.0 X');

  group('拉取结果分类', () {
    test('正常课表页 → ok，带解析出的表', () async {
      final JiaowuFetchResult r = await fetchJiaowuTimetable(
        session: session,
        url: 'https://jwxt.example/jsxsd/xskb/xskb_list.do',
        get: _fake(body: _tableHtml),
      );
      expect(r.status, JiaowuFetchStatus.ok);
      expect(r.table!.isEmpty, isFalse);
      expect(r.table!.rows.first.first, '课程名称');
    });

    test('落到登录页（有密码框）→ loggedOut，不算失败也不算成功', () async {
      final JiaowuFetchResult r = await fetchJiaowuTimetable(
        session: session,
        url: 'https://jwxt.example/jsxsd/xskb/xskb_list.do',
        get: _fake(
            body: _loginHtml,
            finalUrl: 'https://sso.example/login?service=x'),
      );
      expect(r.status, JiaowuFetchStatus.loggedOut);
      expect(r.finalUrl, contains('login'));
    });

    test('HTTP 非 200 → failed', () async {
      final JiaowuFetchResult r = await fetchJiaowuTimetable(
        session: session,
        url: 'https://jwxt.example/x',
        get: _fake(body: 'oops', status: 500),
      );
      expect(r.status, JiaowuFetchStatus.failed);
      expect(r.message, contains('500'));
    });

    test('页面里没有课表表格 → failed（不能伪装成「课表是空的」）', () async {
      final JiaowuFetchResult r = await fetchJiaowuTimetable(
        session: session,
        url: 'https://jwxt.example/x',
        get: _fake(body: '<html><body>维护中</body></html>'),
      );
      expect(r.status, JiaowuFetchStatus.failed);
    });

    test('请求抛异常 → 收敛成 failed，不向上抛', () async {
      final JiaowuFetchResult r = await fetchJiaowuTimetable(
        session: session,
        url: 'https://jwxt.example/x',
        get: (Uri url, Map<String, String> headers) async =>
            throw StateError('断网'),
      );
      expect(r.status, JiaowuFetchStatus.failed);
      expect(r.message, contains('断网'));
    });

    test('地址不合法 → failed，不发请求', () async {
      var called = false;
      final JiaowuFetchResult r = await fetchJiaowuTimetable(
        session: session,
        url: 'not a url',
        get: (Uri url, Map<String, String> headers) async {
          called = true;
          return const JiaowuHttpResponse(
              statusCode: 200, body: '', finalUrl: '');
        },
      );
      expect(r.status, JiaowuFetchStatus.failed);
      expect(called, isFalse);
    });
  });

  group('请求头', () {
    test('带 cookie / UA / Referer，UA 不空时不用 Dart 默认值', () async {
      Map<String, String>? seen;
      await fetchJiaowuTimetable(
        session: session,
        url: 'https://jwxt.example/jsxsd/xskb/xskb_list.do',
        get: _fake(body: _tableHtml, onHeaders: (Map<String, String> h) {
          seen = h;
        }),
      );
      expect(seen!['Cookie'], '_uid=1; JSESSIONID=old');
      expect(seen!['User-Agent'], 'Mozilla/5.0 X');
      expect(seen!['Referer'], 'https://jwxt.example/');
    });

    test('没存过 UA 就不发 User-Agent 头（留给 dart:io 默认）', () async {
      Map<String, String>? seen;
      await fetchJiaowuTimetable(
        session: const JiaowuSession(cookie: 'a=1'),
        url: 'https://jwxt.example/x',
        get: _fake(body: _tableHtml, onHeaders: (Map<String, String> h) {
          seen = h;
        }),
      );
      expect(seen!.containsKey('User-Agent'), isFalse);
    });
  });

  group('Set-Cookie 回写', () {
    test('服务端轮换的 cookie 合并进结果，同名覆盖', () async {
      final JiaowuFetchResult r = await fetchJiaowuTimetable(
        session: session,
        url: 'https://jwxt.example/x',
        get: _fake(body: _tableHtml, setCookies: <String>[
          'JSESSIONID=new; Path=/; HttpOnly',
          'route=abc; Path=/',
        ]),
      );
      expect(r.cookie, contains('JSESSIONID=new'));
      expect(r.cookie, contains('_uid=1'));
      expect(r.cookie, contains('route=abc'));
    });
  });

  group('解码', () {
    test('GBK 页面按 meta charset 还原中文', () {
      final List<int> bytes = gbk.encode('<meta charset="gb2312"><font>课程甲</font>');
      expect(decodeJiaowuHtml(bytes, null), contains('课程甲'));
    });

    test('Content-Type 明确 UTF-8 时优先用返回头', () {
      expect(decodeJiaowuHtml(utf8.encode('学生课表'), 'utf-8'), '学生课表');
    });

    test('字节非法也不抛，退回 UTF-8 容错解码', () {
      expect(() => decodeJiaowuHtml(<int>[0xFF, 0xFE, 0x41], null),
          returnsNormally);
    });
  });

  group('指纹', () {
    test('同一张表两次指纹相同', () async {
      final JiaowuFetchResult a = await fetchJiaowuTimetable(
          session: session, url: 'https://jwxt.example/x',
          get: _fake(body: _tableHtml));
      final JiaowuFetchResult b = await fetchJiaowuTimetable(
          session: session, url: 'https://jwxt.example/x',
          get: _fake(body: _tableHtml));
      expect(jiaowuFingerprint(a.table!), jiaowuFingerprint(b.table!));
      expect(jiaowuFingerprint(a.table!), hasLength(16));
    });

    test('内容改一个字，指纹就变', () async {
      final JiaowuFetchResult a = await fetchJiaowuTimetable(
          session: session, url: 'https://jwxt.example/x',
          get: _fake(body: _tableHtml));
      final JiaowuFetchResult b = await fetchJiaowuTimetable(
          session: session, url: 'https://jwxt.example/x',
          get: _fake(body: _tableHtml.replaceAll('课程甲', '课程乙')));
      expect(jiaowuFingerprint(a.table!),
          isNot(jiaowuFingerprint(b.table!)));
    });
  });
}

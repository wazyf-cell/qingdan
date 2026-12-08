/// 教务课表页的**后台拉取**：带着已保存的 cookie 直接请求「学生课表」那一页。
///
/// 边界（主人 2026-12-08 定的）：
/// - 只读、只取课表页，**不模拟登录、不探测接口、不做定时任务**；
/// - 只在用户动作时调用（进入课表页 / 打开开关的那一次）；
/// - 拿到登录页立刻停手，不重试、不补请求。
///
/// 为什么不是"抓 HTML 再解析"的重复造轮子：`parseQzTimetable` 本来就是干这个的，
/// 这里只负责「发请求 + 判登录 + 解码」，解析仍走同一个解析器，两条路不会漂移。
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:enough_convert/gbk.dart';

import 'package:qingdan/import/course/schedule_file.dart';
import 'package:qingdan/import/jiaowu/jiaowu_qz.dart';
import 'package:qingdan/import/jiaowu/jiaowu_session.dart';

/// 一次 HTTP 结果的最小形状。抽出来是为了单测能注入假实现，不起真网络。
class JiaowuHttpResponse {
  const JiaowuHttpResponse({
    required this.statusCode,
    required this.body,
    required this.finalUrl,
    this.setCookies = const <String>[],
  });

  final int statusCode;
  final String body;

  /// 跟完重定向后的落点。判登录以它为准，不看请求时那个 URL。
  final String finalUrl;
  final List<String> setCookies;
}

typedef JiaowuHttpGet = Future<JiaowuHttpResponse> Function(
    Uri url, Map<String, String> headers);

enum JiaowuFetchStatus { ok, loggedOut, failed }

class JiaowuFetchResult {
  const JiaowuFetchResult._(this.status,
      {this.table, this.cookie, this.finalUrl, this.message});

  final JiaowuFetchStatus status;
  final ScheduleTable? table;

  /// 合并 `Set-Cookie` 之后的 cookie 串；调用方应把它写回凭据库。
  final String? cookie;
  final String? finalUrl;
  final String? message;

  bool get isOk => status == JiaowuFetchStatus.ok;
}

/// 请求一次课表页并解析。任何异常都收敛成 [JiaowuFetchStatus.failed]，
/// 不向上抛——自动拉取失败不该影响课表页本身。
Future<JiaowuFetchResult> fetchJiaowuTimetable({
  required JiaowuSession session,
  required String url,
  JiaowuHttpGet? get,
}) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) {
    return const JiaowuFetchResult._(JiaowuFetchStatus.failed,
        message: '地址不可用');
  }
  final Map<String, String> headers = <String, String>{
    'Cookie': session.cookie,
    if (session.userAgent.isNotEmpty) 'User-Agent': session.userAgent,
    // 不带 Referer 会让「只请求一个深链接」看起来更像脚本。
    'Referer': '${uri.scheme}://${uri.authority}/',
    'Accept': 'text/html,application/xhtml+xml',
    'Accept-Language': 'zh-CN,zh;q=0.9',
  };
  try {
    final JiaowuHttpResponse res = await (get ?? defaultJiaowuGet)(uri, headers);
    final String cookie = mergeJiaowuSetCookie(session.cookie, res.setCookies);
    final bool login = looksLikeJiaowuLogin(
      url: res.finalUrl,
      title: _htmlTitle(res.body),
      hasPasswordField: res.body.contains('type="password"'),
    );
    if (login) {
      return JiaowuFetchResult._(JiaowuFetchStatus.loggedOut,
          cookie: cookie, finalUrl: res.finalUrl);
    }
    if (res.statusCode != 200) {
      return JiaowuFetchResult._(JiaowuFetchStatus.failed,
          cookie: cookie, message: 'HTTP ${res.statusCode}');
    }
    final ScheduleTable table = parseQzTimetable(res.body);
    if (table.isEmpty) {
      return JiaowuFetchResult._(JiaowuFetchStatus.failed,
          cookie: cookie, message: '这一页里没有课表表格');
    }
    return JiaowuFetchResult._(JiaowuFetchStatus.ok,
        table: table, cookie: cookie, finalUrl: res.finalUrl);
  } catch (e) {
    return JiaowuFetchResult._(JiaowuFetchStatus.failed, message: '请求失败：$e');
  }
}

/// 生产实现：dart:io，跟随重定向，15 秒连接 / 20 秒整次超时。
Future<JiaowuHttpResponse> defaultJiaowuGet(
    Uri url, Map<String, String> headers) async {
  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  try {
    final HttpClientRequest req = await client.getUrl(url);
    headers.forEach(req.headers.set);
    final HttpClientResponse res =
        await req.close().timeout(const Duration(seconds: 20));
    final List<int> bytes =
        await res.fold<List<int>>(<int>[], (List<int> a, List<int> b) {
      a.addAll(b);
      return a;
    });
    final Uri finalUrl = res.redirects.isEmpty
        ? url
        : url.resolveUri(res.redirects.last.location);
    return JiaowuHttpResponse(
      statusCode: res.statusCode,
      body: decodeJiaowuHtml(bytes, res.headers.contentType?.charset),
      finalUrl: finalUrl.toString(),
      setCookies:
          res.headers[HttpHeaders.setCookieHeader] ?? const <String>[],
    );
  } finally {
    client.close(force: true);
  }
}

/// 强智页面多为 GBK（`charset=gb2312`），按 Content-Type → `<meta>` → UTF-8 依次判。
/// 判错的代价是中文变乱码、行解析失败，所以宁可按 meta 兜一层。
String decodeJiaowuHtml(List<int> bytes, String? contentTypeCharset) {
  final String charset =
      (contentTypeCharset ?? _metaCharset(bytes) ?? 'utf-8').toLowerCase();
  if (charset.startsWith('gb')) {
    try {
      return gbk.decode(bytes);
    } on Object {
      // 落在非 GBK 字节上时退回 UTF-8，不让解码失败毁掉整次拉取。
    }
  }
  return utf8.decode(bytes, allowMalformed: true);
}

String? _metaCharset(List<int> bytes) {
  final String head =
      latin1.decode(bytes.take(2048).toList(), allowInvalid: true);
  final RegExpMatch? m =
      RegExp(r"""charset\s*=\s*["']?([\w-]+)""", caseSensitive: false)
          .firstMatch(head);
  return m?.group(1);
}

String _htmlTitle(String html) {
  final RegExpMatch? m =
      RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false)
          .firstMatch(html);
  return (m?.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 课表指纹：行内容拼接后取 sha256 前 16 位。只用来判「和上次一样不一样」。
String jiaowuFingerprint(ScheduleTable table) {
  final String raw = table.rows
      .map((List<String> r) => r.map((String c) => c.trim()).join('\u0001'))
      .join('\u0002');
  return sha256.convert(utf8.encode(raw)).toString().substring(0, 16);
}

/// 教务抓取页的会话记忆 + 登录页识别 + 自动拉取的设置位。
///
/// 两层存储，分工固定：
/// - **cookie 与 UA 进系统凭据库**（Windows 凭据管理器 / Android Keystore）——
///   它们是登录凭据，与学习通那套同一口径，不得进 prefs、不得进日志。
/// - **上次落点、开关、时间戳、指纹进 SharedPreferences**——本机使用习惯。
///
/// 蓝航 APP 的做法是启动先判本地会话（`CacheTask.isCacheValid`），有效就直接进
/// 主页（`AuthTask.loginWithCache`）。抓教务这边没有 token 可判，等价物就是：
/// 记住上次抓成功的课表页 + 把 WebView 里的 cookie 存下来，下次带着它去请求。
///
/// **不探测、不模拟登录**：判据只来自页面自身（DOM / URL / 标题）。
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/sync/secure_store.dart';

/// 没有历史时打开学校主页（用户 2026-10-18 定的入口）。
const String kJiaowuEntryUrl = 'https://www.nchu.edu.cn/';

/// 上次抓成功时所在的页面。存 SharedPreferences：本机使用习惯，不参与同步。
const String kJiaowuLastUrlKey = 'jiaowu.lastUrl';

/// 自动更新课表开关，**默认关**。开了也只在用户进入课表页时拉一次。
const String kAutoFetchEnabledKey = 'course.autoFetch';

/// 上次请求课表页的时间（毫秒）。用来做冷却，避免频繁进出课表页反复请求。
const String kJiaowuLastFetchAtKey = 'jiaowu.lastFetchAt';

/// 上次抓到的课表页指纹（行内容拼接后取 sha1 前 16 位）。变了才提示「有更新」。
const String kJiaowuFingerprintKey = 'jiaowu.fingerprint';

/// 两次自动拉取之间的最小间隔。
const Duration kJiaowuFetchCooldown = Duration(hours: 6);

// ── 凭据（系统凭据库）──────────────────────────────────────────────────

const String kJiaowuCookieKey = 'jiaowu.cookie';
const String kJiaowuUserAgentKey = 'jiaowu.userAgent';

/// 一组合法凭据：请求头里的 cookie + 登录时 WebView 的 UA。
class JiaowuSession {
  const JiaowuSession({required this.cookie, this.userAgent = ''});

  final String cookie;
  final String userAgent;

  bool get usable => cookie.trim().isNotEmpty;
}

/// 读凭据；没存过或 cookie 为空返回 null（= 还得手动登录一次）。
Future<JiaowuSession?> loadJiaowuSession({SecureStore? secure}) async {
  final SecureStore store = secure ?? SecureStorageStore();
  final String? cookie = await store.read(kJiaowuCookieKey);
  if (cookie == null || cookie.trim().isEmpty) return null;
  final String? ua = await store.read(kJiaowuUserAgentKey);
  return JiaowuSession(cookie: cookie, userAgent: ua ?? '');
}

/// 登录成功后落盘。UA 拿不到就留空：请求头少一项不影响正确性。
Future<void> saveJiaowuSession(
    {required String cookie, String userAgent = '', SecureStore? secure}) async {
  if (cookie.trim().isEmpty) return;
  final SecureStore store = secure ?? SecureStorageStore();
  await store.write(kJiaowuCookieKey, cookie.trim());
  if (userAgent.trim().isNotEmpty) {
    await store.write(kJiaowuUserAgentKey, userAgent.trim());
  }
}

Future<void> clearJiaowuSession({SecureStore? secure}) async {
  final SecureStore store = secure ?? SecureStorageStore();
  await store.delete(kJiaowuCookieKey);
  await store.delete(kJiaowuUserAgentKey);
}

/// 把服务端下发的 `Set-Cookie` 合并进现有 cookie 串（同名覆盖、空值删除）。
///
/// 少了这一步，本地这份就是**冻结快照**：服务端一轮换会话，应用就再也登不进去，
/// 直到用户手动重登。这是「保持登录」在 HTTP 侧最关键的一块。
String mergeJiaowuSetCookie(String base, Iterable<String> setCookies) {
  final Map<String, String> jar = <String, String>{};
  for (final String part in base.split(';')) {
    final int eq = part.indexOf('=');
    if (eq <= 0) continue;
    jar[part.substring(0, eq).trim()] = part.substring(eq + 1).trim();
  }
  for (final String header in setCookies) {
    final int eq = header.indexOf('=');
    if (eq <= 0) continue;
    final String name = header.substring(0, eq).trim();
    final int semi = header.indexOf(';');
    final String value =
        (semi > eq ? header.substring(eq + 1, semi) : header.substring(eq + 1)).trim();
    if (value.isEmpty) {
      jar.remove(name);
    } else {
      jar[name] = value;
    }
  }
  return jar.entries.map((MapEntry<String, String> e) => '${e.key}=${e.value}').join('; ');
}

// ── 落点与开关（SharedPreferences）────────────────────────────────────

/// 读上次落点；没存过或存了空串就回落到学校主页。
Future<String> loadJiaowuStartUrl({SharedPreferences? prefs}) async {
  final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
  final String? saved = p.getString(kJiaowuLastUrlKey);
  if (saved == null || saved.trim().isEmpty) return kJiaowuEntryUrl;
  return saved;
}

/// 记下这次抓成功的页面；下次直接从这打开。
Future<void> saveJiaowuLastUrl(String url, {SharedPreferences? prefs}) async {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) return;
  final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
  await p.setString(kJiaowuLastUrlKey, trimmed);
}

Future<bool> loadAutoFetchEnabled({SharedPreferences? prefs}) async {
  final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
  return p.getBool(kAutoFetchEnabledKey) ?? false;
}

Future<void> saveAutoFetchEnabled(bool enabled,
    {SharedPreferences? prefs}) async {
  final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
  await p.setBool(kAutoFetchEnabledKey, enabled);
}

Future<DateTime?> loadLastFetchAt({SharedPreferences? prefs}) async {
  final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
  final int? ms = p.getInt(kJiaowuLastFetchAtKey);
  if (ms == null || ms <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

Future<void> saveLastFetchAt(DateTime at, {SharedPreferences? prefs}) async {
  final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
  await p.setInt(kJiaowuLastFetchAtKey, at.millisecondsSinceEpoch);
}

Future<String?> loadFingerprint({SharedPreferences? prefs}) async {
  final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
  return p.getString(kJiaowuFingerprintKey);
}

Future<void> saveFingerprint(String value, {SharedPreferences? prefs}) async {
  final SharedPreferences p = prefs ?? await SharedPreferences.getInstance();
  await p.setString(kJiaowuFingerprintKey, value);
}

/// 该不该现在拉：开关打开 + 拿到落点 + 过了冷却。
bool shouldFetchNow({
  required bool enabled,
  required DateTime now,
  DateTime? lastFetchAt,
}) {
  if (!enabled) return false;
  if (lastFetchAt == null) return true;
  return now.difference(lastFetchAt) >= kJiaowuFetchCooldown;
}

// ── 登录页判据 ────────────────────────────────────────────────────────

/// 登录页判据。三路信号任一命中即算，宁可多提示一次登录也不要把登录页当课表页：
///
/// - `hasPasswordField`：页面里有密码框——最可靠的一路，登录页必然有；
/// - URL 落在认证路径上（`login` / `/cas/` / `passport` / `sso` / `authserver`）；
/// - 标题带「登录」（「已登录」「退出登录」不算）。
///
/// 退出/注销页先排除：它们的 URL 里也带 `login`，但那是登出页不是登录页。
bool looksLikeJiaowuLogin({
  required String url,
  required String title,
  required bool hasPasswordField,
}) {
  if (hasPasswordField) return true;
  final String u = url.toLowerCase();
  if (u.contains('logout') || u.contains('signout')) return false;
  if (title.contains('退出') || title.contains('注销')) return false;
  if (u.contains('login') ||
      u.contains('/cas/') ||
      u.contains('passport') ||
      u.contains('sso') ||
      u.contains('authserver')) {
    return true;
  }
  return title.contains('登录') && !title.contains('已登录');
}

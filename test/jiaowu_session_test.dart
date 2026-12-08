// 教务抓取页的「上次停在哪」与登录页判据。
//
// 这两件事都决定界面行为（从哪一页打开、要不要给「登录后自动回去」的提示），
// 但都不依赖 WebView，所以单独测：WebView 在 widget 测试里起不来平台通道。

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/import/jiaowu/jiaowu_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('上次落点', () {
    test('没存过 → 学校主页', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect(await loadJiaowuStartUrl(), kJiaowuEntryUrl);
    });

    test('存过 → 原样返回（不再回到学校主页）', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        kJiaowuLastUrlKey: 'https://jwxt.nchu.edu.cn/jsxsd/xskb/xskb_list.do',
      });
      expect(await loadJiaowuStartUrl(),
          'https://jwxt.nchu.edu.cn/jsxsd/xskb/xskb_list.do');
    });

    test('存了空串 → 回落到学校主页（手改 prefs / 旧版本残留）', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        kJiaowuLastUrlKey: '   ',
      });
      expect(await loadJiaowuStartUrl(), kJiaowuEntryUrl);
    });

    test('save 去首尾空白，空串不覆盖已有落点', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        kJiaowuLastUrlKey: 'https://a.example/kb',
      });
      await saveJiaowuLastUrl('   ');
      expect(await loadJiaowuStartUrl(), 'https://a.example/kb');

      await saveJiaowuLastUrl('  https://b.example/kb  ');
      expect(await loadJiaowuStartUrl(), 'https://b.example/kb');
    });

    test('注入的 prefs 与默认实例是同一份（测试不污染真机）', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SharedPreferences p = await SharedPreferences.getInstance();
      await saveJiaowuLastUrl('https://c.example/kb', prefs: p);
      expect(p.getString(kJiaowuLastUrlKey), 'https://c.example/kb');
    });
  });

  group('Set-Cookie 合并', () {
    test('同名覆盖、新名追加、空值删除', () {
      final String merged = mergeJiaowuSetCookie(
        'u=1; sid=old; keep=1',
        <String>['sid=new; Path=/; HttpOnly', 'extra=2', 'keep=; Max-Age=0'],
      );
      expect(merged, contains('sid=new'));
      expect(merged, isNot(contains('sid=old')));
      expect(merged, contains('u=1'));
      expect(merged, contains('extra=2'));
      expect(merged, isNot(contains('keep')));
    });

    test('没有 Set-Cookie 时原样返回', () {
      expect(mergeJiaowuSetCookie('u=1; sid=old', const <String>[]),
          'u=1; sid=old');
    });
  });

  group('什么时候该拉', () {
    final DateTime now = DateTime(2026, 12, 8, 12);

    test('开关关着 → 不拉', () {
      expect(shouldFetchNow(enabled: false, now: now), isFalse);
    });

    test('从没拉过 → 拉', () {
      expect(shouldFetchNow(enabled: true, now: now), isTrue);
    });

    test('不到 6 小时 → 不拉；够了 → 拉', () {
      expect(
          shouldFetchNow(
              enabled: true,
              now: now,
              lastFetchAt: now.subtract(const Duration(hours: 5))),
          isFalse);
      expect(
          shouldFetchNow(
              enabled: true,
              now: now,
              lastFetchAt: now.subtract(const Duration(hours: 7))),
          isTrue);
    });
  });

  group('登录页判据', () {
    bool look(String url,
            {String title = '', bool hasPassword = false}) =>
        looksLikeJiaowuLogin(
            url: url, title: title, hasPasswordField: hasPassword);

    test('页面有密码框 → 登录页（最可靠的一路）', () {
      expect(
          look('https://jwxt.nchu.edu.cn/jsxsd/framework/xsMain.jsp',
              hasPassword: true),
          isTrue);
    });

    test('URL 落在认证路径上 → 登录页', () {
      expect(look('https://sso.nchu.edu.cn/login?service=jsxsd'), isTrue);
      expect(look('https://cas.nchu.edu.cn/cas/login'), isTrue);
      expect(look('https://passport.nchu.edu.cn/'), isTrue);
    });

    test('标题只说「登录」也算', () {
      expect(look('https://jwxt.nchu.edu.cn/', title: '统一身份认证登录'), isTrue);
    });

    test('课表页三个信号都没有 → 不是登录页', () {
      expect(
          look('https://jwxt.nchu.edu.cn/jsxsd/xskb/xskb_list.do',
              title: '学生课表查询'),
          isFalse);
    });

    test('退出/注销页不算登录页', () {
      expect(look('https://jwxt.nchu.edu.cn/jsxsd/logout.do', title: '退出登录'),
          isFalse);
      expect(look('https://jwxt.nchu.edu.cn/signout', title: '已注销'), isFalse);
    });

    test('「已登录」不会被当成登录页', () {
      expect(look('https://jwxt.nchu.edu.cn/home', title: '已登录'), isFalse);
    });
  });
}

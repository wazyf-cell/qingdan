/// 常见题库网站清单 + 多题库查询顺序：两条都属于「配置能直接决定答题行为」的口径。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_presets.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/sync/secure_store.dart';

AnswerBankProfile _bank(String id, String url, {bool enabled = true}) =>
    AnswerBankProfile(id: id, name: id, url: url, enabled: enabled);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('常见题库：地址唯一、都是 https，用户点名的三站在列', () {
    expect(kBankSites.length, greaterThanOrEqualTo(7));
    final Set<String> urls = <String>{
      for (final BankSite s in kBankSites) s.url,
    };
    expect(urls, hasLength(kBankSites.length));
    for (final String host in <String>[
      'https://tk.enncy.cn',
      'https://ocs.wanfory.top',
      'https://tiku.zerrorai.com',
    ]) {
      expect(urls, contains(host));
    }
    for (final BankSite s in kBankSites) {
      expect(s.url, startsWith('https://'), reason: s.name);
      expect(s.note.trim(), isNotEmpty, reason: s.name);
    }
    // 至少要有一站能直接导入 JSON，否则「导入 JSON」这条路径没处用。
    expect(kBankSites.where((BankSite s) => s.jsonImport), isNotEmpty);
  });

  test('多题库顺序：优先的排最前，停用的不参与', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await model.upsert(_bank('a', 'http://127.0.0.1/a'));
    await model.upsert(_bank('b', 'http://127.0.0.1/b'));
    await model.upsert(_bank('c', 'http://127.0.0.1/c', enabled: false));

    expect(model.queryables.map((AnswerBankProfile p) => p.id), <String>['a', 'b']);
    await model.setActive('b');
    expect(model.queryables.map((AnswerBankProfile p) => p.id), <String>['b', 'a']);
    expect(model.hasQueryable, isTrue);

    // 停用优先项：它直接退出查询链；全部停用才算「没有题库」。
    await model.setEnabled(model.banks.first, false);
    expect(model.queryables.map((AnswerBankProfile p) => p.id), <String>['b']);
    await model.setEnabled(model.banks[1], false);
    expect(model.queryables, isEmpty);
    expect(model.hasQueryable, isFalse);
  });

  test('地址为空的配置不参与查题', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await model.upsert(_bank('a', '   '));
    expect(model.queryables, isEmpty);
  });

  test('站点模板：预填出的配置能直接渲染出带令牌的请求体', () {
    final BankSite yanxi =
        kBankSites.firstWhere((BankSite s) => s.url == 'https://tk.enncy.cn');
    final AnswerBankProfile p = profileFromTemplate(yanxi, 'x1');
    expect(p.url, 'https://tk.enncy.cn/query');
    expect(p.authHeader, isEmpty, reason: '言溪的令牌走请求体');
    const QuestionSnapshot q = QuestionSnapshot(
      index: 1,
      qid: '1',
      type: AnswerQuestionType.single,
      stem: '质数是什么',
      options: <AnswerOption>[],
    );
    final Map<String, Object?> body =
        renderBankBody(p, q, token: 'tok-abc');
    expect(body['token'], 'tok-abc');
    expect(body['question'], '质数是什么');

    final BankSite ze = kBankSites
        .firstWhere((BankSite s) => s.url == 'https://tiku.zerrorai.com');
    final AnswerBankProfile zp = profileFromTemplate(ze, 'x2');
    expect(zp.url, 'https://api.zaizhexue.top/api/query');
    expect(zp.answerField, 'data', reason: 'ZError 的答案在 data.data');
    expect(zp.explanationField, 'msg');
    expect(zp.authHeader, 'Authorization');
  });

  test('Wan 模板：数据路径 `.`、答案取最外层，请求体只带 title/type/options', () {
    final BankSite wan = kBankSites
        .firstWhere((BankSite s) => s.url == 'https://ocs.wanfory.top');
    final AnswerBankProfile p = profileFromTemplate(wan, 'w1');
    expect(p.dataPath, '.');
    expect(p.answerField, 'answer');
    expect(p.authHeader, isEmpty, reason: 'Wan 的令牌在地址里');
    expect(p.url, contains('/api/answer/'));

    const QuestionSnapshot q = QuestionSnapshot(
      index: 1,
      qid: '1',
      type: AnswerQuestionType.single,
      stem: '1 + 1 等于几',
      options: <AnswerOption>[],
    );
    final Map<String, Object?> body = renderBankBody(p, q);
    expect(body.keys.toSet(), <String>{'title', 'type', 'options'});
    expect(body['title'], '1 + 1 等于几');
  });
}

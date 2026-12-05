/// 题库源扩到 10 个之后的数据层口径：模板清单、查询顺序、`#` 分隔答案、
/// 聚合源的二维答案、表单 / URL 渲染。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_presets.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/sync/secure_store.dart';

const AnswerBankProfile _p = AnswerBankProfile(
  id: 'p1',
  name: '本地题库',
  url: 'http://127.0.0.1:3000/search',
);

QuestionSnapshot _q(String stem,
        {AnswerQuestionType type = AnswerQuestionType.single,
        List<AnswerOption> options = const <AnswerOption>[]}) =>
    QuestionSnapshot(
      index: 1,
      qid: '1',
      type: type,
      stem: stem,
      options: options,
    );

AnswerBankProfile _bank(String id, {bool enabled = true}) => AnswerBankProfile(
      id: id,
      name: id,
      url: 'http://127.0.0.1/$id',
      enabled: enabled,
    );

AnswerBankProfile _from(String namePart, String id) => profileFromTemplate(
      kApiSites.firstWhere((BankSite s) => s.name.contains(namePart)),
      id,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('十个源都能一键预填，每条都写了令牌怎么拿', () {
    final List<BankSite> ready =
        kApiSites.where((BankSite s) => s.template != null).toList();
    expect(ready.length, greaterThanOrEqualTo(10));
    final String names = ready.map((BankSite s) => s.name).join('|');
    for (final String key in <String>[
      'ICodeF',
      '万能',
      '爱点',
      '言溪',
      '柠檬',
      '题库海',
      'tikuAdapter',
      '自定义',
    ]) {
      expect(names, contains(key), reason: '清单缺 $key');
    }
    for (final BankSite s in ready) {
      expect(s.kind, BankSiteKind.jsonConfig, reason: s.name);
      expect(s.template!.hint.trim(), isNotEmpty, reason: s.name);
      expect(s.template!.apiUrl.trim(), isNotEmpty, reason: s.name);
    }
  });

  test('模板地址两两不同：一键新建不会生成两份一样的配置', () {
    final List<String> urls = <String>[
      for (final BankSite s in kApiSites)
        if (s.template != null) s.template!.apiUrl,
    ];
    expect(urls.toSet(), hasLength(urls.length));
  });

  test('ICodeF 是表单题库：question= 提交、答案在 data', () {
    final AnswerBankProfile p = _from('ICodeF', 'ic');
    expect(p.contentType, 'form');
    expect(p.bodyTemplate, contains('question='));
    expect(p.dataPath, 'data');

    final String body = renderBankFormBody(p, _q('1+1=?'));
    expect(body, startsWith('question='));
    final String first = body.split('&').first.substring('question='.length);
    expect(Uri.decodeQueryComponent(first), '1+1=?');
  });

  test('万能题库：答案在 result.answers，请求头带 plat', () {
    final AnswerBankProfile p = _from('万能题库', 'wn');
    expect(p.extraHeaders['plat'], '0');
    expect(p.dataPath, 'result.answers');

    final Object? json =
        jsonDecode('{"result":{"answers":[["这是一段够长的题干文字","A"]]}}');
    final List<BankHit> hits = parseBankHits(json, p);
    expect(hits.single.answer, 'A');
  });

  test('爱点题库：qlist 里的答案数组拼成一条 # 分隔', () {
    final AnswerBankProfile p = _from('爱点题库', 'ad');
    expect(p.dataPath, 'qlist');

    final Object? json =
        jsonDecode('{"qlist":[{"question":"多选题题干","answer":["A","C"]}]}');
    final List<BankHit> hits = parseBankHits(json, p);
    expect(hits.single.answer, 'A#C');
  });

  test('题库海：请求头带版本号 v，答案路径 data', () {
    final AnswerBankProfile p = _from('题库海', 'th');
    expect(p.extraHeaders['v'], '0.1.0');
    expect(p.dataPath, 'data');
  });

  test('tikuAdapter 聚合：answer.allAnswer 的「题干+答案」与「多种写法」都认', () {
    final AnswerBankProfile p = _from('tikuAdapter', 'ta');
    expect(p.dataPath, 'answer.allAnswer');

    final Object? json = jsonDecode('{"answer":{"answerKey":"B","allAnswer":'
        '[["下列哪个是质数？","B"],["甲","乙"]]}}');
    final List<BankHit> hits = parseBankHits(json, p);
    expect(hits, hasLength(2));
    expect(hits[0].question, '下列哪个是质数？');
    expect(hits[0].answer, 'B');
    expect(hits[1].question, isEmpty);
    expect(hits[1].answer, '甲#乙');
  });

  test('纯字符串答案（icodef 的 data=A#B）解析成一条', () {
    final List<BankHit> hits =
        parseBankHits(jsonDecode('{"code":1,"data":"A#B"}'), _p);
    expect(hits.single.answer, 'A#B');
  });

  test('# 分隔答案：选择题拆成多个字母，填空题保留多空', () {
    const List<AnswerOption> options = <AnswerOption>[
      AnswerOption(letter: 'A', text: '甲'),
      AnswerOption(letter: 'B', text: '乙'),
      AnswerOption(letter: 'C', text: '丙'),
    ];
    final QuestionAnswer? multi = answerFromBank(
      _q('多选', type: AnswerQuestionType.multiple, options: options),
      const BankHit(question: '', answer: 'A#C'),
    );
    expect(multi, isNotNull);
    expect(multi!.letters, <String>['A', 'C']);
    expect(multi.source, AnswerSourceKind.bank);

    final QuestionAnswer? blank = answerFromBank(
      _q('1+1=__，2+2=__', type: AnswerQuestionType.blank),
      const BankHit(question: '', answer: '2#4'),
    );
    expect(blank, isNotNull);
    expect(blank!.blanks, <String>['2', '4']);
  });

  test(r'请求体认 ${question} 别名（tikuAdapter 的写法）', () {
    const AnswerBankProfile p = AnswerBankProfile(
      id: 'q',
      name: 'q',
      url: 'http://127.0.0.1/q',
      bodyTemplate: r'{"q": "${question}"}',
    );
    expect(renderBankBody(p, _q('质数'))['q'], '质数');
  });

  test('表单请求体做 URL 编码，& 由模板自己写', () {
    const AnswerBankProfile p = AnswerBankProfile(
      id: 'f',
      name: 'f',
      url: 'http://127.0.0.1/f',
      contentType: 'form',
      bodyTemplate: r'question=${question}&token=${token}',
    );
    final String body = renderBankFormBody(p, _q('a=1 & b'), token: 'tk 1');
    expect(body.split('&'), hasLength(2), reason: '题干里的 & 必须被编码');
    expect(body, contains('token=tk+1'));
    expect(Uri.decodeQueryComponent(body.split('&').first.substring(9)), 'a=1 & b');
  });

  test(r'GET 地址里的占位符会被替换并编码', () {
    const AnswerBankProfile p = AnswerBankProfile(
      id: 'g',
      name: 'g',
      url: r'https://x.cn/query?title=${title}&token=${token}&q=${unknown}',
      method: 'GET',
    );
    final String url = renderBankUrl(p, _q('1+1=?'), token: 'tk');
    expect(url, isNot(contains(r'${')));
    final Uri uri = Uri.parse(url);
    expect(uri.queryParameters['title'], '1+1=?');
    expect(uri.queryParameters['token'], 'tk');
    expect(uri.queryParameters['q'], '');
  });

  test('查询顺序：优先星标排最前，其余按 order 升序', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await model.upsert(_bank('a'));
    await model.upsert(_bank('b'));
    await model.upsert(_bank('c'));
    // upsert 已把 order 设成 0/1/2；改成 a=2、c=0，验证按 order 而非列表位置。
    await model.upsert(model.banks.first.copyWith(order: 2));
    await model.upsert(model.banks.last.copyWith(order: 0));
    await model.setActive('b');
    expect(model.queryables.map((AnswerBankProfile p) => p.id),
        <String>['b', 'c', 'a']);
  });

  test('上下移：交换位置并把 order 重排成 0..n-1，重新加载仍生效', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await model.upsert(_bank('a'));
    await model.upsert(_bank('b'));
    await model.upsert(_bank('c'));
    await model.setActive('');

    await model.reorder('c', -1);
    expect(model.banks.map((AnswerBankProfile p) => p.id),
        <String>['a', 'c', 'b']);
    expect(model.banks.map((AnswerBankProfile p) => p.order), <int>[0, 1, 2]);

    // 越界不动。
    await model.reorder('a', -1);
    expect(model.banks.map((AnswerBankProfile p) => p.id),
        <String>['a', 'c', 'b']);
    await model.reorder('b', 1);
    expect(model.banks.map((AnswerBankProfile p) => p.id),
        <String>['a', 'c', 'b']);

    final AnswerBankModel again = AnswerBankModel(secure: InMemorySecureStore());
    await again.load();
    await again.setActive('');
    expect(again.queryables.map((AnswerBankProfile p) => p.id),
        <String>['a', 'c', 'b']);
  });

  test('新加的题库排在最后：不会因为 order=0 插到队伍前面', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await model.upsert(_bank('a'));
    await model.upsert(_bank('b'));
    await model.setActive('');
    await model.reorder('b', -1); // 变成 b, a，order 0/1
    await model.upsert(_bank('c'));
    expect(model.queryables.map((AnswerBankProfile p) => p.id),
        <String>['b', 'a', 'c']);
  });

  test('老配置没有 order / contentType / extraHeaders 也能读', () {
    final AnswerBankProfile p = AnswerBankProfile.fromJson(<String, Object?>{
      'id': 'x',
      'name': '老库',
      'url': 'http://127.0.0.1/x',
    });
    expect(p.order, 0);
    expect(p.contentType, 'json');
    expect(p.extraHeaders, isEmpty);
  });

  test('额外请求头往返 JSON 不丢', () {
    final AnswerBankProfile p = _p.copyWith(
        extraHeaders: <String, String>{'plat': '0', 'v': '0.1.0'}, order: 4);
    final Object? decoded = jsonDecode(jsonEncode(p.toJson()));
    final AnswerBankProfile back =
        AnswerBankProfile.fromJson((decoded as Map).cast<String, Object?>());
    expect(back.extraHeaders, <String, String>{'plat': '0', 'v': '0.1.0'});
    expect(back.order, 4);
  });
}

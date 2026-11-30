import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_import.dart';
import 'package:qingdan/domain/answer_models.dart';

const AnswerBankProfile _p = AnswerBankProfile(
  id: 'b1',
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

void main() {
  test('题干归一：去序号、去题型标注、去空白标点', () {
    expect(
      normalizeBankStem('1. （单选题）下列哪个是质数？'),
      normalizeBankStem('下列哪个是质数'),
    );
    expect(normalizeBankStem('  A B  C '), 'abc');
  });

  test('匹配：同题干命中，相似度低的题干宁可判没搜到', () {
    final List<BankHit> hits = <BankHit>[
      const BankHit(question: '下列哪个是质数？', answer: 'B'),
      const BankHit(question: '地球绕谁转？', answer: '太阳'),
    ];
    final BankHit? hit =
        pickBankHit('2.（单选题）下列哪个是质数', hits);
    expect(hit?.answer, 'B');
    expect(pickBankHit('一段完全无关的题干内容在这里', hits), isNull);
  });

  test('标准契约：data 数组里的 question/answer/explanation', () {
    final Object? json = jsonDecode('''
      {"code":0,"message":"success","data":[
        {"question":"下列哪个是质数？","answer":"B","explanation":"2 是质数"},
        {"question":"空答案会被丢掉","answer":""}
      ]}''');
    final List<BankHit> hits = parseBankHits(json, _p);
    expect(hits, hasLength(1));
    expect(hits.first.answer, 'B');
    expect(hits.first.explanation, '2 是质数');
  });

  test('非标准结构：数据路径与字段名可配，二元组也认', () {
    final Object? json = jsonDecode('''
      {"result":{"list":[["1+1=?","2"]]}}''');
    final AnswerBankProfile p = _p.copyWith(dataPath: 'result.list');
    final List<BankHit> hits = parseBankHits(json, p);
    expect(hits.single.question, '1+1=?');
    expect(hits.single.answer, '2');
  });

  test('请求体模板：三个占位符都会被替换，模板不是 JSON 时退回最小体', () {
    final QuestionSnapshot q = _q(
      '下列哪个是质数？',
      options: const <AnswerOption>[
        AnswerOption(letter: 'A', text: '4'),
        AnswerOption(letter: 'B', text: '2'),
      ],
    );
    final Map<String, Object?> body = renderBankBody(_p, q);
    expect(body['question'], q.stem);
    expect('${body['options']}', contains('B. 2'));
    expect(body['type'], '单选题');

    final Map<String, Object?> fallback =
        renderBankBody(_p.copyWith(bodyTemplate: r'not json ${title}'), q);
    expect(fallback['question'], q.stem);
  });

  test('题库答案走 parseAnswer：字母、判断题对错、多空都归一', () {
    final AnswerOption a = const AnswerOption(letter: 'A', text: '对');
    final AnswerOption b = const AnswerOption(letter: 'B', text: '错');
    final QuestionAnswer judge = answerFromBank(
      _q('判断题', type: AnswerQuestionType.judge,
          options: <AnswerOption>[a, b]),
      const BankHit(question: '判断题', answer: '对'),
    );
    expect(judge.letters, <String>['A']);
    expect(judge.source, AnswerSourceKind.bank);

    final QuestionAnswer blank = answerFromBank(
      _q('1+1=__，2+2=__', type: AnswerQuestionType.blank),
      const BankHit(question: '1+1', answer: '2#4'),
    );
    expect(blank.blanks, <String>['2', '4']);
    expect(blank.source, AnswerSourceKind.bank);
  });

  test('answererWrapper 导入：取地址/方法/令牌，handler 降级并给出提示', () {
    final BankImport imported = importAnswererWrapper('''
      {"name":"站点题库","homepage":"https://x","url":"https://x/search",
       "method":"post","type":"GM_xmlhttpRequest","contentType":"json",
       "headers":{"Content-Type":"application/json","Authorization":"Bearer tk"},
       "data":{"question":"\${title}",
               "options":{"handler":"return (env) => env.options"},
               "type":{"handler":"return (env) => 'single'"}},
       "handler":"return (res) => res.data.map(i => [i.question, i.answer])"}
    ''', _p);

    expect(imported.profile.url, 'https://x/search');
    expect(imported.profile.method, 'POST');
    expect(imported.token, 'Bearer tk');
    expect(imported.profile.bodyTemplate, contains(r'${title}'));
    expect(imported.profile.bodyTemplate, contains(r'${options}'));
    expect(imported.warning, contains('handler'));
  });

  test('导入非 JSON 抛 FormatException', () {
    expect(() => importAnswererWrapper('not json', _p),
        throwsA(isA<FormatException>()));
  });
}

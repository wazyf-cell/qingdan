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
    final QuestionAnswer? judge = answerFromBank(
      _q('判断题', type: AnswerQuestionType.judge,
          options: <AnswerOption>[a, b]),
      const BankHit(question: '判断题', answer: '对'),
    );
    expect(judge, isNotNull);
    expect(judge!.letters, <String>['A']);
    expect(judge.source, AnswerSourceKind.bank);

    final QuestionAnswer? blank = answerFromBank(
      _q('1+1=__，2+2=__', type: AnswerQuestionType.blank),
      const BankHit(question: '1+1', answer: '2#4'),
    );
    expect(blank, isNotNull);
    expect(blank!.blanks, <String>['2', '4']);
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

  test(r'请求体里的 ${token} 占位会被替换：令牌放 body 的题库也能用', () {
    const AnswerBankProfile p = AnswerBankProfile(
      id: 'b2',
      name: '言溪',
      url: 'https://tk.enncy.cn/query',
      bodyTemplate:
          r'{"question": "${title}", "options": "${options}", "token": "${token}"}',
    );
    final Map<String, Object?> body = renderBankBody(p, _q('质数是什么'),
        token: 'tok-123');
    expect(body['token'], 'tok-123');
    expect(body['question'], '质数是什么');
  });

  test('只回一条、不带题干的响应（ZError 形态）算命中', () {
    const AnswerBankProfile p = AnswerBankProfile(
      id: 'ze',
      name: 'ZError',
      url: 'https://api.zaizhexue.top/api/query',
      answerField: 'data',
      explanationField: 'msg',
    );
    final Object? json = jsonDecode(
        '{"success":true,"data":{"code":1,"data":"B","msg":"来自题库。。。"}}');
    final List<BankHit> hits = parseBankHits(json, p);
    expect(hits, hasLength(1));
    expect(hits.single.answer, 'B');
    expect(hits.single.explanation, '来自题库。。。');
    final BankHit? hit = pickBankHit('太阳系中体积最大的行星是？', hits);
    expect(hit?.answer, 'B');
  });

  test('题库把「凭证为空 / 配置无效」写进 answer 时不当作答案', () {
    const AnswerBankProfile p = AnswerBankProfile(
      id: 'b3',
      name: '言溪',
      url: 'https://tk.enncy.cn/query',
    );
    final Object? json = jsonDecode(
        '{"code":0,"data":{"question":"1+1","answer":"凭证为空或者配置错误，请自行检查或者联系客服查看。"}}');
    expect(parseBankHits(json, p), isEmpty);
  });

  test('导入 ocsjs 数组形态（ZError 官方示例是数组），未知占位符渲染成空串', () {
    const String raw = r'''[{"name":"ZE题库","homepage":"https://tiku.zerror.cc/",'''
        r'''"url":"https://api.zaizhexue.top/api/query","method":"post",'''
        r'''"type":"GM_xmlhttpRequest","data":{"v":"2","title":"${title}",'''
        r'''"options":"${options}","type":"${type}",'''
        r'''"images":{"handler":"return (env) => env.images"},'''
        r'''"suggestion_title":"${suggestion_title}"},'''
        r'''"headers":{"Content-Type":"application/json",'''
        r'''"Authorization":"Bearer abc"},"handler":"return (res)=>res"}]''';
    final BankImport imported =
        importAnswererWrapper(raw, const AnswerBankProfile(
            id: 'z', name: '旧名字', url: ''));
    expect(imported.profile.name, 'ZE题库');
    expect(imported.profile.url, 'https://api.zaizhexue.top/api/query');
    expect(imported.profile.method, 'POST');
    expect(imported.profile.authHeader, 'Authorization');
    expect(imported.token, 'Bearer abc');
    expect(imported.warning, contains('images'));

    final Map<String, Object?> body = renderBankBody(
        imported.profile, _q('质数是什么'), token: '');
    expect(body.containsKey('images'), isFalse);
    expect(body['suggestion_title'], '', reason: '未识别的占位符应清空');
    expect(body['title'], '质数是什么');
  });

  test('Wan 形态：答案在最外层，导入后按 `.` + question/answer 解析', () {
    const String raw = r'''[{"url":"https://ocs.wanfory.top/api/answer/tok-test",'''
        r'''"name":"Wan题库","method":"post","contentType":"json",'''
        r'''"headers":{"Content-Type":"application/json"},'''
        r'''"data":{"title":"${title}","type":"${type}","options":"${options}",'''
        r'''"images":{"handler":"return (env) => env.images || []"},'''
        r'''"suggestion_title":"${suggestion_title}"},'''
        r'''"handler":"return (res) => res.code === 1 ? [res.question, res.answer] : [res.msg, undefined]"}]''';
    final BankImport imported = importAnswererWrapper(
        raw, const AnswerBankProfile(id: 'w', name: '旧名', url: ''));
    expect(imported.profile.url, 'https://ocs.wanfory.top/api/answer/tok-test');
    expect(imported.profile.method, 'POST');
    expect(imported.profile.dataPath, '.');
    expect(imported.profile.answerField, 'answer');
    expect(imported.profile.authHeader, '');
    expect(imported.warning, contains('最外层'));

    // 命中：code=1，题干/答案都在最外层。
    final Map<String, Object?> body =
        renderBankBody(imported.profile, _q('1 + 1 等于几'));
    expect(body['title'], '1 + 1 等于几');
    expect(body.containsKey('images'), isFalse);
    final List<BankHit> hits = parseBankHits(<String, Object?>{
      'code': 1,
      'question': '1 + 1 等于几',
      'answer': '2',
    }, imported.profile);
    expect(hits.single.answer, '2');

    // 失败：code=0 只给 msg，原因要能拿出来（不当答案）。
    const Map<String, Object?> failed = <String, Object?>{
      'code': 0,
      'msg': '额度不足',
    };
    expect(parseBankHits(failed, imported.profile), isEmpty);
    expect(bankErrorText(failed, imported.profile), '额度不足');
  });

  // 2026-12-05 复审：tikuAdapter 的 `answer.allAnswer` 是三层数组，
  // 旧代码对数组用 `.toString()`，答案会变成字面量「[A, B]」——
  // 校验只看「不是错误词、长度够」，于是整串被填进答题框。
  test('嵌套数组答案：拍平成 # 分隔，不写成字面量 [A, B]', () {
    final Object? json = jsonDecode(
        '{"data":[{"question":"下列哪个是质数？","answer":[["A","B"]]}]}');
    final List<BankHit> hits = parseBankHits(json, _p);
    expect(hits.single.answer, 'A#B');
  });

  test('二元组的答案本身是数组、外面再套一层也认', () {
    final Object? two = jsonDecode('{"data":[["q",["A","B"]]]}');
    expect(parseBankHits(two, _p).single.answer, 'A#B');
    final Object? wrapped = jsonDecode('{"data":[[["q","A"]]]}');
    final List<BankHit> hits = parseBankHits(wrapped, _p);
    expect(hits.single.question, 'q');
    expect(hits.single.answer, 'A');
  });

  test('「暂无答案」是提示语不是答案：整条命中被滤掉', () {
    final Object? json = jsonDecode(
        '{"data":[{"question":"q","answer":"暂无答案"}]}');
    expect(parseBankHits(json, _p), isEmpty);
  });

  test('失败原因藏在 dataPath 指到的那层 msg 里也要读到', () {
    final Object? json = jsonDecode(
        '{"success":false,"data":{"code":0,"data":"","msg":"令牌无效"}}');
    final AnswerBankProfile p = _p.copyWith(dataPath: 'data', answerField: 'data');
    expect(bankErrorText(json, p), '令牌无效');
  });
}

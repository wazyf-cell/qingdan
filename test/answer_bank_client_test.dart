import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/application/answer_bank_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_models.dart';

class _ThrowingTransport implements AiTransport {
  _ThrowingTransport(this.error);

  final Exception error;

  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) async {
    throw error;
  }
}

class _FakeTransport implements AiTransport {
  _FakeTransport(this.statusCode, this.body);

  final int statusCode;
  final String body;
  AiHttpRequest? last;

  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) async {
    last = request;
    return AiHttpReply(statusCode: statusCode, body: body);
  }
}

const AnswerBankProfile _p = AnswerBankProfile(
  id: 'b1',
  name: '本地题库',
  url: 'http://127.0.0.1:3000/search',
);

const QuestionSnapshot _q = QuestionSnapshot(
  index: 1,
  qid: '1',
  type: AnswerQuestionType.single,
  stem: '下列哪个是质数？',
  options: <AnswerOption>[
    AnswerOption(letter: 'A', text: '4'),
    AnswerOption(letter: 'B', text: '2'),
  ],
);

void main() {
  test('查到：返回命中，请求带方法/头/模板渲染后的题干预', () async {
    final _FakeTransport t = _FakeTransport(
      200,
      jsonEncode(<String, Object?>{
        'code': 0,
        'data': <Object?>[
          <String, Object?>{'question': '下列哪个是质数？', 'answer': 'B'},
        ],
      }),
    );
    final AnswerBankClient client = AnswerBankClient(transport: t);
    final BankSearchResult res = await client.search(_p, '', _q);

    expect(res.hasError, isFalse);
    expect(res.hits.single.answer, 'B');
    expect(t.last!.method, 'POST');
    expect(t.last!.url.toString(), _p.url);
    expect('${t.last!.body['question']}', _q.stem);
    // 没有令牌就不该带 Authorization 头。
    expect(t.last!.headers.containsKey('Authorization'), isFalse);
  });

  test('令牌按配置的头名原样发出，不二次包装 Bearer', () async {
    final _FakeTransport t = _FakeTransport(200, '{"data":[]}');
    final AnswerBankClient client = AnswerBankClient(transport: t);
    await client.search(_p, 'Bearer tk', _q);
    expect(t.last!.headers['Authorization'], 'Bearer tk');
  });

  test('非 2xx 与坏 JSON 都收成可展示的错误，不抛到 UI', () async {
    final AnswerBankClient bad =
        AnswerBankClient(transport: _FakeTransport(500, 'oops'));
    expect((await bad.search(_p, '', _q)).error, contains('500'));

    final AnswerBankClient notJson =
        AnswerBankClient(transport: _FakeTransport(200, '<html>'));
    expect((await notJson.search(_p, '', _q)).error, contains('JSON'));
  });

  test('连通测试用内置测试题', () async {
    final _FakeTransport t = _FakeTransport(200, '{"data":[]}');
    final AnswerBankClient client = AnswerBankClient(transport: t);
    final BankSearchResult res = await client.probe(_p, '');
    expect(res.hasError, isFalse);
    expect('${t.last!.body['question']}', kBankProbeQuestion.stem);
  });

  test('题库用答案字段回「凭证为空」时不算答案，但把原话带回来给用户看', () async {
    final _FakeTransport t = _FakeTransport(
      200,
      jsonEncode(<String, Object?>{
        'code': 0,
        'data': <String, Object?>{
          'question': '下列哪个是质数？',
          'answer': '凭证为空或者配置错误',
        },
      }),
    );
    final AnswerBankClient client = AnswerBankClient(transport: t);
    final BankSearchResult res = await client.search(_p, '', _q);

    expect(res.hasError, isFalse, reason: '请求是通的，只是没答案');
    expect(res.hits, isEmpty);
    expect(res.notice, contains('凭证为空'));
  });

  test('超时与连不上分别给可读原因，不是裸异常类型', () async {
    final AnswerBankClient slow = AnswerBankClient(
        transport: _ThrowingTransport(TimeoutException('slow')));
    expect((await slow.search(_p, '', _q)).error, contains('超时'));

    final AnswerBankClient down = AnswerBankClient(
        transport: _ThrowingTransport(
            const SocketException('Connection refused')));
    expect((await down.search(_p, '', _q)).error, contains('连不上题库'));
  });
}

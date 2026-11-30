import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_controller.dart';

const String _twoQuestions = '['
    '{"index":1,"qid":"1","type":"单选题","stem":"下列哪个是质数？",'
    '"options":[{"letter":"A","text":"4"},{"letter":"B","text":"2"}]},'
    '{"index":2,"qid":"2","type":"单选题","stem":"1+1 等于几？",'
    '"options":[{"letter":"A","text":"1"},{"letter":"B","text":"2"}]}'
    ']';

class _FakeBridge implements AnswerPageBridge {
  final List<Map<String, Object?>> filled = <Map<String, Object?>>[];

  @override
  Future<String?> extract() async => _twoQuestions;

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async {
    filled.add(payload);
    return '{"ok":true,"detail":"点击 1 次"}';
  }

  @override
  Future<String?> clearOne(String qid) async => '{"ok":true}';

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

class _FakeAi implements AiTransport {
  int calls = 0;

  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) async {
    calls++;
    return AiHttpReply(
      statusCode: 200,
      body: jsonEncode(<String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{
              'content': '{"answer":"B","confidence":0.9,"explanation":"AI"}',
            },
          },
        ],
      }),
    );
  }
}

QuestionAnswer? _hitFor(QuestionSnapshot q) {
  if (q.qid != '1') return null;
  return answerFromBank(
      q, const BankHit(question: '下列哪个是质数？', answer: 'B'));
}

void main() {
  test('题库命中就不问 AI；未命中且没 AI 时记失败并说明原因', () async {
    final _FakeBridge bridge = _FakeBridge();
    final AnswerController controller =
        AnswerController(bridge: bridge, bank: (QuestionSnapshot q) async => _hitFor(q));

    final AnswerRunResult res = await controller.run();

    expect(res.summary.succeeded, 1);
    expect(res.summary.failed, 1);
    expect(res.answers[0].source, AnswerSourceKind.bank);
    expect(res.answers[0].letters, <String>['B']);
    expect(res.answers[1].isFailure, isTrue);
    expect(res.answers[1].error, contains('题库未命中'));
    // 只有命中那一题被填。
    expect(bridge.filled, hasLength(1));
    expect(bridge.filled.single['qid'], '1');
  });

  test('题库没搜到 → 落到 AI，来源标 AI', () async {
    final _FakeAi ai = _FakeAi();
    final _FakeBridge bridge = _FakeBridge();
    final AnswerController controller = AnswerController(
      bridge: bridge,
      client: AiAnswerClient(transport: ai),
      profile: const AiProfile(
          id: 'p1', name: 'x', protocol: AiProtocol.openai, model: 'm'),
      apiKey: 'k',
      bank: (QuestionSnapshot q) async => _hitFor(q),
    );

    final AnswerRunResult res = await controller.run();

    expect(ai.calls, 1, reason: '题库命中的那题不该再请求模型');
    expect(res.answers[0].source, AnswerSourceKind.bank);
    expect(res.answers[1].source, AnswerSourceKind.ai);
    expect(res.summary.succeeded, 2);
  });

  test('题库抛异常按未命中处理，AI 照常兜底', () async {
    final _FakeAi ai = _FakeAi();
    final AnswerController controller = AnswerController(
      bridge: _FakeBridge(),
      client: AiAnswerClient(transport: ai),
      profile: const AiProfile(
          id: 'p1', name: 'x', protocol: AiProtocol.openai, model: 'm'),
      apiKey: 'k',
      bank: (QuestionSnapshot q) async => throw Exception('bank down'),
    );

    final AnswerRunResult res = await controller.run();

    expect(ai.calls, 2);
    expect(res.summary.failed, 0);
    expect(res.answers.every((QuestionAnswer a) => a.source == AnswerSourceKind.ai),
        isTrue);
  });
}

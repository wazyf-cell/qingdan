import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_controller.dart';

/// 按题干里的题型返回不同答案的假传输层。
class _FakeTransport implements AiTransport {
  int calls = 0;
  AiChatRequest? last;

  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) async {
    calls++;
    // 只看用户那一句（系统提示词里也含「多选题」，不能整包 jsonEncode 匹配）。
    final List<dynamic> messages = request.body['messages'] as List<dynamic>;
    final Object? content = (messages.last as Map)['content'];
    final String userText =
        content is String ? content : jsonEncode(content);
    final String answer;
    if (userText.contains('多选题')) {
      answer = '{"answer":["A","C"],"confidence":0.9,"explanation":"多选"}';
    } else if (userText.contains('判断题')) {
      // 判断题让模型回「对/错」；这里故意回 A，验证解析层仍能归一到 true。
      answer = '{"answer":"A","confidence":0.9,"explanation":"判断"}';
    } else if (userText.contains('填空题')) {
      answer = '{"answer":["甲","乙"],"confidence":0.8,"explanation":"填空"}';
    } else if (userText.contains('低置信')) {
      answer = '{"answer":"B","confidence":0.3,"explanation":"猜的"}';
    } else {
      answer = '{"answer":"B","confidence":0.95,"explanation":"单选"}';
    }
    return AiHttpReply(
      statusCode: 200,
      body: jsonEncode(<String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{'content': answer},
          },
        ],
        'usage': <String, Object?>{'prompt_tokens': 10, 'completion_tokens': 5},
      }),
    );
  }
}

class _FakeBridge implements AnswerPageBridge {
  _FakeBridge(this.questionsJson, {this.failQids = const <String>{}});

  final String questionsJson;
  final Set<String> failQids;
  final List<Map<String, Object?>> filled = <Map<String, Object?>>[];
  final List<String> cleared = <String>[];

  @override
  Future<String?> extract() async => questionsJson;

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async {
    filled.add(payload);
    if (failQids.contains(payload['qid'])) {
      return '{"ok":false,"detail":"页面无响应"}';
    }
    return '{"ok":true,"detail":"ok"}';
  }

  @override
  Future<String?> clearOne(String qid) async {
    cleared.add(qid);
    return '{"ok":true,"detail":"ok","clicked":1,"cleared":0}';
  }

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

class _ThrowingBridge extends _FakeBridge {
  _ThrowingBridge(super.questionsJson);

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async {
    filled.add(payload);
    throw Exception('bridge exploded');
  }

  @override
  Future<String?> clearOne(String qid) async {
    cleared.add(qid);
    throw Exception('clear exploded');
  }
}

Map<String, Object?> _q(String qid, String type, String stem,
        {List<String> letters = const <String>['A', 'B'],
        List<String> images = const <String>[]}) =>
    <String, Object?>{
      'index': int.parse(qid),
      'qid': qid,
      'type': type,
      'stem': stem,
      'options': <Map<String, String>>[
        for (final String l in letters)
          <String, String>{'letter': l, 'text': '选项$l'},
      ],
      'images': images,
    };

String _questions() => jsonEncode(<Map<String, Object?>>[
      _q('1', '单选题', '单选题干'),
      _q('2', '多选题', '多选题干', letters: <String>['A', 'B', 'C']),
      _q('3', '填空题', '填空题干'),
    ]);

AnswerController _controller({
  required AiTransport transport,
  required AnswerPageBridge bridge,
  Future<String?> Function(String url)? imageFetcher,
}) =>
    AnswerController(
      client: AiAnswerClient(transport: transport, sleep: (_) async {}),
      profile: const AiProfile(
        id: 'p',
        name: 'p',
        protocol: AiProtocol.openai,
        model: 'm',
      ),
      apiKey: 'k',
      bridge: bridge,
      imageFetcher: imageFetcher,
    );

void main() {
  test('编排：识别三种题型、串行填写、汇总与用量正确', () async {
    final _FakeTransport transport = _FakeTransport();
    final _FakeBridge bridge = _FakeBridge(_questions());
    final AnswerRunResult result = await _controller(
      transport: transport,
      bridge: bridge,
    ).run();

    expect(result.questions.length, 3);
    expect(result.answers[0].letters, <String>['B']);
    expect(result.answers[1].letters, <String>['A', 'C']);
    expect(result.answers[2].blanks, <String>['甲', '乙']);
    expect(result.summary.succeeded, 3);
    expect(result.summary.failed, 0);
    expect(result.summary.inputTokens, 30);
    expect(result.summary.outputTokens, 15);

    // 填写顺序与题序一致，类型映射正确。
    expect(bridge.filled.map((Map<String, Object?> p) => p['type']),
        <String>['single', 'multiple', 'blank']);
    expect(bridge.filled[0]['qid'], '1');
    expect(bridge.filled[1]['letters'], <String>['A', 'C']);
    expect(bridge.filled[2]['blanks'], <String>['甲', '乙']);
  });

  test('判断题：字母归一到 true/false 后按单选通道填写（真机回归）', () async {
    final String json = jsonEncode(<Map<String, Object?>>[
      _q('7', '判断题', '判断题干', letters: <String>['true', 'false']),
    ]);
    final _FakeBridge bridge = _FakeBridge(json);
    final AnswerRunResult result = await _controller(
      transport: _FakeTransport(),
      bridge: bridge,
    ).run();

    expect(result.answers.single.letters, <String>['true'],
        reason: '模型回 A，判断题必须归一到页面的 data=true');
    expect(result.summary.succeeded, 1);
    expect(bridge.filled.single['type'], 'single');
    expect(bridge.filled.single['letters'], <String>['true']);
  });

  test('识别失败：不阻断其余题，计入失败且不填', () async {
    final _FakeBridge bridge = _FakeBridge('not-a-list');
    final AnswerRunResult result = await _controller(
      transport: _FakeTransport(),
      bridge: bridge,
    ).run();
    expect(result.questions, isEmpty);
    expect(result.summary.total, 0);
    expect(bridge.filled, isEmpty);
  });

  test('填写失败：该题从成功改为失败，三类计数覆盖全部题', () async {
    final _FakeBridge bridge =
        _FakeBridge(_questions(), failQids: const <String>{'2'});
    final AnswerRunResult result = await _controller(
      transport: _FakeTransport(),
      bridge: bridge,
    ).run();

    expect(result.summary.total, 3);
    expect(result.summary.succeeded, 2);
    expect(result.summary.pending, 0);
    expect(result.summary.failed, 1);
    expect(result.summary.succeeded + result.summary.pending + result.summary.failed,
        result.summary.total);
    expect(result.fillErrors.length, 1);
    expect(result.answers[1].isFailure, isTrue);
    expect(result.answers[1].error, contains('填写失败'));
    // 保留识别结果，方便逐题排查。
    expect(result.answers[1].letters, <String>['A', 'C']);
  });

  test('混合：低置信待确认 + 填写失败 + 成功，三者互斥', () async {
    final _FakeBridge bridge = _FakeBridge(
      jsonEncode(<Map<String, Object?>>[
        _q('1', '单选题', '单选题干'),
        _q('2', '单选题', '低置信题干'),
        _q('3', '填空题', '填空题干'),
      ]),
      failQids: const <String>{'3'},
    );
    final AnswerRunResult result = await _controller(
      transport: _FakeTransport(),
      bridge: bridge,
    ).run();
    expect(result.summary.succeeded, 1);
    expect(result.summary.pending, 1);
    expect(result.summary.failed, 1);
    expect(result.summary.total, 3);
  });

  test('提取序号不连续：按位置取题，不越界不错位', () async {
    final String json = jsonEncode(<Map<String, Object?>>[
      <String, Object?>{..._q('1', '单选题', '单选题干'), 'index': 5},
      <String, Object?>{..._q('2', '单选题', '单选题干'), 'index': 9},
    ]);
    final _FakeBridge bridge = _FakeBridge(json);
    final AnswerRunResult result = await _controller(
      transport: _FakeTransport(),
      bridge: bridge,
    ).run();
    expect(bridge.filled.map((Map<String, Object?> p) => p['qid']),
        <String>['1', '2']);
    expect(result.summary.succeeded, 2);
  });

  test('桥抛异常：单题记失败，其余题继续填', () async {
    final _FakeBridge bridge = _ThrowingBridge(_questions());
    final AnswerRunResult result = await _controller(
      transport: _FakeTransport(),
      bridge: bridge,
    ).run();
    expect(result.summary.failed, 3);
    expect(result.summary.succeeded, 0);
    expect(result.fillErrors.length, 3);
    expect(bridge.filled.length, 3);
  });

  test('图片抓取抛异常：跳过该图，本题照常作答', () async {
    final _FakeBridge bridge = _FakeBridge(jsonEncode(<Map<String, Object?>>[
      _q('1', '单选题', '单选题干', images: <String>['http://x/1.png']),
    ]));
    final AnswerRunResult result = await _controller(
      transport: _FakeTransport(),
      bridge: bridge,
      imageFetcher: (String url) async => throw Exception('download failed'),
    ).run();
    expect(result.summary.succeeded, 1);
    expect(result.summary.failed, 0);
  });

  test('复合题：小题作用域随 payload 下传，填写不串小题', () async {
    final String json = jsonEncode(<Map<String, Object?>>[
      <String, Object?>{
        ..._q('9', '单选题', '复合题主干 第1小题', letters: <String>['A', 'B']),
        'scope': '9a',
      },
      <String, Object?>{
        ..._q('9', '单选题', '复合题主干 第2小题', letters: <String>['A', 'B']),
        'scope': '9b',
      },
    ]);
    final _FakeBridge bridge = _FakeBridge(json);
    final AnswerRunResult result = await _controller(
      transport: _FakeTransport(),
      bridge: bridge,
    ).run();

    expect(result.questions.map((QuestionSnapshot q) => q.scope),
        <String>['9a', '9b']);
    expect(bridge.filled.map((Map<String, Object?> p) => p['scope']),
        <String>['9a', '9b']);
    expect(result.summary.total, 2);
  });
}

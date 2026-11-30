import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_controller.dart';

/// 清空重答（M7.1 §六）的编排测试：只看清空的顺序、计数与失败隔离。
class _ClearBridge implements AnswerPageBridge {
  _ClearBridge(this.questions, {this.failQids = const <String>{}});

  final List<Map<String, Object?>> questions;
  final Set<String> failQids;
  final List<String> cleared = <String>[];
  String? thrown;

  @override
  Future<String?> extract() async => jsonEncode(questions);

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async =>
      '{"ok":true,"detail":"ok"}';

  @override
  Future<String?> clearOne(String qid) async {
    cleared.add(qid);
    if (thrown != null) throw Exception(thrown!);
    if (failQids.contains(qid)) {
      return '{"ok":false,"detail":"找不到题目容器"}';
    }
    return '{"ok":true,"clicked":1,"cleared":0}';
  }

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

class _NoopTransport implements AiTransport {
  @override
  Future<AiHttpReply> send(AiHttpRequest request,
          {Duration timeout = const Duration(seconds: 60)}) async =>
      AiHttpReply(
        statusCode: 200,
        body: jsonEncode(<String, Object?>{
          'choices': <Object?>[
            <String, Object?>{
              'message': <String, Object?>{'content': '{"answer":"A","confidence":0.9}'},
            },
          ],
        }),
      );
}

AnswerController _controller(AnswerPageBridge bridge) => AnswerController(
      client: AiAnswerClient(transport: _NoopTransport(), sleep: (_) async {}),
      profile: const AiProfile(
        id: 'p',
        name: 'p',
        protocol: AiProtocol.openai,
        model: 'm',
      ),
      apiKey: 'k',
      bridge: bridge,
    );

List<Map<String, Object?>> _questions() => <Map<String, Object?>>[
      for (int i = 1; i <= 3; i++)
        <String, Object?>{
          'index': i,
          'qid': '$i',
          'type': '单选题',
          'stem': '题干 $i',
          'options': <Map<String, String>>[
            <String, String>{'letter': 'A', 'text': '甲'},
            <String, String>{'letter': 'B', 'text': '乙'},
          ],
          'images': <String>[],
        },
    ];

void main() {
  test('逐题串行清空，成功计数正确', () async {
    final _ClearBridge bridge = _ClearBridge(_questions());
    final AnswerController c = _controller(bridge);
    final AnswerRunResult run = await c.run();
    final AnswerClearResult cleared = await c.clearAll(run.questions);

    expect(bridge.cleared, <String>['1', '2', '3'], reason: '必须按题序串行清空');
    expect(cleared.cleared, 3);
    expect(cleared.hasErrors, isFalse);
  });

  test('单题清空失败只记录，不影响其余题', () async {
    final _ClearBridge bridge =
        _ClearBridge(_questions(), failQids: const <String>{'2'});
    final AnswerController c = _controller(bridge);
    final AnswerRunResult run = await c.run();
    final AnswerClearResult cleared = await c.clearAll(run.questions);

    expect(cleared.cleared, 2);
    expect(cleared.errors.length, 1);
    expect(cleared.errors.single, contains('第 2 题清空失败'));
    expect(bridge.cleared, <String>['1', '2', '3']);
  });

  test('桥抛异常也按题记录，不中断', () async {
    final _ClearBridge bridge = _ClearBridge(_questions())..thrown = 'clear exploded';
    final AnswerController c = _controller(bridge);
    final AnswerRunResult run = await c.run();
    final AnswerClearResult cleared = await c.clearAll(run.questions);

    expect(cleared.cleared, 0);
    expect(cleared.errors.length, 3);
    expect(cleared.errors.first, contains('清空异常'));
  });
}

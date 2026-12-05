import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_controller.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_preview.dart';

/// 永远回「B」的假模型：整卷链路只关心「算完 → 预览 → 填」的顺序。
class _Transport implements AiTransport {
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
              'content': '{"answer":"B","confidence":0.9,"explanation":"x"}',
            },
          },
        ],
        'usage': <String, Object?>{'prompt_tokens': 10, 'completion_tokens': 5},
      }),
    );
  }
}

/// 只实现整卷桥：控制器据此走「一页读完整卷」那条链路。
class _Bridge implements AnswerPageBridge {
  _Bridge(this.questionsJson);

  final String questionsJson;
  final List<Map<String, Object?>> filled = <Map<String, Object?>>[];

  @override
  Future<String?> extract() async => questionsJson;

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async {
    filled.add(payload);
    return '{"ok":true,"detail":"ok"}';
  }

  @override
  Future<String?> clearOne(String qid) async =>
      '{"ok":true,"detail":"ok","clicked":1,"cleared":0}';

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

String _twoQuestions() => jsonEncode(<Map<String, Object?>>[
      <String, Object?>{
        'index': 1,
        'qid': '11',
        'type': '单选题',
        'stem': '第一题',
        'options': <Map<String, String>>[
          <String, String>{'letter': 'A', 'text': '甲'},
          <String, String>{'letter': 'B', 'text': '乙'},
        ],
      },
      <String, Object?>{
        'index': 2,
        'qid': '12',
        'type': '判断题',
        'stem': '第二题',
        'options': <Map<String, String>>[
          <String, String>{'letter': 'true', 'text': '对'},
          <String, String>{'letter': 'false', 'text': '错'},
        ],
      },
    ]);

AnswerController _controller(_Bridge bridge, _Transport transport) =>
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
    );

void main() {
  test('整卷：预览取消 → 页面一题不填，结果标 canceled', () async {
    final _Transport transport = _Transport();
    final _Bridge bridge = _Bridge(_twoQuestions());
    PaperPreview? seen;
    final AnswerRunResult result = await _controller(bridge, transport).run(
      beforeFill: (PaperPreview p) async {
        seen = p;
        return false;
      },
    );

    expect(seen, isNotNull);
    expect(seen!.rows.length, 2);
    expect(seen!.total, 2);
    expect(seen!.rows.first.number, 1);
    expect(seen!.rows.first.stem, '第一题');
    expect(bridge.filled, isEmpty, reason: '取消后不许动页面');
    expect(result.canceled, isTrue);
    expect(result.singleMode, isFalse);
    expect(result.summary.failed, 2);
    expect(result.fillErrors.single, contains('已取消'));
  });

  test('整卷：预览确认 → 按题序串行填，汇总与用量正确', () async {
    final _Transport transport = _Transport();
    final _Bridge bridge = _Bridge(_twoQuestions());
    PaperPreview? seen;
    final AnswerRunResult result = await _controller(bridge, transport).run(
      beforeFill: (PaperPreview p) async {
        seen = p;
        return true;
      },
    );

    expect(seen!.rows.map((PaperPreviewRow r) => r.number), <int>[1, 2]);
    expect(bridge.filled.map((Map<String, Object?> p) => p['qid']),
        <String>['11', '12']);
    expect(bridge.filled.first['type'], 'single');
    expect(result.canceled, isFalse);
    expect(result.summary.succeeded, 2);
    expect(result.summary.failed, 0);
    expect(result.summary.total, 2);
    expect(result.summary.inputTokens, 20);
  });

  test('整卷首轮：简答题 payload 带 essay=true，其余题型 essay=false', () async {
    // 填写脚本用 `p.essay === true` 区分「简答合并进一个编辑器」和
    // 「填空按 .editorBlank 逐空铺开」；首轮没有 result，判定必须来自解析阶段
    // 的 essayQids（与结果里的 isEssayAt 同源），不能缺键或一律 false。
    final _Bridge bridge = _Bridge(jsonEncode(<Map<String, Object?>>[
      <String, Object?>{
        'index': 1,
        'qid': '21',
        'type': '单选题',
        'stem': '第一题',
        'options': <Map<String, String>>[
          <String, String>{'letter': 'A', 'text': '甲'},
          <String, String>{'letter': 'B', 'text': '乙'},
        ],
      },
      <String, Object?>{
        'index': 2,
        'qid': '22',
        'type': '填空题',
        'stem': '第二题',
        'options': <Object?>[],
      },
      <String, Object?>{
        'index': 3,
        'qid': '23',
        'type': '简答题',
        'stem': '第三题',
        'options': <Object?>[],
      },
    ]));
    final AnswerRunResult result = await _controller(bridge, _Transport()).run(
      beforeFill: (PaperPreview p) async => true,
    );

    final Map<String, Object?> essayByQid = <String, Object?>{
      for (final Map<String, Object?> p in bridge.filled)
        p['qid'].toString(): p['essay'],
    };
    expect(essayByQid['21'], isFalse, reason: '单选不是简答');
    expect(essayByQid['22'], isFalse, reason: '填空按空铺开，不合并');
    expect(essayByQid['23'], isTrue, reason: '简答合并进一个编辑器');
    expect(result.essayQids, <String>{'23'});
  });

  test('整卷：不给预览回调时保持原行为（算完就填）', () async {
    final _Bridge bridge = _Bridge(_twoQuestions());
    final AnswerRunResult result =
        await _controller(bridge, _Transport()).run();
    expect(bridge.filled.length, 2);
    expect(result.summary.succeeded, 2);
    expect(result.canceled, isFalse);
  });
}

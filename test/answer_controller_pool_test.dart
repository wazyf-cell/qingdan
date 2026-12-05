// 整卷链路的并发上限：默认 3 路，填写仍然串行按题序。
//
// 用假传输层在「发送时」记在飞数量，跑完再核对峰值与填写顺序。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_controller.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_pool.dart';

/// 每问一题延时 60ms，记在飞峰值。
class _SlowTransport implements AiTransport {
  int inFlight = 0;
  int peak = 0;
  int calls = 0;

  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) async {
    calls++;
    inFlight++;
    if (inFlight > peak) peak = inFlight;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    inFlight--;
    return AiHttpReply(
      statusCode: 200,
      body: jsonEncode(<String, Object?>{
        'choices': <Object?>[
          <String, Object?>{
            'message': <String, Object?>{
              'content': '{"answer":"A","confidence":0.9,"explanation":"x"}',
            },
          },
        ],
        'usage': <String, Object?>{'prompt_tokens': 1, 'completion_tokens': 1},
      }),
    );
  }
}

class _Bridge implements AnswerPageBridge {
  _Bridge(this.count);

  final int count;
  final List<String> filled = <String>[];

  @override
  Future<String?> extract() async => jsonEncode(<Map<String, Object?>>[
        for (int i = 1; i <= count; i++)
          <String, Object?>{
            'index': i,
            'qid': 'q$i',
            'type': '单选题',
            'stem': '第 $i 题',
            'options': <Map<String, String>>[
              <String, String>{'letter': 'A', 'text': '甲'},
              <String, String>{'letter': 'B', 'text': '乙'},
            ],
            'images': <String>[],
          },
      ]);

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async {
    filled.add(payload['qid'].toString());
    return '{"ok":true}';
  }

  @override
  Future<String?> clearOne(String qid) async => '{"ok":true}';

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

AnswerController _controller(AiTransport transport, AnswerPageBridge bridge,
        {int? concurrency}) =>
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
      concurrency: concurrency ?? SolvePool.kDefaultSolveConcurrency,
    );

void main() {
  test('整卷默认 3 路：9 题同时在飞不超过 3，填写仍按题序', () async {
    final _SlowTransport transport = _SlowTransport();
    final _Bridge bridge = _Bridge(9);

    final AnswerRunResult result = await _controller(transport, bridge).run();

    expect(transport.peak, 3, reason: '默认并发必须是 3');
    expect(transport.inFlight, 0);
    expect(result.summary.succeeded, 9);
    expect(bridge.filled, <String>[for (int i = 1; i <= 9; i++) 'q$i'],
        reason: '填写是全局单把手，必须严格按题序');
  });

  test('并发参数越界被夹到 [1, 4]', () async {
    final _SlowTransport high = _SlowTransport();
    await _controller(high, _Bridge(8), concurrency: 99).run();
    expect(high.peak, SolvePool.kMaxSolveConcurrency);

    final _SlowTransport low = _SlowTransport();
    await _controller(low, _Bridge(3), concurrency: 0).run();
    expect(low.peak, 1, reason: '0 或负数按 1 路处理，不能一题都不发');
  });

  test('实测：9 题 × 60ms，3 路比 1 路快一倍以上', () async {
    final Stopwatch serialWatch = Stopwatch()..start();
    await _controller(_SlowTransport(), _Bridge(9), concurrency: 1).run();
    serialWatch.stop();

    final Stopwatch pooledWatch = Stopwatch()..start();
    await _controller(_SlowTransport(), _Bridge(9), concurrency: 3).run();
    pooledWatch.stop();

    // ignore: avoid_print
    print('[whole] 9 题 × 60ms：1 路 ${serialWatch.elapsedMilliseconds}ms → '
        '3 路 ${pooledWatch.elapsedMilliseconds}ms');
    expect(pooledWatch.elapsedMilliseconds,
        lessThan(serialWatch.elapsedMilliseconds ~/ 2));
  });
}

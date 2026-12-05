import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_controller.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';

/// 永远不回的传输层：模拟真机上 provider 挂死（4 次 × 60 秒那种）。
class _HangingTransport implements AiTransport {
  int calls = 0;

  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) {
    calls++;
    return Completer<AiHttpReply>().future; // 永不完成
  }
}

/// 固定答案的题库：命中即用、不走 AI，只测停止对填写阶段的影响。
Future<QuestionAnswer?> _bank(QuestionSnapshot q) async => QuestionAnswer(
      index: q.index,
      qid: q.qid,
      letters: const <String>['B'],
      blanks: const <String>[],
      confidence: 0.9,
      source: AnswerSourceKind.bank,
    );

class _Bridge implements AnswerPageBridge {
  _Bridge(this.questionsJson, {this.fillDelay = Duration.zero});

  final String questionsJson;
  final Duration fillDelay;
  final List<String> filledQids = <String>[];

  @override
  Future<String?> extract() async => questionsJson;

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async {
    if (fillDelay > Duration.zero) {
      await Future<void>.delayed(fillDelay);
    }
    filledQids.add(payload['qid'] as String);
    return '{"ok":true}';
  }

  @override
  Future<String?> clearOne(String qid) async => '{"ok":true}';

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

Map<String, Object?> _q(String qid) => <String, Object?>{
      'index': int.parse(qid),
      'qid': qid,
      'type': '单选题',
      'stem': '题干$qid',
      'options': <Map<String, String>>[
        <String, String>{'letter': 'A', 'text': '选项A'},
        <String, String>{'letter': 'B', 'text': '选项B'},
      ],
      'images': <String>[],
    };

String _questions(int n) =>
    jsonEncode(<Map<String, Object?>>[for (int i = 1; i <= n; i++) _q('$i')]);

const AiProfile _profile = AiProfile(
  id: 'p',
  name: 'p',
  protocol: AiProtocol.openai,
  model: 'm',
);

void main() {
  test('RunStopSignal：工作先完成正常返回，先停止则返回 null 并吞掉迟到异常',
      () async {
    final RunStopSignal s = RunStopSignal();
    expect(await s.race(Future<int>.value(7)), 7);
    expect(s.stopped, isFalse);

    final Completer<int> late = Completer<int>();
    final Future<int?> racing = s.race(late.future);
    s.stop();
    expect(await racing, isNull);
    late.completeError(StateError('迟到的失败')); // 不应变成未捕获异常
    await Future<void>.delayed(Duration.zero);
  });

  test('AI 挂死时停止：run 立刻收尾，不填写，全部题记「已停止，未作答」', () async {
    final _HangingTransport transport = _HangingTransport();
    final _Bridge bridge = _Bridge(_questions(2));
    final AnswerController c = AnswerController(
      client: AiAnswerClient(transport: transport),
      profile: _profile,
      apiKey: 'k',
      bridge: bridge,
    );

    final Future<AnswerRunResult> running = c.run();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    c.stop();
    final AnswerRunResult result =
        await running.timeout(const Duration(seconds: 2));

    expect(result.stopped, isTrue);
    expect(transport.calls, greaterThan(0), reason: '停止前确实发出了请求');
    expect(bridge.filledQids, isEmpty);
    expect(result.summary.total, 2);
    expect(result.summary.failed, 2);
    expect(
      result.answers.every((QuestionAnswer a) => a.error == '已停止，未作答'),
      isTrue,
    );
  });

  test('填写阶段停止：已填的保留，算好未填的记「已停止，未填写」', () async {
    final _Bridge bridge =
        _Bridge(_questions(3), fillDelay: const Duration(milliseconds: 60));
    final AnswerController c = AnswerController(
      client: null,
      profile: null,
      bridge: bridge,
      bank: _bank,
    );

    final Future<AnswerRunResult> running = c.run();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    c.stop();
    final AnswerRunResult r =
        await running.timeout(const Duration(seconds: 2));

    expect(r.stopped, isTrue);
    expect(bridge.filledQids, <String>['1'], reason: '停止后不再开新题');
    expect(r.answers[0].isFailure, isFalse);
    expect(r.answers[1].error, '已停止，未填写');
    expect(r.answers[1].letters, <String>['B'], reason: '答案保留，便于核对');
    expect(r.answers[2].error, '已停止，未填写');
    expect(r.summary.succeeded, 1);
    expect(r.summary.failed, 2);
  });

  test('一题卡死不再拖住前面的题：算完就填，停止只损失卡住的那题', () async {
    final _HangingTransport transport = _HangingTransport();
    final _Bridge bridge = _Bridge(_questions(3));
    final AnswerController c = AnswerController(
      client: AiAnswerClient(transport: transport),
      profile: _profile,
      apiKey: 'k',
      bridge: bridge,
      bank: (QuestionSnapshot q) async => q.qid == '3' ? null : _bank(q),
      concurrency: 1,
    );

    final Future<AnswerRunResult> running = c.run();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(bridge.filledQids, <String>['1', '2'],
        reason: '第 3 题还挂着，前两题照样先落进页面');

    c.stop();
    final AnswerRunResult r =
        await running.timeout(const Duration(seconds: 2));
    expect(r.stopped, isTrue);
    expect(bridge.filledQids, <String>['1', '2']);
    expect(r.summary.succeeded, 2);
    expect(r.summary.failed, 1);
    expect(r.answers[2].error, '已停止，未作答');
  });

  test('提取完先报 0/n：卡在模型上时界面不再是 0/0', () async {
    final _HangingTransport transport = _HangingTransport();
    final AnswerController c = AnswerController(
      client: AiAnswerClient(transport: transport),
      profile: _profile,
      apiKey: 'k',
      bridge: _Bridge(_questions(2)),
    );
    final List<String> seen = <String>[];
    final Future<AnswerRunResult> running =
        c.run(onProgress: (int done, int total) => seen.add('$done/$total'));

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(seen, <String>['0/2'], reason: '提取完立刻报总数，别停在识别阶段');
    c.stop();
    await running.timeout(const Duration(seconds: 2));
    expect(seen, <String>['0/2'], reason: '一题都没算出来，进度就停在 0/2');
  });

  test('开跑前已停止：不发请求、不填写，直接给停止结果', () async {
    final _HangingTransport transport = _HangingTransport();
    final _Bridge bridge = _Bridge(_questions(2));
    final AnswerController c = AnswerController(
      client: AiAnswerClient(transport: transport),
      profile: _profile,
      apiKey: 'k',
      bridge: bridge,
    );

    c.stop();
    final AnswerRunResult r = await c.run();

    expect(r.stopped, isTrue);
    expect(transport.calls, 0);
    expect(bridge.filledQids, isEmpty);
    expect(r.summary.total, 2);
    expect(r.summary.failed, 2);
  });
}

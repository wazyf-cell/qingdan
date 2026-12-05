/// 单题重答（「待确认 N」里点刷新）：重算一条 → 填回页面 → 换掉结果。
///
/// 钉住四件事：只动那一条（别的答案与计数不重算）、按**位置**替换（复合题
/// 同题号不撞车）、填不进去也保留答案并记失败、单题页先直达那一题再填。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_controller.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_reanswer.dart';

import 'chaoxing_prefetch_harness.dart' show FakePrefetchBridge, pageJson;
import 'chaoxing_single_run_harness.dart' show FakeSingleBridge;

/// 整卷页假桥：只记录填了什么，不碰 WebView。
class _PaperBridge implements AnswerPageBridge {
  _PaperBridge({this.fail = false});

  final bool fail;
  final List<Map<String, Object?>> filled = <Map<String, Object?>>[];

  @override
  Future<String?> extract() async => '[]';

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async {
    filled.add(payload);
    return fail
        ? '{"ok":false,"detail":"目标选项存在但未选中"}'
        : '{"ok":true,"detail":"ok"}';
  }

  @override
  Future<String?> clearOne(String qid) async => '{"ok":true}';

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

QuestionSnapshot _q(int index, {String qid = '', AnswerQuestionType type = AnswerQuestionType.single}) =>
    QuestionSnapshot(
      index: index,
      qid: qid.isEmpty ? 'q$index' : qid,
      type: type,
      stem: '第 $index 题',
      options: const <AnswerOption>[
        AnswerOption(letter: 'A', text: '甲'),
        AnswerOption(letter: 'B', text: '乙'),
      ],
    );

QuestionAnswer _a(int index, {double confidence = 0.3, String qid = ''}) =>
    QuestionAnswer(
      index: index,
      qid: qid.isEmpty ? 'q$index' : qid,
      letters: const <String>['B'],
      blanks: const <String>[],
      confidence: confidence,
      source: AnswerSourceKind.ai,
    );

AnswerRunResult _result({
  required List<QuestionSnapshot> questions,
  required List<QuestionAnswer> answers,
  bool singleMode = false,
  Set<String> essayQids = const <String>{},
}) {
  bool ok(QuestionAnswer a) => !a.isFailure && !a.isLowConfidence;
  return AnswerRunResult(
    questions: questions,
    answers: answers,
    summary: AnswerSessionSummary(
      total: answers.length,
      succeeded: answers.where(ok).length,
      pending: answers.where((QuestionAnswer a) => a.isLowConfidence).length,
      failed: answers.where((QuestionAnswer a) => a.isFailure).length,
      inputTokens: 10,
      outputTokens: 5,
      startedAt: DateTime(2026, 12, 1, 12, 0),
      finishedAt: DateTime(2026, 12, 1, 12, 1),
    ),
    fillErrors: const <String>[],
    singleMode: singleMode,
    essayQids: essayQids,
  );
}

/// 题库命中的固定答案：置信度 0.9，字母 A。
Future<QuestionAnswer?> _bankHit(QuestionSnapshot q) async => QuestionAnswer(
      index: q.index,
      qid: q.qid,
      letters: const <String>['A'],
      blanks: const <String>[],
      confidence: 0.9,
      source: AnswerSourceKind.ai,
    );

void main() {
  test('按位置替换：旧答案出原桶、新答案入新桶，用量累加，原结果不被改',
      () {
    final AnswerRunResult result = _result(
      questions: <QuestionSnapshot>[_q(1), _q(2)],
      answers: <QuestionAnswer>[_a(1), _a(2, confidence: 0.95)],
    );
    expect(result.summary.pending, 1);
    expect(result.summary.succeeded, 1);

    final AnswerRunResult next = result.replaceAnswerAt(
      0,
      QuestionAnswer(
        index: 1,
        qid: 'q1',
        letters: const <String>['A'],
        blanks: const <String>[],
        confidence: 0.9,
        source: AnswerSourceKind.bank,
      ),
      inputTokens: 7,
      outputTokens: 3,
    );

    expect(next.answers[0].confidence, 0.9);
    expect(next.answers[0].source, AnswerSourceKind.bank);
    expect(next.summary.pending, 0);
    expect(next.summary.succeeded, 2);
    expect(next.summary.inputTokens, 17);
    expect(next.summary.outputTokens, 8);
    expect(result.summary.pending, 1, reason: '原结果必须保持不动');
  });

  test('按位置替换失败答案：从失败桶挪到成功桶', () {
    final AnswerRunResult result = _result(
      questions: <QuestionSnapshot>[_q(1)],
      answers: <QuestionAnswer>[
        QuestionAnswer.failure(1, 'q1', '请求异常'),
      ],
    );
    expect(result.summary.failed, 1);
    final AnswerRunResult next = result.replaceAnswerAt(0, _a(1, confidence: 0.95));
    expect(next.summary.failed, 0);
    expect(next.summary.succeeded, 1);
    expect(next.answers[0].isFailure, isFalse);
  });

  test('整卷页重答：只填那一条，简答标记进 payload，别的答案不动', () async {
    final _PaperBridge bridge = _PaperBridge();
    final AnswerController controller =
        AnswerController(bridge: bridge, bank: _bankHit);
    final AnswerRunResult result = _result(
      questions: <QuestionSnapshot>[_q(1), _q(2)],
      answers: <QuestionAnswer>[_a(1), _a(2, confidence: 0.95)],
      essayQids: const <String>{'q1'},
    );

    final AnswerRunResult? next = await reanswerAtPosition(
        controller: controller, result: result, position: 0);

    expect(next, isNotNull);
    expect(bridge.filled.single['qid'], 'q1');
    expect(bridge.filled.single['essay'], isTrue, reason: '简答要合并进一个文本框');
    expect(next!.answers[0].letters, <String>['A']);
    expect(next.answers[0].source, AnswerSourceKind.bank);
    expect(next.summary.pending, 0);
    expect(next.summary.succeeded, 2);
    expect(next.answers[1].confidence, 0.95, reason: '没点的题不该被重算');
    expect(result.answers[0].confidence, 0.3);
  });

  test('重答填不进去：答案留着但带错误，计入失败', () async {
    final _PaperBridge bridge = _PaperBridge(fail: true);
    final AnswerController controller =
        AnswerController(bridge: bridge, bank: _bankHit);
    final AnswerRunResult result = _result(
      questions: <QuestionSnapshot>[_q(1)],
      answers: <QuestionAnswer>[_a(1)],
    );

    final AnswerRunResult? next = await reanswerAtPosition(
        controller: controller, result: result, position: 0);

    expect(next, isNotNull);
    expect(next!.answers[0].isFailure, isTrue);
    expect(next.answers[0].letters, <String>['A'], reason: '算出来的答案要保留');
    expect(next.summary.failed, 1);
    expect(next.summary.pending, 0);
  });

  test('重答没算出来：失败答案照样换掉旧的，页面一题不填', () async {
    final _PaperBridge bridge = _PaperBridge();
    // 没有题库、没有 client → 直接记「题库未命中，且没有配置 AI 兜底」。
    final AnswerController controller = AnswerController(bridge: bridge);
    final AnswerRunResult result = _result(
      questions: <QuestionSnapshot>[_q(1)],
      answers: <QuestionAnswer>[_a(1)],
    );

    final AnswerRunResult? next = await reanswerAtPosition(
        controller: controller, result: result, position: 0);

    expect(next, isNotNull);
    expect(next!.answers[0].isFailure, isTrue);
    expect(next.summary.failed, 1);
    expect(next.summary.pending, 0);
    expect(bridge.filled, isEmpty, reason: '没算出答案就不该动页面');
  });

  test('单题页重答：先直达那一题再填，essay 标记带进 payload', () async {
    final FakePrefetchBridge bridge = FakePrefetchBridge(pages: <String>[
      pageJson(1, 3, qid: 'q1'),
      pageJson(2, 3, qid: 'q2'),
      pageJson(3, 3, qid: 'q3'),
    ]);
    final AnswerController controller =
        AnswerController(bridge: bridge, bank: _bankHit);
    final AnswerRunResult result = _result(
      questions: <QuestionSnapshot>[_q(1), _q(3)],
      answers: <QuestionAnswer>[_a(1, confidence: 0.95), _a(3)],
      singleMode: true,
      essayQids: const <String>{'q3'},
    );

    final AnswerRunResult? next = await reanswerAtPosition(
        controller: controller, result: result, position: 1);

    expect(next, isNotNull);
    expect(bridge.loads, <int>[2], reason: '第 3 题 = 下标 2，直达一次');
    expect(bridge.fills.single['qid'], 'q3');
    expect(bridge.fills.single['essay'], isTrue);
    expect(next!.answers[1].confidence, 0.9);
    expect(next.summary.pending, 0);
    expect(next.summary.succeeded, 2);
  });

  test('单题页翻不过去：返回 null，原结果不动、一题不填', () async {
    // 题号读不到（current=0）→ 逐页翻第一步就失败。
    final FakeSingleBridge bridge = FakeSingleBridge(
      pages: <String>[pageJson(0, 3, qid: 'q1')],
    );
    int bankCalls = 0;
    final AnswerController controller = AnswerController(
      bridge: bridge,
      bank: (QuestionSnapshot q) {
        bankCalls++;
        return _bankHit(q);
      },
    );
    final AnswerRunResult result = _result(
      questions: <QuestionSnapshot>[_q(3)],
      answers: <QuestionAnswer>[_a(3)],
      singleMode: true,
    );

    final AnswerRunResult? next = await reanswerAtPosition(
        controller: controller, result: result, position: 0);

    expect(next, isNull);
    expect(bridge.fills, isEmpty);
    expect(bankCalls, 0, reason: '翻不过去就不该白花一次模型请求');
  });
}

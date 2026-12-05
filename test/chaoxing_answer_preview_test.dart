/// 整卷预览：装配、计数、取消路径、面板本身。
///
/// 这一层要钉的是「用户在页面被改动之前看到了什么」：
/// 题号顺序、低置信度与没答案的分类、取消时一题都不填。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch_run.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_preview.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_solver.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

import 'chaoxing_prefetch_harness.dart';

QuestionSnapshot _q(int index, {AnswerQuestionType type = AnswerQuestionType.single}) =>
    QuestionSnapshot(
      index: index,
      qid: 'q$index',
      type: type,
      stem: '第 $index 题',
      options: const <AnswerOption>[],
    );

Answered _a(int index, {double confidence = 0.9, String? error}) => Answered(
      answer: error != null
          ? QuestionAnswer.failure(index, 'q$index', error)
          : QuestionAnswer(
              index: index,
              qid: 'q$index',
              letters: const <String>['A'],
              blanks: const <String>[],
              confidence: confidence,
            ),
      inputTokens: 10,
      outputTokens: 5,
    );

void main() {
  group('PaperPreview.of 装配', () {
    test('题号按页面顺序、答案按出现顺序一一对应', () {
      final PaperPreview p = PaperPreview.of(
        <SinglePageData>[
          SinglePageData(current: 1, total: 3, questions: <QuestionSnapshot>[_q(1)]),
          SinglePageData(current: 2, total: 3, questions: <QuestionSnapshot>[_q(2)]),
        ],
        <Answered>[_a(1), _a(2)],
        total: 3,
      );
      expect(p.rows.map((PaperPreviewRow r) => r.number).toList(), <int>[1, 2]);
      expect(p.total, 3);
      expect(p.covered, 2);
      expect(p.missingCount, 0);
      expect(p.lowCount, 0);
    });

    test('低置信度算待确认，失败算没答案', () {
      final PaperPreview p = PaperPreview.of(
        <SinglePageData>[
          SinglePageData(current: 1, total: 3, questions: <QuestionSnapshot>[_q(1)]),
          SinglePageData(current: 2, total: 3, questions: <QuestionSnapshot>[_q(2)]),
          SinglePageData(current: 3, total: 3, questions: <QuestionSnapshot>[_q(3)]),
        ],
        <Answered>[_a(1), _a(2, confidence: 0.4), _a(3, error: '模型超时')],
        total: 3,
      );
      expect(p.lowCount, 1);
      expect(p.missingCount, 1);
      expect(p.rows[1].isLow, isTrue);
      expect(p.rows[2].isMissing, isTrue);
      expect(p.rows[2].answerText, '模型超时');
    });

    test('答案少于题（中途停止）：多出来的题算没答案，不越界', () {
      final PaperPreview p = PaperPreview.of(
        <SinglePageData>[
          SinglePageData(current: 1, total: 3, questions: <QuestionSnapshot>[_q(1)]),
          SinglePageData(current: 2, total: 3, questions: <QuestionSnapshot>[_q(2)]),
        ],
        <Answered>[_a(1)],
        total: 3,
      );
      expect(p.rows.length, 2);
      expect(p.rows[1].isMissing, isTrue);
      expect(p.rows[1].answerText, '没有答案');
    });

    test('current 为 0 时退化成列表位置 +1，不出现「第 0 题」', () {
      final PaperPreview p = PaperPreview.of(
        <SinglePageData>[
          SinglePageData(current: 0, total: 2, questions: <QuestionSnapshot>[_q(1)]),
          SinglePageData(current: 0, total: 2, questions: <QuestionSnapshot>[_q(2)]),
        ],
        <Answered>[_a(1), _a(2)],
        total: 2,
      );
      expect(p.rows.map((PaperPreviewRow r) => r.number).toList(), <int>[1, 2]);
    });

    test('判断题显示「对」「错」，不把页面的 true/false 摆给用户', () {
      // 2026-12-05 真机：预览里第 3 题写成「判断题 · true」。页面 data 是
      // true/false，提交要用原值，显示层归一（见 answer_display.dart）。
      final PaperPreview p = PaperPreview.fromAnswers(
        <QuestionSnapshot>[_q(1, type: AnswerQuestionType.judge)],
        const <QuestionAnswer?>[
          QuestionAnswer(
            index: 1,
            qid: 'q1',
            letters: <String>['true'],
            blanks: <String>[],
            confidence: 0.95,
          ),
        ],
      );
      expect(p.rows.single.answerText, '对（95% · AI）');
    });

    test('答案文本带置信度与来源，填空多空用斜杠分隔', () {
      final PaperPreview p = PaperPreview.of(
        <SinglePageData>[
          SinglePageData(
            current: 1,
            total: 2,
            questions: <QuestionSnapshot>[
              _q(1, type: AnswerQuestionType.blank),
            ],
          ),
        ],
        <Answered>[
          const Answered(
            answer: QuestionAnswer(
              index: 1,
              qid: 'q1',
              letters: <String>[],
              blanks: <String>['北京', '上海'],
              confidence: 0.5,
              source: AnswerSourceKind.bank,
            ),
            inputTokens: 0,
            outputTokens: 0,
          ),
        ],
        total: 2,
      );
      // 判据与汇总条、逐题明细同源（answer_review.dart）：置信度 0.5 低于
      // 0.7 就是「待确认」，预览里也要当场说出来，不能等到填完才发现。
      expect(p.rows.single.answerText, '北京 / 上海（50% · 题库 · 低置信度）');
    });
  });

  group('取消路径', () {
    test('预览返回 false：一题都不填，结果标 canceled', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(
        pages: <String>[pageJson(1, 2), pageJson(2, 2)],
        navJson: kNavJson.replaceAll('"total":3', '"total":2'),
      );
      PaperPreview? seen;
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: () => DateTime(2026, 12, 1),
        beforeFill: (PaperPreview p) async {
          seen = p;
          return false;
        },
      );
      expect(r, isNotNull);
      expect(r!.canceled, isTrue);
      expect(r.summary.succeeded, 0);
      expect(r.summary.failed, 2);
      expect(bridge.fills, isEmpty, reason: '取消后页面一题都不能动');
      expect(seen, isNotNull);
      expect(seen!.rows.length, 2);
      // 读完了、问完了才摆预览：取消时答案已经算出来，只是没填。
      expect(bridge.loads, <int>[0, 1]);
    });

    test('预览返回 true：照常填完，canceled 为 false', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(pages: <String>[
        pageJson(1, 2),
        pageJson(2, 2),
      ]);
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: () => DateTime(2026, 12, 1),
        beforeFill: (PaperPreview p) async => true,
      );
      expect(r, isNotNull);
      expect(r!.canceled, isFalse);
      expect(r.summary.succeeded, 2);
      expect(bridge.fills.length, 2);
    });

    test('预览期间停止：记 stopped 不记 canceled，页面一题都不动', () async {
      // 预览面板被遮罩盖住时，顶栏「停止」只能靠信号：面板收起后必须走
      // 「已停止」而非「已取消」，否则按的是停止、汇总条却写取消。
      final FakePrefetchBridge bridge = FakePrefetchBridge(pages: <String>[
        pageJson(1, 2),
        pageJson(2, 2),
      ]);
      final RunStopSignal stop = RunStopSignal();
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: stop,
        clock: () => DateTime(2026, 12, 1),
        beforeFill: (PaperPreview p) async {
          stop.stop();
          return false;
        },
      );
      expect(r, isNotNull);
      expect(r!.stopped, isTrue);
      expect(r.canceled, isFalse);
      expect(r.fillErrors.join(), contains('已停止'));
      expect(bridge.fills, isEmpty, reason: '停止后页面一题都不能动');
    });

    test('没传 beforeFill：直接填，行为与从前一致', () async {
      final FakePrefetchBridge bridge = FakePrefetchBridge(pages: <String>[
        pageJson(1, 1),
      ]);
      final AnswerRunResult? r = await runPrefetchSession(
        bridge: bridge,
        solver: bankSolver(),
        stop: RunStopSignal(),
        clock: () => DateTime(2026, 12, 1),
      );
      expect(r!.canceled, isFalse);
      expect(bridge.fills.length, 1);
    });
  });
}

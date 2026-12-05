/// 求解阶段的进度（2026-12-02 HONOR 真机）：整卷预取问 50 题花了 4 分 19 秒，
/// 这 4 分钟里顶栏一直是「求解 0/49」，人看着就是卡死。
///
/// 这里钉三件事：
/// 1. `pagesSolvedThrough` 只报整页都拿到答案的页，宁可少一页也不虚报；
/// 2. 一批问完就报一次进度，中途会动，不是只在结束时跳一下；
/// 3. 报的是「页」，与顶栏那个 /49 同一把尺子。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_prefetch_run.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_stop.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';

import 'chaoxing_prefetch_harness.dart';

SinglePageData _page(int n, int questions, {int total = 3}) => SinglePageData(
      current: n,
      total: total,
      questions: <QuestionSnapshot>[
        for (int i = 0; i < questions; i++)
          QuestionSnapshot(
            index: n,
            qid: 'q$n-$i',
            type: AnswerQuestionType.single,
            stem: '第 $n 题',
            options: const <AnswerOption>[],
          ),
      ],
    );

void main() {
  group('pagesSolvedThrough', () {
    test('每题一页：解了几题就是几页', () {
      final List<SinglePageData> paper = <SinglePageData>[
        _page(1, 1),
        _page(2, 1),
        _page(3, 1),
      ];
      expect(pagesSolvedThrough(paper, 0), 0);
      expect(pagesSolvedThrough(paper, 2), 2);
      expect(pagesSolvedThrough(paper, 3), 3);
    });

    test('一页多题：只算整页都拿到答案的', () {
      final List<SinglePageData> paper = <SinglePageData>[
        _page(1, 2),
        _page(2, 3),
      ];
      expect(pagesSolvedThrough(paper, 1), 0, reason: '第一页还差一题，不能算过');
      expect(pagesSolvedThrough(paper, 2), 1);
      expect(pagesSolvedThrough(paper, 4), 1);
      expect(pagesSolvedThrough(paper, 5), 2);
    });

    test('没识别到题的页不用等答案，直接算过', () {
      final List<SinglePageData> paper = <SinglePageData>[
        _page(1, 0),
        _page(2, 1),
      ];
      expect(pagesSolvedThrough(paper, 0), 1);
      expect(pagesSolvedThrough(paper, 1), 2);
    });
  });

  test('求解逐批报进度：中途会动，不是只在结束时跳一下', () async {
    const int total = 12;
    final List<String> progress = <String>[];
    final FakePrefetchBridge bridge = FakePrefetchBridge(
      pages: <String>[for (int i = 1; i <= total; i++) pageJson(i, total)],
      navJson: kNavJson.replaceAll('"total":3', '"total":$total'),
    );

    await runPrefetchSession(
      bridge: bridge,
      solver: bankSolver(),
      stop: RunStopSignal(),
      clock: DateTime.now,
      onProgress: (int done, int t) => progress.add('$done/$t'),
    );

    expect(progress.first, '0/$total', reason: '开跑先报一次，不能停在识别阶段的 0/0');
    expect(progress, contains('10/$total'),
        reason: '第一批 10 题问完就该动一次——真机上这 4 分钟里本该动的是这里');
    expect(progress.last, '$total/$total');
  });
}

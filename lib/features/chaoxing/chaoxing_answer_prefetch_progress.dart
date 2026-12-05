/// 求解阶段的进度尺子。
///
/// 从 `chaoxing_answer_prefetch_run.dart` 拆出来（那边加上停止/取消两条
/// 早退分支后到了 320 行，破了单文件 300 行上限）。
library;

import 'chaoxing_answer_types.dart';

/// 已拿到答案的题数能「整页盖住」多少页。
///
/// 求解阶段按页报进度用（顶栏写「求解 n/49」）：答案按题序回填，
/// 所以前 [solvedQuestions] 道题覆盖的页数 = 从第一页起、题数累加仍在
/// 这个数以内的页。只算**整页**都齐的，宁可少报一页也不虚报。
/// 没有任何题的页（识别失败）算已过——它本来就不用等答案。
int pagesSolvedThrough(List<SinglePageData> paper, int solvedQuestions) {
  int pages = 0;
  int acc = 0;
  for (final SinglePageData p in paper) {
    acc += p.questions.length;
    if (acc > solvedQuestions) break;
    pages++;
  }
  return pages;
}

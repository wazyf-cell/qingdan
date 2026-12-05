/// 一轮答完后的那句提示语。
///
/// 从答题页里拆出来，是因为这段判断有六个分支、每条都要能被单测直接钉住；
/// 放在 State 里只能靠 widget 测试绕着验证，改一个分支得搭一整页。
library;

import 'chaoxing_answer_types.dart';

/// 一轮跑完要显示在提示行的文字。
///
/// 优先级：取消 > 没识别到题 > 停止 > 全成功 > 有未完成。
/// 「取消」必须排最前：取消时 `failed == total`，按失败讲会把用户吓一跳，
/// 而实际上页面一题都没动。
String answerNoteOf(AnswerRunResult result) {
  if (result.canceled) {
    return '已取消填写：页面一题都没动，可重新点「开始答题」';
  }
  if (result.questions.isEmpty) {
    return result.singleMode
        ? '没识别到题目：确认当前停在单题答题页，再点「开始答题」'
        : '没识别到题目：确认当前停在整卷预览页，再点「开始答题」';
  }
  if (result.stopped) {
    final int filled = result.summary.succeeded + result.summary.pending;
    return '已停止：已填 $filled/${result.summary.total} 题，其余未作答，请逐题核对';
  }
  // 有题没填上（模型回话解析不出答案、题库也没命中、页面回填失败）时，
  // 光说「已填完」会让人以为整卷齐了：真机 2026-12-05 假模型回垃圾时
  // 汇总条写着「失败 2」，提示行却是「已填完」。
  final int failed = result.summary.failed;
  if (failed > 0) {
    if (failed >= result.summary.total) {
      return '一题都没填上：$failed 题失败，见逐题列表';
    }
    final int filled = result.summary.succeeded + result.summary.pending;
    return '已填 $filled/${result.summary.total} 题，$failed 题没填上，见逐题列表';
  }
  if (result.fillErrors.isEmpty) {
    return '已填完，请逐题核对后自己提交';
  }
  return '有 ${result.fillErrors.length} 条未完成，见逐题列表';
}

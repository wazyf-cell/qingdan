/// 答题页「跑完之后」那一组动作：定位某题、导出结果。
///
/// 从 `chaoxing_answer_page.dart` 拆出来只为守住 300 行——页面要腾出位置放
/// 自动开始、暂停、重试整卷。这里只做「读结果 → 动页面」，不碰运行状态机。
library;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'package:qingdan/domain/answer_models.dart';

import 'chaoxing_answer_export.dart';
import 'chaoxing_answer_page_log.dart';
import 'chaoxing_answer_page_scripts.dart';
import 'chaoxing_answer_types.dart';

/// 汇总条里点某一题：整卷页就地高亮，单题页交给 [walk] 翻过去。
///
/// [walk] 由页面提供（它握着留档状态与 note 写入），这里不重复实现翻页。
Future<void> revealQuestion({
  required InAppWebViewController? web,
  required AnswerRunResult? result,
  required Future<void> Function(int number) walk,
  required int number,
}) async {
  if (web == null) return;
  if (result?.singleMode == true) {
    await walk(number);
    return;
  }
  final int n = result?.questions.length ?? 0;
  if (number < 1 || number > n) return;
  final QuestionSnapshot q = result!.questions[number - 1];
  await web.callAsyncJavaScript(
    functionBody: kRevealQuestionJs,
    arguments: <String, dynamic>{'argsQid': q.qid, 'argsScope': q.scope},
  );
}

/// 导出这一轮的结果，返回要弹给用户的一句话。
Future<String> exportAnswerNote({
  required InAppWebViewController? web,
  required AnswerRunResult? result,
  required AnswerPageLog pages,
}) async {
  final AnswerRunResult? r = result;
  if (r == null) return '还没有可导出的结果';
  return exportAnswerToast(web, r, pages: pages);
}

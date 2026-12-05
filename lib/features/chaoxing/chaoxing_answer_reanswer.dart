/// 「待确认 N」/「逐题」列表里的单题重答：翻到那题 → 再问一次 → 填回页面 → 换掉结果。
///
/// 为什么单独一条链路：整轮重跑会把已经确认好的答案一起重算（题库也可能
/// 换结果），用户只想改那一两道低置信度的题。所以这里只动一条：
///
///  - **单题页**：页面一页一题，得先回到那一题（`loadUrl(index)` 直达，
///    读不到导航参数再逐页翻），再填——填写仍然走页面自己的输入通道，
///    保存挂在「下一题」的回调里，这里不点「下一题」，所以只落当前题。
///  - **整卷页**：题都渲染在同一页 DOM 里，直接按 qid/scope 填，不用翻页。
///
/// 返回 null = 没重答（拿不到题、翻不过去），调用方保留原结果。
library;

import 'package:qingdan/domain/answer_models.dart';

import 'chaoxing_answer_controller.dart';
import 'chaoxing_answer_prefetch_bridge.dart';
import 'chaoxing_answer_single_io.dart';
import 'chaoxing_answer_solver.dart';
import 'chaoxing_answer_walk.dart';

/// 重答第 [position] 条答案，返回替换过的新结果；失败返回 null。
///
/// [onNote] 只在翻页时给一句进度（单题页要换页，整卷页不会调）。
Future<AnswerRunResult?> reanswerAtPosition({
  required AnswerController controller,
  required AnswerRunResult result,
  required int position,
  void Function(String note)? onNote,
}) async {
  final QuestionSnapshot? q = result.snapshotAt(position);
  if (q == null) return null;
  final AnswerPageBridge bridge = controller.bridge;
  final SingleQuestionBridge? single =
      result.singleMode && bridge is SingleQuestionBridge
          ? bridge as SingleQuestionBridge
          : null;
  if (single != null) {
    onNote?.call('正在翻到第 ${q.index} 题…');
    if (!await goToQuestion(single, q.index)) return null;
  }
  final Answered fresh = await controller.solveOne(q);
  final QuestionAnswer a = fresh.answer;
  // 算出来是失败也要换掉：旧答案可能还是错的，留着反而误导。
  if (a.isFailure) {
    return result.replaceAnswerAt(position, a,
        inputTokens: fresh.inputTokens, outputTokens: fresh.outputTokens);
  }
  // 整卷页里简答题也是 UEditor：`fillOne` 的脚本按题型走，简答分支会合并成
  // 一个编辑器；这里把 essay 标记一起带过去，免得重答把简答写散。
  final bool essay = result.isEssayAt(position);
  final String? error = single != null
      ? await fillSingle(single, q, a, essay: essay)
      : await _fillPaper(bridge, q, a, essay: essay);
  return result.replaceAnswerAt(
    position,
    error == null ? a : a.withError(error),
    inputTokens: fresh.inputTokens,
    outputTokens: fresh.outputTokens,
  );
}

/// 把单题页翻到第 [number] 题（1 基）。能直达就直达，读不到导航参数才逐页翻。
Future<bool> goToQuestion(SingleQuestionBridge bridge, int number) async {
  if (number <= 0) return false;
  if (bridge is PrefetchBridge) {
    if (await bridge.loadIndex(number - 1) != null) {
      return true;
    }
  }
  final WalkResult r = await walkToNumber(bridge: bridge, target: number);
  return r.ok;
}

/// 整卷页的填写通道：payload 与 `runPaperSession` 里的一致。
Future<String?> _fillPaper(AnswerPageBridge bridge, QuestionSnapshot q,
    QuestionAnswer a, {required bool essay}) async {
  try {
    final Map<String, Object?>? res = AnswerSolver.decode(
      await bridge.fillOne(<String, Object?>{
        'qid': q.qid,
        'scope': q.scope,
        'type': AnswerSolver.jsType(q.type),
        'letters': a.letters,
        'blanks': a.blanks,
        'essay': essay,
      }),
    );
    if (res == null || res['ok'] != true) {
      return '填写失败：${res?['detail'] ?? '页面无响应'}';
    }
    return null;
  } on Exception catch (e) {
    return '填写异常：$e';
  }
}

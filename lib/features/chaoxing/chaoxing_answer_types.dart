/// 答题会话的类型契约：页面桥、一次运行的结果、清空结果（M7.1）。
///
/// 从 controller 拆出，一是守住 300 行，二是让 UI 只依赖这份契约、
/// 不依赖编排实现。
library;

import 'package:qingdan/domain/answer_models.dart';

/// 页面桥：由答题页的 WebView 实现（测试注入假桥，不碰插件）。
abstract class AnswerPageBridge {
  /// 执行提取脚本，返回 JSON 字符串。
  Future<String?> extract();

  /// 填一题；[payload] 含 qid/scope/type/letters/blanks。返回 JSON 字符串。
  Future<String?> fillOne(Map<String, Object?> payload);

  /// 清空一题已填内容（走页面自己的 toggle / UEditor，不做 DOM 硬删）。
  Future<String?> clearOne(String qid);

  /// 滚动到某题并高亮；[scope] 非空时定位到复合题的某个小题。
  Future<void> reveal(String qid, {String scope = ''});
}

/// 题库查询钩子：返回 null = 没搜到（交给 AI 兜底）；抛异常 = 题库不可用，
/// 同样按没搜到处理。返回非 null 的答案必须是带 [AnswerSourceKind.bank] 的。
typedef BankLookup = Future<QuestionAnswer?> Function(QuestionSnapshot q);

/// 清空结果：触发过清空的题数 + 失败说明。
class AnswerClearResult {
  const AnswerClearResult({required this.cleared, required this.errors});

  final int cleared;
  final List<String> errors;

  bool get hasErrors => errors.isNotEmpty;
}

/// 一次答题的完整结果。
class AnswerRunResult {
  const AnswerRunResult({
    required this.questions,
    required this.answers,
    required this.summary,
    required this.fillErrors,
  });

  final List<QuestionSnapshot> questions;
  final List<QuestionAnswer> answers;
  final AnswerSessionSummary summary;

  /// 填写阶段的错误（识别成功但落库失败），按题序说明。
  final List<String> fillErrors;
}

/// 答题会话的类型契约：页面桥、一次运行的结果、清空结果（M7.1）。
///
/// 从 controller 拆出，一是守住 300 行，二是让 UI 只依赖这份契约、
/// 不依赖编排实现。
library;

import 'package:qingdan/domain/answer_models.dart';

import 'answer_review.dart';

/// 单题翻页模式的页面桥（学习通手机版 `work/phone/doHomeWork`）。
///
/// 与 [AnswerPageBridge] 分开定义：整卷模式的假桥不必实现它，控制器用
/// `bridge is SingleQuestionBridge` 判断当前桥是否支持单题链路。
abstract class SingleQuestionBridge {
  /// 当前页面 URL；控制器据此判定是否走单题模式。
  Future<String?> currentUrl();

  /// 提取当前页题目，返回 JSON：
  /// `{current, total, url, questions:[{index,qid,scope,type,className,stem,options,images}]}`。
  Future<String?> extractSingle();

  /// 填当前页的一题（复合题按 scope 收窄）；返回 JSON `{ok, detail, clicked, filled}`。
  Future<String?> fillSingle(Map<String, Object?> payload);

  /// 点「下一题」并等待切换，返回 JSON `{changed, detail, before, after}`。
  Future<String?> nextSingle();

  /// 点「上一题」（诊断遍历用），返回同上。
  Future<String?> prevSingle();

  /// 打开答题卡 → 按未答列表跳题 → 关闭，返回 JSON `{changed, picked, ...}`。
  Future<String?> jumpByAnswerCard({
    required int current,
    required int total,
    required List<int> answered,
  });
}

/// 单题页解析结果（纯数据）。
class SinglePageData {
  const SinglePageData({
    required this.current,
    required this.total,
    required this.questions,
    this.essayKeys = const <String>{},
  });

  /// 当前题号（「1/49」里的 1）；解析不到时为 0。
  final int current;

  /// 总题数（「1/49」里的 49）；解析不到时为 0。
  final int total;

  /// 当前页的题目；复合题会拆成多条同页快照。
  final List<QuestionSnapshot> questions;

  /// 原始题型是「简答 / 主观」的题键（`qid|scope`），填写时合并进一个文本框。
  final Set<String> essayKeys;

  bool isEssay(QuestionSnapshot q) => essayKeys.contains('${q.qid}|${q.scope}');
}

/// 页面导航状态（「下一题」/答题卡返回的 before/after）。
class SingleNavState {
  const SingleNavState({
    this.current = 0,
    this.total = 0,
    this.qid = '',
    this.stem = '',
  });

  final int current;
  final int total;
  final String qid;
  final String stem;

  bool get isEmpty => current == 0 && qid.isEmpty && stem.isEmpty;
}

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
    this.stopped = false,
    this.singleMode = false,
    this.canceled = false,
    this.essayQids = const <String>{},
  });

  final List<QuestionSnapshot> questions;
  final List<QuestionAnswer> answers;
  final AnswerSessionSummary summary;

  /// 填写阶段的错误（识别成功但落库失败），按题序说明。
  final List<String> fillErrors;

  /// 用户中途点了「停止」：没排到的题记「已停止，未作答」，
  /// 算出了答案但没填的记「已停止，未填写」。
  final bool stopped;

  /// 本轮走的是单题翻页模式（学习通手机版 `work/phone/doHomeWork`）。
  final bool singleMode;

  /// 用户在整卷预览里点了取消：答案已经算出来了，但页面一题都没填。
  /// 界面据此提示「已取消填写：页面未改动」，不要把失败计数当真。
  final bool canceled;

  /// 原始题型是「简答 / 主观」的 qid 集合。
  ///
  /// 单题重答要拿它判断「这题该合并进一个文本框」，而那时页面已经翻走了、
  /// 拿不到 `SinglePageData`，所以结果里得自带一份。简答题不会是复合题，
  /// 按 qid 记就够，不必带 scope。
  final Set<String> essayQids;

  /// 第 [position] 条答案是不是简答/主观题。
  bool isEssayAt(int position) =>
      position >= 0 &&
      position < answers.length &&
      essayQids.contains(answers[position].qid);

  /// 本轮是否真的把答案落进了页面。
  ///
  /// 只认「成功 + 待确认」——这两类代表页面确实被改过。取消（一题未填）
  /// 与全失败都不算，否则三段进度会画成「全部已过」，与同屏汇总条自相矛盾。
  bool get filledSomething =>
      !canceled && summary.succeeded + summary.pending > 0;

  /// 第 [position] 条答案对应的题目快照（单题重答要拿它再问一次）。
  /// 三条链路的 `questions` 与 `answers` 在前段都是同序对齐的：整卷页严格
  /// 一一对应；预取链路两者都是展平后的 `all`；逐页翻链路 `seen` 与
  /// `answers` 同序（复合题按 `number|qid|scope` 去重，条数一致）。
  /// 末尾补的「未作答」失败记录没有快照，返回 null——那些题本来也不在
  /// 「待确认」列表里，不参与重答。
  QuestionSnapshot? snapshotAt(int position) =>
      position >= 0 && position < answers.length && position < questions.length
          ? questions[position]
          : null;

  /// 按**位置**替换一条答案（单题重答用）。
  ///
  /// 为什么按位置而不是按 index/qid 找：复合题同一题号下有多条（qid 相同、
  /// scope 不同），而 [QuestionAnswer] 不记 scope，按 index+qid 找必然撞车。
  /// 三类计数按「旧答案 → 新答案」迁移增减，**不重算整轮**——单题模式的
  /// `answers` 只装了本轮真跑过的题，重算会把没跑过的题一起算成失败。
  AnswerRunResult replaceAnswerAt(
    int position,
    QuestionAnswer fresh, {
    int inputTokens = 0,
    int outputTokens = 0,
  }) {
    final List<QuestionAnswer> next = List<QuestionAnswer>.of(answers);
    int succeeded = summary.succeeded;
    int pending = summary.pending;
    int failed = summary.failed;
    if (position >= 0 && position < next.length) {
      switch (_bucket(snapshotAt(position), next[position])) {
        case 0:
          succeeded--;
        case 1:
          pending--;
        default:
          failed--;
      }
      next[position] = fresh;
    } else {
      // 结果里还没有这条（理论上走不到）：补进去，总数跟着涨。
      next.add(fresh);
    }
    switch (_bucket(
          position >= 0 && position < questions.length
              ? questions[position]
              : null,
          fresh,
        )) {
      case 0:
        succeeded++;
      case 1:
        pending++;
      default:
        failed++;
    }
    return AnswerRunResult(
      questions: questions,
      answers: next,
      summary: AnswerSessionSummary(
        total: next.length > summary.total ? next.length : summary.total,
        succeeded: succeeded < 0 ? 0 : succeeded,
        pending: pending < 0 ? 0 : pending,
        failed: failed < 0 ? 0 : failed,
        inputTokens: summary.inputTokens + inputTokens,
        outputTokens: summary.outputTokens + outputTokens,
        startedAt: summary.startedAt,
        finishedAt: summary.finishedAt,
      ),
      fillErrors: fillErrors,
      stopped: stopped,
      singleMode: singleMode,
      canceled: canceled,
      essayQids: essayQids,
    );
  }

  /// 0 = 成功 / 1 = 待确认 / 2 = 失败，与三类计数一一对应。
  ///
  /// 待确认的判据统一在 `answer_review.dart`：低置信度，或主观题不是题库命中。
  /// 这里必须拿到题目快照，否则主观题会被算进「成功」。
  static int _bucket(QuestionSnapshot? q, QuestionAnswer a) =>
      a.isFailure ? 2 : (needsReview(q, a) ? 1 : 0);
}

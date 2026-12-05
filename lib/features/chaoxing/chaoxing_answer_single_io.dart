/// 单题模式的两次 WebView 往返：前进一题、把答案填进当前题。
///
/// 从 `chaoxing_answer_single.dart` 拆出来只为守住 300 行；编排（循环、汇总）
/// 留在那边，这里只做「调桥 + 判结果」。
library;

import 'package:flutter/foundation.dart';
import 'package:qingdan/domain/answer_models.dart';

import 'chaoxing_answer_parse.dart';
import 'chaoxing_answer_solver.dart';
import 'chaoxing_answer_stop.dart';
import 'chaoxing_answer_types.dart';

/// 点完「下一题」后，等新页面顶上来多久算超时。
///
/// 手机版作业页的一题 = 一次 ajax 存盘 + 一次整页跳转，真机实测 0.6–1.5 秒；
/// 给到 8 秒是为了容忍弱网，而不是常态。
const Duration kAdvanceTimeout = Duration(seconds: 8);

/// 轮询间隔：页面跳转期间 `evaluateJavascript` 可能拿到 null，靠多轮覆盖。
const Duration kAdvancePollGap = Duration(milliseconds: 180);

/// 前进一步失败时最多试几轮（一轮 = 下一题 + 答题卡）。
///
/// 2026-12-02 真机：第 13 题点「下一题」页面没动，答题卡也没换页，整轮就
/// 停在这里——第 14–49 题全被记成「未作答」。而「下一题」是页面自己
/// `submitForm(true, cb)` 存盘成功后才跳的，弱网/服务端慢一拍就会空转一次。
/// 单次卡住不该等于整卷中断，所以重试，重试完仍不动才认输。
const int kAdvanceTries = 3;

/// 两轮之间停多久：给页面那次存盘 ajax 一点时间落地。
const Duration kAdvanceRetryGap = Duration(milliseconds: 800);

/// 前进一步：先点「下一题」，没动再试答题卡；都没动就重试 [kAdvanceTries] 轮。
///
/// 手机版的「下一题」是 fire-and-forget：点下去页面先存盘再整页跳转，跳转
/// 会销毁 JS 上下文，`callAsyncJavaScript` 永远等不到返回值（实测因此每题
/// 空转 15 秒）。所以脚本点完立刻返回，这里负责轮询新的 `#questionId`。
Future<SinglePageData?> advanceSingle({
  required SingleQuestionBridge bridge,
  required RunStopSignal stop,
  required SinglePageData page,
  required List<int> answered,
  required int total,
}) async {
  for (int attempt = 1; attempt <= kAdvanceTries; attempt++) {
    if (stop.stopped) return null;
    final ({bool changed, int picked, String detail}) next =
        parseAdvanceResult(await bridge.nextSingle());
    debugPrint('[single] nextSingle attempt=$attempt '
        'changed=${next.changed} detail=${next.detail}');
    if (next.changed) {
      final SinglePageData? p =
          await waitForPageChange(bridge: bridge, stop: stop, from: page);
      if (p != null) return p;
    }
    if (stop.stopped) return null;
    final ({bool changed, int picked, String detail}) card =
        parseAdvanceResult(await bridge.jumpByAnswerCard(
      current: page.current,
      total: total,
      answered: answered,
    ));
    debugPrint('[single] answerCard attempt=$attempt changed=${card.changed} '
        'picked=${card.picked} detail=${card.detail}');
    if (card.changed) {
      final SinglePageData? p =
          await waitForPageChange(bridge: bridge, stop: stop, from: page);
      if (p != null) return p;
    }
    if (stop.stopped) return null;
    if (attempt < kAdvanceTries) {
      await Future<void>.delayed(kAdvanceRetryGap);
    }
  }
  return null;
}

/// 等页面换成另一题；超时返回 null（由上层记「无法前进」）。
Future<SinglePageData?> waitForPageChange({
  required SingleQuestionBridge bridge,
  required RunStopSignal stop,
  required SinglePageData from,
  Duration timeout = kAdvanceTimeout,
}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (stop.stopped) return null;
    await Future<void>.delayed(kAdvancePollGap);
    final SinglePageData? p = parseSinglePage(await bridge.extractSingle());
    // 题号倒退不算「前进」：页面误点「上一题」或服务端把请求弹回首页时，
    // 认了就会在两道题之间来回翻，且每题都被当成新题重答。
    final bool back =
        p != null && p.current > 0 && from.current > 0 && p.current < from.current;
    if (p != null && !back && singlePagesDiffer(from, p)) return p;
  }
  return null;
}

/// 一次填不上时最多试几轮。
///
/// 2026-12-02 真机（49 题整卷）：第 27–29、41–45、47–48 共 11 题报
/// 「填写失败：页面无响应」——`evaluateJavascript` 正好落在页面跳转/脚本注入的
/// 空档里，返回 null。成段出现、页面其实没坏，重试一次基本就上了。
/// 只有「页面无响应」才重试：报「点击后选中…」这类明确原因重试也不会变。
const int kFillTries = 3;

/// 两轮之间停多久：等页面把脚本挂上、把 DOM 铺完。
const Duration kFillRetryGap = Duration(milliseconds: 500);

/// 把一条答案填进当前题；返回 null 表示成功。
Future<String?> fillSingle(
  SingleQuestionBridge bridge,
  QuestionSnapshot q,
  QuestionAnswer a, {
  required bool essay,
}) async {
  final Map<String, Object?> payload = <String, Object?>{
    'qid': q.qid,
    'scope': q.scope,
    'type': AnswerSolver.jsType(q.type),
    'judge': q.type == AnswerQuestionType.judge,
    'letters': a.letters,
    'blanks': a.blanks,
    'essay': essay,
  };
  String? lastError;
  for (int attempt = 1; attempt <= kFillTries; attempt++) {
    if (attempt > 1) await Future<void>.delayed(kFillRetryGap);
    try {
      final Map<String, Object?>? res =
          AnswerSolver.decode(await bridge.fillSingle(payload));
      if (res != null) {
        // 有回话就到此为止：成功是成功，失败是页面自己的判断（选不中、
        // 没有可用答案…），再点一次结果一样。
        return res['ok'] == true
            ? null
            : '填写失败：${res['detail'] ?? '页面无响应'}';
      }
      lastError = '填写失败：页面无响应';
      // 页面已经换走了就别再填——这一填会落到下一题上。宁可直接报错。
      final SinglePageData? now = parseSinglePage(await bridge.extractSingle());
      if (now == null || !_stillOn(now, q)) break;
    } on Exception catch (e) {
      return '填写异常：$e';
    }
  }
  return lastError;
}

/// 当前页还是不是这一题（qid 对得上就算）。
///
/// qid 解析不到时只能放行：手机版有的题型没有 `#questionId`，卡死在这里
/// 反而会丢掉能填的题。
bool _stillOn(SinglePageData page, QuestionSnapshot q) {
  if (q.qid.isEmpty || page.questions.isEmpty) return true;
  return page.questions.any((QuestionSnapshot s) => s.qid == q.qid);
}

/// 诊断用：在单题页上**逐页翻**到指定题号，顺手让每页都被留档。
///
/// 起因：单题页一页一题，每种题型（单选 / 多选 / 判断 / 填空 / 简答 /
/// 阅读理解）的 DOM 完全不同，靠点界面一种一种抓太慢。页面留档本来就在
/// 每次加载完时拍一张（见 `chaoxing_answer_page_log.dart`），所以只要有人
/// 把卷子翻一遍，导出诊断包就能一次拿到全部形态。
///
/// 关于改 URL：2026-12-01 用 49 页夹具重做了实验，结论**推翻**了早先的
/// 「改 index 没用」——只要 `workAnswerId + enc` 一起带着，`index` 就是 0 基
/// 题号，直达成功 41/41。所以「跳到第 n 题」现在优先走
/// [ChaoxingPrefetchBridge.loadIndex]（见 `chaoxing_answer_prefetch_bridge.dart`），
/// 本文件这套逐页翻只作为读不到导航参数时的兜底。
///
/// 逐页翻仍然只能靠页面自己的 `getTheNextQuestion(this, ∓1)`：**换页前的答案
/// 落库**就挂在它调用的 `submitForm(true, cb)` 里，直接改 URL 跳页会丢掉这一页。
///
/// 本文件只负责「翻一页、等一页」，不碰 HTML、不答题、不提交。
library;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'chaoxing_answer_parse.dart';
import 'chaoxing_answer_prefetch_bridge.dart';
import 'chaoxing_answer_single_bridge.dart';
import 'chaoxing_answer_types.dart';

/// 界面侧入口：拿 WebView 直接翻到第 [target] 题，返回一句给人看的结果。
///
/// 放在这里而不是答题页里，是为了让答题页只留「拿结果、写 Note」两行——
/// 那个文件已经在 300 行上限上卡着了。
Future<String> walkToNumberInWeb(
  InAppWebViewController web,
  int target,
  void Function(String note) onNote, {
  int maxSteps = 60,
}) async {
  // 先试 index 直达：一次 `loadUrl` 换过去，比点几十次「下一题」快得多。
  // 这里是**只读**跳转（看题、留档），不涉及答案落库，所以可以走这条路；
  // 答题时的翻页仍必须用页面自己的按钮（保存挂在它的回调里）。
  final ChaoxingPrefetchBridge fast = ChaoxingPrefetchBridge(web);
  onNote('正在跳到第 $target 题…');
  if (await fast.loadIndex(target - 1) != null) {
    return '已到第 $target 题';
  }
  final WalkResult r = await walkToNumber(
    bridge: ChaoxingSingleBridge(web),
    target: target,
    maxSteps: maxSteps,
    onStep: (int at) => onNote('正在翻页：第 $at 题'),
  );
  if (r.ok) return '已到第 ${r.stoppedAt} 题';
  return '翻页停在：${r.reason}（第 ${r.stoppedAt} 题）';
}

/// 一次翻页的结果（纯数据，给界面写 Note 用）。
class WalkResult {
  const WalkResult({
    required this.steps,
    required this.stoppedAt,
    this.reason,
  });

  /// 真正换过去的页数（不含起始页）。
  final int steps;

  /// 停下来时停在第几题；0 表示没读到题号。
  final int stoppedAt;

  /// 停下来的原因；null 表示走到了目标题（或目标就在当前页）。
  final String? reason;

  bool get ok => reason == null;
}

/// 每页换题后等多久算「没换」：24 次 × 250ms = 6 秒。
///
/// 学习通这一页自带 175KB HTML 与一堆图片，真机上整页跳转要好几秒；
/// 4 秒会误判成「没生效」。
const int _kPollTries = 24;
const Duration _kPollGap = Duration(milliseconds: 250);

/// 一次没成功时先等一下再重试：多半是「刚加载完、DOM 还没就绪」或
/// 「点击已触发，返回值在跳转中被丢掉」这两种情况，都值得再试。
const Duration _kSettle = Duration(milliseconds: 700);
const int _kRetries = 3;

/// 从当前页翻到第 [target] 题（1 基），最多 [maxSteps] 步。
///
/// [onStep] 每成功换一页回调一次当前题号；[stop] 返回 true 时立刻收手
/// （界面上的「停止」走这条）。
Future<WalkResult> walkToNumber({
  required SingleQuestionBridge bridge,
  required int target,
  int maxSteps = 60,
  void Function(int current)? onStep,
  bool Function()? stop,
  Duration pollGap = _kPollGap,
  Duration retryDelay = _kSettle,
}) async {
  final SinglePageData? first =
      parseSinglePage(await bridge.extractSingle());
  int cur = first?.current ?? 0;
  if (cur == 0) {
    return const WalkResult(steps: 0, stoppedAt: 0, reason: '没读到当前题号');
  }
  if (target <= 0) target = 1;
  int steps = 0;
  int retries = 0;
  while (cur != target && steps < maxSteps) {
    if (stop?.call() ?? false) {
      return WalkResult(steps: steps, stoppedAt: cur, reason: '已停止');
    }
    final bool back = target < cur;
    // 点击本身可能是「成功了但返回值在跳转中丢掉」，所以先点、再轮询题号；
    // 只有题号没动才算这次没成。
    final String? raw =
        back ? await bridge.prevSingle() : await bridge.nextSingle();
    final bool refused = raw != null &&
        (raw.contains('"fired":false') || raw.contains('"changed":false'));
    final int? moved =
        refused ? null : await _waitForChange(bridge, cur, pollGap);
    if (moved == null) {
      if (++retries < _kRetries) {
        await Future<void>.delayed(retryDelay);
        continue;
      }
      return WalkResult(
        steps: steps,
        stoppedAt: cur,
        reason: refused
            ? (back ? '没找到「上一题」' : '没找到「下一题」')
            : '翻页没有生效',
      );
    }
    retries = 0;
    cur = moved;
    steps++;
    onStep?.call(cur);
  }
  return WalkResult(
    steps: steps,
    stoppedAt: cur,
    reason: cur == target ? null : '步数用尽（停在第 $cur 题）',
  );
}

/// 轮询到题号真的变了为止；超时返回 null。
Future<int?> _waitForChange(
    SingleQuestionBridge bridge, int from, Duration gap) async {
  for (int i = 0; i < _kPollTries; i++) {
    await Future<void>.delayed(gap);
    final SinglePageData? page = parseSinglePage(await bridge.extractSingle());
    final int now = page?.current ?? 0;
    if (now != 0 && now != from) return now;
  }
  return null;
}

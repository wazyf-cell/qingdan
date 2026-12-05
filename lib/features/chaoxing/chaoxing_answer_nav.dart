/// 单题翻页的导航结果解析：点完「下一题 / 答题卡」之后，判断页面到底有没有换题。
///
/// 与 [parseSinglePage] 分开是两种活：这一步只比对「前后是不是同一页」，
/// 不碰题目内容；拆出来也让 `chaoxing_answer_parse.dart` 回到 300 行以内。
library;

import 'chaoxing_answer_parse.dart';
import 'chaoxing_answer_types.dart';

/// 解析「下一题 / 答题卡」返回的导航结果。
///
/// 优先读脚本给的 `changed`；缺失时用 before/after 的题号、qid、题干对比。
({bool changed, int picked, String detail}) parseAdvanceResult(String? raw) {
  final Map<String, Object?>? m = mapOfJson(raw);
  if (m == null) return (changed: false, picked: 0, detail: '页面无响应');
  final SingleNavState before = parseNavState(m['before']);
  final SingleNavState after = parseNavState(m['after']);
  bool changed = m['changed'] == true;
  if (!m.containsKey('changed')) changed = _stateChanged(before, after);
  return (
    changed: changed,
    picked: (m['picked'] as num?)?.toInt() ?? after.current,
    detail: (m['detail'] ?? '').toString(),
  );
}

/// 解析导航状态对象。
SingleNavState parseNavState(Object? raw) {
  if (raw is! Map) return const SingleNavState();
  final Map<String, Object?> m = raw.cast<String, Object?>();
  return SingleNavState(
    current: (m['current'] as num?)?.toInt() ?? 0,
    total: (m['total'] as num?)?.toInt() ?? 0,
    qid: (m['qid'] ?? '').toString(),
    stem: (m['stem'] ?? '').toString(),
  );
}

bool _stateChanged(SingleNavState before, SingleNavState after) {
  if (after.isEmpty) return false;
  if (before.isEmpty) return true;
  return before.current != after.current ||
      before.qid != after.qid ||
      (after.stem.isNotEmpty && before.stem.isNotEmpty && before.stem != after.stem);
}

/// 当前题号：优先页面进度，其次题干开头的数字，最后退回调用方的序号。
int singlePageNumber(SinglePageData page, int fallback) {
  if (page.current > 0) return page.current;
  final int? fromStem = page.questions.isEmpty
      ? null
      : questionNumberFromStem(page.questions.first.stem);
  return fromStem ?? fallback;
}

String _fingerprint(SinglePageData p) => p.questions.isEmpty
    ? ''
    : '${p.questions.first.qid}|${p.questions.first.scope}|'
        '${p.questions.first.stem}';

/// 两页是否不同：题号、qid/scope、题干任一变化都算前进。
bool singlePagesDiffer(SinglePageData a, SinglePageData b) {
  if (a.current != b.current) return true;
  return _fingerprint(a) != _fingerprint(b);
}

/// 把缺失题号压成「第 6–49 题」这样的区间说明。
String missingRangeLabel(List<int> nums) {
  if (nums.isEmpty) return '';
  final List<String> parts = <String>[];
  int start = nums.first;
  int prev = start;
  for (int i = 1; i <= nums.length; i++) {
    final int? n = i < nums.length ? nums[i] : null;
    if (n == prev + 1) {
      prev = n!;
      continue;
    }
    parts.add(start == prev ? '第 $start 题' : '第 $start–$prev 题');
    if (n != null) {
      start = n;
      prev = n;
    }
  }
  return parts.join('、');
}


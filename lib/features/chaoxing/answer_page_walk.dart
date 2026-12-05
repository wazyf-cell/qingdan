part of 'chaoxing_answer_page.dart';

/// 答题页上「翻页留档 / 跳到某题 / 导出」这一组：只读当前结果，不装配会话。
///
/// 与 [_AnswerPageActions] 拆开只为守住 300 行；两边共享同一个 State，
/// 所以这里用 `on _AnswerPageActions` 继承 web / pageLog / _note 等成员。
mixin _AnswerPageWalk on _AnswerPageActions {
  /// 单题页翻到第 [number] 题；翻完把结果写进 Note。
  Future<void> _walkTo(int number) async {
    final InAppWebViewController? w = web;
    if (w == null || _running || _walking) return;
    setState(() => _walking = true);
    final String note = await walkToNumberInWeb(
        w, number, (String n) { if (mounted) setState(() => _note = n); });
    if (!mounted) return;
    setState(() {
      _walking = false;
      _note = '$note（已留档 ${pageLog.items.length} 页）';
    });
  }

  Future<void> reveal(int number) => revealQuestion(
        web: web,
        result: _result,
        walk: _walkTo,
        number: number,
      );

  Future<void> export() async {
    final String note =
        await exportAnswerNote(web: web, result: _result, pages: pageLog);
    _toast(note);
  }
}

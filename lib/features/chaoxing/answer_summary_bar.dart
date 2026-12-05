/// 答题汇总横条（M7.1）：成功 / 待确认 / 失败 + token + 用时，点开逐题列表。
///
/// 只展示结果，不改页面；「逐题定位」通过回调让答题页滚动到对应题目并高亮。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_detail_sheet.dart';
import 'chaoxing_answer_controller.dart';

class AnswerSummaryBar extends StatelessWidget {
  const AnswerSummaryBar({
    super.key,
    required this.result,
    required this.onReveal,
    this.onExport,
    this.onWalk,
    this.onReanswer,
  });

  final AnswerRunResult result;

  /// 传出去的是**题号**（1 基），不是快照。
  ///
  /// 单题模式下 `result.questions` 只装了本轮真跑过的那几题，拿「第 N 题」
  /// 去查 `questions[N-1]` 必然错位（真机踩过：点「第 1 题」跳回了第 49 题）。
  final ValueChanged<int> onReveal;
  final VoidCallback? onExport;

  /// 诊断：从当前题往前逐页翻一遍，顺手把每页 DOM 收进诊断包。
  final VoidCallback? onWalk;

  /// 单题重答；传出去的是**答案在结果里的位置**（0 基）。
  ///
  /// 不能传题号：复合题同题号有多条答案（scope 不同），按题号查必然撞车。
  /// null = 这条链路不支持重答（例如没配模型）。
  final Future<void> Function(int position)? onReanswer;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AnswerSessionSummary s = result.summary;
    // 来源统计：题库配了却一条没命中时，这行会直接暴露出来——不然界面上
    // 全是 AI，用户只会以为「题库没生效」，看不出是请求失败还是真没收录。
    final int bankCount = result.answers
        .where((QuestionAnswer a) => a.source == AnswerSourceKind.bank)
        .length;
    // 只数真正走了模型的题。「总数 - 题库」会把仅题库模式下没命中的失败题
    // 也算成 AI，跟逐题列表写的话自相矛盾（真机：成功 4 却标 AI 2）。
    final int aiCount = result.answers
        .where((QuestionAnswer a) => a.source == AnswerSourceKind.ai)
        .length;
    // 主观题（简答/论述/名词解释…）走 AI 的有多少题。学习通把主观题和填空
    // 归成同一个类型，界面上只写「AI N」看不出这 N 题里几道是需要自己过一遍
    // 的整段文字——单独点出来，用户才知道该去哪里核对。
    int subjectiveAiCount = 0;
    for (int i = 0; i < result.answers.length; i++) {
      final QuestionSnapshot? q = result.snapshotAt(i);
      if (q != null &&
          q.subjective &&
          result.answers[i].source == AnswerSourceKind.ai) {
        subjectiveAiCount++;
      }
    }
    // 取消时 failed 等于总题数（页面一题没动），照「失败 N」念会让人以为答案全错了；
    // 换成「算出 N 题 · 一题未填」。N 从结果里实算——取消分支的答案列表按题号铺满，
    // 没算出来的是失败项，拿 s.total 冒充会和同屏的整卷预览对不上（真机踩过：
    // 求解中途停止，预览「没答案 6」，汇总条却写「算出 6 题」）。
    final int solvedOnCancel = result.answers
        .where((QuestionAnswer a) => !a.isFailure)
        .length;
    final String counts = result.canceled
        ? '已取消 · 算出 $solvedOnCancel 题 · 一题未填'
        : '成功 ${s.succeeded} · 待确认 ${s.pending} · 失败 ${s.failed}';
    // 取消时答案列表里没算出来的都是失败项、来源为 none，念「题库 0 · AI 0」
    // 没有信息量；只留这一轮已经花掉的成本。
    // 不写「用时」二字：0:52 自带冒号，读作时长没有歧义。
    final String subjectiveTag =
        subjectiveAiCount == 0 ? '' : '（主观 $subjectiveAiCount）';
    final String metrics = result.canceled
        ? '${_elapsed(s.elapsed)} · ${s.totalTokens} tokens'
        : '题库 $bankCount · AI $aiCount$subjectiveTag'
            ' · ${_elapsed(s.elapsed)} · ${s.totalTokens} tokens';
    return Container(
      key: const ValueKey<String>('answer-summary'),
      width: double.infinity,
      color: colors.surfaceHigh,
      padding: const EdgeInsets.fromLTRB(
          AppDimens.s12, AppDimens.s8, AppDimens.s8, AppDimens.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              // 计数与按钮同一行：三个计数短，右侧按钮占掉近一半宽也放得下。
              Expanded(
                child: Text(
                  counts,
                  key: const ValueKey<String>('answer-summary-text'),
                  style: AppTypography.meta.copyWith(color: colors.textPrimary),
                ),
              ),
              // 待确认的题要能一步点到：横条上的数字本身没有指向性，
              // 而「哪几题是我该看一眼的」恰恰是用户最想知道的。
              if (s.pending > 0)
                TextButton(
                  key: const ValueKey<String>('answer-summary-pending'),
                  onPressed: () => _showList(context, pendingOnly: true),
                  child: Text('待确认 ${s.pending}'),
                ),
              TextButton(
                key: const ValueKey<String>('answer-summary-list'),
                onPressed: () => _showList(context),
                child: const Text('逐题'),
              ),
              if (onWalk != null)
                IconButton(
                  key: const ValueKey<String>('answer-summary-walk'),
                  tooltip: '逐页留档（诊断，不答题）',
                  icon: const Icon(Icons.layers_outlined, size: 20),
                  onPressed: onWalk,
                ),
              if (onExport != null)
                IconButton(
                  key: const ValueKey<String>('answer-summary-export'),
                  tooltip: '导出诊断包',
                  icon: const Icon(Icons.bug_report_outlined, size: 20),
                  onPressed: onExport,
                ),
            ],
          ),
          // 来源与成本单独占一整行：跟按钮抢宽度时，「120 tokens」会被拆成
          // 两行——真机 366dp 上第二行读作「题库 4 · AI 2 · 0:53 · 120」，
          // 单独一行 `tokens`。独占整宽后一句话收得下，也不会因为以后再加
          // 一个按钮又崩掉。
          Text(
            metrics,
            key: const ValueKey<String>('answer-summary-metrics'),
            style: AppTypography.meta.copyWith(color: colors.textFaint),
          ),
        ],
      ),
    );
  }

  void _showList(BuildContext context, {bool pendingOnly = false}) {
    showAnswerDetailSheet(
      context,
      result: result,
      onReveal: onReveal,
      pendingOnly: pendingOnly,
      onReanswer: onReanswer,
    );
  }

  static String _elapsed(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

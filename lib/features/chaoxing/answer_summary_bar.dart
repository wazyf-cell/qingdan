/// 答题汇总横条（M7.1）：成功 / 待确认 / 失败 + token + 用时，点开逐题列表。
///
/// 只展示结果，不改页面；「逐题定位」通过回调让答题页滚动到对应题目并高亮。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'chaoxing_answer_controller.dart';

class AnswerSummaryBar extends StatelessWidget {
  const AnswerSummaryBar({
    super.key,
    required this.result,
    required this.onReveal,
    this.onExport,
  });

  final AnswerRunResult result;
  final ValueChanged<QuestionSnapshot> onReveal;
  final VoidCallback? onExport;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AnswerSessionSummary s = result.summary;
    // 来源统计：题库配了却一条没命中时，这行会直接暴露出来——不然界面上
    // 全是 AI，用户只会以为「题库没生效」，看不出是请求失败还是真没收录。
    final int bankCount = result.answers
        .where((QuestionAnswer a) => a.source == AnswerSourceKind.bank)
        .length;
    final int aiCount = result.answers.length - bankCount;
    return Container(
      key: const ValueKey<String>('answer-summary'),
      width: double.infinity,
      color: colors.surfaceHigh,
      padding: const EdgeInsets.fromLTRB(
          AppDimens.s12, AppDimens.s8, AppDimens.s8, AppDimens.s8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              '成功 ${s.succeeded} · 待确认 ${s.pending} · 失败 ${s.failed}'
              ' · 题库 $bankCount · AI $aiCount'
              ' · 用时 ${_elapsed(s.elapsed)} · ${s.totalTokens} tokens',
              key: const ValueKey<String>('answer-summary-text'),
              style: AppTypography.meta.copyWith(color: colors.textPrimary),
            ),
          ),
          TextButton(
            key: const ValueKey<String>('answer-summary-list'),
            onPressed: () => _showList(context),
            child: const Text('逐题'),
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
    );
  }

  void _showList(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext ctx) {
        final AppColors colors = AppColors.of(ctx);
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.6,
            child: ListView(
              children: <Widget>[
                for (final QuestionAnswer a in result.answers)
                  ListTile(
                    key: ValueKey<String>('answer-item-${a.index}'),
                    dense: true,
                    leading: Icon(
                      a.isFailure
                          ? Icons.error_outline
                          : (a.isLowConfidence
                              ? Icons.help_outline
                              : Icons.check_circle_outline),
                      size: 20,
                      color: a.isFailure
                          ? colors.overdue
                          : (a.isLowConfidence ? colors.textSecondary : colors.success),
                    ),
                    title: Text('第 ${a.index} 题 · ${a.source.label}'),
                    subtitle: Text(
                      a.isFailure
                          ? (a.error ?? '失败')
                          : _answerText(a),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.meta,
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      final QuestionSnapshot? q = a.index - 1 < result.questions.length
                          ? result.questions[a.index - 1]
                          : null;
                      if (q != null) onReveal(q);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static String _answerText(QuestionAnswer a) {
    final String core = a.letters.isNotEmpty
        ? a.letters.join('')
        : a.blanks.join(' / ');
    final String conf = '（${(a.confidence * 100).round()}%）';
    final String why = a.explanation.isEmpty ? '' : ' · ${a.explanation}';
    return '$core$conf$why';
  }

  static String _elapsed(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

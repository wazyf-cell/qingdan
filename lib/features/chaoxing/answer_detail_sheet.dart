/// 逐题明细弹层：成功 / 待确认 / 失败一屏看完，点一行跳到该题，可单题重答。
///
/// 从 `answer_summary_bar.dart` 抽出来：汇总条只留计数与入口（守 300 行），
/// 明细里每题标出来源——题库命中写库名，AI 写模型配置名。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:qingdan/domain/answer_display.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_review.dart';
import 'chaoxing_answer_controller.dart';

/// 打开明细弹层。[pendingOnly] = 只看待确认的题。
Future<void> showAnswerDetailSheet(
  BuildContext context, {
  required AnswerRunResult result,
  required ValueChanged<int> onReveal,
  bool pendingOnly = false,
  Future<void> Function(int position)? onReanswer,
}) {
  // 待确认的判据统一在 answer_review.dart：低置信度，或主观题不是题库命中。
  // 位置从完整结果里取：列表筛过之后下标就变了，按筛后下标重答会答错题。
  final List<(int, QuestionAnswer)> rows = <(int, QuestionAnswer)>[
    for (int i = 0; i < result.answers.length; i++)
      if (!pendingOnly || needsReview(result.snapshotAt(i), result.answers[i]))
        (i, result.answers[i]),
  ];
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext ctx) {
      return SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.6,
          child: ListView(
            children: <Widget>[
              if (pendingOnly)
                ListTile(
                  dense: true,
                  title: Text('待确认 ${rows.length} 题 · 点一行跳到该题',
                      key: const ValueKey<String>('answer-pending-title'),
                      style: AppTypography.meta),
                ),
              for (final (int pos, QuestionAnswer a) in rows)
                _DetailRow(
                  answer: a,
                  // 题型从快照取：判断题的答案字母是页面的 true/false，
                  // 只有知道题型才能归一成「对」「错」（见 answer_display.dart）。
                  type: result.snapshotAt(pos)?.type,
                  needsReview: needsReview(result.snapshotAt(pos), a),
                  reason: reviewReason(result.snapshotAt(pos), a),
                  // 重答在后台跑，弹层里看到的是上一轮的快照；点完就关，
                  // 让用户直接看顶栏进度与新的汇总条。
                  onReanswer: onReanswer == null
                      ? null
                      : () {
                          Navigator.of(ctx).pop();
                          unawaited(onReanswer(pos));
                        },
                  onReveal: () {
                    Navigator.of(ctx).pop();
                    onReveal(a.index);
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// 明细里的一行。抽成组件是因为状态判定（失败 / 待确认 / 成功）现在有三档，
/// 图标、颜色、副标题都要跟着同一个判据走。
class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.answer,
    required this.needsReview,
    required this.reason,
    required this.onReveal,
    this.type,
    this.onReanswer,
  });

  final QuestionAnswer answer;

  /// 题型；null = 快照没对上（例如换页后重答），按选择题显示原字母。
  final AnswerQuestionType? type;

  final bool needsReview;
  final String? reason;
  final VoidCallback onReveal;
  final VoidCallback? onReanswer;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final bool failed = answer.isFailure;
    return ListTile(
      key: ValueKey<String>('answer-item-${answer.index}'),
      dense: true,
      leading: Icon(
        failed
            ? Icons.error_outline
            : (needsReview ? Icons.help_outline : Icons.check_circle_outline),
        size: 20,
        color: failed
            ? colors.overdue
            : (needsReview ? colors.textSecondary : colors.success),
      ),
      title: Text('第 ${answer.index} 题 · ${_sourceOf(answer)}'
          '${reason == null ? '' : ' · $reason'}'),
      subtitle: Text(
        failed ? (answer.error ?? '失败') : _answerText(answer, type),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.meta,
      ),
      trailing: onReanswer == null
          ? null
          : IconButton(
              key: ValueKey<String>('answer-reanswer-${answer.index}'),
              tooltip: '重答这一题',
              icon: const Icon(Icons.refresh, size: 20),
              onPressed: onReanswer,
            ),
      onTap: onReveal,
    );
  }
}

/// 「题库 · 题库宝（言溪）」/「AI · DeepSeek」；没记具体名字就只写大类。
String _sourceOf(QuestionAnswer a) {
  final String label = a.sourceLabel.trim();
  return label.isEmpty ? a.source.label : '${a.source.label} · $label';
}

String _answerText(QuestionAnswer a, AnswerQuestionType? type) {
  final String core = answerCoreText(a, type: type);
  final String conf = '（${(a.confidence * 100).round()}%）';
  final String why = a.explanation.isEmpty ? '' : ' · ${a.explanation}';
  return '$core$conf$why';
}

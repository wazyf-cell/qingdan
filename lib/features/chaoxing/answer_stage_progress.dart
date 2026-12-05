/// 答题三段进度：识别 → 求解 → 回填。
///
/// 阶段只由「是否在跑 / 已解几题 / 共几题」推出来，不再让每个调用点各写一句话：
/// 以前一条 `LinearProgressIndicator` 加一句 note，用户看不出卡在哪一段。
/// 出现确认预览时页面仍会把 note 写进同一行，文案口径不变。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 答题的三个阶段。
enum AnswerStage {
  recognize('识别'),
  solve('求解'),
  fill('回填');

  const AnswerStage(this.label);

  final String label;
}

/// 由运行状态推当前阶段；没在跑返回 null（不显示进度条）。
///
/// [filled] 为 true 表示本轮已跑完且确实落过答案：此时三段应当全部呈「已过」，
/// 而不是因为 `running` 变 false 就把三段全画回空心圈——真机上填完后页头还是
/// 「○ 识别 ○ 求解 ○ 回填」，用户会以为没执行。
AnswerStage? answerStageOf({
  required bool running,
  required int done,
  required int total,
  bool filled = false,
  bool filling = false,
}) {
  if (!running) return filled ? AnswerStage.fill : null;
  // 过了确认预览、正在往页面里写：这一段就是回填，与 done/total 无关
  // （回填的计数从 0 起，拿它判断会把回填画成求解）。
  if (filling) return AnswerStage.fill;
  // 还没解出第一题 = 还在读页面 / 等第一份答案回来。
  if (total == 0) return AnswerStage.recognize;
  if (done < total) return AnswerStage.solve;
  return AnswerStage.fill;
}

/// 三段进度 + 一句说明。键名沿用 `answer-progress` / `answer-note`。
class AnswerStageProgress extends StatelessWidget {
  const AnswerStageProgress({
    super.key,
    required this.running,
    required this.done,
    required this.total,
    this.note,
    this.filled = false,
    this.filling = false,
  });

  final bool running;
  final int done;
  final int total;
  final String? note;

  /// 本轮已跑完且落过答案：让三段停在「全部已过」，不再画回空心圈。
  final bool filled;

  /// 过了确认预览、正在往页面里写：三段停在「回填」。
  final bool filling;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AnswerStage? stage = answerStageOf(
        running: running,
        done: done,
        total: total,
        filled: filled,
        filling: filling);
    if (stage == null && note == null) return const SizedBox.shrink();
    final int current = stage?.index ?? AnswerStage.fill.index;
    // 没在跑、但停在「回填」= 本轮已经跑完并落过答案：此刻没有「当前段」，
    // 三段全是过去时。否则最后一段会画成空心圈，看着像还没填。
    final bool complete = !running && stage != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppDimens.s12, AppDimens.s4, AppDimens.s12, 0),
          child: Row(
            children: <Widget>[
              for (final AnswerStage s in AnswerStage.values)
                _StageChip(
                  stage: s,
                  current: stage == null ? null : current,
                  complete: complete,
                  done: done,
                  total: total,
                  colors: colors,
                ),
            ],
          ),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppDimens.s12, AppDimens.s4, AppDimens.s12, AppDimens.s4),
            child: Text(note!,
                key: const ValueKey<String>('answer-note'),
                style: AppTypography.meta
                    .copyWith(color: colors.textSecondary)),
          ),
        if (running)
          LinearProgressIndicator(
            key: const ValueKey<String>('answer-progress'),
            value: stage == AnswerStage.recognize
                ? null
                : (total == 0 ? null : done / total),
          ),
      ],
    );
  }
}

class _StageChip extends StatelessWidget {
  const _StageChip({
    required this.stage,
    required this.current,
    required this.complete,
    required this.done,
    required this.total,
    required this.colors,
  });

  final AnswerStage stage;

  /// 当前阶段下标；null = 没在跑（全部按未开始画）。
  final int? current;

  /// 本轮已跑完：三段全画已过，没有当前段。
  final bool complete;
  final int done;
  final int total;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final bool passed =
        complete || (current != null && stage.index < current!);
    final bool active =
        !complete && current != null && stage.index == current;
    final Color color = passed
        ? colors.success
        : (active ? colors.accent : colors.textFaint);
    final String label = active && stage == AnswerStage.solve && total > 0
        ? '${stage.label} $done/$total'
        : stage.label;
    return Expanded(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(passed ? Icons.check_circle : Icons.circle_outlined,
              size: 14, color: color),
          const SizedBox(width: AppDimens.s4),
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.meta.copyWith(
                    color: color,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400)),
          ),
          if (stage != AnswerStage.values.last)
            const SizedBox(width: AppDimens.s8),
        ],
      ),
    );
  }
}

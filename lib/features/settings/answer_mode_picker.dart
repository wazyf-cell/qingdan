/// 答题来源三选一（仅 AI / 仅题库 / 题库 + AI 兜底）。
///
/// 以前这档行为是「有没有启用题库」×「AI 兜底开关」推出来的，用户得自己推理
/// 当前处于哪种；写成一排可选项，选哪档就只挂哪条通道。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/domain/answer_mode.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

class AnswerModePicker extends StatelessWidget {
  const AnswerModePicker({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  final AnswerMode mode;
  final ValueChanged<AnswerMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Padding(
      key: const ValueKey<String>('bank-mode-group'),
      padding: const EdgeInsets.fromLTRB(
          AppDimens.s4, AppDimens.s8, AppDimens.s4, AppDimens.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('答题来源',
              style: AppTypography.body.copyWith(color: colors.textPrimary)),
          const SizedBox(height: AppDimens.s4),
          Wrap(
            spacing: AppDimens.s8,
            runSpacing: AppDimens.s8,
            children: <Widget>[
              for (final AnswerMode m in AnswerMode.values)
                ChoiceChip(
                  key: ValueKey<String>('bank-mode-${m.name}'),
                  label: Text(m.label),
                  selected: mode == m,
                  onSelected: (_) => onChanged(m),
                ),
            ],
          ),
          const SizedBox(height: AppDimens.s4),
          Text(mode.hint,
              key: const ValueKey<String>('bank-mode-hint'),
              style: AppTypography.meta.copyWith(color: colors.textFaint)),
        ],
      ),
    );
  }
}

/// 设置 · 学习通「答题来源」节：谁上场、按什么顺序查、没命中怎么办。
///
/// 从「题库答题」节里把**只读的决策视图**抽出来放在学习通组下：用户点开
/// 学习通时想看的是「这题会问谁」，而不是再翻一遍题库列表去自己推。
/// 这里只读与切换模式，增删改题库仍在「AI 与题库 → 题库答题」。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_mode.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_bank_model.dart';
import 'answer_mode_picker.dart';

const String kAnswerSourceChainKey = 'cx-source-chain';
const String kAnswerSourceEmptyKey = 'cx-source-empty';

class AnswerSourceSection extends StatelessWidget {
  const AnswerSourceSection({super.key, this.showTitle = true});

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    final AnswerBankModel model = context.watch<AnswerBankModel>();
    final List<AnswerBankProfile> chain = model.queryables;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showTitle) ...<Widget>[
          Text('答题来源',
              style:
                  AppTypography.panelTitle.copyWith(color: colors.textPrimary)),
          const SizedBox(height: AppDimens.s8),
        ],
        AnswerModePicker(
          mode: model.mode,
          onChanged: (AnswerMode m) => model.setMode(m),
        ),
        const SizedBox(height: AppDimens.s16),
        Text('查询顺序',
            style: AppTypography.body.copyWith(color: colors.textPrimary)),
        const SizedBox(height: AppDimens.s4),
        if (chain.isEmpty)
          Text(
            '还没有可查的题库。到「AI 与题库 → 题库答题」添加一份，'
            '或把答题来源切到「仅 AI」。',
            key: const ValueKey<String>(kAnswerSourceEmptyKey),
            style: AppTypography.meta.copyWith(color: colors.textFaint),
          )
        else ...<Widget>[
          Text(
            '命中即停：第 1 份查到答案就不再问后面的库。',
            style: AppTypography.meta.copyWith(color: colors.textFaint),
          ),
          const SizedBox(height: AppDimens.s8),
          Container(
            key: const ValueKey<String>(kAnswerSourceChainKey),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
                horizontal: AppDimens.s12, vertical: AppDimens.s8),
            decoration: BoxDecoration(
              color: colors.surfaceHigh,
              borderRadius: BorderRadius.circular(AppDimens.radiusMobile),
            ),
            child: Text(
              <String>[
                for (int i = 0; i < chain.length; i++)
                  '${i + 1}. ${chain[i].name}',
              ].join(' → '),
              style: AppTypography.meta.copyWith(color: colors.textSecondary),
            ),
          ),
          const SizedBox(height: AppDimens.s8),
          Text(
            '要改顺序或增删题库，去「AI 与题库 → 题库答题」。',
            style: AppTypography.meta.copyWith(color: colors.textFaint),
          ),
        ],
      ],
    );
  }
}

/// 取件整页：底部导航第 5 格（开关在设置 → 取件码，默认关）。
///
/// 内容与弹层同源（[PickupList]）：一行当前策略 + 两组站点 + 点「打开」。
/// 整页比弹层多两样东西——顶部不重复标题（56dp 顶栏已经写了「取件」），
/// 底部多一条「改设置」入口：在弹层里改设置要先关面板再翻三层设置，
/// 既然它已经是一个常驻页签，就该给一条直达。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/features/settings/pickup_section.dart';
import 'package:qingdan/features/settings/settings_section_page.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'pickup_list.dart';

class PickupPage extends StatelessWidget {
  const PickupPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppColors c = AppColors.of(context);
    return ListView(
      padding: const EdgeInsets.only(top: AppDimens.s8),
      children: <Widget>[
        const PickupList(),
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppDimens.s16, 0, AppDimens.s16, AppDimens.s16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey<String>('pickup-page-settings'),
              onPressed: () => pushSettingsSection(
                context,
                title: '取件码',
                content: (bool showTitle) => PickupSection(showTitle: showTitle),
              ),
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('改打开方式 / 加站点'),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppDimens.s16, 0, AppDimens.s16, AppDimens.s24),
          child: Text(
            '不想让它占底部一格？设置 → 取件码 里关掉「在底部导航显示「取件」页」，'
            '清单页右上角的取件码图标照旧可用。',
            style: AppTypography.meta.copyWith(color: c.textFaint, height: 1.4),
          ),
        ),
      ],
    );
  }
}

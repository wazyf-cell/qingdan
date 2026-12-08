/// 课表页顶部的「教务课表有更新」提示条。
///
/// 只做提示，不自动改数据：导入仍走五步向导（合并 / 覆盖 / 仅新增由用户在向导里
/// 选），这样手工加的课不会被一次后台拉取悄悄覆盖掉。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

class CourseUpdateBanner extends StatelessWidget {
  const CourseUpdateBanner({
    required this.onImport,
    required this.onDismiss,
    super.key,
  });

  final VoidCallback onImport;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Container(
      key: const ValueKey<String>('course-update-banner'),
      margin: const EdgeInsets.fromLTRB(
          AppDimens.s12, AppDimens.s8, AppDimens.s12, 0),
      padding: const EdgeInsets.fromLTRB(AppDimens.s12, 2, 4, 2),
      decoration: BoxDecoration(
        color: colors.surfaceHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.sync, size: 18, color: colors.textSecondary),
          const SizedBox(width: AppDimens.s8),
          Expanded(
            child: Text('教务课表有更新',
                style:
                    AppTypography.meta.copyWith(color: colors.textPrimary)),
          ),
          TextButton(
            key: const ValueKey<String>('course-update-import'),
            onPressed: onImport,
            child: const Text('导入'),
          ),
          IconButton(
            key: const ValueKey<String>('course-update-dismiss'),
            tooltip: '这次先不看',
            icon: Icon(Icons.close, size: 18, color: colors.textFaint),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

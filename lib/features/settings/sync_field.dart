/// 同步配置页的单行输入框（标签 + 文本框 + 可选尾部按钮）。
///
/// 从 `sync_section.dart` 拆出：加「应用密码明文查看」按钮后那个文件超过 300 行
/// 红线（318），按职责把纯展示件挪走，表单逻辑仍留在原处。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

class SyncField extends StatelessWidget {
  const SyncField({
    required this.label,
    required this.controller,
    this.fieldKey,
    this.hint,
    this.obscure = false,
    this.suffix,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final String? fieldKey;
  final String? hint;
  final bool obscure;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label,
            style: AppTypography.meta.copyWith(color: colors.textSecondary)),
        const SizedBox(height: AppDimens.s4),
        TextField(
          key: fieldKey == null ? null : ValueKey<String>(fieldKey!),
          controller: controller,
          obscureText: obscure,
          style: AppTypography.body.copyWith(color: colors.textPrimary),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: AppTypography.body.copyWith(color: colors.textFaint),
            filled: true,
            fillColor: colors.surfaceHigh,
            suffixIcon: suffix,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppDimens.radiusDesktop),
            ),
          ),
        ),
      ],
    );
  }
}

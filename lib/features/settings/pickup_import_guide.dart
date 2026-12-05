/// 设置 · 取件码 → 「导入什么 / 怎么导入」的页面内说明。
///
/// 用户的原话：「导入什么怎么导入也要给出提示在这个取件码页面」。所以三行讲清
/// 吃的是什么格式、`group` 只能填哪两个值、按 id 怎么合并；下面折叠一份能直接
/// 复制改的 JSON 骨架（两组各一条），与弹窗里「插入模板」给的是同一份字符串。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:qingdan/domain/pickup_import.dart';
import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

class PickupImportGuide extends StatelessWidget {
  const PickupImportGuide({super.key});

  @override
  Widget build(BuildContext context) {
    final AppColors c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '导入什么：上游取件 App 的 sites.json（schema 1），或者自己写一条。',
          key: const ValueKey<String>('pickup-guide-format'),
          style: AppTypography.meta.copyWith(color: c.textSecondary, height: 1.5),
        ),
        Text(
          'group 只能填 pickup（取件码）或 pending（待取快递），决定它落在哪一组。',
          key: const ValueKey<String>('pickup-guide-group'),
          style: AppTypography.meta.copyWith(color: c.textSecondary, height: 1.5),
        ),
        Text(
          '按 id 合并：同 id 覆盖内置那一条，新 id 追加在后面；导入的条目可以单独删。',
          key: const ValueKey<String>('pickup-guide-merge'),
          style: AppTypography.meta.copyWith(color: c.textSecondary, height: 1.5),
        ),
        const SizedBox(height: AppDimens.s4),
        Theme(
          // 折叠头自己带上下内边距，别让 ExpansionTile 默认的 16dp 撑开间距。
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const ValueKey<String>('pickup-guide-examples'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            title: Text('格式示例',
                style: AppTypography.meta.copyWith(color: c.accent)),
            children: <Widget>[
              for (final PickupGroup group in PickupGroup.values)
                _example(context, group),
            ],
          ),
        ),
      ],
    );
  }

  Widget _example(BuildContext context, PickupGroup group) {
    final AppColors c = AppColors.of(context);
    final String json = pickupSiteTemplateJson(group);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text('${group.title}（group: ${group.name}）',
                    style:
                        AppTypography.meta.copyWith(color: c.textSecondary)),
              ),
              TextButton.icon(
                key: ValueKey<String>('pickup-copy-${group.name}'),
                onPressed: () => _copy(context, json),
                icon: const Icon(Icons.copy_outlined, size: 16),
                label: const Text('复制'),
              ),
            ],
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppDimens.s8),
            decoration: BoxDecoration(
              color: c.surfaceHigh,
              borderRadius: BorderRadius.circular(AppDimens.radiusDesktop),
            ),
            child: SelectableText(
              json,
              key: ValueKey<String>('pickup-example-${group.name}'),
              style: AppTypography.meta.copyWith(
                color: c.textSecondary,
                height: 1.4,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _copy(BuildContext context, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已复制这段 JSON')));
  }
}

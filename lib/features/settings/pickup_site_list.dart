/// 设置 · 取件码 → 站点清单：7 条内置 + 自建，按两组分开列。
///
/// 用户的原话是「要显示那 7 个站点」，所以这里把生效列表逐条画出来，而不是只报
/// 一个条数。分组用 `PickupGroup`（取件码 / 待取快递），顺序沿用 `kPickupSites`。
///
/// 自建（含覆盖内置同 id）的那条带一个删除按钮：内置 7 条删不动，删了以后各平台
/// 改版就再也回不来；覆盖项删掉会回落到内置原文，正是用户想「撤销改动」的语义。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/pickup/pickup_monogram.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 两组站点清单。[model] 为 null（纯 UI 装配）时按内置 7 条渲染。
class PickupSiteList extends StatelessWidget {
  const PickupSiteList({super.key, required this.model});

  final PickupModel? model;

  @override
  Widget build(BuildContext context) {
    final AppColors c = AppColors.of(context);
    final List<PickupSite> sites = model?.sites ?? kPickupSites;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final PickupGroup group in PickupGroup.values)
          if (sites.any((PickupSite s) => s.group == group)) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(
                  top: AppDimens.s8, bottom: AppDimens.s4),
              child: Text(group.title,
                  key: ValueKey<String>('pickup-group-${group.name}'),
                  style: AppTypography.groupHeader
                      .copyWith(color: c.textFaint)),
            ),
            for (final PickupSite site in sites)
              if (site.group == group) _row(context, site),
          ],
      ],
    );
  }

  Widget _row(BuildContext context, PickupSite site) {
    final AppColors c = AppColors.of(context);
    final bool custom = model?.isCustom(site.id) ?? false;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.s4),
      child: Row(
        key: ValueKey<String>('pickup-site-${site.id}'),
        children: <Widget>[
          PickupMonogram(site: site, size: 32),
          const SizedBox(width: AppDimens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(site.label,
                          style: AppTypography.body
                              .copyWith(color: c.textPrimary)),
                    ),
                    if (custom) ...<Widget>[
                      const SizedBox(width: AppDimens.s4),
                      _Tag(text: '自建', color: c.accent),
                    ] else ...<Widget>[
                      const SizedBox(width: AppDimens.s4),
                      _Tag(text: '内置', color: c.textFaint),
                    ],
                  ],
                ),
                Text('${site.hint} · 网页兜底 ${site.webHost}',
                    style:
                        AppTypography.meta.copyWith(color: c.textFaint)),
              ],
            ),
          ),
          if (custom)
            IconButton(
              key: ValueKey<String>('pickup-delete-${site.id}'),
              onPressed: () => model?.removeSite(site.id),
              icon: const Icon(Icons.delete_outline, size: 18),
              tooltip: '删除这条自建站点',
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(AppDimens.s4),
      ),
      child: Text(text,
          style: AppTypography.meta.copyWith(color: color, height: 1.2)),
    );
  }
}

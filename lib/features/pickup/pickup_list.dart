/// 取件站点列表：策略行 + 两组站点 + 点「打开」按当前策略跳转。
///
/// 弹层（`pickup_sheet.dart`）与整页（`pickup_page.dart`）共用这一份，两边只有
/// 外层容器不同——弹层是 0.62 屏高的底部面板，整页是底部导航的第 5 格。
/// 列表里不放任何编辑控件：改策略、导入站点、开关页签都在设置 → 取件码。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/pickup/pickup_monogram.dart';
import 'package:qingdan/features/pickup/pickup_open.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

class PickupList extends StatelessWidget {
  const PickupList({super.key, this.onOpened});

  /// 打开成功后回调：弹层用它关面板，整页不传。
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context) {
    final AppColors c = AppColors.of(context);
    // 装配缺失（纯 UI 测试、或某个入口没套 provider）时按内置 7 条 + 自动档，
    // 与真机默认完全一致，不会白屏。
    final PickupModel? model = context.watch<PickupModel?>();
    final PickupRouteMode mode = model?.routeMode ?? PickupRouteMode.auto;
    final List<PickupSite> sites = model?.sites ?? kPickupSites;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppDimens.s16, 0, AppDimens.s16, AppDimens.s4),
          child: Text(
            pickupModeSummary(mode),
            key: const ValueKey<String>('pickup-sheet-mode'),
            style: AppTypography.meta.copyWith(color: c.textFaint, height: 1.4),
          ),
        ),
        for (final PickupGroup group in PickupGroup.values)
          if (sites.any((PickupSite s) => s.group == group)) ...<Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppDimens.s16, AppDimens.s12, AppDimens.s16, AppDimens.s4),
              child: Text(group.title,
                  key: ValueKey<String>('pickup-group-${group.name}'),
                  style: AppTypography.meta.copyWith(color: c.textFaint)),
            ),
            for (final PickupSite site in sites)
              if (site.group == group) _tile(context, site, mode),
          ],
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppDimens.s16, AppDimens.s8, AppDimens.s16, AppDimens.s16),
          child: Text(
            '这些页面由各平台维护，改版后可能落在首页，此时在 App 里自己点进'
            '「取件」即可。',
            style: AppTypography.meta.copyWith(color: c.textFaint, height: 1.4),
          ),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, PickupSite site, PickupRouteMode mode) {
    return ListTile(
      key: ValueKey<String>('pickup-site-${site.id}'),
      dense: true,
      leading: PickupMonogram(site: site),
      title: Text(site.label),
      subtitle: Text('${site.hint} · 网页兜底 ${site.webHost}',
          style: AppTypography.meta),
      trailing: TextButton(
        key: ValueKey<String>('pickup-open-${site.id}'),
        onPressed: () => openPickupSite(context, site, mode, onOpened: onOpened),
        child: const Text('打开'),
      ),
    );
  }
}

/// 一行说清「这一下会走哪条路」，具体顺序随档位变。
String pickupModeSummary(PickupRouteMode mode) => switch (mode) {
      PickupRouteMode.auto => '当前策略：自动 · 深链 → 启动 App → 网页',
      PickupRouteMode.deepLinkOnly => '当前策略：仅深链 · 跳不过去就什么都不做',
      PickupRouteMode.browserOnly => '当前策略：仅浏览器 · 不唤起 App',
    };

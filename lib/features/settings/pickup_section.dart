/// 设置 · 取件码节（v1.1.1）：页签开关 + 打开策略三档 + 7 站点清单 + 导入。
///
/// 弹层（`lib/features/pickup/pickup_sheet.dart`）只负责点一下就走，所有可改的
/// 东西都在这一节：否则一次误触就改了策略，用户不知道改在哪、也改不回来。
///
/// 导入吃上游取件 App 的 `assets/sites.json` 原格式（schema 1），按 `id` 合并：
/// 同 id 覆盖内置、新 id 追加。解析与合并是纯逻辑，在 `domain/pickup_import.dart`。
///
/// 文件只留骨架：站点清单在 `pickup_site_list.dart`、导入说明在
/// `pickup_import_guide.dart`——三块加起来才不会破 300 行。
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/pickup_import.dart';
import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/shell/shell_tab.dart';
import 'package:qingdan/features/shell/sidebar/sidebar_model.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'pickup_import_dialog.dart';
import 'pickup_import_guide.dart';
import 'pickup_site_list.dart';

class PickupSection extends StatelessWidget {
  const PickupSection({super.key, this.showTitle = true});

  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    // 装配缺失（纯 UI 测试）时按默认档 + 内置站点渲染，不白屏。
    final PickupModel? model = context.watch<PickupModel?>();
    final PickupRouteMode mode = model?.routeMode ?? PickupRouteMode.auto;
    final int custom = model?.imported.length ?? 0;
    final int total = model?.sites.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showTitle) ...<Widget>[
          Text('取件码',
              key: const ValueKey<String>('pickup-section-title'),
              style:
                  AppTypography.panelTitle.copyWith(color: colors.textPrimary)),
          const SizedBox(height: AppDimens.s8),
        ],
        // 开关放最上面：它决定这一整页在手机上出不出现，比打开方式更「上层」。
        SwitchListTile(
          key: const ValueKey<String>('pickup-show-as-tab'),
          value: model?.showAsTab ?? false,
          onChanged: model == null
              ? null
              : (bool value) => _setShowAsTab(context, model, value),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('在底部导航显示「取件」页',
              style: AppTypography.body.copyWith(color: colors.textPrimary)),
          subtitle: Text(
            '关掉后底部导航回到 4 个页签，清单页右上角的取件码图标照旧可用。',
            style: AppTypography.meta.copyWith(color: colors.textFaint, height: 1.4),
          ),
        ),
        // 本地原文有站点读不出来时的一次性提示（批 1⑤）：以前静默丢弃，
        // 用户只会发现「我加的站点不见了」。只报条数，不回显站点原文。
        if (model?.badDataHint != null) ...<Widget>[
          const SizedBox(height: AppDimens.s8),
          Row(children: <Widget>[
            Expanded(
              child: Text(
                model!.badDataHint!,
                key: const ValueKey<String>('pickup-bad-data'),
                style: AppTypography.meta
                    .copyWith(color: colors.overdue, height: 1.4),
              ),
            ),
            TextButton(
              key: const ValueKey<String>('pickup-bad-data-dismiss'),
              onPressed: model.clearBadDataHint,
              child: const Text('知道了'),
            ),
          ]),
        ],
        const SizedBox(height: AppDimens.s16),
        Text('打开方式',
            style: AppTypography.meta.copyWith(color: colors.textSecondary)),
        const SizedBox(height: AppDimens.s8),
        Wrap(
          spacing: AppDimens.s8,
          runSpacing: AppDimens.s8,
          children: <Widget>[
            for (final PickupRouteMode m in PickupRouteMode.values)
              ChoiceChip(
                key: ValueKey<String>('pickup-mode-${m.name}'),
                label: Text(m.title),
                selected: mode == m,
                onSelected: (_) => model?.setRouteMode(m),
              ),
          ],
        ),
        const SizedBox(height: AppDimens.s4),
        Text(mode.hint,
            key: const ValueKey<String>('pickup-mode-hint'),
            style: AppTypography.meta
                .copyWith(color: colors.textFaint, height: 1.4)),
        const SizedBox(height: AppDimens.s24),
        Text('站点',
            style: AppTypography.meta.copyWith(color: colors.textSecondary)),
        const SizedBox(height: AppDimens.s4),
        Text(
          '内置 $total 条${custom > 0 ? '（含自建 $custom 条）' : ''}。'
          '导入按 id 合并：同 id 覆盖内置那一条，新 id 追加在后面。',
          key: const ValueKey<String>('pickup-site-count'),
          style: AppTypography.meta.copyWith(color: colors.textFaint, height: 1.4),
        ),
        const SizedBox(height: AppDimens.s8),
        PickupSiteList(model: model),
        const SizedBox(height: AppDimens.s16),
        const PickupImportGuide(),
        const SizedBox(height: AppDimens.s12),
        Wrap(
          spacing: AppDimens.s8,
          runSpacing: AppDimens.s8,
          children: <Widget>[
            OutlinedButton.icon(
              key: const ValueKey<String>('pickup-import'),
              onPressed: model == null
                  ? null
                  : () => _import(context, model),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('导入站点 JSON'),
            ),
            OutlinedButton.icon(
              key: const ValueKey<String>('pickup-reset'),
              onPressed:
                  model == null || !model.hasCustomSites ? null : model.resetToBuiltIn,
              icon: const Icon(Icons.restart_alt, size: 18),
              label: const Text('恢复内置站点'),
            ),
          ],
        ),
        const SizedBox(height: AppDimens.s16),
        Text(
          '在清单页右上角点「取件码」图标就用这套设置。取件码页面由各平台维护，'
          '改版后可能落在首页，此时在 App 里自己点进「取件」即可。',
          style: AppTypography.meta.copyWith(color: colors.textFaint, height: 1.4),
        ),
      ],
    );
  }

  /// 开关页签：先落盘，再看用户此刻是不是正站在取件页签上——是的话切回清单，
  /// 否则那一格已经不在导航里，用户会卡在一个看不见的页面上。
  ///
  /// 导航模型可能没装配（纯 UI 测试、桌面对话框里没有底部导航），此时只落盘。
  Future<void> _setShowAsTab(
      BuildContext context, PickupModel model, bool value) async {
    await model.setShowAsTab(value);
    if (value || !context.mounted) return;
    final SidebarModel? sidebar = context.read<SidebarModel?>();
    if (sidebar == null || sidebar.tab != ShellTab.pickup) return;
    sidebar.selectTab(ShellTab.tasks);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已从底部导航移除')));
  }

  Future<void> _import(BuildContext context, PickupModel model) async {
    final String? raw = await showPickupImportDialog(context);
    if (raw == null || raw.trim().isEmpty) return;
    final PickupImportResult result = await model.importSites(raw);
    if (!context.mounted) return;
    final String head = result.sites.isEmpty
        ? '没解析出站点，原有设置没动'
        : '已合并 ${result.sites.length} 条，当前共 ${model.sites.length} 条';
    final String detail = result.errors.isEmpty
        ? ''
        : '\n${result.errors.take(5).join('\n')}'
            '${result.errors.length > 5 ? '\n…另有 ${result.errors.length - 5} 条问题' : ''}';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$head$detail')));
  }
}

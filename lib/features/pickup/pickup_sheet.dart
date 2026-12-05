/// 取件码弹层：清单页页头第 4 个图标按钮点开的底部面板。
///
/// 为什么默认用弹层而不是页面：这一屏没有自己的数据、列表、状态与详情，只有几条
/// 静态入口，点一下就跳走。弹层与现有「清单列表」「常见题库网站」同一形态，
/// 零导航成本。
///
/// v1.1.1 起它也**可以**变成第 5 个底部页签（设置 → 取件码 → 在底部导航显示
/// 「取件」页，默认关）。那时渲染的是 [PickupPage]，内容与本弹层同源
/// （[PickupList]），只是换成整页 + 底部「改设置」入口。两条入口共用一份数据、
/// 一个打开函数，开关只决定底部导航多不多一格。
///
/// 这里保持「纯跳板」：只有一行「当前策略」提示，改策略与导入站点都在
/// 设置 → 通用 → 取件码。弹层里不放编辑控件，是为了点一下就走、不误触。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'pickup_list.dart';

Future<void> showPickupSheet(BuildContext pageContext) {
  return showModalBottomSheet<void>(
    context: pageContext,
    isScrollControlled: true,
    builder: (BuildContext ctx) => const _PickupSheet(),
  );
}

class _PickupSheet extends StatelessWidget {
  const _PickupSheet();

  @override
  Widget build(BuildContext context) {
    final AppColors c = AppColors.of(context);
    return SafeArea(
      child: SizedBox(
        // 两组几条的自然高度约 520dp；再高就在面板里滚，别顶到状态栏。
        height: MediaQuery.of(context).size.height * 0.62,
        child: ListView(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppDimens.s16, AppDimens.s16, AppDimens.s16, AppDimens.s4),
              child: Text('取件码',
                  style:
                      AppTypography.panelTitle.copyWith(color: c.textPrimary)),
            ),
            // 成功就关面板：弹层是跳板，任务完成即退场。
            PickupList(
              onOpened: () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      ),
    );
  }
}

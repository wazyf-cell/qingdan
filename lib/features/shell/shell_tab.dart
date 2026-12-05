import 'package:flutter/material.dart';

/// 窄屏（<720dp）底部导航的页签（M5 定案第 1 条；v1.1.1 起可取件页签）。
///
/// 桌面三栏与 720–1039 图标栏**不用它**——那两种形态仍是侧栏/图标栏导航，
/// 只有手机换成底部栏。标签文案定案第 3 条：tab 上写「学习通」，
/// 页面内标题保留全名「学习通待办」（5 个字在 411/4≈103dp 会挤或换行）。
///
/// **默认 4 个**：`pickup` 只有设置 → 取件码里的开关打开后才出现在导航里
/// （见 [visibleShellTabs]）。顺序定案：清单 / 学习通 / 课表 / 取件 / 设置。
enum ShellTab {
  tasks('清单', Icons.list_alt),
  chaoxing('学习通', Icons.school_outlined),
  course('课表', Icons.view_week_outlined),
  pickup('取件', Icons.inventory_2_outlined),
  settings('设置', Icons.settings_outlined);

  const ShellTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// 实际出现在导航里的页签，顺序同 [ShellTab.values]。
///
/// 取件页签由「设置 → 取件码 → 在底部导航显示「取件」页」控制，默认关；
/// 关着时导航回到 4 格，但清单页右上角的取件码图标照旧可用。
List<ShellTab> visibleShellTabs({required bool pickupAsTab}) => <ShellTab>[
      for (final ShellTab tab in ShellTab.values)
        if (tab != ShellTab.pickup || pickupAsTab) tab,
    ];

import 'package:flutter/material.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'settings_nav.dart';
import 'settings_section_page.dart';

/// 设置分组页（v1.0.19）：一级列表点进来，整页列出组内的二级节。
///
/// 与 `SettingsSectionPage` 分开：这一页只负责「选哪一节」，点节名才推到
/// 真正的节内容页。两边都不另起导航机制——路由仍是 `MaterialPageRoute`，
/// 二级页仍是 `pushSettingsSection`。
class SettingsGroupPage extends StatelessWidget {
  const SettingsGroupPage({super.key, required this.group});

  final SettingsGroup group;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colors.surface,
        foregroundColor: colors.textSecondary,
        titleTextStyle: AppTypography.pageTitle
            .copyWith(fontSize: 17, color: colors.textPrimary),
        title: Text(group.title),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: colors.divider),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppDimens.s8),
        children: <Widget>[
          for (final SettingsEntry entry in group.entries)
            SettingsEntryTile(entry: entry),
        ],
      ),
    );
  }
}

/// 组页里的一行；桌面对话框也可以复用（同一份文案/图标/跳转）。
class SettingsEntryTile extends StatelessWidget {
  const SettingsEntryTile({super.key, required this.entry});

  final SettingsEntry entry;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return ListTile(
      key: ValueKey<String>(entry.rowKey),
      leading: Icon(entry.icon, size: 22, color: colors.textSecondary),
      title: Text(entry.title,
          style: AppTypography.body.copyWith(color: colors.textPrimary)),
      subtitle: Text(entry.subtitleFor(context),
          style: AppTypography.meta.copyWith(color: colors.textFaint)),
      trailing: Icon(Icons.chevron_right, size: 20, color: colors.textFaint),
      onTap: () => pushSettingsSection(context,
          title: entry.title, content: entry.content),
    );
  }
}

/// 推开一个分组页。
Future<void> pushSettingsGroup(BuildContext context, SettingsGroup group) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext _) => SettingsGroupPage(group: group),
    ));

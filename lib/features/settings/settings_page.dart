import 'package:flutter/material.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'about_section.dart' show AboutSection, kAppVersion;
import 'settings_group_page.dart';
import 'settings_nav.dart';
import 'settings_section_page.dart';

/// 手机端的设置首页（v1.0.19，待做清单第 4、5 条）：
///
/// 顶部一行「当前版本 v… · 更新通道 GitHub Releases」，下面是五个一级分组，
/// 点组进二级整页，再点节进第三节内容页。
///
/// 版本号只读 [kAppVersion]（`about_section.dart`，与 pubspec 对账的测试钉住），
/// 这里不再手抄一份。更新通道写死「GitHub Releases」：本版本不做自定义更新源。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, this.groups});

  /// 分组清单。默认取 [settingsGroups]；测试用它注入「只有一个节」的组，
  /// 钉住下面那条直进分支（真机上五组都有两个以上节，走不到）。
  final List<SettingsGroup>? groups;

  @override
  Widget build(BuildContext context) {
    final List<SettingsGroup> list = groups ?? settingsGroups();
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.s8),
      children: <Widget>[
        const _VersionRow(),
        const Divider(height: AppDimens.s16),
        for (final SettingsGroup group in list) _GroupRow(group: group),
      ],
    );
  }
}

/// 顶部的版本行：点开「关于」二级页。
class _VersionRow extends StatelessWidget {
  const _VersionRow();

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return ListTile(
      key: const ValueKey<String>('settings-version'),
      leading: Icon(Icons.info_outline, size: 22, color: colors.textSecondary),
      title: Text(
        '当前版本 v$kAppVersion · 更新通道 GitHub Releases',
        key: const ValueKey<String>('settings-version-text'),
        style: AppTypography.body.copyWith(color: colors.textPrimary),
      ),
      subtitle: Text('点开关于页：使用说明、问题反馈与开源许可',
          style: AppTypography.meta.copyWith(color: colors.textFaint)),
      trailing: Icon(Icons.chevron_right, size: 20, color: colors.textFaint),
      onTap: () => pushSettingsSection(context,
          title: '关于',
          content: (bool showTitle) => AboutSection(showTitle: showTitle)),
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.group});

  final SettingsGroup group;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return ListTile(
      key: ValueKey<String>(group.rowKey),
      leading: Icon(group.icon, size: 22, color: colors.textSecondary),
      title: Text(group.title,
          style: AppTypography.body.copyWith(color: colors.textPrimary)),
      subtitle: Text(group.subtitle,
          style: AppTypography.meta.copyWith(color: colors.textFaint)),
      trailing: Icon(Icons.chevron_right, size: 20, color: colors.textFaint),
      // 组里只有一个节时不再推一层「只有一行」的分组页：那一页除了一行
      // 没有任何信息，等于让用户多点一次（主人 2026-12-02 指出的问题）。
      // 直接进节内容页，返回键回到一级，跳转层数与信息量对齐。
      onTap: () => group.entries.length == 1
          ? pushSettingsSection(context,
              title: group.entries.single.title,
              content: group.entries.single.content)
          : pushSettingsGroup(context, group),
    );
  }
}

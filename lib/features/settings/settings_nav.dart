import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';

import 'about_section.dart';
import 'ai_answer_section.dart';
import 'answer_debug_section.dart';
import 'answer_bank_section.dart';
import 'answer_source_section.dart';
import 'appearance_section.dart';
import 'chaoxing_section.dart';
import 'course_section.dart';
import 'data_section.dart';
import 'general_section.dart';
import 'notify_section.dart';
import 'pickup_section.dart';
import 'screen_qa_section.dart';
import 'settings_model.dart';

/// 设置树的一节（二级页）：id + 图标 + 标题 + 副文案 + 内容构造。
///
/// 手机一级页（五组）与桌面对话框左栏共用这一份，加节只改这里。
enum SettingsSectionId {
  appearance,
  notify,
  data,
  course,
  chaoxing,
  answerSource,
  aiAnswer,
  answerBank,
  screenQa,
  answerDebug,
  pickup,
  general,
  about,
}

/// 设置树的一级分组（v1.0.19，待做清单第 5 条）。
///
/// 五组定案：通用 / 外观与提醒 / 数据与同步 / 学习通 / AI 与题库。
/// 「关于」不单独占一级，挂在「通用」组下面当二级页。
enum SettingsGroupId { general, appearanceNotify, dataSync, chaoxing, aiAndBank }

class SettingsEntry {
  const SettingsEntry({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.subtitleBuilder,
    required this.content,
  });

  final SettingsSectionId id;
  final IconData icon;
  final String title;

  /// 二级页那一行副文案：要让用户在一级就知道东西在哪，不写空话。
  final String subtitle;

  /// 需要跟着状态变的那一行副文案（例如「显示答题入口：开 / 关」）。
  ///
  /// 只有确实要显示当前状态的节才给；给了就用它，[subtitle] 只当静态兜底。
  /// 桌面对话框左栏不渲染副文案，所以这里的读依赖只影响手机组页。
  final String Function(BuildContext context)? subtitleBuilder;

  /// 组页实际显示的那一行字。
  String subtitleFor(BuildContext context) =>
      subtitleBuilder?.call(context) ?? subtitle;

  /// `showTitle` 只有桌面对话框需要（右栏没有顶栏，靠节名认节）；
  /// 手机二级页的顶栏已经写了节名，必须传 false，否则两行同名。
  final Widget Function(bool showTitle) content;

  /// 行 key 统一 `settings-<id>`（测试与自动化都认这个，不再手写字符串）。
  String get rowKey => 'settings-${id.name}';
}

/// 一组：id + 图标 + 标题 + 副文案 + 组内的二级节。
///
/// 顺序即界面顺序；[entries] 的顺序即组页里行的顺序。
class SettingsGroup {
  const SettingsGroup({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.entries,
  });

  final SettingsGroupId id;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<SettingsEntry> entries;

  /// 一级行的 key：`settings-group-<id>`。
  String get rowKey => 'settings-group-${id.name}';
}

/// 五组一级 + 每组下面的二级节。**只有这里能加组/加节。**
List<SettingsGroup> settingsGroups() => <SettingsGroup>[
      SettingsGroup(
        id: SettingsGroupId.general,
        icon: Icons.tune,
        title: '通用',
        subtitle: '语言、后台与省电权限、检测更新、关于与使用说明',
        entries: <SettingsEntry>[
          SettingsEntry(
            id: SettingsSectionId.general,
            icon: Icons.tune,
            title: '通用设置',
            subtitle: '语言、后台与省电、添加小组件、检测更新与 GitHub 仓库',
            content: (bool showTitle) => GeneralSection(showTitle: showTitle),
          ),
          SettingsEntry(
            id: SettingsSectionId.pickup,
            icon: Icons.inventory_2_outlined,
            title: '取件码',
            subtitle: '清单页右上角取件码按钮的打开方式与站点',
            // 档位写在组页这一行上：不点进去也知道现在点「打开」会走哪条路。
            // 装配缺失（纯 UI 测试）时按默认「自动」，与弹层兜底口径一致。
            subtitleBuilder: (BuildContext context) {
              final PickupRouteMode mode = context
                      .watch<PickupModel?>()
                      ?.routeMode ??
                  PickupRouteMode.auto;
              return '清单页右上角取件码按钮 · 打开方式：${mode.title}';
            },
            content: (bool showTitle) => PickupSection(showTitle: showTitle),
          ),
          SettingsEntry(
            id: SettingsSectionId.about,
            icon: Icons.info_outline,
            title: '关于',
            subtitle: '版本、使用说明、问题反馈与开源许可',
            content: (bool showTitle) => AboutSection(showTitle: showTitle),
          ),
        ],
      ),
      SettingsGroup(
        id: SettingsGroupId.appearanceNotify,
        icon: Icons.palette_outlined,
        title: '外观与提醒',
        subtitle: '主题、默认页、角标、系统通知权限与三类提醒实测',
        entries: <SettingsEntry>[
          SettingsEntry(
            id: SettingsSectionId.appearance,
            icon: Icons.palette_outlined,
            title: '外观',
            subtitle: '主题、手机默认打开的页面、底部页签角标',
            content: (bool showTitle) => AppearanceSection(showTitle: showTitle),
          ),
          SettingsEntry(
            id: SettingsSectionId.notify,
            icon: Icons.notifications_outlined,
            title: '通知与提醒',
            subtitle: '系统权限、到期与截止提醒、免打扰、测试通知',
            content: (bool showTitle) => NotifySection(showTitle: showTitle),
          ),
        ],
      ),
      SettingsGroup(
        id: SettingsGroupId.dataSync,
        icon: Icons.cloud_outlined,
        title: '数据与同步',
        subtitle: 'WebDAV 同步、回收站自动清空、课表管理与导出',
        entries: <SettingsEntry>[
          SettingsEntry(
            id: SettingsSectionId.data,
            icon: Icons.cloud_outlined,
            title: '同步与回收站',
            subtitle: 'WebDAV 配置与测试连接、回收站多少天后自动清空',
            content: (bool showTitle) => DataSection(showTitle: showTitle),
          ),
          SettingsEntry(
            id: SettingsSectionId.course,
            icon: Icons.calendar_today_outlined,
            title: '课表与导出',
            subtitle: '学期与作息、时间表模板、课表管理、导出课表文件',
            content: (bool showTitle) => CourseSection(showTitle: showTitle),
          ),
        ],
      ),
      SettingsGroup(
        id: SettingsGroupId.chaoxing,
        icon: Icons.school_outlined,
        title: '学习通',
        subtitle: '账号状态与答题入口开关、答题来源与兜底顺序',
        entries: <SettingsEntry>[
          SettingsEntry(
            id: SettingsSectionId.chaoxing,
            icon: Icons.school_outlined,
            title: '账号与入口',
            subtitle: '登录状态、重新登录、退出、隐藏列表、显示答题入口',
            // 开关状态直接写在组页这一行上：不点进去也知道「答题」按钮现在显不显示。
            // 装配缺失（纯 UI 测试）时按默认「开」，与详情页的兜底口径一致。
            subtitleBuilder: (BuildContext context) {
              final bool on =
                  context.watch<SettingsModel?>()?.showAnswerEntry ?? true;
              return '登录状态、重新登录、退出、隐藏列表 · 显示答题入口：${on ? '开' : '关'}';
            },
            content: (bool showTitle) => ChaoxingSection(showTitle: showTitle),
          ),
          SettingsEntry(
            id: SettingsSectionId.answerSource,
            icon: Icons.account_tree_outlined,
            title: '答题来源',
            subtitle: '题库优先还是 AI 优先、未命中怎么办、十库查询顺序',
            content: (bool showTitle) =>
                AnswerSourceSection(showTitle: showTitle),
          ),
        ],
      ),
      SettingsGroup(
        id: SettingsGroupId.aiAndBank,
        icon: Icons.psychology_outlined,
        title: 'AI 与题库',
        subtitle: 'AI 配置与连通测试、题库配置与导入、答题方式',
        entries: <SettingsEntry>[
          SettingsEntry(
            id: SettingsSectionId.aiAnswer,
            icon: Icons.psychology_outlined,
            title: 'AI 答题',
            subtitle: 'AI 配置、连通与图片识别测试',
            content: (bool showTitle) => AiAnswerSection(showTitle: showTitle),
          ),
          SettingsEntry(
            id: SettingsSectionId.answerBank,
            icon: Icons.library_books_outlined,
            title: '题库答题',
            subtitle: '题库配置、JSON 导入、答题来源三档',
            content: (bool showTitle) => AnswerBankSection(showTitle: showTitle),
          ),
          SettingsEntry(
            id: SettingsSectionId.screenQa,
            icon: Icons.screenshot_monitor_outlined,
            title: '截屏搜题',
            subtitle: '悬浮球截屏，用当前 AI 配置出答案（仅 Android，不点不填）',
            content: (bool showTitle) => ScreenQaSection(showTitle: showTitle),
          ),
          if (kDebugMode)
            SettingsEntry(
              id: SettingsSectionId.answerDebug,
              icon: Icons.bug_report_outlined,
              title: '答题调试',
              subtitle: '用任意 URL 打开答题页（仅 debug 版）',
              content: (bool showTitle) =>
                  AnswerDebugSection(showTitle: showTitle),
            ),
        ],
      ),
    ];

/// 扁平的全部二级节（桌面对话框左栏用；顺序跟随五组）。
List<SettingsEntry> settingsEntries() => <SettingsEntry>[
      for (final SettingsGroup group in settingsGroups()) ...group.entries,
    ];

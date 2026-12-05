import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:qingdan/domain/task.dart';
import 'package:qingdan/domain/task_schedule.dart';
import 'package:qingdan/features/common/app_toast.dart';
import 'package:qingdan/features/shell/sidebar/sidebar_model.dart';
import 'package:qingdan/features/tasks/list_shortcuts.dart';
import 'package:qingdan/features/tasks/quick_add_field.dart';
import 'package:qingdan/features/tasks/task_list_body.dart';
import 'package:qingdan/features/tasks/task_pane_model.dart';
import 'package:qingdan/features/tasks/task_row_builder.dart';
import 'package:qingdan/features/tasks/task_search_sheet.dart';
import 'package:qingdan/features/shell/sidebar/sync_status_model.dart';
import 'package:qingdan/sync/sync_status.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 列表区（F1 快速添加 + F9 排序 + 任务行列表 + 空状态 + §3.4 快捷键）。
class TaskListPane extends StatelessWidget {
  const TaskListPane(
      {super.key, this.onOpenDetailPage, this.showHeader = true});

  /// 窄屏形态（<720dp）详情不是内嵌面板：点行后由外层壳推全屏详情页。
  final VoidCallback? onOpenDetailPage;

  /// 标题行（视图名 + 手动同步 + 排序）。清单页（M5）自带页头两行，这里关掉，
  /// 否则同步图标在 56dp 顶栏与页内各出现一次。
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    return ListShortcuts(
      child: Consumer<TaskPaneModel>(builder: (
        BuildContext context,
        TaskPaneModel model,
        _,
      ) {
        _surfaceActionError(context, model);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (showHeader)
              _PaneHeader(model: model, onOpenDetailPage: onOpenDetailPage),
            Padding(
              padding: EdgeInsets.fromLTRB(AppDimens.listPanePaddingH,
                  showHeader ? 0 : AppDimens.s8, AppDimens.listPanePaddingH, 0),
              child: QuickAddField(model: model),
            ),
            const SizedBox(height: AppDimens.s4),
            Expanded(
              child: TaskListBody(
                rows: model.tasks,
                groupHeaders: _groupHeaders(model),
                reorderable: model.isUserList &&
                    model.sortMode == TaskSortMode.manual,
                onReorder: model.reorderManual,
                emptyState: _EmptyState(viewId: model.viewId),
                buildRow: (BuildContext context, Task task, int index) {
                  if (model.collapsing.contains(task.id)) {
                    return const CollapsingRow();
                  }
                  // 行的接线搬到 `task_row_builder.dart`（批 3①）：搜索弹层
                  // 复用同一份，少一处漂移。
                  return buildTaskRow(
                    context: context,
                    model: model,
                    task: task,
                    index: index,
                    onOpenDetailPage: onOpenDetailPage,
                    showDragHandle: model.isUserList &&
                        model.sortMode == TaskSortMode.manual,
                  );
                },
              ),
            ),
          ],
        );
      }),
    );
  }

  /// 把模型留下的「一次性失败提示」换成顶部回执。
  ///
  /// 模型只存文案不弹窗（它没有 BuildContext）；这里在 build 里取走并清空，
  /// 真正插 Overlay 放到 postFrame——build 期间往 Overlay 插东西会报错。
  /// 取走即清空，所以同一帧里重复 build 不会弹第二条。
  static void _surfaceActionError(BuildContext context, TaskPaneModel model) {
    final String? message = model.actionError;
    if (message == null) return;
    model.clearActionError();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      AppToast.show(context, message: message);
    });
  }

  /// 智能清单（今天/最近7天）按关注时间分组：
  /// 已过期 → 已开始 → 今天 → 明天 → 以后。
  static List<String?> _groupHeaders(TaskPaneModel model) {
    final bool smart =
        model.viewId == kSmartToday || model.viewId == kSmartNext7;
    if (!smart) return List<String?>.filled(model.tasks.length, null);
    final List<String?> headers = <String?>[];
    String? last;
    for (final Task t in model.tasks) {
      final String h = groupLabel(groupOf(t, model.now));
      headers.add(h == last ? null : h);
      last = h;
    }
    return headers;
  }

}

class _PaneHeader extends StatelessWidget {
  const _PaneHeader({required this.model, this.onOpenDetailPage});

  final TaskPaneModel model;
  final VoidCallback? onOpenDetailPage;

  @override
  Widget build(BuildContext context) {
    // §2.6：<720dp 时页标题归 56dp 顶栏（移动 17sp），本行只留操作按钮，
    // 否则同一清单名会在顶栏与标题行各渲染一次。
    final bool titleInTopBar =
        MediaQuery.sizeOf(context).width < AppDimens.breakpointNarrow;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppDimens.listPanePaddingH,
          AppDimens.s12, AppDimens.s8, AppDimens.s8),
      child: Row(
        children: <Widget>[
          if (titleInTopBar)
            const Spacer()
          else
            Expanded(
                child: Text(model.currentViewName,
                    key: const ValueKey<String>('paneTitle'),
                    style: AppTypography.pageTitle)),
          // F10 搜索入口（批 3①）：桌面三栏没有 chips 行，入口放在标题行。
          IconButton(
            key: const ValueKey<String>('btn-search'),
            tooltip: '搜索',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: () => showTaskSearch(context,
                model: model, onOpenDetailPage: onOpenDetailPage),
            icon: Icon(Icons.search,
                size: 20, color: AppColors.of(context).textSecondary),
          ),
          // M3 §5.4：标题行右端手动同步图标（同步中禁用置灰）。未装配
          // SyncStatusModel（如测试）时不渲染，保持既有布局。
          if (context.watch<SyncStatusModel?>() != null)
            _ManualSyncButton(model: context.watch<SyncStatusModel>()),
          if (model.isUserList)
            PopupMenuButton<TaskSortMode>(
              tooltip: '排序',
              icon: const Icon(Icons.sort, size: 20),
              onSelected: model.setSortMode,
              itemBuilder: (BuildContext context) => const <PopupMenuEntry<TaskSortMode>>[
                PopupMenuItem<TaskSortMode>(
                    value: TaskSortMode.manual, child: Text('手动排序')),
                PopupMenuItem<TaskSortMode>(
                    value: TaskSortMode.due, child: Text('按到期时间')),
                PopupMenuItem<TaskSortMode>(
                    value: TaskSortMode.priority, child: Text('按优先级')),
                PopupMenuItem<TaskSortMode>(
                    value: TaskSortMode.title, child: Text('按标题')),
              ],
            ),
        ],
      ),
    );
  }
}

/// 手动同步按钮（§5.4）：24dp 图标位，点击即 syncNow；同步中禁用置灰。
/// 触控热区扩到 ≥44dp（移动端）。
class _ManualSyncButton extends StatelessWidget {
  const _ManualSyncButton({required this.model});

  final SyncStatusModel model;

  @override
  Widget build(BuildContext context) {
    final bool busy = model.status.kind == SyncStatusKind.running;
    return Tooltip(
      message: '立即同步',
      child: IconButton(
        onPressed: busy ? null : model.syncNow,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: Icon(
          busy ? Icons.sync : Icons.sync_outlined,
          size: 20,
          color: busy
              ? AppColors.of(context).accent
              : AppColors.of(context).textSecondary,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.viewId});

  final String viewId;

  @override
  Widget build(BuildContext context) {
    final Color faint = Theme.of(context).colorScheme.outline;
    final Widget icon =
        Icon(Icons.check_circle_outline, size: 48, color: faint);
    if (viewId == kSmartToday) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            icon,
            const SizedBox(height: AppDimens.s12),
            Text('今天没有安排', style: TextStyle(color: faint)),
            const SizedBox(height: AppDimens.s4),
            GestureDetector(
              onTap: () =>
                  context.read<SidebarModel>().select(kSmartNext7),
              child: Text('看看最近 7 天 →',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.primary)),
            ),
          ],
        ),
      );
    }
    if (viewId == kSmartCompleted) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            icon,
            const SizedBox(height: AppDimens.s12),
            Text('还没有完成的任务', style: TextStyle(color: faint)),
          ],
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          icon,
          const SizedBox(height: AppDimens.s12),
          Text('这个清单还没有任务', style: TextStyle(color: faint)),
          const SizedBox(height: AppDimens.s4),
          Text('在上方输入框添加，回车保存', style: TextStyle(color: faint, fontSize: 12)),
        ],
      ),
    );
  }
}

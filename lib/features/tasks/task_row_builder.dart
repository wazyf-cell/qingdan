/// 一处构造任务行（批 3①）。
///
/// 这段参数装配原来只存在于 `task_list_pane.dart` 的 `buildRow` 里。搜索弹层
/// 要「结果复用任务行」，照抄一份必然漂移——少接一个回调，那一行的右键菜单就
/// 少一项，而且只有搜索结果里缺。所以抽成函数：列表页与搜索弹层共用同一份
/// 接线，行为差异只允许出现在「打开详情之后做什么」这一个参数上。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import 'package:qingdan/domain/task.dart';
import 'package:qingdan/domain/task_priority.dart';
import 'package:qingdan/features/common/app_toast.dart';
import 'package:qingdan/features/tasks/task_list_pane_dates.dart';
import 'package:qingdan/features/tasks/task_pane_model.dart';
import 'package:qingdan/features/tasks/task_row.dart';

/// 构造一行 [TaskRow]（勾选 / 开详情 / 删除撤销 / 改期 / 改优先级 / 复制 / 移动清单）。
///
/// [onOpenDetailPage] 只在窄屏形态传：点行后由外层壳推全屏详情页；桌面三栏为 null。
/// [onOpenDetail] 整段覆盖「打开详情」这个动作（搜索弹层要先把弹层关掉再开详情，
/// 否则详情被自己的弹层盖住，看起来像没反应）。
Widget buildTaskRow({
  required BuildContext context,
  required TaskPaneModel model,
  required Task task,
  required int index,
  VoidCallback? onOpenDetailPage,
  VoidCallback? onOpenDetail,
  bool showDragHandle = false,
  VoidCallback? onReorder,
}) {
  return TaskRow(
    key: ValueKey<String>(task.id),
    index: index,
    task: task,
    lists: model.lists,
    subtaskProgress: model.subtaskProgress[task.id],
    tagCount: model.tagCounts[task.id] ?? 0,
    selected: model.selectedTaskId == task.id,
    showDragHandle: showDragHandle,
    onReorder: onReorder,
    onToggle: () => model.toggleComplete(task),
    onOpenDetail: onOpenDetail ??
        () {
          model.openDetail(task.id);
          onOpenDetailPage?.call();
        },
    onDelete: () => deleteTaskWithUndo(context, model, task),
    onEditDate: () => pickDueDateFromRowMenu(context, model, task),
    onChangePriority: (TaskPriority p) => model.setPriority(task, p),
    onCopyAsText: () => copyTaskAsText(context, task),
    onMoveToList: (String? listId) => model.moveToList(task, listId),
    onRestore: () {},
    onDeleteForever: () {},
  );
}

/// 删除 + 「已删除，撤销」回执。失败时由列表页的 `actionError` 统一提示。
void deleteTaskWithUndo(
    BuildContext context, TaskPaneModel model, Task task) {
  model.deleteTask(task).then((String? title) {
    // null = 没删成：不能说「已删除」。
    if (!context.mounted || title == null) return;
    AppToast.show(
      context,
      message: '已删除「$title」',
      actionLabel: '撤销',
      onAction: () => model.undoDelete(task.id),
    );
  });
}

/// 复制标题 + 备注到剪贴板。
void copyTaskAsText(BuildContext context, Task task) {
  final StringBuffer buf = StringBuffer(task.title);
  if (task.note.isNotEmpty) {
    buf.write('\n${task.note}');
  }
  Clipboard.setData(ClipboardData(text: buf.toString()));
  AppToast.show(context, message: '已复制');
}

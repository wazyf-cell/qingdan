import 'task.dart';

/// 可被 [TaskClearing.clearing] 显式清空的业务字段。
enum TaskField { dueDate, startDate, endDate, completedTime, listId }

/// 「清空」构造（2026-12-06 批 1②）：`copyWith` 的 `?? this.x` 合并写不进 null，
/// 导致到期日期设了就撤不掉（detail_attributes.dart 的 ✕ 因此一直没渲染）、
/// 取消完成清不掉 completedTime（F3 注释明说「取消清空」）、移入收集箱写不回
/// listId = null。本扩展给业务上有「清空」语义的字段一条显式通道；
/// `id`/`createdTime` 等不该被清的字段不列进 [TaskField]。
///
/// 为什么是扩展而不是改 `copyWith` 语义：Task.copyWith 全仓 354 个调用点，
/// 把 `??` 改成哨兵值会动到每一个调用；本缺陷的已知绕过点（sync_state_dao.dart
/// 的 SQL 层写 NULL、migration_v1_v3.dart 的注释）都是文档化的已知问题，
/// 全量改造超出本批范围。扩展零调用点影响、可回滚。
///
/// 实现注意：每个分支**直接构造**，被清字段硬编码传 null——不能走「可空参数 +
/// `??` 原值」的辅助函数，那会把同一个缺陷原样搬进来。
extension TaskClearing on Task {
  /// 显式把 [field] 置 null 的新 Task（其余字段原样保留）。
  Task clearing(TaskField field) {
    final Task t = this;
    return switch (field) {
      TaskField.dueDate => Task(
          id: t.id,
          title: t.title,
          note: t.note,
          priority: t.priority,
          startDate: t.startDate,
          endDate: t.endDate,
          dueDate: null,
          listId: t.listId,
          completed: t.completed,
          completedTime: t.completedTime,
          createdTime: t.createdTime,
          modifiedTime: t.modifiedTime,
          sortOrder: t.sortOrder,
          deleted: t.deleted,
          deletedTime: t.deletedTime,
          lastSyncedJson: t.lastSyncedJson,
          subtasks: t.subtasks,
        ),
      TaskField.startDate => Task(
          id: t.id,
          title: t.title,
          note: t.note,
          priority: t.priority,
          startDate: null,
          endDate: t.endDate,
          dueDate: t.dueDate,
          listId: t.listId,
          completed: t.completed,
          completedTime: t.completedTime,
          createdTime: t.createdTime,
          modifiedTime: t.modifiedTime,
          sortOrder: t.sortOrder,
          deleted: t.deleted,
          deletedTime: t.deletedTime,
          lastSyncedJson: t.lastSyncedJson,
          subtasks: t.subtasks,
        ),
      TaskField.endDate => Task(
          id: t.id,
          title: t.title,
          note: t.note,
          priority: t.priority,
          startDate: t.startDate,
          endDate: null,
          dueDate: t.dueDate,
          listId: t.listId,
          completed: t.completed,
          completedTime: t.completedTime,
          createdTime: t.createdTime,
          modifiedTime: t.modifiedTime,
          sortOrder: t.sortOrder,
          deleted: t.deleted,
          deletedTime: t.deletedTime,
          lastSyncedJson: t.lastSyncedJson,
          subtasks: t.subtasks,
        ),
      TaskField.completedTime => Task(
          id: t.id,
          title: t.title,
          note: t.note,
          priority: t.priority,
          startDate: t.startDate,
          endDate: t.endDate,
          dueDate: t.dueDate,
          listId: t.listId,
          completed: t.completed,
          completedTime: null,
          createdTime: t.createdTime,
          modifiedTime: t.modifiedTime,
          sortOrder: t.sortOrder,
          deleted: t.deleted,
          deletedTime: t.deletedTime,
          lastSyncedJson: t.lastSyncedJson,
          subtasks: t.subtasks,
        ),
      TaskField.listId => Task(
          id: t.id,
          title: t.title,
          note: t.note,
          priority: t.priority,
          startDate: t.startDate,
          endDate: t.endDate,
          dueDate: t.dueDate,
          listId: null,
          completed: t.completed,
          completedTime: t.completedTime,
          createdTime: t.createdTime,
          modifiedTime: t.modifiedTime,
          sortOrder: t.sortOrder,
          deleted: t.deleted,
          deletedTime: t.deletedTime,
          lastSyncedJson: t.lastSyncedJson,
          subtasks: t.subtasks,
        ),
    };
  }
}

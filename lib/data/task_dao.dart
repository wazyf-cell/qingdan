import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';

import '../domain/field_change.dart';
import '../domain/ids.dart';
import '../domain/op_log_entry.dart';
import '../domain/task.dart';
import '../domain/task_priority.dart';
import '../domain/timestamps.dart';
import 'op_log_writer.dart';
import 'row_diff.dart';
import 'tag_link_op_log.dart';

/// 任务 DAO（F2/F3/F4/F8/F9/F10）。
///
/// 写方法均持有独立事务并同步写 op-log（F38）。
/// 回收站语义（F4）：普通查询过滤 `deleted = 0`；移入回收站为
/// `deleted = 1` 状态变更（走 [update] 记流水）；彻底删除才物理 DELETE，
/// 其子任务由外键 CASCADE 清除。业务规则（如「完成后刷新 modifiedTime」）
/// 属用例层，DAO 只忠实落库。
class TaskDao {
  /// [opLog] 由 AppServices 注入（带本地写回调，M3 同步触发源）；
  /// 省略时退回无回调的 const 实例（既有调用点与测试不受影响）。
  TaskDao(this._db, {OpLogWriter? opLog})
      : _opLog = opLog ?? const OpLogWriter();

  final Database _db;
  final OpLogWriter _opLog;

  /// 未完成任务，按清单 + 手动排序（F8/F9 最高频路径）。
  /// [listId] 为 null 表示收集箱（`list_id IS NULL`，SQL 三值逻辑下 `= NULL` 永假）。
  Future<List<Task>> findActiveByList(String? listId) => listId == null
      ? _queryTasks(
          where: 'deleted = 0 AND completed = 0 AND list_id IS NULL',
          orderBy: 'sort_order ASC, modified_time DESC',
        )
      : _queryTasks(
          where: 'deleted = 0 AND completed = 0 AND list_id = ?',
          whereArgs: <Object?>[listId],
          orderBy: 'sort_order ASC, modified_time DESC',
        );

  /// 回收站（F4）：仅 deleted = 1。
  Future<List<Task>> findTrashed() => _queryTasks(
        where: 'deleted = 1',
        orderBy: 'deleted_time DESC',
      );

  /// 已完成历史（F8 智能清单「已完成」）。
  Future<List<Task>> findCompleted() => _queryTasks(
        where: 'deleted = 0 AND completed = 1',
        orderBy: 'completed_time DESC',
      );

  /// 全部未删除任务（F8 智能清单「所有」）。
  Future<List<Task>> findAllActive() => _queryTasks(
        where: 'deleted = 0',
        orderBy: 'sort_order ASC, modified_time DESC',
      );

  /// 标题 / 备注关键词搜索（F10）；空关键词返回空结果。
  Future<List<Task>> search(String keyword) {
    if (keyword.isEmpty) return Future<List<Task>>.value(<Task>[]);
    return _queryTasks(
      where: "deleted = 0 AND (title LIKE ? ESCAPE '\\' OR note LIKE ? ESCAPE '\\')",
      whereArgs: <Object?>['%${_escapeLike(keyword)}%', '%${_escapeLike(keyword)}%'],
      orderBy: 'modified_time DESC',
    );
  }

  Future<Task?> findById(String id) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'tasks',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isEmpty ? null : Task.fromMap(rows.first);
  }

  /// 新建任务并记 create op-log。
  Future<Task> insert({
    required String title,
    String note = '',
    TaskPriority priority = TaskPriority.none,
    DateTime? startDate,
    DateTime? endDate,
    DateTime? dueDate,
    String? listId,
    int sortOrder = 0,
    String? id,
  }) async {
    final DateTime now = DateTime.now().toUtc();
    final Task task = Task(
      id: id ?? IdGenerator.next(),
      title: title,
      note: note,
      priority: priority,
      startDate: startDate,
      endDate: endDate,
      dueDate: dueDate,
      listId: listId,
      createdTime: now,
      modifiedTime: now,
      sortOrder: sortOrder,
    );
    await _db.transaction((Transaction txn) async {
      await txn.insert('tasks', task.toMap());
      await _opLog.append(
        txn,
        entityType: OpLogEntityType.task,
        entityId: task.id,
        operation: OpLogOperation.create,
        changes: createChanges(task.toMap()),
      );
    });
    return task;
  }

  /// 整体更新并记字段级 update op-log（含完成/取消完成、移入回收站、恢复）。
  Future<void> update(Task task) async {
    final Map<String, Object?>? before = await _rawRow(task.id);
    if (before == null) {
      throw StateError('Task ${task.id} not found');
    }
    final Map<String, Object?> after = task.toMap();
    final List<FieldChange> changes = diffRowMaps(before, after);
    if (changes.isEmpty) return;

    await _db.transaction((Transaction txn) async {
      await txn.update(
        'tasks',
        after,
        where: 'id = ?',
        whereArgs: <Object?>[task.id],
      );
      await _opLog.append(
        txn,
        entityType: OpLogEntityType.task,
        entityId: task.id,
        operation: OpLogOperation.update,
        changes: changes,
      );
    });
  }

  /// 移入回收站（F4）并记 update op-log。
  Future<void> moveToTrash(String id, {DateTime? deletedTime}) async {
    final Task? task = await findById(id);
    if (task == null) return;
    await update(task.copyWith(
      deleted: true,
      deletedTime: deletedTime ?? DateTime.now().toUtc(),
    ));
  }

  /// 彻底删除（F4）并记 delete op-log；子任务与标签关联随外键 CASCADE 清除。
  ///
  /// 关联行是级联删的、不会自动产生流水，须先读出来补 delete 流水，
  /// 否则云端那份关联永远留着（详见 `tag_link_op_log.dart`）。
  Future<void> deleteForever(String id) async {
    final Map<String, Object?>? row = await _rawRow(id);
    if (row == null) return;
    final List<Map<String, Object?>> links = await _db.query('task_tags',
        columns: <String>['id'],
        where: 'task_id = ?',
        whereArgs: <Object?>[id]);
    await _db.transaction((Transaction txn) async {
      await txn.delete('tasks', where: 'id = ?', whereArgs: <Object?>[id]);
      await _opLog.append(
        txn,
        entityType: OpLogEntityType.task,
        entityId: id,
        operation: OpLogOperation.delete,
        changes: <FieldChange>[
          FieldChange(
              field: 'title', oldValue: row['title'] as String?, newValue: null),
        ],
      );
      await appendTagLinkDeletes(
          txn, _opLog, links.map((Map<String, Object?> l) => l['id']! as String));
    });
  }

  /// 某清单（null = 收集箱）下未删除任务的最小 sort_order；一条都没有返回 null。
  ///
  /// 批 2⑥：新建任务只需要「下一个序号」，以前用例层把整张 tasks 表读成 Task
  /// 对象再逐个比较——每建一条就全表扫一遍、再全部映射一次。
  Future<int?> minSortOrder(String? listId) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      listId == null
          ? 'SELECT MIN(sort_order) AS m FROM tasks '
              'WHERE deleted = 0 AND list_id IS NULL'
          : 'SELECT MIN(sort_order) AS m FROM tasks '
              'WHERE deleted = 0 AND list_id = ?',
      listId == null ? null : <Object?>[listId],
    );
    return rows.first['m'] as int?;
  }

  /// 回收站自动清空（M6-A4）：物理删除 `deleted_time` 早于 [cutoff] 的行，
  /// 返回**真删掉**的条数。
  ///
  /// 与 [deleteForever] 同形：**删行与 append task/delete 意图在同一事务内**。
  /// task 是同步实体（`sync_serializer.dart` 的 kEntityTypes），漏记意图的后果
  /// 是另一台设备上该行永远留着、下次 pull 还可能把它复活——单机删除 ≠ 全端清空。
  /// 子行不显式删：`subtasks.task_id` / `task_tags.task_id` 均为
  /// `ON DELETE CASCADE`（migrations.dart:145/168，连接已开 PRAGMA foreign_keys）；
  /// `task_tags` 本身不参与同步（2026-10-10 定案：设备本地视图），无需为它记意图。
  ///
  /// 候选查询**必须在事务内**、且 DELETE 自带同一条件兜底：旧写法把 SELECT 放在
  /// 事务外，某行在 SELECT 后、事务开始前恰好被恢复（用户点「恢复」，或同步 pull
  /// 回来一条 restore 更新），就会被当成过期垃圾物理删掉——那是一条刚复活的活
  /// 数据，且 op-log 还跟着广播删除。事务内查询挡掉同一连接的交错，DELETE 的
  /// WHERE 挡掉跨连接/跨进程的交错；只有 `delete` 真返回受影响行数时才 append
  /// 意图，账不会多一笔。
  Future<int> purgeTrashedBefore(DateTime cutoff) {
    final int? cutoffMs = dateTimeToMs(cutoff);
    return _purgeTrashed(
      where: 'deleted = 1 AND deleted_time IS NOT NULL AND deleted_time < ?',
      whereArgs: <Object?>[cutoffMs],
    );
  }

  /// 清空回收站（批 2⑥）：**一个事务**删掉全部 `deleted = 1` 的行，逐行记意图。
  ///
  /// 以前用例层对每条任务各调一次 [deleteForever]：N 条 = N 个事务、N 次提交，
  /// 中途失败留下「删了一半」的回收站。语义与 [purgeTrashedBefore] 相同，只是
  /// 不设时间阈值。
  Future<int> deleteAllTrashed() =>
      _purgeTrashed(where: 'deleted = 1', whereArgs: const <Object?>[]);

  /// 回收站批量物理删除的共用实现（事务内查询 + 条件删 + 逐行意图）。
  Future<int> _purgeTrashed({
    required String where,
    required List<Object?> whereArgs,
  }) {
    return _db.transaction<int>((Transaction txn) async {
      final List<Map<String, Object?>> doomed = await txn.query(
        'tasks',
        columns: <String>['id', 'title'],
        where: where,
        whereArgs: whereArgs,
      );
      final String guarded = 'id = ? AND $where';
      int purged = 0;
      for (final Map<String, Object?> row in doomed) {
        final String id = row['id']! as String;
        final int deleted = await txn.delete(
          'tasks',
          where: guarded,
          whereArgs: <Object?>[id, ...whereArgs],
        );
        if (deleted == 0) continue; // 这一行已被恢复：一行都不该动，也不记意图。
        purged += deleted;
        await _opLog.append(
          txn,
          entityType: OpLogEntityType.task,
          entityId: id,
          operation: OpLogOperation.delete,
          changes: <FieldChange>[
            FieldChange(
                field: 'title',
                oldValue: row['title'] as String?,
                newValue: null),
          ],
        );
      }
      return purged;
    });
  }

  Future<List<Task>> _queryTasks({
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
  }) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'tasks',
      where: where,
      whereArgs: whereArgs,
      orderBy: orderBy,
    );
    return [for (final Map<String, Object?> r in rows) Task.fromMap(r)];
  }

  Future<Map<String, Object?>?> _rawRow(String id) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'tasks',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// LIKE 通配符转义（配合 ESCAPE '\\'，避免用户输入 % _ 被当通配符）。
  static String _escapeLike(String input) =>
      input.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
}

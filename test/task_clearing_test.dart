// 批 5（代码复查）：TaskClearing.clearing 的「钉住」测试。
//
// clearing() 每个分支都是**手写的 17 字段全量构造**，被清字段硬编码 null。
// 这种写法有一个不会报错的失败模式：以后给 Task 加字段时忘了同步这五处，
// 清空一次就把新字段悄悄重置成默认值（例如新加 `remindTime`，改到期时间就
// 把提醒弄没了），编译器和现有测试都不会响。
//
// 这里用 toMap() 做全列比对：除被清那一列外，任何一列与原件不同都失败。
// toMap() 列全集 = Task 的持久化字段全集，所以新字段一加进来就会在此暴露。

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/task.dart';
import 'package:qingdan/domain/task_clearing.dart';
import 'package:qingdan/domain/task_priority.dart';

/// [TaskField] 对应的 toMap 列名——两边的映射本身也是被测行为的一部分。
const Map<TaskField, String> _column = <TaskField, String>{
  TaskField.dueDate: 'due_date',
  TaskField.startDate: 'start_date',
  TaskField.endDate: 'end_date',
  TaskField.completedTime: 'completed_time',
  TaskField.listId: 'list_id',
};

Task _fullTask() {
  final DateTime base = DateTime.utc(2026, 12, 6, 8, 30);
  return Task(
    id: 'task-1',
    title: '全字段任务',
    note: '备注',
    priority: TaskPriority.high,
    startDate: base,
    endDate: base.add(const Duration(hours: 2)),
    dueDate: base.add(const Duration(days: 1)),
    listId: 'list-1',
    completed: true,
    completedTime: base.add(const Duration(minutes: 5)),
    createdTime: base.subtract(const Duration(days: 2)),
    modifiedTime: base,
    sortOrder: 7,
    deleted: true,
    deletedTime: base,
    lastSyncedJson: '{"id":"task-1"}',
    subtasks: const <Subtask>[
      Subtask(
        id: 'sub-1',
        taskId: 'task-1',
        title: '子任务',
        completed: true,
        sortOrder: 3,
        modifiedTime: null,
      ),
    ],
  );
}

void main() {
  test('每个 TaskField 只清自己那一列，其余列全保留', () {
    for (final TaskField field in TaskField.values) {
      final Task original = _fullTask();
      final Task cleared = original.clearing(field);
      final Map<String, Object?> before = original.toMap();
      final Map<String, Object?> after = cleared.toMap();

      expect(after.keys.toSet(), before.keys.toSet(),
          reason: '${field.name}：列集合不该变');
      for (final String key in before.keys) {
        if (key == _column[field]) {
          expect(after[key], isNull,
              reason: '${field.name}：$key 应被清成 null');
        } else {
          expect(after[key], before[key],
              reason: '${field.name}：$key 被顺手改掉了——'
                  'clearing() 漏抄了某个字段');
        }
      }
      expect(cleared.subtasks, original.subtasks,
          reason: '${field.name}：子任务列表不该丢');
    }
  });

  test('清空不改原对象（clearing 返回新实例）', () {
    final Task original = _fullTask();
    final Task cleared = original.clearing(TaskField.dueDate);
    expect(identical(cleared, original), isFalse);
    expect(original.dueDate, isNotNull, reason: '原对象必须保持原样');
    expect(cleared.dueDate, isNull);
  });

  test('被清字段原本就是 null 时不炸', () {
    const Task bare = Task(id: 'bare', title: '只有必填');
    for (final TaskField field in TaskField.values) {
      final Task cleared = bare.clearing(field);
      expect(cleared.id, 'bare');
      expect(cleared.title, '只有必填');
    }
  });
}

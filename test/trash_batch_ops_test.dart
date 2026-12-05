/// 批 2⑥：回收站批量删（一个事务）与「下一个排序号」的 MIN 聚合。
///
/// 从 `trash_purge_test.dart` 拆出来（单文件 300 行红线），用例与断言一字未改。
/// 核心红线：`deleteAllTrashed` 必须逐行记 task/delete 意图——漏一行，对端就永远
/// 留着那条任务；`minSortOrder` 必须走 SQL 聚合而不是把整表读成 Task 再比较。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/application/app_services.dart';
import 'package:qingdan/application/task_use_case.dart';
import 'package:qingdan/domain/task.dart';

import 'dao_test_helper.dart';

void main() {
  ensureSqfliteFfi();

  group('批 2⑥ 回收站批量删 + 排序号聚合', () {
    test('minSortOrder：取最小值、收集箱单独算、已进回收站的行不算', () async {
      final DaoTestDb env = await DaoTestDb.open();
      final l = await env.listDao.insert(name: '工作');
      expect(await env.taskDao.minSortOrder(l.id), isNull,
          reason: '空清单没有最小值');
      expect(await env.taskDao.minSortOrder(null), isNull);

      await env.taskDao.insert(title: 'b', listId: l.id, sortOrder: 5);
      await env.taskDao.insert(title: 'a', listId: l.id, sortOrder: -2);
      await env.taskDao.insert(title: 'c', listId: l.id, sortOrder: 3);
      await env.taskDao.insert(title: 'inbox', sortOrder: -7);
      expect(await env.taskDao.minSortOrder(l.id), -2);
      expect(await env.taskDao.minSortOrder(null), -7,
          reason: '收集箱只看 list_id IS NULL');

      // 进了回收站的行不再是候选（新建任务不该绕到它后面）。
      final List<Task> inList = await env.taskDao.findActiveByList(l.id);
      await env.taskDao.moveToTrash(
          inList.firstWhere((Task t) => t.sortOrder == -2).id);
      expect(await env.taskDao.minSortOrder(l.id), 3);
      await env.close();
    });

    test('新建任务排最前：sortOrder 是当前最小值 - 1', () async {
      final DaoTestDb env = await DaoTestDb.open();
      final TaskUseCase tasks = TaskUseCase(AppServices(db: env.db));
      final l = await env.listDao.insert(name: '工作');
      final Task first = await tasks.create(title: '第一条', listId: l.id);
      final Task second = await tasks.create(title: '第二条', listId: l.id);
      expect(second.sortOrder, lessThan(first.sortOrder));
      expect(second.sortOrder, first.sortOrder - 1);
      await env.close();
    });

    test('★ deleteAllTrashed：一个事务删光、逐行记 task/delete 意图、活任务不动',
        () async {
      final DaoTestDb env = await DaoTestDb.open();
      final a = await env.taskDao.insert(title: '垃圾一');
      final b = await env.taskDao.insert(title: '垃圾二');
      final c = await env.taskDao.insert(title: '垃圾三');
      final alive = await env.taskDao.insert(title: '活任务');
      for (final Task t in <Task>[a, b, c]) {
        await env.taskDao.moveToTrash(t.id);
      }
      final int before = await env.opLogCount();

      expect(await env.taskDao.deleteAllTrashed(), 3);
      expect(await env.taskDao.findTrashed(), isEmpty);
      expect(await env.taskDao.findById(alive.id), isNotNull,
          reason: 'deleted = 0 的行绝不能被清空回收站带走');

      expect(await env.opLogCount(), before + 3,
          reason: '每删一行记一条意图，一条都不能漏（漏了对端永远留着）');
      final List<Map<String, Object?>> deletes = (await env.opLog('task'))
          .where((Map<String, Object?> r) => r['operation'] == 'delete')
          .toList();
      expect(deletes.map((Map<String, Object?> r) => r['entity_id']),
          containsAll(<String>[a.id, b.id, c.id]));
      await env.close();
    });

    test('deleteAllTrashed：空回收站返回 0，不写任何 op-log', () async {
      final DaoTestDb env = await DaoTestDb.open();
      await env.taskDao.insert(title: '还活着');
      final int before = await env.opLogCount();
      expect(await env.taskDao.deleteAllTrashed(), 0);
      expect(await env.opLogCount(), before);
      await env.close();
    });

    test('TaskUseCase.emptyTrash 返回真删掉的条数', () async {
      final DaoTestDb env = await DaoTestDb.open();
      final TaskUseCase tasks = TaskUseCase(AppServices(db: env.db));
      final a = await env.taskDao.insert(title: '甲');
      final b = await env.taskDao.insert(title: '乙');
      await env.taskDao.moveToTrash(a.id);
      await env.taskDao.moveToTrash(b.id);

      expect(await tasks.emptyTrash(), 2);
      expect(await env.taskDao.findTrashed(), isEmpty);
      expect(await tasks.emptyTrash(), 0, reason: '再清一次就是空操作');
      await env.close();
    });
  });
}

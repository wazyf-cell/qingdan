// 批 2①：行内标注（子任务进度 ◐n/m + 标签计数）的批量读取。
//
// 以前 `loadAnnotations` 对每个任务各发 2 条查询：30 条任务 = 60 次往返，
// 每次 `load()` 都重来一遍。这里先钉行为（同样的输入得到同样的标注），
// 再钉「查询按批走」——逐任务那条路径一次都不许再被调用。

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/app_services.dart';
import 'package:qingdan/application/task_use_case.dart';
import 'package:qingdan/domain/tag.dart';
import 'package:qingdan/domain/task.dart';

import 'tasks_harness.dart';

/// 记录「逐任务」与「批量」两条路径各被调了几次。
class _CountingTaskUseCase extends TaskUseCase {
  _CountingTaskUseCase(super.services);

  int perTaskSubtask = 0;
  int perTaskTag = 0;
  int bulkSubtask = 0;
  int bulkTag = 0;

  /// 清零后再数：`h.start()` 自己会 load 一次，不清零就数进了首屏那次。
  void reset() {
    perTaskSubtask = 0;
    perTaskTag = 0;
    bulkSubtask = 0;
    bulkTag = 0;
  }

  @override
  Future<List<Subtask>> findSubtasks(String taskId) {
    perTaskSubtask++;
    return super.findSubtasks(taskId);
  }

  @override
  Future<List<Tag>> findTagsOf(String taskId) {
    perTaskTag++;
    return super.findTagsOf(taskId);
  }

  @override
  Future<Map<String, List<int>>> subtaskProgressFor(List<String> taskIds) {
    bulkSubtask++;
    return super.subtaskProgressFor(taskIds);
  }

  @override
  Future<Map<String, int>> tagCountsFor(List<String> taskIds) {
    bulkTag++;
    return super.tagCountsFor(taskIds);
  }
}

void main() {
  TasksHarness.boot();

  late _CountingTaskUseCase counting;
  late TasksHarness h;

  setUp(() async {
    h = TasksHarness(
        useCaseFactory: (AppServices s) => counting = _CountingTaskUseCase(s));
    await h.start();
  });
  tearDown(() => h.stop());

  testWidgets('标注按批读：逐任务路径 0 次，批量路径各 1 次', (tester) async {
    final List<Task> tasks =
        (await h.io(tester, () => h.taskUseCase.findAllActive()))!;

    // 给两条任务各挂一点标注：一条 2 个子任务（1 个已完成）+ 1 个标签。
    final Task milk = tasks.firstWhere((Task t) => t.title == '买牛奶');
    await h.io(tester, () async {
      final Subtask a =
          await h.taskUseCase.addSubtask(taskId: milk.id, title: '甲');
      await h.taskUseCase.addSubtask(taskId: milk.id, title: '乙');
      await h.taskUseCase.setSubtaskCompleted(a, true);
      final Tag tag = await h.taskUseCase.createTag('急');
      await h.taskUseCase.attachTag(taskId: milk.id, tagId: tag.id);
    });

    counting.reset();
    await h.io(tester, () => h.paneModel.load());

    expect(counting.perTaskSubtask, 0, reason: '逐任务查子任务必须一条都不发');
    expect(counting.perTaskTag, 0, reason: '逐任务查标签必须一条都不发');
    expect(counting.bulkSubtask, 1);
    expect(counting.bulkTag, 1);

    expect(h.paneModel.subtaskProgress[milk.id], <int>[1, 2],
        reason: '行为不能变：1/2 完成');
    expect(h.paneModel.tagCounts[milk.id], 1);
  });

  testWidgets('没有子任务 / 标签的任务不进 map（行内不画空标注）', (tester) async {
    await h.io(tester, () => h.paneModel.load());
    expect(h.paneModel.subtaskProgress, isEmpty);
    expect(h.paneModel.tagCounts, isEmpty);
  });

  testWidgets('超过 999 个 id 也不炸：分批 IN 查询结果仍然正确', (tester) async {
    final List<String> ids = <String>[
      for (int i = 0; i < 1200; i++) 'fake-$i',
    ];
    final Task milk =
        (await h.io(tester, () => h.taskUseCase.findAllActive()))!
            .firstWhere((Task t) => t.title == '买牛奶');
    await h.io(tester, () async {
      final Subtask a =
          await h.taskUseCase.addSubtask(taskId: milk.id, title: '甲');
      await h.taskUseCase.setSubtaskCompleted(a, true);
    });

    final Map<String, List<int>> progress =
        (await h.io(tester, () => h.taskUseCase.subtaskProgressFor(ids)))!;
    expect(progress, isEmpty, reason: '假 id 一个都不该有进度');

    final Map<String, List<int>> real = (await h.io(
      tester,
      () => h.taskUseCase.subtaskProgressFor(<String>[...ids, milk.id]),
    ))!;
    expect(real[milk.id], <int>[1, 1],
        reason: '第 1201 个 id 落在第二批分片里，照样要查到');
  });
}

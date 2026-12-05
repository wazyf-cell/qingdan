// 批 3②：排序方式挂 prefs（键 `tasks.sortMode`），重启后保持。
//
// 断言三件事：选了就写进去、读得回来、读到脏值/没值都退回手动排序
// （prefs 被手改过不该让清单页排不出来）。

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/application/app_services.dart';
import 'package:qingdan/application/task_list_use_case.dart';
import 'package:qingdan/application/task_use_case.dart';
import 'package:qingdan/domain/task_list.dart';
import 'package:qingdan/features/shell/sidebar/sidebar_model.dart';
import 'package:qingdan/features/tasks/task_pane_model.dart';

import 'dao_test_helper.dart';

void main() {
  ensureSqfliteFfi();

  late DaoTestDb env;
  late TaskUseCase tasks;
  late TaskListUseCase lists;
  late SidebarModel sidebar;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    env = await DaoTestDb.open();
    final AppServices services = AppServices(db: env.db);
    tasks = TaskUseCase(services);
    lists = TaskListUseCase(services);
    sidebar = SidebarModel(listUseCase: lists);
    await sidebar.load();
  });
  tearDown(() async => env.close());

  Future<TaskPaneModel> model() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final TaskPaneModel m =
        TaskPaneModel(useCase: tasks, sidebar: sidebar, prefs: prefs);
    await m.load();
    return m;
  }

  test('默认手动排序；选「按到期」后写进 prefs，新实例读得回来', () async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final TaskPaneModel first = await model();
    expect(first.sortMode, TaskSortMode.manual);

    first.setSortMode(TaskSortMode.due);
    // 落盘是 unawaited 副作用：等它跑完（真异步区，plain test 里直接等即可）。
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(prefs.getString(TaskPaneModel.kSortModeKey), 'due');

    final TaskPaneModel second = await model();
    await second.restoreSortMode();
    expect(second.sortMode, TaskSortMode.due, reason: '重启后应保持上次的选择');
  });

  test('恢复排序会按该档重排当前列表（不是只改枚举）', () async {
    // 手动档只对**用户清单**有意义（智能视图恒按日期，`sortTasks` 的 smart 分支），
    // 所以先建一条清单并切过去。
    final TaskList l = await lists.create(name: '工作');
    sidebar.select(l.id); // 同步切换视图；计数刷新由侧栏自己异步做
    // 新任务排最前（sortOrder = 当前最小值 - 1），所以先建的反而在后面。
    // 先建「昨天」、后建「明天」：手动档第一条是「明天」，按到期档第一条是
    // 「昨天」——两档顺序不同，才分得出「真重排」与「只改枚举」。
    await tasks.create(
        title: '昨天到期',
        listId: l.id,
        dueDate: DateTime.now().subtract(const Duration(days: 1)));
    await tasks.create(
        title: '明天到期',
        listId: l.id,
        dueDate: DateTime.now().add(const Duration(days: 1)));

    final TaskPaneModel m = await model();
    expect(m.tasks.first.title, '明天到期',
        reason: 'seed 侧确认手动排序（新建在前）不是按到期排的');

    m.setSortMode(TaskSortMode.due);
    expect(m.tasks.first.title, '昨天到期', reason: 'setSortMode 立刻重排');

    await Future<void>.delayed(const Duration(milliseconds: 20));
    final TaskPaneModel fresh = await model();
    await fresh.restoreSortMode();
    expect(fresh.tasks.first.title, '昨天到期',
        reason: 'restore 之后列表也必须是新顺序，不能只改枚举');
  });

  test('prefs 里是脏值 / 没值 → 退回手动排序，不抛', () async {
    SharedPreferences.setMockInitialValues(
        <String, Object>{TaskPaneModel.kSortModeKey: 'not-a-mode'});
    final TaskPaneModel dirty = await model();
    await dirty.restoreSortMode();
    expect(dirty.sortMode, TaskSortMode.manual);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final TaskPaneModel empty = await model();
    await empty.restoreSortMode();
    expect(empty.sortMode, TaskSortMode.manual);
  });
}

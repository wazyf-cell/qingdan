// 批 1③：`TaskPaneModel` 的读写失败必须让用户看得见。
//
// 以前这些动作都从 `onTap` 里 fire-and-forget 发出，异常直接落到 Zone——
// 控制台一行栈，界面上是「点了没反应」，连「是不是没点上」都分不出来。
// 现在统一由 `TaskPaneModel.actionError` 承载，列表页换成顶部回执。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/app_services.dart';
import 'package:qingdan/application/task_use_case.dart';
import 'package:qingdan/domain/task.dart';
import 'package:qingdan/features/common/app_toast.dart';
import 'package:qingdan/features/tasks/task_checkbox.dart';
import 'package:qingdan/features/tasks/task_pane_model.dart';

import 'tasks_harness.dart';

/// 可切换「写库必失败 / 读库必失败」的用例子类。
class _FlakyTaskUseCase extends TaskUseCase {
  _FlakyTaskUseCase(super.services);

  bool failWrites = false;
  bool failReads = false;

  @override
  Future<void> setCompleted(Task task, bool completed) {
    if (failWrites) throw StateError('模拟写库失败');
    return super.setCompleted(task, completed);
  }

  @override
  Future<String> moveToTrash(String id) {
    if (failWrites) throw StateError('模拟删除失败');
    return super.moveToTrash(id);
  }

  @override
  Future<List<Task>> findAllActive() {
    if (failReads) throw StateError('模拟读库失败');
    return super.findAllActive();
  }
}

void main() {
  TasksHarness.boot();

  late _FlakyTaskUseCase flaky;
  late TasksHarness h;

  setUp(() async {
    h = TasksHarness(
        useCaseFactory: (AppServices services) => flaky = _FlakyTaskUseCase(services));
    await h.start();
  });

  tearDown(() async {
    AppToast.dismiss();
    await h.stop();
  });

  Future<Task> taskNamed(WidgetTester tester, String title) async {
    final List<Task>? all = await h.io(tester, () => h.taskUseCase.findAllActive());
    return all!.firstWhere((Task t) => t.title == title);
  }

  testWidgets('勾完成时写库失败：给顶部回执，且列表不谎报已完成', (tester) async {
    await h.pumpAtWidth(tester, 411);
    final Task milk = await taskNamed(tester, '买牛奶');
    expect(find.byKey(kAppToastKey), findsNothing);

    flaky.failWrites = true;
    await h.tapIo(
      tester,
      find.descendant(
        of: find.byKey(ValueKey<String>(milk.id)),
        matching: find.byType(TaskCheckbox),
      ),
    );

    expect(find.byKey(kAppToastKey), findsOneWidget,
        reason: '写失败必须有可见回执，不能只在控制台留一行栈');
    expect(find.text('操作失败，请重试'), findsOneWidget);
    final Task? after =
        await h.io<Task?>(tester, () => h.taskUseCase.findById(milk.id));
    expect(after!.completed, isFalse, reason: '写失败了就不能显示成已完成');
  });

  testWidgets('切视图时读库失败：给「刷新失败」回执，界面不崩', (tester) async {
    await h.pumpAtWidth(tester, 411);
    expect(find.byKey(kAppToastKey), findsNothing);

    flaky.failReads = true;
    await h.tapIo(tester, h.key('chip:all'));

    expect(find.byKey(kAppToastKey), findsOneWidget,
        reason: '`load()` 仍然 rethrow，但界面必须把它变成一条回执');
    expect(find.text('列表刷新失败，请重试'), findsOneWidget);
    expect(tester.takeException(), isNull,
        reason: 'fire-and-forget 的重载不许把异常抛成 Zone 未捕获');
  });

  // 批 5（代码复查）：详情页的写路径在模型外（detail_pane 自己 catch），
  // 以前只 debugPrint——改标题/备注失败时界面安静回滚，看起来像「改了没生效」。
  testWidgets('详情页写库失败：经 reportActionError 在列表页给出回执', (tester) async {
    await h.pumpAtWidth(tester, 411);
    expect(find.byKey(kAppToastKey), findsNothing);

    h.paneModel.reportActionError('保存失败，请重试');
    await tester.pumpAndSettle();

    expect(find.byKey(kAppToastKey), findsOneWidget,
        reason: '详情页的失败也必须有一条走模型的提示通道');
    expect(find.text('保存失败，请重试'), findsOneWidget);
  });

  testWidgets('删除失败时不说「已删除」', (tester) async {
    await h.pumpAtWidth(tester, 411);
    final Task milk = await taskNamed(tester, '买牛奶');

    flaky.failWrites = true;
    await h.io(tester, () => h.paneModel.deleteTask(milk));
    await tester.pumpAndSettle();

    expect(find.textContaining('已删除'), findsNothing,
        reason: '没删成还说「已删除」比不说更糟');
    final Task? still =
        await h.io<Task?>(tester, () => h.taskUseCase.findById(milk.id));
    expect(still!.deleted, isFalse);
  });
}

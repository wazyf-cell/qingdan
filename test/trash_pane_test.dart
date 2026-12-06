// 批 1④：回收站面板。
//
// 以前 `_reload()` 裸 await：读库失败时异常落进 Zone，界面停在「还没加载」的
// 空白上——和「回收站是空的」长得一样，分不出是没数据还是没读到。现在失败
// 有文案 + 重试；另外本面板随页签销毁重建，只靠 initState 那一次读库，别的
// 设备删/恢复的任务要等重启才出现，所以接了一次同步轮次变化。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/application/app_services.dart';
import 'package:qingdan/application/task_list_use_case.dart';
import 'package:qingdan/application/task_use_case.dart';
import 'package:qingdan/domain/task.dart';
import 'package:qingdan/features/settings/settings_model.dart';
import 'package:qingdan/features/shell/sidebar/sidebar_model.dart';
import 'package:qingdan/features/shell/sidebar/sync_status_model.dart';
import 'package:qingdan/features/tasks/task_pane_model.dart';
import 'package:qingdan/features/tasks/trash_pane.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/sync/sync_config_store.dart';
import 'package:qingdan/sync/sync_coordinator.dart';
import 'package:qingdan/sync/sync_status.dart';
import 'package:qingdan/theme/app_theme.dart';

import 'sync_fakes.dart';
import 'tasks_harness.dart';

/// 可手动推一次「同步成功」的状态模型。
///
/// 真协调器要靠 `syncNow()` + 假时钟推进才发得出第二条带新 `lastSuccessAt`
/// 的状态；本用例只关心「状态变了面板有没有重读」，所以直接覆写 `status`
/// 再 `notifyListeners()`——被钉的是回收站那段接线，不是协调器（协调器另有
/// 一组测试）。
class _PokeSyncStatus extends SyncStatusModel {
  _PokeSyncStatus({required super.coordinator});

  SyncStatus _fake = const SyncStatus(kind: SyncStatusKind.unconfigured);

  @override
  SyncStatus get status => _fake;

  void pokeSuccess(DateTime at) {
    _fake = SyncStatus(kind: SyncStatusKind.idle, lastSuccessAt: at);
    notifyListeners();
  }
}

/// 可让 `findTrashed` / 删除类写操作必失败、并记录次数的用例子类。
class _FlakyTaskUseCase extends TaskUseCase {
  _FlakyTaskUseCase(super.services);

  bool failReads = false;
  int reads = 0;

  /// 写失败开关：覆盖点「彻底删除」与「清空回收站」两条路径。
  bool failWrites = false;
  int deleteForeverCalls = 0;
  int emptyTrashCalls = 0;

  @override
  Future<List<Task>> findTrashed() {
    reads++;
    if (failReads) throw StateError('模拟回收站读库失败');
    return super.findTrashed();
  }

  @override
  Future<void> deleteForever(String id) {
    deleteForeverCalls++;
    if (failWrites) throw StateError('模拟彻底删除失败');
    return super.deleteForever(id);
  }

  @override
  Future<int> emptyTrash() {
    emptyTrashCalls++;
    if (failWrites) throw StateError('模拟清空回收站失败');
    return super.emptyTrash();
  }
}

void main() {
  TasksHarness.boot();

  late _FlakyTaskUseCase flaky;
  late TasksHarness h;

  setUp(() async {
    h = TasksHarness(
        useCaseFactory: (AppServices s) => flaky = _FlakyTaskUseCase(s));
    await h.start();
  });
  tearDown(() => h.stop());

  /// 面板的读库是真实异步：放行真实事件循环再 pump。
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump();
  }

  Future<void> pumpTrash(WidgetTester tester,
      {SyncStatusModel? syncOverride}) async {
    tester.view.physicalSize = const Size(411, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<TaskListUseCase>.value(value: h.listUseCase),
          Provider<TaskUseCase>.value(value: h.taskUseCase),
          ChangeNotifierProvider<SidebarModel>.value(value: h.sidebar),
          ChangeNotifierProvider<TaskPaneModel>.value(value: h.paneModel),
          ChangeNotifierProvider<SettingsModel>.value(value: h.settings),
          ChangeNotifierProvider<SyncStatusModel>.value(
              value: syncOverride ?? h.syncStatus),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: TrashPane()),
        ),
      ),
    );
    await settle(tester);
  }

  Future<Task> trashOne(WidgetTester tester, String title) async {
    final Task t = (await h.io(tester, () => h.taskUseCase.create(title: title)))!;
    await h.io(tester, () => h.taskUseCase.moveToTrash(t.id));
    return t;
  }

  testWidgets('恢复：行消失，任务回到未删除', (tester) async {
    final Task t = await trashOne(tester, '要恢复');
    await pumpTrash(tester);
    expect(find.text('要恢复'), findsOneWidget);

    await h.tapIo(
        tester, find.descendant(
            of: find.byKey(ValueKey<String>(t.id)),
            matching: find.byTooltip('恢复')));
    await settle(tester);

    expect(find.text('要恢复'), findsNothing, reason: '恢复后就不在回收站里了');
    final Task? after = await h.io<Task?>(tester, () => h.taskUseCase.findById(t.id));
    expect(after!.deleted, isFalse);
  });

  testWidgets('彻底删除：先确认，确认后行消失且库里没有', (tester) async {
    final Task t = await trashOne(tester, '要彻底删');
    await pumpTrash(tester);

    await tester.longPress(find.byKey(ValueKey<String>(t.id)));
    await tester.pumpAndSettle();
    await h.tapIo(tester, find.text('彻底删除'));
    // 确认对话框：再点一次同名按钮（对话框里那颗 FilledButton）。
    await h.tapIo(tester, find.widgetWithText(FilledButton, '彻底删除'));
    await settle(tester);

    expect(find.text('要彻底删'), findsNothing);
    expect(await h.io<Task?>(tester, () => h.taskUseCase.findById(t.id)), isNull,
        reason: '彻底删除必须真删行');
  });

  testWidgets('清空回收站：取消不动，确认后空态', (tester) async {
    await trashOne(tester, '甲');
    await trashOne(tester, '乙');
    await pumpTrash(tester);
    expect(find.text('甲'), findsOneWidget);

    await h.tapIo(tester, find.text('清空回收站'));
    await h.tapIo(tester, find.widgetWithText(TextButton, '取消'));
    expect(find.text('甲'), findsOneWidget, reason: '取消不能清');

    await h.tapIo(tester, find.text('清空回收站'));
    await h.tapIo(tester, find.widgetWithText(FilledButton, '清空回收站'));
    await settle(tester);

    expect(find.text('回收站是空的'), findsOneWidget);
    final List<Task> left = (await h.io(tester, () => h.taskUseCase.findTrashed()))!;
    expect(left, isEmpty);
  });

  testWidgets('读库失败：显示失败与重试，不是「回收站是空的」', (tester) async {
    await trashOne(tester, '读不到');
    flaky.failReads = true;
    await pumpTrash(tester);

    expect(find.byKey(const ValueKey<String>('trash-error')), findsOneWidget);
    expect(find.text('回收站是空的'), findsNothing,
        reason: '读不到不等于没数据，两者不能长得一样');

    flaky.failReads = false;
    await h.tapIo(tester, find.byKey(const ValueKey<String>('trash-retry')));
    await settle(tester);

    expect(find.text('读不到'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('trash-error')), findsNothing);
  });

  // 批 5（代码复查）：写操作失败以前只 debugPrint，界面上「点了没反应」——
  // 更糟的是失败后 `_reload()` 成功会把 `_error` 清掉，连失败文案都看不见。
  testWidgets('彻底删除失败：提示留着，重试重跑那次删除而不是只重读列表',
      (tester) async {
    final Task t = await trashOne(tester, '删不掉');
    await pumpTrash(tester);

    flaky.failWrites = true;
    await tester.longPress(find.byKey(ValueKey<String>(t.id)));
    await tester.pumpAndSettle();
    await h.tapIo(tester, find.text('彻底删除'));
    await h.tapIo(tester, find.widgetWithText(FilledButton, '彻底删除'));
    await settle(tester);

    expect(find.byKey(const ValueKey<String>('trash-error')), findsOneWidget,
        reason: '写失败必须看得见，不能安静回滚');
    expect(find.text('彻底删除失败，请重试'), findsOneWidget);
    expect(flaky.deleteForeverCalls, 1);
    final Task? still = await h.io<Task?>(
        tester, () => h.taskUseCase.findById(t.id));
    expect(still, isNotNull, reason: '没删掉就是还在库里');

    // 重试：重跑同一件事，不是把列表重读一遍糊过去。
    flaky.failWrites = false;
    await h.tapIo(tester, find.byKey(const ValueKey<String>('trash-retry')));
    await settle(tester);

    expect(flaky.deleteForeverCalls, 2, reason: '重试必须重跑删除动作');
    expect(find.byKey(const ValueKey<String>('trash-error')), findsNothing);
    expect(await h.io<Task?>(tester, () => h.taskUseCase.findById(t.id)), isNull);
  });

  testWidgets('清空失败：提示留着，重试后真空了', (tester) async {
    await trashOne(tester, '甲');
    await trashOne(tester, '乙');
    await pumpTrash(tester);

    flaky.failWrites = true;
    await h.tapIo(tester, find.text('清空回收站'));
    await h.tapIo(tester, find.widgetWithText(FilledButton, '清空回收站'));
    await settle(tester);

    expect(find.text('清空失败，请重试'), findsOneWidget);
    expect(flaky.emptyTrashCalls, 1);
    expect((await h.io(tester, () => h.taskUseCase.findTrashed()))!.length, 2,
        reason: '清空失败后两条都该还在');

    flaky.failWrites = false;
    await h.tapIo(tester, find.byKey(const ValueKey<String>('trash-retry')));
    await settle(tester);

    expect(flaky.emptyTrashCalls, 2, reason: '重试必须重跑清空动作');
    expect(find.text('回收站是空的'), findsOneWidget);
  });

  testWidgets('同步成功一轮后自动重读：别的设备删/恢复的任务不用重启就能看到',
      (tester) async {
    final _PokeSyncStatus sync = _PokeSyncStatus(
      coordinator: SyncCoordinator(
        configStore: SyncConfigStore(
          prefs: await SharedPreferences.getInstance(),
          secure: InMemorySecureStore(),
        ),
        runnerFactory: FakeFactory(CountingRunner()),
        timers: FakeTimers(),
      ),
    );
    addTearDown(sync.dispose);

    await trashOne(tester, '甲');
    await pumpTrash(tester, syncOverride: sync);
    expect(find.text('甲'), findsOneWidget);
    final int afterFirstLoad = flaky.reads;

    // 面板开着的时候，另一台设备同步下来一条已删除任务。
    final Task late = await trashOne(tester, '乙');
    expect(find.text('乙'), findsNothing, reason: '还没收到同步轮次，不该凭空出现');

    final DateTime t1 = DateTime(2026, 12, 6, 10, 30);
    sync.pokeSuccess(t1);
    await settle(tester);

    expect(find.text('乙'), findsOneWidget,
        reason: '同步成功后必须重读——否则这条要等重启才出现');
    expect(flaky.reads, greaterThan(afterFirstLoad), reason: '确实重读了库');

    // 同一个 lastSuccessAt 再通知一次（状态模型的其它字段也可能触发
    // notifyListeners）：不能每通知一次就查一次库。
    final int afterSync = flaky.reads;
    sync.pokeSuccess(t1);
    await settle(tester);
    expect(flaky.reads, afterSync,
        reason: '轮次没变就不重读，避免无关状态变化把回收站刷成高频查询');
    expect(find.text(late.title), findsOneWidget);
  });
}

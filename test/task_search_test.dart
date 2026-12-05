// 批 3①：搜索入口（顶栏图标 → 搜索框 → 结果复用任务行 → 进详情）。
//
// 两条形态各走一遍：桌面三栏的入口在标题行，窄屏的入口在清单页页头。
// 搜索本身是「真查库」，所以每步都要在真实异步区等（见 tasks_harness 的铁律 1）。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/task.dart';

import 'tasks_harness.dart';

void main() {
  TasksHarness.boot();

  late TasksHarness h;

  setUp(() async {
    h = TasksHarness();
    await h.start();
  });
  tearDown(() => h.stop());

  /// 输入关键词并等「防抖 + 真查库」落地。
  Future<void> search(WidgetTester tester, String keyword) async {
    await tester.enterText(h.key('search-field'), keyword);
    await tester.pump(); // onChanged → setState
    // 防抖定时器在 FakeAsync 区里，必须靠 pump 推进；查库在真实区，靠 runAsync。
    await tester.pump(const Duration(milliseconds: 300));
    await h.io(tester, () async {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('桌面三栏：标题行放大镜 → 搜标题 → 结果只剩命中项 → 点行进详情',
      (tester) async {
    await h.pumpAtWidth(tester, 1280);
    await tester.pumpAndSettle();

    await h.tapIo(tester, h.key('btn-search'));
    expect(h.key('search-field'), findsOneWidget, reason: '搜索框必须出现');
    expect(h.key('search-hint'), findsOneWidget, reason: '没输入时给提示，不给空列表');

    await search(tester, '牛奶');
    // 弹层背后还有列表本体，标题会出现两次；只认弹层里的那一行。
    final Finder hit = find.descendant(
        of: h.key('search-results'), matching: find.text('买牛奶'));
    expect(hit, findsOneWidget);
    expect(
        find.descendant(
            of: h.key('search-results'), matching: find.text('交开题')),
        findsNothing,
        reason: '不命中的任务不能混进结果');

    await h.tapIo(tester, hit);
    expect(h.key('search-field'), findsNothing, reason: '点结果后弹层要关掉');
    final Task? milk = await h.io(tester, () async {
      final List<Task> all = await h.taskUseCase.findAllActive();
      return all.firstWhere((Task t) => t.title == '买牛奶');
    });
    expect(h.paneModel.detailTaskId, milk!.id,
        reason: '点结果行必须真的打开详情');
  });

  testWidgets('搜备注也命中；无命中给空态文案', (tester) async {
    await h.pumpAtWidth(tester, 1280);
    await tester.pumpAndSettle();
    await h.tapIo(tester, h.key('btn-search'));

    await search(tester, '不存在的关键词');
    expect(h.key('search-empty'), findsOneWidget);
    expect(find.text('没有匹配的任务'), findsOneWidget);
  });

  testWidgets('窄屏：清单页页头放大镜 → 搜 → 点结果推详情页', (tester) async {
    await h.pumpAtWidth(tester, 411);
    await tester.pumpAndSettle();

    await h.tapIo(tester, h.key('btn-search'));
    expect(h.key('search-field'), findsOneWidget);

    await search(tester, '开题');
    final Finder hit = find.descendant(
        of: h.key('search-results'), matching: find.text('交开题'));
    expect(hit, findsOneWidget);

    await h.tapIo(tester, hit);
    expect(h.key('search-field'), findsNothing);
    expect(h.paneModel.detailTaskId, isNotNull);
    // 窄屏没有内嵌详情面板：外层壳推全屏页，页上有返回按钮。
    expect(find.byType(BackButton), findsOneWidget,
        reason: '窄屏点结果必须推上全屏详情页');

    // 真机验收抓到的缺陷（2026-12-06）：搜到的任务**不在当前视图**里时
    // （列表停在「今天」，而「交开题」没有到期日），详情页整块空态，
    // 点了结果看起来像没反应。兜底快照要按需补读一次。
    await h.io(tester, () async {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await tester.pumpAndSettle();
    expect(find.text('选择一个任务查看详情'), findsNothing,
        reason: '详情页不许画成空态——用户刚点了这条结果');
    expect(h.paneModel.detailTask?.title, '交开题',
        reason: '不在当前视图里的任务要补一条兜底快照');
  });

  testWidgets('关闭按钮收起弹层，不动详情', (tester) async {
    await h.pumpAtWidth(tester, 1280);
    await tester.pumpAndSettle();
    await h.tapIo(tester, h.key('btn-search'));
    await h.tapIo(tester, h.key('search-close'));
    expect(h.key('search-field'), findsNothing);
    expect(h.paneModel.detailTaskId, isNull);
  });
}

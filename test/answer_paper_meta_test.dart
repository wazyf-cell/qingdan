/// 整卷题数缓存（M7.5 Q8）：`PaperMeta` 的取数与措辞、`AnswerPaperMetaStore` 的读写。
///
/// 为什么值得测：这份缓存只影响详情页那一行字，坏了不会报错（读写都吞异常），
/// 所以只能靠测试盯住三件容易被顺手改坏的事：
/// 1. `fromJson` 的「坏数据当没存过」口径——以前详情页会因此显示 `整卷 0 题`；
/// 2. 「（主观 N）」只在 N > 0 时出现，0 和缺失同一个意思；
/// 3. 键前缀 `cx-paper-total:` 与 taskId 的拼接方式，改了就等于所有旧缓存失效。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/features/chaoxing/answer_paper_meta.dart';
import 'package:qingdan/theme/app_theme.dart';

/// 永远不返回的 store：把 `PaperMetaLine` 钉在「加载中」那一帧，
/// 才能断言它此时确实不占位。
class _HangingStore extends AnswerPaperMetaStore {
  @override
  Future<PaperMeta?> load(String taskId) => Completer<PaperMeta?>().future;
}

void main() {
  group('PaperMeta.fromJson', () {
    test('正常数据：total 与 subjective 都读出来', () {
      final PaperMeta? m = PaperMeta.fromJson(<String, Object?>{
        'total': 49,
        'subjective': 6,
      });
      expect(m, isNotNull);
      expect(m!.total, 49);
      expect(m.subjective, 6);
    });

    test('subjective 缺失 / 负数 / 非数字一律按 0', () {
      for (final Object? sub in <Object?>[null, -1, 'x', 0]) {
        final PaperMeta? m =
            PaperMeta.fromJson(<String, Object?>{'total': 9, 'subjective': sub});
        expect(m, isNotNull);
        expect(m!.subjective, 0, reason: 'subjective=$sub 应归零');
      }
    });

    test('total 缺失 / 0 / 负数 / 字符串 → 当作没存过', () {
      for (final Object? total in <Object?>[null, 0, -3, '49']) {
        expect(PaperMeta.fromJson(<String, Object?>{'total': total}),
            isNull,
            reason: 'total=$total 应判为无效');
      }
    });

    test('不是 Map（数组 / null / 字符串）直接返回 null', () {
      expect(PaperMeta.fromJson(<Object?>[49]), isNull);
      expect(PaperMeta.fromJson(null), isNull);
      expect(PaperMeta.fromJson('{"total":49}'), isNull);
    });

    test('toJson 只带两个字段，能原样回读', () {
      const PaperMeta meta = PaperMeta(total: 12, subjective: 3);
      expect(meta.toJson(), <String, Object?>{'total': 12, 'subjective': 3});
      final PaperMeta? back = PaperMeta.fromJson(meta.toJson());
      expect(back!.total, 12);
      expect(back.subjective, 3);
    });
  });

  group('PaperMeta.line 的措辞', () {
    test('没有主观题时不出现括号', () {
      expect(const PaperMeta(total: 3).line(), '整卷 3 题 · 点「答题」按顺序作答');
    });

    test('有主观题时补「（主观 N）」', () {
      expect(const PaperMeta(total: 49, subjective: 6).line(),
          '整卷 49 题（主观 6） · 点「答题」按顺序作答');
    });

    test('答题入口关掉时只剩题数，不指向不存在的按钮', () {
      expect(const PaperMeta(total: 49, subjective: 6).line(withEntryHint: false),
          '整卷 49 题（主观 6）');
    });
  });

  group('AnswerPaperMetaStore', () {
    setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

    test('存了能读回来，键就是 cx-paper-total:<taskId>', () async {
      final AnswerPaperMetaStore store = AnswerPaperMetaStore();
      await store.save('task-1', const PaperMeta(total: 20, subjective: 2));

      final SharedPreferences p = await SharedPreferences.getInstance();
      expect(p.getString('cx-paper-total:task-1'), isNotNull);
      expect(p.getString('${AnswerPaperMetaStore.kKeyPrefix}task-1'),
          jsonEncode(<String, Object?>{'total': 20, 'subjective': 2}));

      final PaperMeta? back = await store.load('task-1');
      expect(back!.total, 20);
      expect(back.subjective, 2);
    });

    test('不同的 taskId 互不串味', () async {
      final AnswerPaperMetaStore store = AnswerPaperMetaStore();
      await store.save('a', const PaperMeta(total: 5));
      await store.save('b', const PaperMeta(total: 8));
      expect((await store.load('a'))!.total, 5);
      expect((await store.load('b'))!.total, 8);
    });

    test('taskId 为空：读返回 null，写不落盘', () async {
      final AnswerPaperMetaStore store = AnswerPaperMetaStore();
      expect(await store.load(''), isNull);
      await store.save('', const PaperMeta(total: 5));

      final SharedPreferences p = await SharedPreferences.getInstance();
      expect(p.getKeys().where((String k) => k.startsWith('cx-paper-total:')),
          isEmpty);
    });

    test('total <= 0 的 meta 不写（避免把 0 题当观测值缓存下来）', () async {
      final AnswerPaperMetaStore store = AnswerPaperMetaStore();
      await store.save('task-1', const PaperMeta(total: 0));
      final SharedPreferences p = await SharedPreferences.getInstance();
      expect(p.getString('cx-paper-total:task-1'), isNull);
    });

    test('缓存内容是坏 JSON：读回 null，不抛', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cx-paper-total:task-1': '{not json',
      });
      final AnswerPaperMetaStore store = AnswerPaperMetaStore();
      expect(await store.load('task-1'), isNull);
    });

    test('缓存内容是合法 JSON 但结构不对：读回 null', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cx-paper-total:task-1': '"abc"',
      });
      expect(await AnswerPaperMetaStore().load('task-1'), isNull);
    });

    test('注入的 prefs 生效（不依赖全局实例）', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'cx-paper-total:t': jsonEncode(<String, Object?>{'total': 7}),
      });
      final SharedPreferences p = await SharedPreferences.getInstance();
      expect((await AnswerPaperMetaStore(p).load('t'))!.total, 7);
    });
  });

  group('PaperMetaLine', () {
    Future<void> pumpLine(WidgetTester tester, String taskId) async {
      await tester.pumpWidget(MaterialApp(
        // 必须走 AppTheme：AppColors.of 读的是它装的 ThemeExtension。
        theme: AppTheme.light(),
        home: Scaffold(body: PaperMetaLine(taskId: taskId)),
      ));
    }

    testWidgets('有缓存：显示整卷题数', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await AnswerPaperMetaStore()
          .save('task-1', const PaperMeta(total: 49, subjective: 6));

      await pumpLine(tester, 'task-1');
      await tester.pumpAndSettle();

      expect(find.text('整卷 49 题（主观 6） · 点「答题」按顺序作答'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('detail-paper-meta')), findsOneWidget);
    });

    testWidgets('没缓存：显示引导语', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      await pumpLine(tester, 'task-none');
      await tester.pumpAndSettle();

      expect(find.text('点「答题」查看整卷题数'), findsOneWidget);
    });

    testWidgets('加载完成前不占位（不闪引导语）', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      // mock prefs 的 getInstance 是同步完成的，一帧就绪，观察不到「未加载」那一帧；
      // 用一个永远不返回的 store 把状态钉在加载中，才是这条断言真正想验的东西。
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: PaperMetaLine(taskId: 'x', store: _HangingStore())),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('detail-paper-meta')), findsNothing);
      expect(find.text('点「答题」查看整卷题数'), findsNothing);
    });
  });
}
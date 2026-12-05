import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_chain.dart';
import 'package:qingdan/domain/answer_mode.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/features/settings/answer_bank_section.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/theme/app_theme.dart';

/// 题库节的统一外壳：Provider 挂在 MaterialApp 之上（真机就是这样）。
Widget _section(AnswerBankModel model) => ChangeNotifierProvider<AnswerBankModel>.value(
      value: model,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(child: AnswerBankSection()),
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('题库节：空态、添加入口、答题来源三档都在', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: ChangeNotifierProvider<AnswerBankModel>.value(
          value: model,
          child: const SingleChildScrollView(child: AnswerBankSection()),
        ),
      ),
    ));

    expect(find.byKey(const ValueKey<String>('bank-set-empty')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(kBankSectionAddKey)), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bank-mode-group')), findsOneWidget);
    for (final AnswerMode m in AnswerMode.values) {
      expect(find.byKey(ValueKey<String>('bank-mode-${m.name}')), findsOneWidget);
    }
    expect(find.text('题库 + AI 兜底'), findsOneWidget);
  });

  testWidgets('题库节：有配置时列出并标出生效项', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await model.upsert(const AnswerBankProfile(
      id: 'b1',
      name: '本地题库',
      url: 'http://127.0.0.1:18081/search',
    ));

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: ChangeNotifierProvider<AnswerBankModel>.value(
          value: model,
          child: const SingleChildScrollView(child: AnswerBankSection()),
        ),
      ),
    ));

    expect(find.text('本地题库'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bank-set-empty')), findsNothing);
    expect(find.byKey(const ValueKey<String>('bank-set-b1')), findsOneWidget);
  });

  testWidgets('题库节：多份启用写明查题顺序，开关能单独停用一份',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await model.upsert(const AnswerBankProfile(
        id: 'b1', name: '甲库', url: 'http://127.0.0.1:18081/a'));
    await model.upsert(const AnswerBankProfile(
        id: 'b2', name: '乙库', url: 'http://127.0.0.1:18081/b'));

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: ChangeNotifierProvider<AnswerBankModel>.value(
          value: model,
          child: const SingleChildScrollView(child: AnswerBankSection()),
        ),
      ),
    ));

    expect(find.byKey(const ValueKey<String>('bank-set-sites')), findsOneWidget);
    expect(find.textContaining('查题顺序：甲库 → 乙库'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('bank-set-enabled-b1')));
    await tester.pumpAndSettle();
    expect(model.banks.first.enabled, isFalse);
    expect(find.textContaining('查题顺序：乙库'), findsOneWidget);
  });

  testWidgets('一键添加免费题库：补齐三家，重复入口随即消失',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await tester.pumpWidget(_section(model));

    expect(find.byKey(const ValueKey<String>('bank-set-import-free')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('bank-set-import-free')));
    await tester.pumpAndSettle();

    expect(model.banks, hasLength(3));
    expect(model.banks.map((AnswerBankProfile p) => p.url),
        contains('https://cx.icodef.com/wyn-nb?v=4'));
    expect(model.banks.map((AnswerBankProfile p) => p.url),
        contains('http://lyck6.cn/scriptService/api/autoFreeAnswer'));
    expect(find.byKey(const ValueKey<String>('bank-set-import-free')),
        findsNothing, reason: '三家都加过了就不该再入口');
  });

  testWidgets('溢出菜单：下移改变顺序并把 order 重排', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await model.upsert(const AnswerBankProfile(
        id: 'a', name: '甲库', url: 'http://127.0.0.1:18081/a'));
    await model.upsert(const AnswerBankProfile(
        id: 'b', name: '乙库', url: 'http://127.0.0.1:18081/b'));
    await model.upsert(const AnswerBankProfile(
        id: 'c', name: '丙库', url: 'http://127.0.0.1:18081/c'));
    await tester.pumpWidget(_section(model));

    await tester.tap(find.byKey(const ValueKey<String>('bank-set-menu-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下移（后查）'));
    await tester.pumpAndSettle();

    expect(model.banks.map((AnswerBankProfile p) => p.id),
        <String>['b', 'a', 'c']);
    expect(model.banks.map((AnswerBankProfile p) => p.order), <int>[0, 1, 2]);
  });

  testWidgets('状态点：查过一次后每行显示上一轮结果', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();
    await model.upsert(const AnswerBankProfile(
        id: 'b1', name: '本地题库', url: 'http://127.0.0.1:18081/search'));
    await tester.pumpWidget(_section(model));
    expect(find.byKey(const ValueKey<String>('bank-set-status-b1')), findsNothing);

    model.setLastReports(const <BankLinkReport>[
      BankLinkReport(id: 'b1', name: '本地题库', state: BankLinkState.hit),
    ]);
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('bank-set-status-b1')),
        findsOneWidget);
  });

  test('关闭 AI 兜底会落盘，重启后仍是关', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel first = AnswerBankModel(secure: InMemorySecureStore());
    await first.load();
    expect(first.aiFallback, isTrue);
    await first.setAiFallback(false);

    final AnswerBankModel second = AnswerBankModel(secure: InMemorySecureStore());
    await second.load();
    expect(second.aiFallback, isFalse);
  });

  testWidgets('常见题库弹层：有契约的站点给「模板」按钮，点开预填编辑页',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
    await model.load();

    // 弹层与编辑页都是新路由：Provider 要挂在 MaterialApp 之上（真机就是这样），
    // 挂在 home 里面的话路由读不到。
    await tester.pumpWidget(ChangeNotifierProvider<AnswerBankModel>.value(
      value: model,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(child: AnswerBankSection()),
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey<String>('bank-set-sites')));
    await tester.pumpAndSettle();
    final Finder tpl =
        find.byKey(const ValueKey<String>('bank-site-template-题库宝（言溪题库）'));
    expect(tpl, findsOneWidget);

    await tester.tap(tpl);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bank-hint')), findsOneWidget);
    expect(find.text('https://tk.enncy.cn/query'), findsOneWidget);
  });
}

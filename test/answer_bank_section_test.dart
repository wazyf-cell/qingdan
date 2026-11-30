import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/features/settings/answer_bank_section.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('题库节：空态、添加入口、AI 兜底开关都在', (WidgetTester tester) async {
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
    expect(find.byKey(const ValueKey<String>('bank-fallback')), findsOneWidget);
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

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
}

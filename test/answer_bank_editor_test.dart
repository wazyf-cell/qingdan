/// 编辑页三条主流程：保存（含令牌进凭据库）、测试连通、粘贴 JSON 导入。
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/application/answer_bank_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/features/settings/answer_bank_editor.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/theme/app_theme.dart';

/// 假题库：回一条固定命中。
class _Hit implements AiTransport {
  @override
  Future<AiHttpReply> send(AiHttpRequest request,
          {Duration timeout = const Duration(seconds: 60)}) async =>
      AiHttpReply(
        statusCode: 200,
        body: jsonEncode(<String, Object?>{
          'code': 0,
          'data': <Object?>[
            <String, Object?>{'question': '太阳系中最大的行星', 'answer': 'A'},
          ],
        }),
      );
}

class _Reply {
  const _Reply({required this.model});
  final AnswerBankModel model;
}

Future<_Reply> _openEditor(WidgetTester tester, {AnswerBankClient? client}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final InMemorySecureStore store = InMemorySecureStore();
  final AnswerBankModel model = AnswerBankModel(secure: store);
  await model.load();
  await tester.pumpWidget(ChangeNotifierProvider<AnswerBankModel>.value(
    value: model,
    child: MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () => showAnswerBankEditor(context, client: client),
            child: const Text('新建'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('新建'));
  await tester.pumpAndSettle();
  return _Reply(model: model);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('保存：配置进列表、令牌进系统凭据库', (WidgetTester tester) async {
    final _Reply r = await _openEditor(tester);
    await tester.enterText(
        find.byKey(const ValueKey<String>('bank-name')), '甲库');
    await tester.enterText(find.byKey(const ValueKey<String>('bank-url')),
        'https://bank.example/search');
    await tester.enterText(
        find.byKey(const ValueKey<String>('bank-token')), 'sk-1');

    await tester.tap(find.byKey(const ValueKey<String>('bank-save')));
    await tester.pumpAndSettle();

    expect(find.text('新建'), findsOneWidget, reason: '保存后回到上一页');
    expect(r.model.banks, hasLength(1));
    expect(r.model.banks.single.name, '甲库');
    expect(r.model.banks.single.url, 'https://bank.example/search');
    expect(await r.model.tokenOf(r.model.banks.single.id), 'sk-1');
  });

  testWidgets('测试连通：命中时把示例答案显示出来', (WidgetTester tester) async {
    await _openEditor(tester,
        client: AnswerBankClient(transport: _Hit()));
    await tester.enterText(find.byKey(const ValueKey<String>('bank-url')),
        'https://bank.example/search');
    await tester.tap(find.byKey(const ValueKey<String>('bank-test')));
    await tester.pumpAndSettle();

    expect(find.textContaining('连通正常'), findsOneWidget);
    expect(find.textContaining('太阳系中最大的行星'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bank-note')), findsOneWidget);
  });

  testWidgets('导入 JSON：地址与名称填进表单，提示已导入',
      (WidgetTester tester) async {
    await _openEditor(tester);
    await tester.tap(find.byKey(const ValueKey<String>('bank-import')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('bank-import-text')),
      '{"name":"导入库","url":"https://import.example/q","method":"post"}',
    );
    await tester.tap(find.byKey(const ValueKey<String>('bank-import-confirm')));
    await tester.pumpAndSettle();

    expect(find.text('导入库'), findsOneWidget);
    expect(find.text('https://import.example/q'), findsOneWidget);
    expect(find.textContaining('已导入'), findsOneWidget);
  });

  testWidgets('导入坏 JSON：给出导入失败的提示，表单不动',
      (WidgetTester tester) async {
    await _openEditor(tester);
    await tester.enterText(find.byKey(const ValueKey<String>('bank-url')),
        'https://keep.example/search');
    await tester.tap(find.byKey(const ValueKey<String>('bank-import')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey<String>('bank-import-text')), 'not json');
    await tester.tap(find.byKey(const ValueKey<String>('bank-import-confirm')));
    await tester.pumpAndSettle();

    expect(find.textContaining('导入失败'), findsOneWidget);
    expect(find.text('https://keep.example/search'), findsOneWidget);
  });
}

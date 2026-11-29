import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/settings/ai_answer_section.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/theme/app_theme.dart';

Future<AnswerProfilesModel> _model() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final AnswerProfilesModel model =
      AnswerProfilesModel(secure: InMemorySecureStore());
  await model.load();
  return model;
}

Widget _wrap(AnswerProfilesModel model) => ChangeNotifierProvider<AnswerProfilesModel>.value(
      value: model,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: AiAnswerSection()),
      ),
    );

void main() {
  testWidgets('空状态：提示 + 添加入口', (WidgetTester tester) async {
    final AnswerProfilesModel model = await _model();
    await tester.pumpWidget(_wrap(model));
    expect(find.byKey(const ValueKey<String>('ai-set-empty')), findsOneWidget);
    expect(find.text('添加 AI 配置'), findsOneWidget);
  });

  testWidgets('有配置：显示名称与协议，生效项有对勾', (WidgetTester tester) async {
    final AnswerProfilesModel model = await _model();
    await model.upsert(const AiProfile(
      id: 'p1',
      name: 'DeepSeek 主力',
      protocol: AiProtocol.openai,
      model: 'deepseek-chat',
    ));
    await tester.pumpWidget(_wrap(model));
    expect(find.text('DeepSeek 主力'), findsOneWidget);
    expect(find.textContaining('OpenAI 兼容'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.textContaining('当前生效：DeepSeek 主力'), findsOneWidget);
  });

  testWidgets('点添加打开编辑页', (WidgetTester tester) async {
    final AnswerProfilesModel model = await _model();
    await tester.pumpWidget(_wrap(model));
    await tester.tap(find.text('添加 AI 配置'));
    await tester.pumpAndSettle();
    expect(find.text('新建 AI 配置'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ai-edit-key')), findsOneWidget);
  });
}

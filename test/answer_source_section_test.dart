/// 「学习通 → 答题来源」节：模式可切、查询顺序只读预览、空态有指引。
///
/// 这一节是 2026-12-02 为回答「学习通二级页只有一行」而拆出来的：它把
/// 「这题会问谁、按什么顺序问」摆到学习通组下，只读展示，增删改仍在
/// 「AI 与题库 → 题库答题」。所以这里钉三件事：
///  - 空库时给出去哪加库的指引，不画一条空箭头；
///  - 有库时按 `queryables` 的顺序编号列出，第 1 名就是最先问的；
///  - 模式三档可切且落回模型。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_mode.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/features/settings/answer_source_section.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/theme/app_theme.dart';

Widget _shell(AnswerBankModel model) =>
    ChangeNotifierProvider<AnswerBankModel>.value(
      value: model,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: AnswerSourceSection(showTitle: false),
          ),
        ),
      ),
    );

Future<AnswerBankModel> _model(List<AnswerBankProfile> banks) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final AnswerBankModel model = AnswerBankModel(secure: InMemorySecureStore());
  await model.load();
  for (final AnswerBankProfile p in banks) {
    await model.upsert(p);
  }
  return model;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('空库：给出去哪加库的指引，不画空箭头', (WidgetTester tester) async {
    final AnswerBankModel model = await _model(<AnswerBankProfile>[]);
    await tester.pumpWidget(_shell(model));

    expect(find.byKey(const ValueKey<String>(kAnswerSourceEmptyKey)),
        findsOneWidget);
    expect(find.textContaining('还没有可查的题库'), findsOneWidget);
    expect(find.textContaining('题库答题'), findsOneWidget,
        reason: '空态必须指路，不能只说没有');
    expect(find.byKey(const ValueKey<String>(kAnswerSourceChainKey)), findsNothing);
  });

  testWidgets('有库：优先库排最前，其余按上移后的次序编号',
      (WidgetTester tester) async {
    final AnswerBankModel model = await _model(<AnswerBankProfile>[
      const AnswerBankProfile(id: 'b1', name: '甲库', url: 'http://127.0.0.1:18081/a'),
      const AnswerBankProfile(id: 'b2', name: '乙库', url: 'http://127.0.0.1:18081/b'),
      const AnswerBankProfile(id: 'b3', name: '丙库', url: 'http://127.0.0.1:18081/c'),
    ]);
    // 用真实的「上移」改顺序，不直接塞 order：upsert 会把新库排到队尾，
    // 手写 order 会被它覆盖，那样测的就不是用户走的那条路。
    await model.reorder('b3', -1);
    await tester.pumpWidget(_shell(model));

    final Text chain = tester.widget<Text>(find.descendant(
        of: find.byKey(const ValueKey<String>(kAnswerSourceChainKey)),
        matching: find.byType(Text)));
    // 两条规则同时在页面上：优先库（第一份，activeId）永远第 1 个问；
    // 其余按上移后的 order 排。编号就是询问次序。
    expect(chain.data, '1. 甲库 → 2. 丙库 → 3. 乙库',
        reason: '优先库最前，其余按上移结果');
    expect(find.byKey(const ValueKey<String>(kAnswerSourceEmptyKey)),
        findsNothing);
    expect(find.textContaining('命中即停'), findsOneWidget);
  });

  testWidgets('模式三档都能看到，点「仅 AI」切回模型', (WidgetTester tester) async {
    final AnswerBankModel model = await _model(<AnswerBankProfile>[
      const AnswerBankProfile(id: 'b1', name: '甲库', url: 'http://x/a'),
    ]);
    expect(model.mode, AnswerMode.bankThenAi, reason: '默认题库 + AI 兜底');
    await tester.pumpWidget(_shell(model));

    for (final AnswerMode m in AnswerMode.values) {
      expect(find.byKey(ValueKey<String>('bank-mode-${m.name}')),
          findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey<String>('bank-mode-aiOnly')));
    await tester.pumpAndSettle();
    expect(model.mode, AnswerMode.aiOnly);
    expect(tester.takeException(), isNull);
  });
}

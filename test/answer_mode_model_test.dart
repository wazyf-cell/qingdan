/// 答题来源三模式：一份真值 + 旧布尔开关的迁移。
///
/// 以前是「有没有题库」×「AI 兜底开关」推出来的隐式行为，两个开关各存一份。
/// 现在只存 [AnswerBankModel.mode]，`aiFallback` 是它的只读视图——这里钉住这一点。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_mode.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/sync/secure_store.dart';

Future<AnswerBankModel> _load() async {
  final AnswerBankModel m = AnswerBankModel(secure: InMemorySecureStore());
  await m.load();
  return m;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('默认是「题库 + AI 兜底」', () async {
    final AnswerBankModel m = await _load();
    expect(m.mode, AnswerMode.bankThenAi);
    expect(m.aiFallback, isTrue);
  });

  test('选模式会落盘，重启后仍是同一档', () async {
    final AnswerBankModel first = await _load();
    await first.setMode(AnswerMode.aiOnly);
    expect(first.mode, AnswerMode.aiOnly);

    final AnswerBankModel second = await _load();
    expect(second.mode, AnswerMode.aiOnly);
    expect(second.aiFallback, isFalse, reason: '只有题库 + AI 才算兜底开着');
  });

  test('旧键迁移：没有 mode 键时按旧布尔还原', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AnswerBankModel.kAiFallbackKey: false,
    });
    final AnswerBankModel m = await _load();
    expect(m.mode, AnswerMode.bankOnly);
    expect(m.aiFallback, isFalse);
  });

  test('新键优先于旧键（升级后又回退装旧版再装新版）', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      AnswerBankModel.kAiFallbackKey: false,
      AnswerBankModel.kModeKey: AnswerMode.aiOnly.name,
    });
    final AnswerBankModel m = await _load();
    expect(m.mode, AnswerMode.aiOnly);
  });

  test('旧接口写的是新键，不再写旧键', () async {
    final AnswerBankModel m = await _load();
    await m.setAiFallback(false);
    final SharedPreferences p = await SharedPreferences.getInstance();
    expect(p.getString(AnswerBankModel.kModeKey), AnswerMode.bankOnly.name);
    expect(p.getBool(AnswerBankModel.kAiFallbackKey), isNull);
  });

  test('未知模式名一律回到默认档', () {
    expect(AnswerMode.fromName('nope'), AnswerMode.bankThenAi);
    expect(AnswerMode.fromName(null), AnswerMode.bankThenAi);
  });
}

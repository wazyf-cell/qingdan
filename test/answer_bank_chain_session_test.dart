/// 会话层接线：10 个库走查询链——首批三个并行、命中即停、状态回传、
/// 整场错误只弹一次。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/application/answer_bank_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_chain.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_session.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_types.dart';
import 'package:qingdan/features/settings/answer_bank_model.dart';
import 'package:qingdan/features/settings/answer_profiles_model.dart';
import 'package:qingdan/sync/secure_store.dart';

class _Bridge implements AnswerPageBridge {
  @override
  Future<String?> extract() async => '[]';
  @override
  Future<String?> fillOne(Map<String, Object?> payload) async => '{"ok":true}';
  @override
  Future<String?> clearOne(String qid) async => '{"ok":true}';
  @override
  Future<void> reveal(String qid, {String scope = ''}) async {}
}

const QuestionSnapshot _planet = QuestionSnapshot(
  index: 1,
  qid: '101',
  type: AnswerQuestionType.single,
  stem: '太阳系中体积最大的行星是？',
  options: <AnswerOption>[
    AnswerOption(letter: 'A', text: '木星'),
    AnswerOption(letter: 'B', text: '土星'),
  ],
);

/// 十个库的假题库：命中 [hitUrl] 就回答案，其余回空；记录并发峰值。
class _TenBanks implements AiTransport {
  _TenBanks({this.hitUrl});

  final String? hitUrl;
  final List<String> seen = <String>[];
  int running = 0;
  int peak = 0;

  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) async {
    final String url = request.url.toString();
    seen.add(url);
    running++;
    if (running > peak) peak = running;
    await Future<void>.delayed(const Duration(milliseconds: 15));
    running--;
    final bool hit = url == hitUrl;
    return AiHttpReply(
      statusCode: 200,
      body: jsonEncode(<String, Object?>{
        'code': 0,
        'data': hit
            ? <Object?>[
                <String, Object?>{
                  'question': '太阳系中体积最大的行星是？',
                  'answer': 'A',
                },
              ]
            : const <Object?>[],
      }),
    );
  }
}

/// 每个库回不同答案：按完整 URL 查表，空串 = 没收录。
class _AnswerByUrl implements AiTransport {
  _AnswerByUrl(this.answers);

  final Map<String, String> answers;
  final List<String> seen = <String>[];

  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) async {
    final String url = request.url.toString();
    seen.add(url);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final String answer = answers[url] ?? '';
    return AiHttpReply(
      statusCode: 200,
      body: jsonEncode(<String, Object?>{
        'code': 0,
        'data': answer.isEmpty
            ? const <Object?>[]
            : <Object?>[
                <String, Object?>{
                  'question': '太阳系中体积最大的行星是？',
                  'answer': answer,
                },
              ],
      }),
    );
  }
}

/// 十个库全挂。
class _AllDown implements AiTransport {
  int calls = 0;
  @override
  Future<AiHttpReply> send(AiHttpRequest request,
      {Duration timeout = const Duration(seconds: 60)}) async {
    calls++;
    throw Exception('connect failed');
  }
}

Future<AnswerBankModel> _tenBanks() async {
  final AnswerBankModel banks = AnswerBankModel(secure: InMemorySecureStore());
  await banks.load();
  for (int i = 1; i <= 10; i++) {
    await banks.upsert(AnswerBankProfile(
      id: 'b$i',
      name: '第$i库',
      url: 'http://127.0.0.1:1/b$i',
    ));
  }
  return banks;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('10 个库：首批三个并行，第二个命中就停，状态按配置顺序回传', () async {
    final AnswerBankModel banks = await _tenBanks();
    final _TenBanks transport = _TenBanks(hitUrl: 'http://127.0.0.1:1/b2');
    final List<String> errors = <String>[];
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: AnswerProfilesModel(secure: InMemorySecureStore()),
      banks: banks,
      bridge: _Bridge(),
      bankClient: AnswerBankClient(transport: transport),
      onBankError: errors.add,
    );

    final QuestionAnswer? answer = await setup.controller!.bank!(_planet);
    expect(answer, isNotNull);
    expect(answer!.letters, <String>['A']);
    expect(answer.source, AnswerSourceKind.bank);
    expect(answer.sourceLabel, '第2库');
    expect(transport.peak, 3, reason: '同时最多三个请求在飞');
    expect(transport.seen, hasLength(3), reason: '命中后不再开下一批');
    expect(errors, isEmpty);

    expect(banks.lastReports, hasLength(10));
    expect(banks.lastStateOf('b2'), BankLinkState.hit);
    expect(banks.lastStateOf('b10'), BankLinkState.skipped);
  });

  test('10 个库全挂：整场只弹一次错误，状态点标满报错', () async {
    final AnswerBankModel banks = await _tenBanks();
    final _AllDown transport = _AllDown();
    final List<String> errors = <String>[];
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: AnswerProfilesModel(secure: InMemorySecureStore()),
      banks: banks,
      bridge: _Bridge(),
      bankClient: AnswerBankClient(transport: transport),
      onBankError: errors.add,
    );

    expect(await setup.controller!.bank!(_planet), isNull);
    expect(await setup.controller!.bank!(_planet), isNull);
    expect(errors, hasLength(1), reason: '10 条报错逐个弹没法看');
    expect(errors.single, startsWith('第1库：'));
    expect(transport.calls, greaterThanOrEqualTo(6),
        reason: '两题各自至少跑满首批三个');
    expect(
      banks.lastReports.every((BankLinkReport r) => r.state == BankLinkState.error),
      isTrue,
    );
  });

  test('首个库命中但过不了题型校验：不掐链，后面还有正确答案的库照样查', () async {
    // 真机口径：单选回「以上都对」这种提示语，旧代码在「非空命中」就停链，
    // 第 4 库的正确答案永远查不到，只能无谓地落 AI。
    final AnswerBankModel banks = await _tenBanks();
    final _AnswerByUrl transport = _AnswerByUrl(<String, String>{
      'http://127.0.0.1:1/b1': '以上都对',
      'http://127.0.0.1:1/b4': 'A',
    });
    final List<String> errors = <String>[];
    final AnswerSessionSetup setup = await buildAnswerSession(
      profiles: AnswerProfilesModel(secure: InMemorySecureStore()),
      banks: banks,
      bridge: _Bridge(),
      bankClient: AnswerBankClient(transport: transport),
      onBankError: errors.add,
    );

    final QuestionAnswer? answer = await setup.controller!.bank!(_planet);
    expect(answer, isNotNull);
    expect(answer!.letters, <String>['A']);
    expect(answer.source, AnswerSourceKind.bank);
    expect(answer.sourceLabel, '第4库');
    expect(transport.seen, hasLength(6),
        reason: '前一批三个都没通过校验，接着查第二批');
    expect(banks.lastStateOf('b1'), BankLinkState.empty);
    expect(banks.lastStateOf('b4'), BankLinkState.hit);
    expect(errors.length, lessThanOrEqualTo(1),
        reason: '「命中但答案对不上题型」整场只说一次');
  });
}

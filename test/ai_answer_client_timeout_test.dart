import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';

const String _okBody = '{"choices":[{"message":{"content":"A"}}],'
    '"usage":{"prompt_tokens":3,"completion_tokens":1}}';

/// 假传输：脚本里每项是「超时」或一个状态码。
class _FakeTransport implements AiTransport {
  _FakeTransport(this.script);

  final List<Object> script;
  final List<Duration> timeouts = <Duration>[];
  int calls = 0;

  @override
  Future<AiHttpReply> send(AiHttpRequest request, {Duration? timeout}) async {
    timeouts.add(timeout ?? Duration.zero);
    // 脚本用尽后一直接着最后一项，方便写「一直失败」的用例。
    final Object step = script.isEmpty
        ? 200
        : script[calls < script.length ? calls : script.length - 1];
    calls++;
    if (step == 'timeout') {
      throw TimeoutException('模拟超时');
    }
    final int code = step as int;
    return AiHttpReply(
      statusCode: code,
      body: code == 200 ? _okBody : '{"error":"x"}',
    );
  }
}

const AiProfile _profile = AiProfile(
  id: 'p',
  name: 'test',
  protocol: AiProtocol.openai,
  model: 'm',
);

AiChatRequest _req() => const AiChatRequest(
      profile: _profile,
      system: 's',
      userText: 'u',
    );

AiAnswerClient _client(_FakeTransport t, List<Duration> slept) =>
    AiAnswerClient(transport: t, sleep: (Duration d) async => slept.add(d));

void main() {
  test('单次请求上限是 45 秒', () {
    expect(AiAnswerClient.kChatTimeout, const Duration(seconds: 45));
  });

  test('超时只补一次，且不退避', () async {
    final _FakeTransport t = _FakeTransport(<Object>['timeout']);
    final List<Duration> slept = <Duration>[];
    await expectLater(
      _client(t, slept).complete(_req()),
      throwsA(isA<AiAnswerException>().having(
        (AiAnswerException e) => e.message,
        'message',
        contains('请求超时'),
      )),
    );
    // 第一次 + 补一次 = 2 次；超时路径不进退避。
    expect(t.calls, 2);
    expect(slept, isEmpty);
    expect(
      t.timeouts.every((Duration d) => d == const Duration(seconds: 45)),
      isTrue,
    );
  });

  test('超时一次后成功：两次调用就把答案拿回来', () async {
    final _FakeTransport t = _FakeTransport(<Object>['timeout', 200]);
    final AiAnswerClient c = _client(t, <Duration>[]);
    final AiAnswerResult r = await c.complete(_req());
    expect(r.answer, 'A');
    expect(t.calls, 2);
  });

  test('5xx 仍按退避重试（与超时分开计）', () async {
    final _FakeTransport t = _FakeTransport(<Object>[503]);
    final List<Duration> slept = <Duration>[];
    await expectLater(
      _client(t, slept).complete(_req()),
      throwsA(isA<AiAnswerException>()),
    );
    expect(t.calls, 4); // 第一次 + 3 次重试
    expect(slept, AiAnswerClient.kBackoff);
  });
}

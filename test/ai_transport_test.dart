/// 传输层的线上行为：POST 必须带 Content-Length，不能退化成 chunked。
///
/// 起因（2026-11-30 真机验收）：dart:io 默认用 chunked 发请求体，只读
/// `Content-Length` 的服务端拿到空 body，题库那边表现为「一条都没命中」，
/// 客户端又静默回落 AI，整场作答全标 AI —— 排查了两轮才定位。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';

void main() {
  test('POST 带 Content-Length，请求体完整到达', () async {
    final HttpServer server =
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    int? seenLength;
    String? seenBody;
    final Future<void> served = server.first.then((HttpRequest req) async {
      seenLength = req.contentLength;
      seenBody = await utf8.decoder.bind(req).join();
      req.response.statusCode = 200;
      req.response.write('{"ok":true}');
      await req.response.close();
    });

    final AiHttpReply reply = await IoAiTransport().send(AiHttpRequest(
      url: Uri.parse('http://127.0.0.1:${server.port}/search'),
      headers: const <String, String>{'Content-Type': 'application/json'},
      body: const <String, Object?>{'question': '太阳系中体积最大的行星是？'},
    ));
    await served;

    expect(reply.statusCode, 200);
    expect(seenLength, isNotNull);
    expect(seenLength, greaterThan(0));
    expect(jsonDecode(seenBody!),
        <String, Object?>{'question': '太阳系中体积最大的行星是？'});
  });
}

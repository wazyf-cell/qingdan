/// 题库查询（脚本源）：按 `answererWrapper` 契约发一次请求，解析命中列表。
///
/// 传输层复用 AI 那条 [AiTransport]（dart:io + 假实现注入），不引入新依赖；
/// 错误串只带状态码与异常类型，不把令牌拼进去。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_models.dart';

import 'ai_answer_client.dart' show AiHttpReply, AiTransport, IoAiTransport;

/// 一次查询的结果：命中列表，或一条可直接展示的错误。
class BankSearchResult {
  const BankSearchResult({this.hits = const <BankHit>[], this.error, this.notice});

  final List<BankHit> hits;
  final String? error;

  /// 题库自己说明了「为什么没答案」（凭证为空、次数用完…），但没给可用答案。
  /// 只用于展示，不会被当成答案；也说明这次请求是通的。
  final String? notice;

  bool get hasError => error != null;
  bool get isEmpty => hits.isEmpty;
}

/// 内置的连通测试题：题库能回一条答案就算通。
const QuestionSnapshot kBankProbeQuestion = QuestionSnapshot(
  index: 1,
  qid: 'probe',
  type: AnswerQuestionType.single,
  stem: '1 + 1 等于几',
  options: <AnswerOption>[
    AnswerOption(letter: 'A', text: '1'),
    AnswerOption(letter: 'B', text: '2'),
    AnswerOption(letter: 'C', text: '3'),
    AnswerOption(letter: 'D', text: '4'),
  ],
);

class AnswerBankClient {
  AnswerBankClient({AiTransport? transport})
      : _transport = transport ?? IoAiTransport();

  final AiTransport _transport;

  /// 查一道题。网络/状态码/结构错误都收成 [BankSearchResult.error]，
  /// 由调用方决定「降级到 AI」还是「记失败」。
  ///
  /// [timeout] 默认 6 秒：题库链会一次挂好几个源，等满 20 秒会把整卷拖死。
  Future<BankSearchResult> search(
      AnswerBankProfile p, String token, QuestionSnapshot q,
      {Duration timeout = const Duration(seconds: 6)}) async {
    final bool isGet = p.method.toUpperCase() == 'GET';
    // GET 不带请求体，题干只能落在 URL 占位符里。
    final String raw = isGet ? renderBankUrl(p, q, token: token) : p.url.trim();
    if (raw.isEmpty) return const BankSearchResult(error: '题库地址为空');
    final Uri? uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme) {
      return const BankSearchResult(error: '题库地址不是合法 URL');
    }
    final bool form = p.contentType == 'form';
    final Map<String, String> headers = <String, String>{
      // 题库强制要求的额外头（万能的 `plat`、题库海的 `v`）先铺底，
      // 下面两行再按本应用自己的约定覆盖，避免用户把 Content-Type 写错。
      ...p.extraHeaders,
      'Content-Type':
          form ? 'application/x-www-form-urlencoded' : 'application/json',
    };
    final String headerName = p.authHeader.trim();
    if (headerName.isNotEmpty && token.trim().isNotEmpty) {
      // 令牌原样发出：是否带 `Bearer ` 前缀由用户在令牌里写清，不做二次包装。
      headers[headerName] = token.trim();
    }
    final AiHttpRequest request = AiHttpRequest(
      url: uri,
      method: isGet ? 'GET' : 'POST',
      headers: headers,
      body: (isGet || form) ? const <String, Object?>{} : renderBankBody(p, q, token: token),
      // 表单型题库走 [renderBankFormBody]：原样发 `question=...`，不再 JSON 编码。
      formBody: isGet || !form ? null : renderBankFormBody(p, q, token: token),
    );
    try {
      final AiHttpReply reply = await _transport.send(request, timeout: timeout);
      if (reply.statusCode < 200 || reply.statusCode >= 300) {
        return BankSearchResult(error: '题库返回 ${reply.statusCode}');
      }
      final Object? json = jsonDecode(reply.body);
      final List<BankHit> hits = parseBankHits(json, p);
      if (hits.isNotEmpty) return BankSearchResult(hits: hits);
      final String why = bankErrorText(json, p);
      return BankSearchResult(notice: why.isEmpty ? null : why);
    } on TimeoutException {
      final int sec = timeout.inSeconds;
      return BankSearchResult(error: '题库超时（$sec 秒没响应）');
    } on SocketException {
      return const BankSearchResult(error: '连不上题库（域名、端口或网络不通）');
    } on FormatException {
      return const BankSearchResult(error: '题库响应不是 JSON');
    } on Exception catch (e) {
      return BankSearchResult(error: '题库请求失败：${e.runtimeType}');
    }
  }

  /// 连通测试：用内置测试题打一发，返回原文或错误。
  Future<BankSearchResult> probe(AnswerBankProfile p, String token) =>
      search(p, token, kBankProbeQuestion);
}

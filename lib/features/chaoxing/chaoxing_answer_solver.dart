/// 单题求解：题库优先、AI 兜底（M7.1）。
///
/// 从编排里拆出来，一是守住 300 行，二是「一道题怎么变成答案」这件事
/// 与「怎么并发、怎么填、怎么收尾」分开，两边都能单独测。
///
/// 批量通道（M7.4）走同一个类：[solveBatch] 一次问十题，模型漏掉或答坏的
/// 那几题**逐题降级**重问——批量是加速手段，不是新的失败来源。
library;

import 'dart:convert';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_batch_prompts.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/domain/answer_prompts.dart';

import 'chaoxing_answer_types.dart';

/// 一题的答案与它花掉的 token。
class Answered {
  const Answered({
    required this.answer,
    required this.inputTokens,
    required this.outputTokens,
  });

  final QuestionAnswer answer;
  final int inputTokens;
  final int outputTokens;
}

class AnswerSolver {
  AnswerSolver({
    this.client,
    this.profile,
    this.apiKey = '',
    this.bank,
    this.imageFetcher,
    this.onSolved,
  });

  /// AI 通道；只查题库时可为空（此时未命中直接记失败，不发假请求）。
  final AiAnswerClient? client;
  final AiProfile? profile;
  final String apiKey;

  /// 题库（脚本源）查询；null = 未配置题库。命中即用，未命中走 AI。
  final BankLookup? bank;

  /// 把题内图片 URL 抓成 data URL；返回 null 表示取不到（跳过该图）。
  final Future<String?> Function(String url)? imageFetcher;

  /// 每解出一题就回调一次。
  ///
  /// 存在的理由只有一个：顶栏要显示「求解 12/49 · 夹具库」里那个来源名。
  /// `onProgress(done, total)` 的签名被测试逐字钉住，塞不进第三个参数，
  /// 所以来源走这条独立通道，不污染进度回调的契约。
  final void Function(QuestionAnswer answer)? onSolved;

  Future<Answered> solve(QuestionSnapshot q) async {
    final Answered? hit = await bankSolve(q);
    final Answered out = hit ?? await aiSolve(q);
    onSolved?.call(out.answer);
    return out;
  }

  /// 题库一问：命中返回答案，未命中 / 不可用返回 null（AI 兜底还在）。
  ///
  /// 主观题（简答 / 论述 / 名词解释）**一次请求都不发**：题库对成段论述几乎
  /// 只会回一句错误提示或一句干瘪的话，问它纯属浪费配额和 6 秒超时（M7.5 Q3）。
  Future<Answered?> bankSolve(QuestionSnapshot q) async {
    if (q.subjective) return null;
    final BankLookup? lookup = bank;
    if (lookup == null) return null;
    try {
      final QuestionAnswer? hit = await lookup(q);
      if (hit != null && !hit.isFailure) {
        return Answered(
            answer: hit.withSource(AnswerSourceKind.bank),
            inputTokens: 0,
            outputTokens: 0);
      }
    } on Exception {
      // 落到 AI 分支。
    }
    return null;
  }

  /// 单题问模型。
  Future<Answered> aiSolve(QuestionSnapshot q) async {
    final AiAnswerClient? ai = client;
    final AiProfile? p = profile;
    if (ai == null || p == null) {
      return Answered(
        // 这条失败没走 AI（题库模式没开兜底），来源如实标「未命中」，
        // 否则汇总条会把它算进「AI N」。
        answer: QuestionAnswer.failure(
                q.index, q.qid, '题库未命中，且没有配置 AI 兜底')
            .withSource(AnswerSourceKind.none),
        inputTokens: 0,
        outputTokens: 0,
      );
    }
    try {
      final List<String> images = <String>[];
      final Future<String?> Function(String)? fetcher = imageFetcher;
      if (fetcher != null) {
        for (final String url in q.imageUrls) {
          try {
            final String? data = await fetcher(url);
            if (data != null) images.add(data);
          } on Exception {
            // 单张图取不到就跳过，不让一张图拖垮整题。
          }
        }
      }
      final AiAnswerResult r = await ai.complete(AiChatRequest(
        profile: p,
        system: kAnswerSystemPrompt,
        userText: buildAnswerPrompt(q),
        imageDataUrls: images,
        jsonMode: true,
        apiKey: apiKey,
      ));
      return Answered(
        answer: parseAnswer(q, r.answer),
        inputTokens: r.inputTokens,
        outputTokens: r.outputTokens,
      );
    } on AiAnswerException catch (e) {
      return Answered(
        answer: QuestionAnswer.failure(q.index, q.qid, e.message),
        inputTokens: 0,
        outputTokens: 0,
      );
    } on Exception catch (e) {
      // 网络/编码等非 AI 层异常也只算本题失败，不让整轮中断。
      return Answered(
        answer: QuestionAnswer.failure(q.index, q.qid, '请求异常：$e'),
        inputTokens: 0,
        outputTokens: 0,
      );
    }
  }

  /// 批量求解：题库先行，剩下的合成 [kAnswerBatchSize] 题一次请求。
  ///
  /// 不参与批量的题：带图的题（一次请求塞十张图 token 与出错面都翻倍），
  /// 以及批量回复里漏掉/答坏的题——这些一律退回 [aiSolve] 单题重问。
  /// 返回与 [qs] 等长，顺序一一对应，**永不返回更短的列表**。
  Future<List<Answered>> solveBatch(List<QuestionSnapshot> qs) async {
    final List<Answered?> out = List<Answered?>.filled(qs.length, null);
    final List<int> todo = <int>[];
    for (int i = 0; i < qs.length; i++) {
      final Answered? hit = await bankSolve(qs[i]);
      if (hit != null) {
        out[i] = hit;
      } else {
        todo.add(i);
      }
    }
    if (todo.isNotEmpty) {
      await _aiBatchInto(qs, todo, out);
    }
    final List<Answered> done = <Answered>[];
    for (int i = 0; i < qs.length; i++) {
      final Answered a = out[i] ?? await aiSolve(qs[i]);
      onSolved?.call(a.answer);
      done.add(a);
    }
    return done;
  }

  /// 把 [todo] 里的题合成若干次请求，解出来的写回 [out]。
  Future<void> _aiBatchInto(List<QuestionSnapshot> qs, List<int> todo,
      List<Answered?> out) async {
    final AiAnswerClient? ai = client;
    final AiProfile? p = profile;
    if (ai == null || p == null) return;
    final List<int> plain = <int>[
      for (final int i in todo)
        if (qs[i].imageUrls.isEmpty) i,
    ];
    for (int start = 0; start < plain.length; start += kAnswerBatchSize) {
      final int end = start + kAnswerBatchSize > plain.length
          ? plain.length
          : start + kAnswerBatchSize;
      final List<int> chunk = plain.sublist(start, end);
      final List<QuestionSnapshot> sub = <QuestionSnapshot>[
        for (final int i in chunk) qs[i],
      ];
      try {
        final AiAnswerResult r = await ai.complete(AiChatRequest(
          profile: p,
          system: kAnswerSystemPrompt,
          userText: buildBatchAnswerPrompt(sub),
          jsonMode: true,
          apiKey: apiKey,
        ));
        final List<QuestionAnswer?> got = parseBatchAnswers(sub, r.answer);
        // token 记账：这一批的总量摊到解出来的每一题上，总数才对得上。
        final int solved = got.where((QuestionAnswer? a) => a != null).length;
        final int inEach = solved == 0 ? 0 : r.inputTokens ~/ solved;
        final int outEach = solved == 0 ? 0 : r.outputTokens ~/ solved;
        for (int k = 0; k < chunk.length; k++) {
          final QuestionAnswer? a = got[k];
          if (a == null) continue; // 留给逐题降级
          out[chunk[k]] = Answered(
              answer: a, inputTokens: inEach, outputTokens: outEach);
        }
      } on Exception {
        // 整批失败（超时/限流/解析）不记账：这一批全部走逐题降级。
      }
    }
  }

  static String jsType(AnswerQuestionType t) => switch (t) {
        AnswerQuestionType.blank => 'blank',
        AnswerQuestionType.multiple => 'multiple',
        _ => 'single',
      };

  static Map<String, Object?>? decode(String? raw) {
    if (raw == null) return null;
    final Object? d = jsonDecode(raw);
    return d is Map ? d.cast<String, Object?>() : null;
  }
}

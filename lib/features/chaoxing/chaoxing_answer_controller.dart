/// 答题会话编排：提取 → 并发请求 AI → 串行填写 → 汇总（M7.1）。
///
/// 并发只用于「问模型」，填写一律串行——学习通考试预览的保存是全局单把手，
/// 并发填会互相 abort（MultiAI 实测坑）。UI 只读本类的结果，不碰 WebView 细节。
library;

import 'dart:convert';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/domain/answer_prompts.dart';

import 'chaoxing_answer_types.dart';

export 'chaoxing_answer_types.dart';

class AnswerController {
  AnswerController({
    required this.client,
    required this.profile,
    required this.apiKey,
    required this.bridge,
    this.imageFetcher,
    this.concurrency = 2,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AiAnswerClient client;
  final AiProfile profile;
  final String apiKey;
  final AnswerPageBridge bridge;

  /// 把题内图片 URL 抓成 data URL；返回 null 表示取不到（跳过该图）。
  final Future<String?> Function(String url)? imageFetcher;

  final int concurrency;
  final DateTime Function() _clock;

  /// 跑完整流程。`[onProgress]` 回调（已完成识别数 / 总题数）。
  Future<AnswerRunResult> run({void Function(int done, int total)? onProgress}) async {
    final DateTime startedAt = _clock();
    final List<QuestionSnapshot> questions = await _extractQuestions();
    final int total = questions.length;
    final List<QuestionAnswer?> answers =
        List<QuestionAnswer?>.filled(total, null, growable: true);
    final List<(int, int)> tokens =
        List<(int, int)>.filled(total, (0, 0), growable: true);

    int done = 0;
    int next = 0;
    Future<void> worker() async {
      while (true) {
        final int i = next++;
        if (i >= total) return;
        final _Answered a = await _answerOne(questions[i]);
        answers[i] = a.answer;
        tokens[i] = (a.inputTokens, a.outputTokens);
        done++;
        onProgress?.call(done, total);
      }
    }

    final int workers =
        concurrency < 1 ? 1 : (concurrency > 4 ? 4 : concurrency);
    await Future.wait(<Future<void>>[
      for (int w = 0; w < workers; w++) worker(),
    ]);

    // 串行填写：按列表位置取题，不拿答案里的 index 反查——提取序号可能不连续，
    // 用 `questions[a.index - 1]` 会错位甚至越界。
    final List<String> fillErrors = <String>[];
    for (int i = 0; i < total; i++) {
      final QuestionAnswer? a = answers[i];
      if (a == null || a.isFailure) continue;
      final QuestionSnapshot q = questions[i];
      final Map<String, Object?> payload = <String, Object?>{
        'qid': q.qid,
        'scope': q.scope,
        'type': _jsType(q.type),
        'letters': a.letters,
        'blanks': a.blanks,
      };
      String? error;
      try {
        final Map<String, Object?>? res = _decode(await bridge.fillOne(payload));
        if (res == null || res['ok'] != true) {
          error = '第 ${q.index} 题填写失败：${res?['detail'] ?? '页面无响应'}';
        }
      } on Exception catch (e) {
        error = '第 ${q.index} 题填写异常：$e';
      }
      if (error != null) {
        fillErrors.add(error);
        answers[i] = a.withError(error);
      }
    }

    // 三类计数互斥且严格覆盖全部题：失败（识别或填写）> 待确认 > 成功。
    final List<QuestionAnswer> finalAnswers = <QuestionAnswer>[];
    int succeeded = 0;
    int pending = 0;
    int failed = 0;
    for (int i = 0; i < total; i++) {
      final QuestionAnswer a = answers[i] ??
          QuestionAnswer.failure(i + 1, questions[i].qid, '未处理');
      finalAnswers.add(a);
      if (a.isFailure) {
        failed++;
      } else if (a.isLowConfidence) {
        pending++;
      } else {
        succeeded++;
      }
    }

    final int inTok =
        tokens.fold<int>(0, (int sum, (int, int) t) => sum + t.$1);
    final int outTok =
        tokens.fold<int>(0, (int sum, (int, int) t) => sum + t.$2);

    return AnswerRunResult(
      questions: questions,
      answers: finalAnswers,
      summary: AnswerSessionSummary(
        total: total,
        succeeded: succeeded,
        pending: pending,
        failed: failed,
        inputTokens: inTok,
        outputTokens: outTok,
        startedAt: startedAt,
        finishedAt: _clock(),
      ),
      fillErrors: fillErrors,
    );
  }

  /// 清空已填内容（「清空重答」用）。逐题串行——保存是全局单把手，
  /// 并发清空会互相 abort。单题失败只记录，不中断其余题。
  Future<AnswerClearResult> clearAll(List<QuestionSnapshot> questions) async {
    int cleared = 0;
    final List<String> errors = <String>[];
    for (final QuestionSnapshot q in questions) {
      String? error;
      try {
        final Map<String, Object?>? res = _decode(await bridge.clearOne(q.qid));
        if (res == null || res['ok'] != true) {
          error = '第 ${q.index} 题清空失败：${res?['detail'] ?? '页面无响应'}';
        } else {
          final Object? n = res['clicked'];
          final Object? b = res['cleared'];
          final int count = ((n is num ? n.toInt() : 0) +
              (b is num ? b.toInt() : 0));
          if (count > 0) cleared++;
        }
      } on Exception catch (e) {
        error = '第 ${q.index} 题清空异常：$e';
      }
      if (error != null) errors.add(error);
    }
    return AnswerClearResult(cleared: cleared, errors: errors);
  }

  Future<List<QuestionSnapshot>> _extractQuestions() async {
    final String? raw = await bridge.extract();
    if (raw == null) return const <QuestionSnapshot>[];
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      // 页面没加载完 / 不在题目页时脚本可能拿到非 JSON：当作「没有题目」，
      // 由上层提示用户，而不是把异常抛到 UI 崩掉整页。
      return const <QuestionSnapshot>[];
    }
    if (decoded is! List) return const <QuestionSnapshot>[];
    final List<QuestionSnapshot> out = <QuestionSnapshot>[];
    for (final Object? e in decoded) {
      if (e is! Map) continue;
      final Map<String, Object?> m = e.cast<String, Object?>();
      final List<AnswerOption> options = <AnswerOption>[
        for (final Object? o in (m['options'] as List? ?? const <Object?>[]))
          if (o is Map)
            AnswerOption(
              letter: (o['letter'] ?? '').toString(),
              text: (o['text'] ?? '').toString(),
            ),
      ];
      out.add(QuestionSnapshot(
        index: (m['index'] as num?)?.toInt() ?? out.length + 1,
        qid: (m['qid'] ?? '').toString(),
        scope: (m['scope'] ?? '').toString(),
        type: AnswerQuestionType.fromChaoxing((m['type'] ?? '').toString()),
        stem: (m['stem'] ?? '').toString(),
        options: options,
        imageUrls: <String>[
          for (final Object? u in (m['images'] as List? ?? const <Object?>[]))
            if (u != null) u.toString(),
        ],
      ));
    }
    return out;
  }

  Future<_Answered> _answerOne(QuestionSnapshot q) async {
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
      final AiAnswerResult r = await client.complete(AiChatRequest(
        profile: profile,
        system: kAnswerSystemPrompt,
        userText: buildAnswerPrompt(q),
        imageDataUrls: images,
        jsonMode: true,
        apiKey: apiKey,
      ));
      return _Answered(
        answer: parseAnswer(q, r.answer),
        inputTokens: r.inputTokens,
        outputTokens: r.outputTokens,
      );
    } on AiAnswerException catch (e) {
      return _Answered(
        answer: QuestionAnswer.failure(q.index, q.qid, e.message),
        inputTokens: 0,
        outputTokens: 0,
      );
    } on Exception catch (e) {
      // 网络/编码等非 AI 层异常也只算本题失败，不让整轮中断。
      return _Answered(
        answer: QuestionAnswer.failure(q.index, q.qid, '请求异常：$e'),
        inputTokens: 0,
        outputTokens: 0,
      );
    }
  }

  static String _jsType(AnswerQuestionType t) => switch (t) {
        AnswerQuestionType.blank => 'blank',
        AnswerQuestionType.multiple => 'multiple',
        _ => 'single',
      };

  static Map<String, Object?>? _decode(String? raw) {
    if (raw == null) return null;
    final Object? d = jsonDecode(raw);
    return d is Map ? d.cast<String, Object?>() : null;
  }
}

class _Answered {
  const _Answered({
    required this.answer,
    required this.inputTokens,
    required this.outputTokens,
  });

  final QuestionAnswer answer;
  final int inputTokens;
  final int outputTokens;
}

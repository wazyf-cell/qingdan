/// M7.1 AI 答题的纯数据模型（无 IO，可单测）：只描述「一道题长什么样、一个答案长
/// 什么样」，不关心 DOM、不关心 HTTP，也不碰 Flutter。
library;

import 'ai_local_host.dart';

// 汇总单列一份：本文件守 300 行。
export 'answer_session_summary.dart';

/// 支持的三种协议。UI 上按这个名字展示，序列化也用它。
enum AiProtocol {
  openai('OpenAI 兼容'),
  anthropic('Anthropic'),
  gemini('Gemini');

  const AiProtocol(this.label);

  final String label;

  static AiProtocol fromName(String? name) => AiProtocol.values.firstWhere(
        (AiProtocol p) => p.name == name,
        orElse: () => AiProtocol.openai,
      );
}

/// 一份 AI 配置。**Key 不在这里**——只存一个系统凭据库里的键名引用，
/// 真正的 Key 由 `AnswerProfileStore` 读写 `SecureStore`。
class AiProfile {
  const AiProfile({
    required this.id,
    required this.name,
    required this.protocol,
    required this.model,
    this.baseUrl = '',
    this.temperature = 0,
  });

  final String id;
  final String name;
  final AiProtocol protocol;

  /// 手动输入的模型名，如 `deepseek-chat` / `claude-sonnet-5-5` / `gemini-2.5-pro`。
  final String model;

  /// 留空 = 用协议默认地址（见 [defaultBaseUrl]）。
  final String baseUrl;

  /// 客观题默认 0，不发散。
  final double temperature;

  /// 协议默认基址（不带结尾斜杠）。
  String get resolvedBaseUrl {
    final String trimmed = baseUrl.trim();
    if (trimmed.isEmpty) return defaultBaseUrl(protocol);
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  /// 系统凭据库里本配置的 Key 键名。
  String get keyRef => 'answer.ai.$id.key';

  /// 基址指本机/局域网时可以不带 Key（见 [isLocalBaseUrl]）。自建中转、one-api、
  /// ollama、`adb reverse` 出来的端口普遍不校验鉴权；云服务地址仍要求填 Key。
  bool get allowsEmptyKey => isLocalBaseUrl(resolvedBaseUrl);

  AiProfile copyWith({
    String? name,
    AiProtocol? protocol,
    String? model,
    String? baseUrl,
    double? temperature,
  }) =>
      AiProfile(
        id: id,
        name: name ?? this.name,
        protocol: protocol ?? this.protocol,
        model: model ?? this.model,
        baseUrl: baseUrl ?? this.baseUrl,
        temperature: temperature ?? this.temperature,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'protocol': protocol.name,
        'model': model,
        'baseUrl': baseUrl,
        'temperature': temperature,
      };

  static AiProfile fromJson(Map<String, Object?> json) => AiProfile(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        protocol: AiProtocol.fromName(json['protocol'] as String?),
        model: (json['model'] as String?) ?? '',
        baseUrl: (json['baseUrl'] as String?) ?? '',
        temperature: (json['temperature'] as num?)?.toDouble() ?? 0,
      );

  static String defaultBaseUrl(AiProtocol p) => switch (p) {
        AiProtocol.openai => 'https://api.openai.com/v1',
        AiProtocol.anthropic => 'https://api.anthropic.com',
        AiProtocol.gemini => 'https://generativelanguage.googleapis.com',
      };
}

/// 题型归一后的枚举。复合题的小题按单题处理，不单独建枚举。
enum AnswerQuestionType {
  single('单选题'),
  multiple('多选题'),
  judge('判断题'),
  blank('填空题'),
  unknown('未知题型');

  const AnswerQuestionType(this.label);

  final String label;

  /// 把学习通 `typename` / `typeName` 的中文串归一。
  ///
  /// 复合题 / 共用选项 / 阅读理解都是「一组小题，每题若干选项」，小题按单题处理；
  /// 简答 / 名词解释 / 论述没有独立枚举，走填空通道（原文另行标记为 essay）。
  static const List<String> _blankWords = <String>[
    '填空', '简答', '名词解释', '论述', '辨析', '分析', '主观', '问答'];
  static const List<String> _choiceWords = <String>[
    '单选', '共用', '阅读', '材料', '复合', '组合'];
  static AnswerQuestionType fromChaoxing(String raw) {
    final String s = raw.replaceAll(RegExp(r'\s'), '');
    if (s.contains('多选')) return AnswerQuestionType.multiple;
    if (s.contains('判断')) return AnswerQuestionType.judge;
    if (_blankWords.any(s.contains)) return AnswerQuestionType.blank;
    if (_choiceWords.any(s.contains)) return AnswerQuestionType.single;
    return AnswerQuestionType.unknown;
  }
}

/// 一个选项：显示字母只是渲染产物，匹配一律按 [text]。
class AnswerOption {
  const AnswerOption({required this.letter, required this.text});

  /// 服务端原始字母（`data` 属性），提交时用它。
  final String letter;

  /// 选项文本（去首尾空白、压空白）。
  final String text;
}

/// 从页面提取出来的一道题。
class QuestionSnapshot {
  const QuestionSnapshot({
    required this.index,
    required this.qid,
    required this.type,
    required this.stem,
    required this.options,
    this.scope = '',
    this.subjective = false,
    this.imageUrls = const <String>[],
    this.imageDataUrls = const <String>[],
  });

  /// 页面顺序，从 1 开始。
  final int index;

  /// 学习通的 qid（`data` 属性）。
  final String qid;

  /// 复合题小题的选项作用域（`span.num_option` 的 qid）；单题为空。同一复合题下
  /// 各小题都有 A/B/C，只按字母找会点到别的小题，填写时要带回去收窄。
  final String scope;

  final AnswerQuestionType type;
  final String stem;
  final List<AnswerOption> options;

  /// 主观题（简答 / 名词解释 / 论述 / 辨析 / 分析 / 问答）。
  ///
  /// 主观题与填空共用 [AnswerQuestionType.blank] 这条「写进文本框」的通道，但
  /// **来源**该相反：填空的答案是确定的词，题库更准；简答是成段论述，题库几乎
  /// 只会回一句错误提示或一句干瘪的话。所以主观题一次题库请求都不发，直接问 AI
  /// （M7.5 Q3，见 `AnswerSolver.bankSolve`）。
  final bool subjective;

  /// 题内图片的远程地址（提取阶段拿到，作答前由调用方转 data URL）。
  final List<String> imageUrls;

  /// 题内图片的 data URL（`data:image/png;base64,...`），已按大小过滤。
  final List<String> imageDataUrls;

  bool get isCompound => scope.isNotEmpty;

  bool get hasImages => imageUrls.isNotEmpty || imageDataUrls.isNotEmpty;
}

/// 置信度分级：低于 0.7 记为待确认。
enum AnswerConfidence { high, medium, low }

/// 答案从哪来：AI 模型、题库（脚本源），或压根没问到答案。
///
/// `none` 给「根本没问过」的失败占位：这类记录没走 AI，却因默认来源是 AI 被记进「AI N」。
enum AnswerSourceKind {
  ai('AI'),
  bank('题库'),
  none('未命中');

  const AnswerSourceKind(this.label);

  final String label;
}

AnswerConfidence confidenceOf(double value) {
  if (value >= 0.7) return AnswerConfidence.high;
  if (value >= 0.4) return AnswerConfidence.medium;
  return AnswerConfidence.low;
}

/// 一道题的作答结果。选择题用 [letters]，填空题用 [blanks]。
class QuestionAnswer {
  const QuestionAnswer({
    required this.index,
    required this.qid,
    required this.letters,
    required this.blanks,
    required this.confidence,
    this.explanation = '',
    this.error,
    this.source = AnswerSourceKind.ai,
    this.sourceLabel = '',
  });

  final int index;
  final String qid;
  final List<String> letters;
  final List<String> blanks;
  final double confidence;
  final String explanation;

  /// 这道题的答案来自哪里（题库命中 / AI 生成）。默认 AI，与 M7.1 行为一致。
  final AnswerSourceKind source;

  /// 具体是谁给的（题库名 / AI 配置名）。空串 = 没记，汇总里只显示大类。
  final String sourceLabel;

  /// 非空 = 本题失败（超时/解析失败），UI 记入「失败」。
  final String? error;

  bool get isFailure => error != null;
  bool get isLowConfidence => !isFailure && confidence < 0.7;

  /// [error] 非空 = 失败。默认来源记 AI（解析/请求失败都在模型这条路上）；编排层
  /// 「没答、没走模型」类失败要显式传 [AnswerSourceKind.none]，否则会算进「AI N」。
  factory QuestionAnswer.failure(int index, String qid, String error,
          {AnswerSourceKind source = AnswerSourceKind.ai}) =>
      QuestionAnswer(
        index: index,
        qid: qid,
        letters: const <String>[],
        blanks: const <String>[],
        confidence: 0,
        error: error,
        source: source,
      );

  /// 识别成功但填写失败：保留答案与置信度，只补一条错误，便于逐题排查。
  QuestionAnswer withError(String error) => QuestionAnswer(
        index: index,
        qid: qid,
        letters: letters,
        blanks: blanks,
        confidence: confidence,
        explanation: explanation,
        error: error,
        source: source,
        sourceLabel: sourceLabel,
      );

  /// 换来源标记（题库命中后打标）。[label] = 具体哪个库 / 哪份 AI 配置。
  QuestionAnswer withSource(AnswerSourceKind kind, {String? label}) =>
      QuestionAnswer(
        index: index,
        qid: qid,
        letters: letters,
        blanks: blanks,
        confidence: confidence,
        explanation: explanation,
        error: error,
        source: kind,
        sourceLabel: label ?? sourceLabel,
      );
}
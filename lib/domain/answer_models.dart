/// M7.1 AI 答题的纯数据模型（无 IO，可单测）。
///
/// 这里的类型只描述「一道题长什么样、一个答案长什么样」，
/// 不关心 DOM、不关心 HTTP，也不碰 Flutter。
library;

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
  static AnswerQuestionType fromChaoxing(String raw) {
    final String s = raw.replaceAll(RegExp(r'\s'), '');
    if (s.contains('多选')) return AnswerQuestionType.multiple;
    if (s.contains('判断')) return AnswerQuestionType.judge;
    if (s.contains('填空')) return AnswerQuestionType.blank;
    if (s.contains('单选')) return AnswerQuestionType.single;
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
    this.imageUrls = const <String>[],
    this.imageDataUrls = const <String>[],
  });

  /// 页面顺序，从 1 开始。
  final int index;

  /// 学习通的 qid（`data` 属性）。
  final String qid;

  /// 复合题小题的选项作用域（`span.num_option` 的 qid）；单题为空。
  ///
  /// 复合题下多个小题各有 A/B/C，只按字母找会点到别的小题的同字母选项，
  /// 所以填写时要把它带回去收窄。
  final String scope;

  final AnswerQuestionType type;
  final String stem;
  final List<AnswerOption> options;

  /// 题内图片的远程地址（提取阶段拿到，作答前由调用方转 data URL）。
  final List<String> imageUrls;

  /// 题内图片的 data URL（`data:image/png;base64,...`），已按大小过滤。
  final List<String> imageDataUrls;

  bool get isCompound => scope.isNotEmpty;

  bool get hasImages => imageUrls.isNotEmpty || imageDataUrls.isNotEmpty;
}

/// 置信度分级：低于 0.7 记为待确认。
enum AnswerConfidence { high, medium, low }

/// 答案从哪来：AI 模型，还是题库（脚本源）。逐题列表按它打标。
enum AnswerSourceKind {
  ai('AI'),
  bank('题库');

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
  });

  final int index;
  final String qid;
  final List<String> letters;
  final List<String> blanks;
  final double confidence;
  final String explanation;

  /// 这道题的答案来自哪里（题库命中 / AI 生成）。默认 AI，与 M7.1 行为一致。
  final AnswerSourceKind source;

  /// 非空 = 本题失败（超时/解析失败），UI 记入「失败」。
  final String? error;

  bool get isFailure => error != null;
  bool get isLowConfidence => !isFailure && confidence < 0.7;

  factory QuestionAnswer.failure(int index, String qid, String error) =>
      QuestionAnswer(
        index: index,
        qid: qid,
        letters: const <String>[],
        blanks: const <String>[],
        confidence: 0,
        error: error,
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
      );

  /// 换来源标记（题库命中后打标）。
  QuestionAnswer withSource(AnswerSourceKind kind) => QuestionAnswer(
        index: index,
        qid: qid,
        letters: letters,
        blanks: blanks,
        confidence: confidence,
        explanation: explanation,
        error: error,
        source: kind,
      );
}

/// 一次答题会话的汇总（顶部横条用）。
class AnswerSessionSummary {
  const AnswerSessionSummary({
    required this.total,
    required this.succeeded,
    required this.pending,
    required this.failed,
    required this.inputTokens,
    required this.outputTokens,
    required this.startedAt,
    this.finishedAt,
  });

  final int total;
  final int succeeded;
  final int pending;
  final int failed;
  final int inputTokens;
  final int outputTokens;
  final DateTime startedAt;
  final DateTime? finishedAt;

  int get totalTokens => inputTokens + outputTokens;

  Duration get elapsed => (finishedAt ?? startedAt).difference(startedAt);
}

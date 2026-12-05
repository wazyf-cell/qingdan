/// 提取脚本的返回值 → 题目模型（纯函数，可单测）。
///
/// 从 controller 拆出：解析是纯数据活，编排是流程活，混在一起既超行数又让
/// 「页面拿到非 JSON」这类边界只能靠集成测试覆盖。
library;

export 'chaoxing_answer_nav.dart';

import 'dart:convert';

import 'package:qingdan/domain/answer_models.dart';

import 'chaoxing_answer_types.dart';

/// 解析整卷提取结果。[raw] 为 null 或不是 JSON 数组时返回空表——页面没加载完、
/// 或者根本不在题目页，都按「没有题目」处理，由上层提示用户。
List<QuestionSnapshot> parseExtractedQuestions(String? raw) =>
    parseExtracted(raw).questions;

/// 整卷提取结果一次解析出两样东西：题目快照 + 简答题 qid。
///
/// 简答标记要跟着结果走：单题重答时页面早就翻走了，拿不到当页的
/// `SinglePageData`，只能靠结果自带的那一份判断「该不该合并进一个文本框」。
/// 整卷链路没有 `SinglePageData`，所以在这里按原始题型串补一份。
({List<QuestionSnapshot> questions, Set<String> essayQids}) parseExtracted(
    String? raw) {
  final List<QuestionSnapshot> out = <QuestionSnapshot>[];
  final Set<String> essays = <String>{};
  final Object? decoded = _decode(raw);
  if (decoded is! List) {
    return (questions: out, essayQids: essays);
  }
  for (final Object? e in decoded) {
    if (e is! Map) continue;
    final String rawType = (e['type'] ?? '').toString();
    final QuestionSnapshot? q = _snapshotFrom(
      e.cast<String, Object?>(),
      fallbackIndex: out.length + 1,
      rawType: rawType,
      className: (e['className'] ?? '').toString(),
    );
    if (q == null) continue;
    out.add(q);
    if (isEssayType(rawType)) essays.add(q.qid);
  }
  return (questions: out, essayQids: essays);
}

Object? _decode(String? raw) {
  if (raw == null) return null;
  try {
    return jsonDecode(raw);
  } on FormatException {
    return null;
  }
}

/// 单题模式判定：学习通手机版作业答题页。
bool isSinglePageUrl(String? url) =>
    url != null && url.contains('/work/phone/doHomeWork');

/// 从「1/49」「第 5 题 / 共 49 题」这类文本里取当前题号与总数。
({int current, int total})? parseProgressText(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  final RegExp simple = RegExp(r'(\d{1,3})\s*[/／]\s*(\d{1,3})');
  final Match? m1 = simple.firstMatch(text);
  if (m1 != null) {
    return (
      current: int.parse(m1.group(1)!),
      total: int.parse(m1.group(2)!),
    );
  }
  final RegExp chinese =
      RegExp(r'第\s*(\d{1,3})\s*题\s*[/／,，]?\s*共?\s*(\d{1,3})\s*题');
  final Match? m2 = chinese.firstMatch(text);
  if (m2 != null) {
    return (
      current: int.parse(m2.group(1)!),
      total: int.parse(m2.group(2)!),
    );
  }
  return null;
}

/// 题干开头的题号（「12. 题干」「（单选题）3、题干」）→ 12 / 3；没有则 null。
int? questionNumberFromStem(String stem) {
  final RegExp re = RegExp(
      r'^\s*(?:[（(\[【][^）)\]】]{1,12}[）)\]】]\s*)?(\d{1,3})\s*[.、．)）]');
  final Match? m = re.firstMatch(stem);
  return m == null ? null : int.parse(m.group(1)!);
}

/// 选项去重：页面用多套选择器兜底时同一行可能被取到多次。
///
/// 有字母的按字母去重（保留第一次取到的文本）；没有字母的按文本去重。
List<AnswerOption> dedupeOptions(Iterable<AnswerOption> input) {
  final Set<String> seen = <String>{};
  final List<AnswerOption> out = <AnswerOption>[];
  for (final AnswerOption o in input) {
    final String letter = o.letter.trim();
    final String text = o.text.trim();
    if (letter.isEmpty && text.isEmpty) continue;
    final String key = letter.isNotEmpty
        ? 'l:${letter.toLowerCase()}'
        : 't:${_normalize(text)}';
    if (!seen.add(key)) continue;
    final String safeLetter = letter.isNotEmpty
        ? letter
        : String.fromCharCode(65 + (out.length % 26));
    out.add(AnswerOption(letter: safeLetter, text: text));
  }
  return out;
}

/// 单题页题型归一：先按中文原文归一（[AnswerQuestionType.fromChaoxing]），
/// 中文没线索时再看容器 className 里的英文（`singleQuesId` / `multiple` / `judge`）。
AnswerQuestionType singleQuestionType(String raw, {String className = ''}) {
  final AnswerQuestionType byName = AnswerQuestionType.fromChaoxing(raw);
  if (byName != AnswerQuestionType.unknown) return byName;
  final String l = '$raw $className'.replaceAll(RegExp(r'\s'), '').toLowerCase();
  if (l.contains('multiple') || l.contains('multi')) {
    return AnswerQuestionType.multiple;
  }
  if (l.contains('judge') || l.contains('truefalse')) {
    return AnswerQuestionType.judge;
  }
  if (<String>['blank', 'fill', 'essay', 'short', 'subject'].any(l.contains)) {
    // 简答 / 名词解释没有独立枚举，走填空通道写 UEditor；原文另行标记为 essay。
    return AnswerQuestionType.blank;
  }
  if (<String>['single', 'radio', 'choice'].any(l.contains)) {
    return AnswerQuestionType.single;
  }
  return AnswerQuestionType.unknown;
}

/// 容器类题型（复合题 / 共用选项 / 阅读理解）的小题再归一次型：小问标题里写着
/// 「多选题」就按多选，否则按单选——学习通把小题的题型标在小问标题里，主容器只写
/// 「复合题」这种笼统字样（`singleQuestionType` 的既有约定）。
AnswerQuestionType subQuestionType(
    AnswerQuestionType base, String rawType, String stem) {
  if (base != AnswerQuestionType.single) return base;
  final String s = rawType.replaceAll(RegExp(r'\s'), '');
  final bool container =
      <String>['复合', '共用', '阅读', '材料', '组合'].any(s.contains);
  if (!container) return base;
  return stem.contains('多选') ? AnswerQuestionType.multiple : base;
}

/// 原始题型是否「简答 / 主观」——填写时把所有空合并进一个文本框。
bool isEssayType(String raw) {
  final String s = raw.replaceAll(RegExp(r'\s'), '').toLowerCase();
  return s.contains('简答') ||
      s.contains('名词解释') ||
      s.contains('论述') ||
      s.contains('辨析') ||
      s.contains('分析') ||
      s.contains('主观') ||
      s.contains('问答') ||
      s.contains('essay') ||
      s.contains('short');
}

/// 解析单题页提取结果。容忍三种形态：对象（新脚本）、数组（旧脚本）、坏 JSON。
SinglePageData? parseSinglePage(String? raw) {
  final Map<String, Object?>? m = mapOfJson(raw);
  if (m == null) {
    final List<QuestionSnapshot> list = parseExtractedQuestions(raw);
    if (list.isEmpty) return null;
    return SinglePageData(
      current: list.first.index,
      total: list.length,
      questions: list,
    );
  }
  final int total = (m['total'] as num?)?.toInt() ?? 0;
  int current = (m['current'] as num?)?.toInt() ?? 0;
  final List<QuestionSnapshot> questions = <QuestionSnapshot>[];
  final Set<String> essays = <String>{};
  for (final Object? e in (m['questions'] as List? ?? const <Object?>[])) {
    if (e is! Map) continue;
    final Map<String, Object?> q = e.cast<String, Object?>();
    final String rawType = (q['type'] ?? '').toString();
    final QuestionSnapshot? snap = _snapshotFrom(
      q,
      fallbackIndex: questions.length + 1,
      rawType: rawType,
      className: (q['className'] ?? '').toString(),
      dedupe: true,
    );
    if (snap == null) continue;
    questions.add(snap);
    if (isEssayType(rawType)) essays.add('${snap.qid}|${snap.scope}');
  }
  if (current == 0 && questions.isNotEmpty) {
    // 解析不到题号时保持 0，让编排层用「第几步」兜底；不能退回列表下标，
    // 否则每页都会被当成第 1 题，第二页起会被误判成「已答过」。
    current = questionNumberFromStem(questions.first.stem) ?? 0;
  }
  if (total == 0 && current == 0 && questions.isEmpty) return null;
  return SinglePageData(
    current: current,
    // 进度文本解析失败时保持 0：编排层会按「下一步」继续走，直到页面不再前进，
    // 不能拿题号或列表长度冒充总数，否则第 1 题后就会误判「已全部答完」。
    total: total,
    questions: questions,
    essayKeys: essays,
  );
}

/// JSON 对象解析：不是对象（数组 / 坏 JSON / null）一律返回 null。
Map<String, Object?>? mapOfJson(String? raw) {
  if (raw == null) return null;
  try {
    final Object? decoded = jsonDecode(raw);
    return decoded is Map ? decoded.cast<String, Object?>() : null;
  } on FormatException {
    return null;
  }
}

QuestionSnapshot? _snapshotFrom(
  Map<String, Object?> m, {
  required int fallbackIndex,
  required String rawType,
  String className = '',
  bool dedupe = false,
}) {
  final String stem = (m['stem'] ?? '').toString();
  final List<AnswerOption> rawOptions = <AnswerOption>[
    for (final Object? o in (m['options'] as List? ?? const <Object?>[]))
      if (o is Map)
        AnswerOption(
          letter: (o['letter'] ?? '').toString(),
          text: (o['text'] ?? '').toString(),
        ),
  ];
  return QuestionSnapshot(
    index: (m['index'] as num?)?.toInt() ?? fallbackIndex,
    qid: (m['qid'] ?? '').toString(),
    scope: (m['scope'] ?? '').toString(),
    type: subQuestionType(
        singleQuestionType(rawType, className: className), rawType, stem),
    // 主观题标记跟着原始题型串走：只有这里同时看得到 `rawType` 与 `className`。
    // 判断题/选择题即使题干里带「分析」也不会被误标——[isEssayType] 只认题型串。
    subjective: isEssayType(rawType),
    stem: stem,
    options: dedupe ? dedupeOptions(rawOptions) : rawOptions,
    imageUrls: <String>[
      for (final Object? u in (m['images'] as List? ?? const <Object?>[]))
        if (u != null) u.toString(),
    ],
  );
}

String _normalize(String s) =>
    s.replaceAll(RegExp(r'[\s\p{P}]', unicode: true), '').toLowerCase();

/// 提取脚本的返回值 → [QuestionSnapshot] 列表（纯函数，可单测）。
///
/// 从 controller 拆出：解析是纯数据活，编排是流程活，混在一起既超行数又让
/// 「页面拿到非 JSON」这类边界只能靠集成测试覆盖。
library;

import 'dart:convert';

import 'package:qingdan/domain/answer_models.dart';

/// 解析提取结果。[raw] 为 null 或不是 JSON 数组时返回空表——页面没加载完、
/// 或者根本不在题目页，都按「没有题目」处理，由上层提示用户。
List<QuestionSnapshot> parseExtractedQuestions(String? raw) {
  if (raw == null) return const <QuestionSnapshot>[];
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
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

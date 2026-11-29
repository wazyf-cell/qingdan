/// 答题诊断包导出（M7.1）：当前页 HTML（脱敏）+ 每题识别结果 + 用量。
///
/// 脱敏只做最小必要：把 name/id 含 cookie / token / password / session 的隐藏
/// input 的 value 清空，避免把凭据片段写进用户随手分享的文件。导出物落在
/// 应用支持目录，路径回给 UI 提示，不上传、不联网。
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'chaoxing_answer_controller.dart';

/// 写诊断包，返回目录路径。
Future<String> exportAnswerDiagnostic({
  required String html,
  required AnswerRunResult result,
}) async {
  final Directory base = await getApplicationSupportDirectory();
  final String stamp = DateTime.now()
      .toIso8601String()
      .replaceAll(':', '-')
      .replaceAll('.', '-');
  final Directory dir = Directory('${base.path}/answer-diagnostics/$stamp');
  await dir.create(recursive: true);

  final File htmlFile = File('${dir.path}/page.html');
  await htmlFile.writeAsString(sanitizeHtml(html));

  final File jsonFile = File('${dir.path}/result.json');
  await jsonFile.writeAsString(const JsonEncoder.withIndent('  ').convert(
    <String, Object?>{
      'summary': <String, Object?>{
        'total': result.summary.total,
        'succeeded': result.summary.succeeded,
        'pending': result.summary.pending,
        'failed': result.summary.failed,
        'inputTokens': result.summary.inputTokens,
        'outputTokens': result.summary.outputTokens,
        'elapsedMs': result.summary.elapsed.inMilliseconds,
      },
      'questions': <Map<String, Object?>>[
        for (final QuestionSnapshot q in result.questions)
          <String, Object?>{
            'index': q.index,
            'qid': q.qid,
            'type': q.type.name,
            'stem': q.stem,
            'options': <Map<String, String>>[
              for (final AnswerOption o in q.options)
                <String, String>{'letter': o.letter, 'text': o.text},
            ],
            'imageCount': q.imageUrls.length,
          },
      ],
      'answers': <Map<String, Object?>>[
        for (final QuestionAnswer a in result.answers)
          <String, Object?>{
            'index': a.index,
            'letters': a.letters,
            'blanks': a.blanks,
            'confidence': a.confidence,
            'explanation': a.explanation,
            'error': a.error,
          },
      ],
      'fillErrors': result.fillErrors,
    },
  ));
  return dir.path;
}

/// 清空含敏感语义的隐藏字段值。只动 `value="..."`，不改页面结构。
String sanitizeHtml(String html) {
  if (html.isEmpty) return html;
  final RegExp inputTag = RegExp(r'<input\b[^>]*>', caseSensitive: false);
  return html.replaceAllMapped(inputTag, (Match m) {
    final String tag = m.group(0) ?? '';
    final String lower = tag.toLowerCase();
    final bool sensitive = lower.contains('cookie') ||
        lower.contains('token') ||
        lower.contains('passw') ||
        lower.contains('session');
    if (!sensitive) return tag;
    return tag.replaceAll(RegExp(r'value\s*=\s*"[^"]*"', caseSensitive: false),
        'value=""');
  });
}

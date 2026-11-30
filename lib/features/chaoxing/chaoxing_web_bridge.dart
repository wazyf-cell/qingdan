/// 答题页在真 WebView 上的桥接：提取 / 填一题 / 清空一题 / 定位（M7.1）。
///
/// 从答题页拆出来，页面文件专心做 UI，也守住 300 行上限。
library;

import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'chaoxing_answer_controller.dart';
import 'chaoxing_answer_page_scripts.dart';
import 'chaoxing_answer_scripts.dart';

/// 把注入脚本包成用例层要的 [AnswerPageBridge]；页面不直接碰 JS 字符串。
class ChaoxingWebViewBridge implements AnswerPageBridge {
  ChaoxingWebViewBridge(this._web);

  final InAppWebViewController _web;

  @override
  Future<String?> extract() async {
    final Object? r =
        await _web.evaluateJavascript(source: kExtractQuestionsJs);
    return r?.toString();
  }

  @override
  Future<String?> fillOne(Map<String, Object?> payload) async {
    final CallAsyncJavaScriptResult? r = await _web.callAsyncJavaScript(
      functionBody: kFillOneQuestionJs,
      arguments: <String, dynamic>{'payload': jsonEncode(payload)},
    );
    final Object? value = r?.value;
    return value?.toString();
  }

  @override
  Future<String?> clearOne(String qid) async {
    final CallAsyncJavaScriptResult? r = await _web.callAsyncJavaScript(
      functionBody: kClearOneQuestionJs,
      arguments: <String, dynamic>{
        'payload': jsonEncode(<String, Object?>{'qid': qid}),
      },
    );
    return r?.value?.toString();
  }

  @override
  Future<void> reveal(String qid, {String scope = ''}) async {
    await _web.callAsyncJavaScript(
      functionBody: kRevealQuestionJs,
      arguments: <String, dynamic>{'argsQid': qid, 'argsScope': scope},
    );
  }
}

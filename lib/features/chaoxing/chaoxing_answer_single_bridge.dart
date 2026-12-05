/// 单题模式的 WebView 桥：整卷方法委托给 [ChaoxingWebViewBridge]，
/// 单题方法走 `chaoxing_answer_single_scripts.dart` / `chaoxing_answer_fill_scripts.dart`
/// 的 JS。页面只构造这一份桥，整卷与单题两种模式共用。
library;

import 'dart:convert';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'chaoxing_answer_fill_scripts.dart';
import 'chaoxing_answer_single_scripts.dart';
import 'chaoxing_answer_types.dart';
import 'chaoxing_web_bridge.dart';

/// 单题模式下每次 JS 往返的上限。
///
/// 真机实测踩过：填写脚本要等页面自己的保存请求回来，页面不回来 JS 就永远
/// 不 resolve，整个循环连同「停止」一起钉死（界面停在「正在停止…」）。
/// 超时按「页面无响应」处理，让循环继续 / 能停。
const Duration kSingleCallTimeout = Duration(seconds: 15);

class ChaoxingSingleBridge implements AnswerPageBridge, SingleQuestionBridge {
  ChaoxingSingleBridge(this._web) : _whole = ChaoxingWebViewBridge(_web);

  final InAppWebViewController _web;
  final ChaoxingWebViewBridge _whole;

  @override
  Future<String?> extract() => _whole.extract();

  @override
  Future<String?> fillOne(Map<String, Object?> payload) => _whole.fillOne(payload);

  @override
  Future<String?> clearOne(String qid) => _whole.clearOne(qid);

  @override
  Future<void> reveal(String qid, {String scope = ''}) =>
      _whole.reveal(qid, scope: scope);

  @override
  Future<String?> currentUrl() async => (await _web.getUrl())?.toString();

  @override
  Future<String?> extractSingle() async {
    try {
      final Object? r = await _web
          .evaluateJavascript(source: kExtractSingleQuestionJs)
          .timeout(kSingleCallTimeout);
      return r?.toString();
    } on Exception {
      // 超时与「跳转中页面不可用」都按无响应处理，让循环继续 / 能停。
      return null;
    }
  }

  @override
  Future<String?> fillSingle(Map<String, Object?> payload) async {
    try {
      final CallAsyncJavaScriptResult? r = await _web
          .callAsyncJavaScript(
            functionBody: kFillSingleQuestionJs,
            arguments: <String, dynamic>{'payload': jsonEncode(payload)},
          )
          .timeout(kSingleCallTimeout);
      return r?.value?.toString();
    } on Exception {
      // 超时与「跳转中页面不可用」都按无响应处理，让循环继续 / 能停。
      return null;
    }
  }

  @override
  Future<String?> nextSingle() async {
    try {
      final CallAsyncJavaScriptResult? r = await _web
          .callAsyncJavaScript(functionBody: kNextSingleQuestionJs)
          .timeout(kSingleCallTimeout);
      return r?.value?.toString();
    } on Exception {
      // 超时与「跳转中页面不可用」都按无响应处理，让循环继续 / 能停。
      return null;
    }
  }

  @override
  Future<String?> prevSingle() async {
    try {
      final CallAsyncJavaScriptResult? r = await _web
          .callAsyncJavaScript(functionBody: kPrevSingleQuestionJs)
          .timeout(kSingleCallTimeout);
      return r?.value?.toString();
    } on Exception {
      return null;
    }
  }

  @override
  Future<String?> jumpByAnswerCard({
    required int current,
    required int total,
    required List<int> answered,
  }) async {
    try {
      final CallAsyncJavaScriptResult? r = await _web
          .callAsyncJavaScript(
            functionBody: kJumpAnswerCardJs,
            arguments: <String, dynamic>{
              'payload': jsonEncode(<String, Object?>{
                'current': current,
                'total': total,
                'answered': answered,
              }),
            },
          )
          .timeout(kSingleCallTimeout);
      return r?.value?.toString();
    } on Exception {
      // 超时与「跳转中页面不可用」都按无响应处理，让循环继续 / 能停。
      return null;
    }
  }
}


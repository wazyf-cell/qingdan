/// 答题页的两个入口（正常作业 / 调试 URL）。
///
/// 从 `chaoxing_answer_page.dart` 拆出来：那个文件守着 300 行，
/// 而入口函数与页面状态无关，放一起纯占地方。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/import/chaoxing/chaoxing_models.dart';

import 'chaoxing_answer_page.dart';
import 'chaoxing_answer_webview.dart';

/// 打开答题页。
///
/// [entryUrl] 是详情页 WebView 当前所在的地址——用户看到的整卷就在那一页上，
/// 传过来就答那一页；不传则按入口地址 / 拼出来的地址走。
void showChaoxingAnswerPage(BuildContext context, ChaoxingTask task,
        {AnswerWebViewBuilder? webView, String? entryUrl}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext _) => ChaoxingAnswerPage(
          task: task, webView: webView, entryUrl: entryUrl),
    ));

/// 调试入口（仅 debug 版暴露）：直接对任意 URL 打开答题页。
///
/// 为什么需要它：答题链路（提取/填答/题库查询）要在**不碰真实账号**的前提下
/// 反复验收，靠的就是本地夹具页；没有这个入口，夹具页只能用真作业地址替代。
void showChaoxingAnswerPageForUrl(BuildContext context, String url) {
  final ChaoxingTask task = ChaoxingTask(
    id: 'debug',
    courseId: 'debug',
    courseName: '调试页',
    title: url,
    kind: '作业',
    ongoing: true,
    detailEntryUrl: url,
  );
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (BuildContext _) => ChaoxingAnswerPage(task: task),
  ));
}

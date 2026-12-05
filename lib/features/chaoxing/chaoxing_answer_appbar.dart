/// 答题页顶栏：标题 + 「清空重答 / 暂停 / 停止 / 开始答题」。
///
/// 从 `chaoxing_answer_page.dart` 拆出来只为守住 300 行；状态仍由页面持有，
/// 这里只负责按钮的显示条件与回调转发。
library;

import 'package:flutter/material.dart';

import 'chaoxing_answer_types.dart';

/// 顶栏；[running] 时显示「求解 n/m · 来源」并让出暂停 / 停止。
class AnswerAppBar extends StatelessWidget implements PreferredSizeWidget {
  const AnswerAppBar({
    super.key,
    required this.title,
    required this.running,
    required this.canStart,
    required this.done,
    required this.total,
    required this.result,
    required this.onStart,
    required this.onStop,
    required this.onClearAndRestart,
    this.paused = false,
    this.filling = false,
    this.previewing = false,
    this.sourceLabel,
    this.onPause,
    this.onResume,
    this.onRetryDesktop,
  });

  final String title;
  final bool running;

  /// 地址拼不出来时不给「开始答题」。
  final bool canStart;
  final int done;
  final int total;

  /// 上一轮的结果；「清空重答」只在整卷结果上出现。
  final AnswerRunResult? result;

  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onClearAndRestart;

  /// 已暂停：进度文本后补一句，按钮变成「继续」。
  final bool paused;

  /// 已经过了确认预览、正在往页面里写：同样的 n/m 这时说的是「回填」，
  /// 不再是「求解」（两段的计数各自从 0 起，混着写会看成倒退）。
  final bool filling;

  /// 整卷预览正开着：遮罩盖住顶栏，暂停 / 停止点了也到不了，索性不显示。
  final bool previewing;

  /// 最近一题的来源短名（题库名 / AI / —）；null 时进度只写题数。
  final String? sourceLabel;

  final VoidCallback? onPause;
  final VoidCallback? onResume;

  /// 电脑版整卷试过且失败时给的重试入口；null = 不显示。
  final VoidCallback? onRetryDesktop;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  /// 进度文本：`求解 12/49 · 夹具库`；回填阶段换成 `回填 3/49`，暂停时补 `· 已暂停`。
  String get _progress {
    if (previewing) return total > 0 ? '待确认 $total 题' : '待确认…';
    final String verb = filling ? '回填' : '求解';
    final String base = total > 0 ? '$verb $done/$total' : '$verb…';
    final String src = (sourceLabel ?? '').trim();
    final String withSrc = src.isEmpty ? base : '$base · $src';
    return paused ? '$withSrc · 已暂停' : withSrc;
  }

  @override
  Widget build(BuildContext context) {
    final AnswerRunResult? r = result;
    return AppBar(
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: <Widget>[
        if (onRetryDesktop != null && !running)
          TextButton(
            key: const ValueKey<String>('answer-retry-desktop'),
            onPressed: onRetryDesktop,
            child: const Text('重试整卷'),
          ),
        if (r != null && !running && !r.singleMode && r.questions.isNotEmpty)
          TextButton(
            key: const ValueKey<String>('answer-clear'),
            onPressed: onClearAndRestart,
            child: const Text('清空重答'),
          ),
        if (running && !previewing)
          TextButton(
            key: ValueKey<String>(paused ? 'answer-resume' : 'answer-pause'),
            onPressed: paused ? onResume : onPause,
            child: Text(paused ? '继续' : '暂停'),
          ),
        if (running && !previewing)
          TextButton(
            key: const ValueKey<String>('answer-stop'),
            onPressed: onStop,
            child: const Text('停止'),
          ),
        if (running)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Center(
              // 进度带来源会变长；限宽 + 省略，别让 actions 溢出成黄黑条。
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  _progress,
                  key: const ValueKey<String>('answer-start'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ),
          )
        else
          // 空闲时它仍是入口：自动开始只跑一次，用户停掉 / 取消后靠这里再来一轮。
          TextButton(
            key: const ValueKey<String>('answer-start'),
            onPressed: canStart ? onStart : null,
            child: const Text('开始答题'),
          ),
      ],
    );
  }
}

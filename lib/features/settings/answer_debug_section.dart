/// 设置 · 答题调试节（仅 debug 版出现）。
///
/// 作用只有一个：给一个输入框，把任意 URL 直接塞进答题页。这样提取 / 填答 /
/// 题库查询可以在本地夹具页上反复验收，不必依赖真实作业、也不必登录真账号。
/// `kDebugMode` 为假时整节不注册，发布版看不到它。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import '../chaoxing/chaoxing_answer_entry.dart';

class AnswerDebugSection extends StatefulWidget {
  const AnswerDebugSection({super.key, this.showTitle = true});

  final bool showTitle;

  @override
  State<AnswerDebugSection> createState() => _AnswerDebugSectionState();
}

class _AnswerDebugSectionState extends State<AnswerDebugSection> {
  final TextEditingController _url = TextEditingController(
      text: 'http://127.0.0.1:18080/m71_fixture.html');

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (widget.showTitle) ...<Widget>[
          Text('答题调试',
              style:
                  AppTypography.panelTitle.copyWith(color: colors.textPrimary)),
          const SizedBox(height: AppDimens.s8),
        ],
        TextField(
          key: const ValueKey<String>('answer-debug-url'),
          controller: _url,
          decoration: const InputDecoration(
            labelText: '题目页地址',
            hintText: 'http://127.0.0.1:18080/m71_fixture.html',
          ),
        ),
        const SizedBox(height: AppDimens.s8),
        FilledButton(
          key: const ValueKey<String>('answer-debug-open'),
          onPressed: () {
            final String url = _url.text.trim();
            if (url.isEmpty) return;
            showChaoxingAnswerPageForUrl(context, url);
          },
          child: const Text('打开答题页'),
        ),
        Padding(
          padding: const EdgeInsets.only(top: AppDimens.s8),
          child: Text(
            '只在 debug 版出现。手机直连 127.0.0.1 需要 adb reverse：'
            'adb reverse tcp:18080 tcp:18080（题库同理，端口按配置）。',
            style: AppTypography.meta
                .copyWith(color: colors.textFaint, height: 1.4),
          ),
        ),
      ],
    );
  }
}

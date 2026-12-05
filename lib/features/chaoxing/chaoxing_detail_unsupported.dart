/// 详情页的「这条打不开」降级屏（M7.5 从 `chaoxing_detail_page.dart` 拆出）。
///
/// 拆出来只为守住 300 行；内容与行为一个字没改，注释随代码一起搬。
library;

import 'package:flutter/material.dart';

import 'package:qingdan/import/chaoxing/chaoxing_links.dart';
import 'package:qingdan/import/chaoxing/chaoxing_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 拼不出 URL（课堂活动，或**真作业缺 `clazzId`** / **真考试缺 `examId`**）：
/// **如实降级，不假装能看**。两类 null 的成因不一样，话也必须分开——
/// `detailUrlOf`（`chaoxing_links.dart`）对作业页与考试页来的条目在缺参数时
/// 同样返回 null，那种条目其实**有**题目页，只是我们手里少一个参数。把两种
/// 情况都写成「这类条目没有题目页」会让用户以为这条作业/考试天生看不了，
/// 从而不去超星里点开它。
///
/// [onOpenFallback] 只在能给出兜底网页地址时被调用（按钮只在那种情况下出现）。
Widget chaoxingUnsupportedBody(
  BuildContext context,
  ChaoxingTask t, {
  required VoidCallback onOpenFallback,
}) {
  final AppColors colors = AppColors.of(context);
  final bool hasRealPage =
      t.serverStatus != null || t.source == ChaoxingSource.exam;
  // 缺的哪个参数要点名：作业缺 clazzId、考试缺 examId，成因不同，
  // 写成同一句话用户就不知道该回超星找什么。
  final List<String> missing = <String>[
    if (t.courseId.isEmpty) 'courseId',
    if (t.clazzId == null || t.clazzId!.isEmpty) 'clazzId',
    if (t.source == ChaoxingSource.exam &&
        (t.examId == null || t.examId!.isEmpty))
      'examId',
  ];
  final String headline =
      hasRealPage ? '这条${t.kind}打不开' : '该类型暂不支持查看详情';
  final String reason = hasRealPage
      ? '它在超星里是有题目页的，但抓到的这一行没带 ${missing.join(' / ')}，'
          '我们拼不出地址。请在「学习通」App 或网页版里进这门课打开。'
      : '这类「${t.kind}」在超星里没有单独的题目页，'
          '请在「学习通」App 或网页版的课程里打开。';
  final String? fallback = webFallbackUrlOf(t);
  final bool coursePage =
      t.courseId.isNotEmpty && (t.clazzId?.isNotEmpty ?? false);
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(AppDimens.s24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.info_outline, size: 40, color: colors.textFaint),
          const SizedBox(height: AppDimens.s12),
          Text(headline,
              key: const ValueKey<String>('detail-headline'),
              style: AppTypography.body.copyWith(color: colors.textPrimary)),
          const SizedBox(height: AppDimens.s8),
          Text(reason,
              key: const ValueKey<String>('detail-reason'),
              textAlign: TextAlign.center,
              style: AppTypography.meta.copyWith(color: colors.textSecondary)),
          if (fallback != null) ...<Widget>[
            const SizedBox(height: AppDimens.s12),
            Text(
                coursePage
                    ? '可以用带登录态的网页版课程打开，自己找到这一条。'
                    : '可以直接打开学习通网页版考试列表，按标题找到它。',
                textAlign: TextAlign.center,
                style: AppTypography.meta.copyWith(color: colors.textFaint)),
            const SizedBox(height: AppDimens.s8),
            FilledButton.tonal(
              key: const ValueKey<String>('detail-open-web-fallback'),
              onPressed: onOpenFallback,
              child: Text(coursePage ? '打开网页版课程' : '打开学习通网页版考试列表'),
            ),
          ],
        ],
      ),
    ),
  );
}

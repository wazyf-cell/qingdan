/// 整卷预览：预取把全卷读完、答完之后，先把整卷摆出来，确认再逐页落进页面。
///
/// 为什么要它：预取是「读 → 问 → 填」三段。前两段跑完时答案已经全在内存里，
/// 但用户看到的却是页面自己翻回第 1 题、一路往下填——中间没有任何
/// 「这一卷到底答成了什么」的视图。低置信度、没识别到的题，只能等填完
/// 在摘要条里才看得到，那时已经落库了。
///
/// 把中间结果先摆出来，用户可以在动页面之前整卷核对一遍，不合适的直接取消。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'package:qingdan/domain/answer_display.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_dimens.dart';
import 'package:qingdan/theme/app_typography.dart';

import 'answer_review.dart';
import 'chaoxing_answer_solver.dart';
import 'chaoxing_answer_stop.dart';
import 'chaoxing_answer_types.dart';

/// 预览里的一行：一道题 + 它的答案（可能还没有）。
class PaperPreviewRow {
  const PaperPreviewRow({
    required this.number,
    required this.type,
    required this.stem,
    required this.answer,
    this.subjective = false,
  });

  /// 题号（1 基），与页面上的「第 N 题」一致。
  final int number;
  final AnswerQuestionType type;
  final String stem;

  /// 答案；null = 这一题没被批量覆盖到（例如中途停止）。
  final QuestionAnswer? answer;

  /// 主观题（简答/论述/名词解释…）。主观题由 AI 写的要标待确认。
  final bool subjective;

  bool get isMissing => answer == null || answer!.isFailure;

  /// 待确认：低置信度，或主观题不是题库命中。判据在 [answer_review.dart]。
  bool get isLow => !isMissing && needsReviewOf(subjective, answer!);

  String get answerText {
    final QuestionAnswer? a = answer;
    if (a == null) return '没有答案';
    if (a.isFailure) return a.error ?? '失败';
    // 判断题的字母是页面的 `data="true|false"`，摆给用户看要归一成「对」「错」。
    final String core = answerCoreText(a, type: type);
    final String? why = reviewReasonOf(subjective, a);
    final String tag = why == null ? '' : ' · $why';
    return '$core（${(a.confidence * 100).round()}% · ${a.source.label}$tag）';
  }
}

/// 整卷预览数据：一题的顺序与题号都来自预取时的页面顺序。
class PaperPreview {
  const PaperPreview({
    required this.rows,
    required this.total,
    required this.covered,
  });

  final List<PaperPreviewRow> rows;

  /// 服务端说的总题数。
  final int total;

  /// 实际读到的页数；中途换页失败会小于 [total]。
  final int covered;

  int get lowCount => rows.where((PaperPreviewRow r) => r.isLow).length;
  int get missingCount => rows.where((PaperPreviewRow r) => r.isMissing).length;

  /// 标题里「多少题」的写法。
  ///
  /// 为什么不写「${rows.length}/${total} 题」：一页可以带多道小题（复合题按小题
  /// 拆分，见 M7.1），所以行数**本来就可能多于页数**。2026-12-02 真机读到
  /// 「52/49 题」，看着像多读了 3 页，其实只是拆出来的小题。改成：小题数单独
  /// 报，页没读全才追一句「只读到 x/y 页」。
  String get title {
    final String base =
        '整卷预览 · ${rows.length} 题 · 待确认 $lowCount · 没答案 $missingCount';
    return covered < total ? '$base · 只读到 $covered/$total 页' : base;
  }

  /// 由整卷（一页里读完全部题）的结果装配：题与答案按下标一一对应。
  ///
  /// 与 [PaperPreview.of] 的差别只是数据形状：那边是「每页一批题」，
  /// 这边是「一次提问拿到的整卷快照」。
  factory PaperPreview.fromAnswers(
    List<QuestionSnapshot> questions,
    List<QuestionAnswer?> answers,
  ) {
    final List<PaperPreviewRow> rows = <PaperPreviewRow>[];
    for (int i = 0; i < questions.length; i++) {
      final QuestionSnapshot q = questions[i];
      rows.add(PaperPreviewRow(
        number: q.index,
        type: q.type,
        stem: q.stem,
        answer: i < answers.length ? answers[i] : null,
        subjective: q.subjective,
      ));
    }
    return PaperPreview(
        rows: rows, total: questions.length, covered: questions.length);
  }

  /// 由预取结果装配：题与答案按出现顺序一一对应（[solved] 与题序同长）。
  factory PaperPreview.of(
    List<SinglePageData> paper,
    List<Answered> solved, {
    required int total,
  }) {
    final List<PaperPreviewRow> rows = <PaperPreviewRow>[];
    int cursor = 0;
    for (int i = 0; i < paper.length; i++) {
      final SinglePageData page = paper[i];
      final int number = page.current > 0 ? page.current : i + 1;
      for (final QuestionSnapshot q in page.questions) {
        final QuestionAnswer? a =
            cursor < solved.length ? solved[cursor].answer : null;
        cursor++;
        rows.add(PaperPreviewRow(
          number: number,
          type: q.type,
          stem: q.stem,
          answer: a,
          subjective: q.subjective,
        ));
      }
    }
    return PaperPreview(rows: rows, total: total, covered: paper.length);
  }
}

/// 弹出整卷预览并等确认；返回 true = 开始填写。
///
/// [onNote] 用来把「正在等确认」写进答题页的提示行——弹窗盖住了页面，
/// 不写一句用户会以为卡住了。
///
/// [stop] 传进来之后，「停止」在预览期间也生效：遮罩挡住了顶栏，点不到
/// 那颗按钮，所以信号置位时由这里把面板按「未确认」收起来。调用方看
/// `stop.stopped` 区分「用户取消」和「用户停止」（2026-12-05 真机）。
Future<bool> confirmPaperPreview(
  BuildContext context,
  PaperPreview preview, {
  void Function(String note)? onNote,
  RunStopSignal? stop,
}) async {
  onNote?.call('整卷已读 ${preview.rows.length} 题，确认后开始填写…');
  // 面板自己的出口（点取消/确认）会 complete 这个 cue；停止会抢在那之前
  // 返回 null，此时替用户把面板弹掉。两种收尾都要释放 race 的等待者。
  // 只弹「当前还是顶层的面板」：用户已经点了取消、路由正在退场时再来一次
  // pop 会弹到下面那一页。
  final Completer<void> closed = Completer<void>();
  final NavigatorState navigator = Navigator.of(context, rootNavigator: true);
  ModalRoute<dynamic>? sheetRoute;
  if (stop != null) {
    stop.race(closed.future).then((_) {
      if (stop.stopped &&
          navigator.mounted &&
          sheetRoute != null &&
          sheetRoute!.isCurrent) {
        navigator.pop(false);
      }
    });
  }
  final bool? ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    // 全项目对话框都不做过渡动画（§1.2）。这里也一样：面板滑入的 250ms 里
    // 「确认填写」一直在移动，手指/自动点击落下去很容易打空，表现为
    // 「点了没反应、要连点几次」（2026-12-02 真机验收遇到）。
    sheetAnimationStyle: AnimationStyle.noAnimation,
    // 关掉下拉关闭：整块面板跟按钮抢手势，手指按下时哪怕移了两三个像素，
    // 也会被判成拖拽而不是点击，按钮就「点不动」。这一层本来就只有
    // 取消/确认两个出口，下拉关闭不提供任何额外能力，只制造误触。
    enableDrag: false,
    // 也不接受点面板外面关闭：点了外面等同「取消」，会把刚算好的一卷丢掉。
    // 要停止就按顶栏「停止」（见上面的 [stop]），取消只走面板里那颗按钮。
    isDismissible: false,
    builder: (BuildContext ctx) {
      sheetRoute ??= ModalRoute.of(ctx);
      return PaperPreviewSheet(preview: preview);
    },
  );
  if (!closed.isCompleted) closed.complete();
  if (ok != true) onNote?.call('已取消填写：页面一题都没动');
  return ok == true;
}

/// 预览面板：整卷逐题列出，底部两个按钮。
class PaperPreviewSheet extends StatelessWidget {
  const PaperPreviewSheet({super.key, required this.preview});

  final PaperPreview preview;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = AppColors.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppDimens.s12, AppDimens.s12, AppDimens.s12, AppDimens.s4),
              child: Text(
                preview.title,
                key: const ValueKey<String>('paper-preview-title'),
                style: AppTypography.meta.copyWith(color: colors.textPrimary),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppDimens.s12, 0, AppDimens.s12, AppDimens.s8),
              child: Text(
                '下面是这一卷将要填进页面的答案。确认后才开始逐题落库，'
                '取消则页面保持原样。',
                style: AppTypography.meta.copyWith(color: colors.textSecondary),
              ),
            ),
            Expanded(
              child: ListView.separated(
                itemCount: preview.rows.length,
                separatorBuilder: (_, _) => Divider(
                    height: 1, color: colors.surfaceHigh),
                itemBuilder: (BuildContext ctx, int i) {
                  final PaperPreviewRow r = preview.rows[i];
                  return ListTile(
                    key: ValueKey<String>('paper-preview-row-$i'),
                    dense: true,
                    leading: Icon(
                      r.isMissing
                          ? Icons.error_outline
                          : (r.isLow
                              ? Icons.help_outline
                              : Icons.check_circle_outline),
                      size: 20,
                      color: r.isMissing
                          ? colors.overdue
                          : (r.isLow ? colors.textSecondary : colors.success),
                    ),
                    title: Text(
                      '第 ${r.number} 题 · ${r.type.label} · ${r.answerText}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      r.stem,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.meta,
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppDimens.s8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    key: const ValueKey<String>('paper-preview-cancel'),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: AppDimens.s8),
                  FilledButton(
                    key: const ValueKey<String>('paper-preview-fill'),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('确认填写'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

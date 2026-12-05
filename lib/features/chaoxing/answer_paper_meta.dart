/// 整卷题数的本机缓存（M7.5 Q8）：详情页只抽出 1 题时，也让用户知道这一卷多大。
///
/// 为什么要有：原生解析走的是「确认页 → 题目页」两跳，手机版题目页一次只渲染
/// 一题，所以详情页永远只显示第 1 题；用户看到 1 道题会以为整份作业只有一道。
/// 答题页在路由判定成功时已经知道真实题数（`PaperProbe.count` 或预取的
/// `NavParams.total`），把它按任务 id 记在 SharedPreferences 里，详情页读到就
/// 显示「整卷 49 题 · 点答题按顺序作答」。
///
/// **只存 SharedPreferences**：题数是这台设备上一次答这道作业时的观测值，
/// 不进数据库、不参与同步（同 `chaoxing_prefs.dart` 的口径）。
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/theme/app_colors.dart';
import 'package:qingdan/theme/app_typography.dart';

/// 一次观测到的整卷规模。
class PaperMeta {
  const PaperMeta({required this.total, this.subjective = 0});

  final int total;

  /// 其中主观题（简答 / 论述…）的条数；解析层判不出来时是 0。
  final int subjective;

  Map<String, Object?> toJson() =>
      <String, Object?>{'total': total, 'subjective': subjective};

  static PaperMeta? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? t = raw['total'];
    if (t is! num || t <= 0) return null;
    final Object? s = raw['subjective'];
    return PaperMeta(
      total: t.toInt(),
      subjective: s is num && s > 0 ? s.toInt() : 0,
    );
  }

  /// 详情页那一行字。
  ///
  /// [withEntryHint] = false 用于设置里关掉「显示答题入口」之后：那颗按钮不在
  /// 屏幕上，再写「点「答题」按顺序作答」就是让人去找一个不存在的东西。
  String line({bool withEntryHint = true}) {
    final String sub = subjective > 0 ? '（主观 $subjective）' : '';
    final String head = '整卷 $total 题$sub';
    return withEntryHint ? '$head · 点「答题」按顺序作答' : head;
  }
}

/// 题数缓存的读写；键前缀 `cx-paper-total:`。
class AnswerPaperMetaStore {
  /// [prefs] 只在测试里注入；生产走默认实例。
  AnswerPaperMetaStore([this._prefs]);

  static const String kKeyPrefix = 'cx-paper-total:';

  final SharedPreferences? _prefs;

  Future<SharedPreferences> _instance() async =>
      _prefs ?? await SharedPreferences.getInstance();

  Future<PaperMeta?> load(String taskId) async {
    if (taskId.isEmpty) return null;
    try {
      final SharedPreferences p = await _instance();
      final String? raw = p.getString('$kKeyPrefix$taskId');
      if (raw == null || raw.isEmpty) return null;
      return PaperMeta.fromJson(jsonDecode(raw));
    } on Exception {
      // 缓存坏了不该让详情页报错：读不到就当没记过。
      return null;
    }
  }

  Future<void> save(String taskId, PaperMeta meta) async {
    if (taskId.isEmpty || meta.total <= 0) return;
    try {
      final SharedPreferences p = await _instance();
      await p.setString('$kKeyPrefix$taskId', jsonEncode(meta.toJson()));
    } on Exception {
      // 同上：写失败只是下次还显示「点答题查看整卷题数」。
    }
  }
}

/// 详情页正文顶部那一行：读到缓存写题数，读不到写引导。
///
/// 自带的 FutureBuilder 让它能一行接进详情页（那个文件已经 278 行）。
class PaperMetaLine extends StatefulWidget {
  const PaperMetaLine({
    super.key,
    required this.taskId,
    this.showAnswerEntry = true,
    this.store,
  });

  final String taskId;

  /// 设置里的「显示答题入口」。关掉时：有缓存只写题数，没缓存整行不出现
  /// （引导语指向的按钮此时并不在屏幕上）。
  final bool showAnswerEntry;

  /// 测试注入；null = 用真实 prefs。
  final AnswerPaperMetaStore? store;

  @override
  State<PaperMetaLine> createState() => _PaperMetaLineState();
}

class _PaperMetaLineState extends State<PaperMetaLine> {
  PaperMeta? _meta;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final AnswerPaperMetaStore store = widget.store ?? AnswerPaperMetaStore();
    final PaperMeta? meta = await store.load(widget.taskId);
    if (!mounted) return;
    setState(() {
      _meta = meta;
      _loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 没加载完不占位：否则每次进详情页都会先闪一句「点答题查看整卷题数」。
    if (!_loaded) return const SizedBox.shrink();
    final PaperMeta? meta = _meta;
    // 入口关掉、又没有缓存：这一行只会告诉用户点一颗不存在的按钮，不如不占位。
    if (meta == null && !widget.showAnswerEntry) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text(
        meta?.line(withEntryHint: widget.showAnswerEntry) ?? '点「答题」查看整卷题数',
        key: const ValueKey<String>('detail-paper-meta'),
        style: AppTypography.meta.copyWith(color: AppColors.of(context).textFaint),
      ),
    );
  }
}

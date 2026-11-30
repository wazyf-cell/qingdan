part of 'chaoxing_model.dart';

/// 头部状态与角标计数：全部是派生值，不写任何状态。
///
/// 单独成 part 只为守住单文件 300 行；这些 getter 被头部、底部页签与
/// 「今天」提示条直接 `watch` 读取，放进扩展不影响调用点。
extension ChaoxingModelStatus on ChaoxingModel {
  bool get stale =>
      fetchedAt != null && now.difference(fetchedAt!) > ChaoxingModel.kStaleAfter;

  /// 头部那一句：刷新中 / 未刷新 / `22:20 更新`（跨天带日期）/ 过期后缀。
  /// 本体在 `chaoxing_counts.dart`，这边只转发。
  String get fetchedAtLabel => fetchedLabel(
      fetchedAt: fetchedAt, now: now, loading: loading, stale: stale);

  /// 本次失败的短文案（`null` = 没有失败）。本体同上。
  String? get errorText => refreshErrorText(error);

  /// 头部实际渲染的那一句。失败时用红字，并把「上次成功」的时间缀上——
  /// 否则「刷新失败」看不出你正看着的是几分钟前还是昨天下午的数据。
  String get statusText {
    final String? cause = refreshErrorText(error);
    if (cause == null) return fetchedAtLabel;
    final DateTime? at = fetchedAt;
    return at == null ? '刷新失败：$cause' : '刷新失败：$cause · ${hhmm(at)}';
  }

  /// 放不下完整句时用的短版：只留时间（没有时间就留状态）。
  String get statusTextCompact => compactLabel(
      fetchedAt: fetchedAt, loading: loading, hasError: statusIsError);

  bool get statusIsError => error != null;

  /// 待办总条数（底部页签角标，M5 定案第 10 条）。没有截止时间的待办也数进来。
  int get todoCount => _countTodos();

  /// 24 小时内到期的待办条数（「今天」页顶部提示条，M5 定案第 7 条）。
  int get dueSoonCount => _countTodos(within: const Duration(hours: 24));

  int _countTodos({Duration? within}) => countTodos(
        tasks: tasks,
        hidden: settings.hidden,
        now: now,
        fetched: fetchedAt != null,
        within: within,
      );
}

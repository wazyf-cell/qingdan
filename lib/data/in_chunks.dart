/// `WHERE x IN (?,?,…)` 的分片工具。
///
/// SQLite 的绑定变量上限是 999（老版本）/ 32766（新版本），一次塞一万个 id
/// 会直接抛。批 2① 的批量标注查询用它兜底：自用数据量本来到不了，但截断
/// 会**静默少数据**（行内标注凭空消失），所以宁可一次写对。
library;

/// 单个 IN 分片的最大元素数。留出余量，不与别的绑定参数抢名额。
const int kInChunkSize = 900;

/// 把 [ids] 切成若干片；空列表返回空（调用方不该发 `IN ()`，那是语法错误）。
Iterable<List<T>> inChunks<T>(List<T> ids) sync* {
  if (ids.isEmpty) return;
  for (int i = 0; i < ids.length; i += kInChunkSize) {
    final int end = i + kInChunkSize < ids.length ? i + kInChunkSize : ids.length;
    yield ids.sublist(i, end);
  }
}

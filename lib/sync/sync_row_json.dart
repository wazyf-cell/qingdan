/// 实体行 Map → 同步 JSON（camelCase）。
///
/// **只此一份**（批 1⑥）：意图推导（`intent_resolver`）与上传快照
/// （`sync_state_writer`）以前各写一份同样的规则，靠注释互相提醒「两边要
/// 一致」——规则改一处忘另一处，两条链就会看到不同的 payload，而且只在
/// 真机同步时暴露。收成唯一实现，两边都 import 它。
///
/// 纯函数、零 IO：不 import sqflite。意图推导的「纯函数」定位靠这条维持。
library;

import 'package:qingdan/data/row_diff.dart' show camelFieldName;
import 'package:qingdan/sync/local_only_columns.dart';

/// 不参与同步的行列（snake_case）。
///
/// `sort_order` 也在内：§5.3 定的是顺序走 order 实体，不进 payload。
const Set<String> kSyncRowSkipKeys = <String>{
  'last_synced_json',
  'rev',
  'device_id',
  'sort_order',
  ...kLocalOnlyRowColumns, // import_batch_id / is_active，见 sync_serializer
};

/// 行 Map → 同步 JSON：列名转 camelCase，跳过非业务键。
Map<String, Object?> rowToSyncJson(Map<String, Object?> row) =>
    <String, Object?>{
      for (final MapEntry<String, Object?> e in row.entries)
        if (!kSyncRowSkipKeys.contains(e.key)) camelFieldName(e.key): e.value,
    };

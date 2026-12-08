/// 标签关联的物理删除流水（同步用）。
///
/// `task_tags` 行在删任务 / 删标签时靠外键 CASCADE 消失，**不会自己产生
/// op-log**。而同步侧把「未上传的 delete 流水」当作物理删的唯一通道，不补流水
/// 云端那条 `entities/task_tag/<id>.json` 就永远留着，对端也会一直挂着一个
/// 指向已删对象的关联。
///
/// 收成一个小文件是因为两个 DAO（任务、标签）都要调，各写一份迟早漏一边。
library;

import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';

import '../domain/field_change.dart';
import '../domain/op_log_entry.dart';
import 'op_log_writer.dart';

/// 在同一事务里为这些关联 id 补 delete 流水。
Future<void> appendTagLinkDeletes(
  Transaction txn,
  OpLogWriter opLog,
  Iterable<String> linkIds,
) async {
  for (final String id in linkIds) {
    await opLog.append(
      txn,
      entityType: OpLogEntityType.taskTag,
      entityId: id,
      operation: OpLogOperation.delete,
      changes: const <FieldChange>[],
    );
  }
}

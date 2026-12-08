import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';

/// 迁移 v7（2026-12-08）：让「全部数据同步」有地方落。
///
/// 两件事：
/// 1. `task_tags` 补 `id` 与 `modified_time`——它原是复合主键、无主键列，
///    同步层的通用路径（按 `id` 读写、落基线、字段级 LWW）一条都用不上；
/// 2. 新建 `synced_settings`——偏好与凭据的镜像表。同步层把它当普通实体，
///    推拉合并全部复用既有引擎，不必另开一条同步通道。
///
/// 幂等：`runMigrations` 整条包在事务里，但重放（新库从 0 连跑 + 旧库升级）
/// 仍要安全，所以 ADD COLUMN 前先查 `PRAGMA table_info`，回填只补 `id IS NULL`。
Future<void> migrateV7(DatabaseExecutor db) async {
  await _addColumnIfMissing(db, 'task_tags', 'id', 'TEXT');
  await _addColumnIfMissing(db, 'task_tags', 'modified_time', 'INTEGER');
  // 回填用 `~` 拼接：id 会成为云端文件名，Windows 文件名不允许冒号。
  await db.execute(
      "UPDATE task_tags SET id = task_id || '~' || tag_id WHERE id IS NULL");
  await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_task_tags_id ON task_tags(id)');

  await db.execute('''
    CREATE TABLE IF NOT EXISTS synced_settings (
      id            TEXT PRIMARY KEY,
      value         TEXT,
      modified_time INTEGER NOT NULL
    )
  ''');
}

Future<void> _addColumnIfMissing(
  DatabaseExecutor db,
  String table,
  String column,
  String definition,
) async {
  final List<Map<String, Object?>> cols =
      await db.rawQuery('PRAGMA table_info($table)');
  final bool exists = cols.any((Map<String, Object?> c) => c['name'] == column);
  if (exists) return;
  await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
}

// 迁移 v7：task_tags 补 id/modified_time + synced_settings 建表。
//
// 幂等性是重点：`runMigrations` 在新库（0 连跑）与旧库（onUpgrade）两条路上
// 都会执行它，重跑不能炸（SQLite 的 ADD COLUMN 没有 IF NOT EXISTS）。

import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/data/migration_v7.dart';
import 'package:qingdan/data/migrations.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';

import 'dao_test_helper.dart' show ensureSqfliteFfi;

Future<Database> _open() async => databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: kLatestSchemaVersion,
        onCreate: (Database db, int version) =>
            runMigrations(db, fromVersion: 0, toVersion: version),
      ),
    );

void main() {
  ensureSqfliteFfi();

  test('新库跑完全量迁移：task_tags 有 id/modified_time，synced_settings 存在',
      () async {
    final Database db = await _open();
    final List<Map<String, Object?>> ttCols =
        await db.rawQuery('PRAGMA table_info(task_tags)');
    final Set<String> ttNames =
        ttCols.map((Map<String, Object?> c) => c['name']! as String).toSet();
    expect(ttNames, containsAll(<String>['id', 'modified_time']));

    final List<Map<String, Object?>> stCols =
        await db.rawQuery('PRAGMA table_info(synced_settings)');
    final Set<String> stNames =
        stCols.map((Map<String, Object?> c) => c['name']! as String).toSet();
    expect(stNames, containsAll(<String>['id', 'value', 'modified_time']));

    final List<Map<String, Object?>> meta = await db.query('_meta',
        where: 'key = ?', whereArgs: <Object?>['applied_migration']);
    expect(meta.first['value'], '$kLatestSchemaVersion');
    await db.close();
  });

  test('v7 重跑是 no-op（旧库升级路径会重复执行）', () async {
    final Database db = await _open();
    await db.insert('task_tags', <String, Object?>{
      'id': 't1~g1',
      'task_id': 't1',
      'tag_id': 'g1',
      'modified_time': 123,
    });

    await migrateV7(db);

    final List<Map<String, Object?>> rows = await db.query('task_tags');
    expect(rows, hasLength(1));
    expect(rows.first['id'], 't1~g1', reason: '重跑不能改写已有 id');
    await db.close();
  });

  test('老库（无 id 列）升级：回填 id 用 ~ 拼接', () async {
    // 手工造一个 v6 形状的库：task_tags 只有复合主键。
    final Database db = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 6,
        onCreate: (Database db, int version) async {
          await db.execute('CREATE TABLE tasks (id TEXT PRIMARY KEY)');
          await db.execute('CREATE TABLE tags (id TEXT PRIMARY KEY)');
          await db.execute('''
            CREATE TABLE task_tags (
              task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
              tag_id  TEXT NOT NULL REFERENCES tags(id)  ON DELETE CASCADE,
              PRIMARY KEY (task_id, tag_id)
            )
          ''');
        },
      ),
    );
    await db.insert('tasks', <String, Object?>{'id': 't1'});
    await db.insert('tags', <String, Object?>{'id': 'g1'});
    await db.insert('task_tags', <String, Object?>{'task_id': 't1', 'tag_id': 'g1'});

    await migrateV7(db);

    final List<Map<String, Object?>> rows = await db.query('task_tags');
    expect(rows.first['id'], 't1~g1');
    await db.close();
  });
}

// 「全量同步」的两块：task_tags 进同步，以及偏好/凭据镜像表。
//
// 用真磁盘库 + LocalFolderBackend（与 sync_two_device_test 同一套夹具），
// 因为要验的正是「两台设备各跑一轮之后，对方那里真的有了」。

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/tag.dart';
import 'package:qingdan/sync/secure_store.dart';
import 'package:qingdan/sync/sync_engine.dart';
import 'package:qingdan/sync/sync_serializer.dart';
import 'package:qingdan/sync/synced_settings.dart';

import 'sync_test_fixture.dart';

void main() {
  group('task_tags 进同步', () {
    late SyncTestFixture fx;

    setUp(() async => fx = await SyncTestFixture.create());
    tearDown(() async => fx.dispose());

    test('不变量：task_tag 排在 task / tag 之后（外键），且与表映射一一对应', () {
      expect(kEntityTypes.indexOf('task_tag'),
          greaterThan(kEntityTypes.indexOf('task')));
      expect(kEntityTypes.indexOf('task_tag'),
          greaterThan(kEntityTypes.indexOf('tag')));
      expect(kEntityTable['task_tag'], 'task_tags');
      expect(kEntityTypes.toSet(), kEntityTable.keys.toSet());
    });

    test('设备1 挂标签 → 设备2 同步后也有这条关联', () async {
      final String tagId =
          (await fx.device1.services.tagDao.insert(name: '重要')).id;
      final String taskId = (await fx.device1.tasks.create(
        title: '带标签的任务',
      ))
          .id;
      await fx.device1.services.tagDao
          .attachToTask(taskId: taskId, tagId: tagId);

      await fx.syncDevice(1);
      await fx.syncDevice(2);

      final List<Tag> tags =
          await fx.device2.services.tagDao.findByTask(taskId);
      expect(tags.map((Tag t) => t.id), contains(tagId),
          reason: '标签关联必须跟着任务一起到对端');
    });

    test('设备1 摘标签 → 设备2 同步后关联消失', () async {
      final String tagId =
          (await fx.device1.services.tagDao.insert(name: '临时')).id;
      final String taskId = (await fx.device1.tasks.create(
        title: '任务',
      ))
          .id;
      await fx.device1.services.tagDao
          .attachToTask(taskId: taskId, tagId: tagId);
      await fx.syncDevice(1);
      await fx.syncDevice(2);
      expect((await fx.device2.services.tagDao.findByTask(taskId)), isNotEmpty);

      await fx.device1.services.tagDao
          .detachFromTask(taskId: taskId, tagId: tagId);
      await fx.syncDevice(1);
      await fx.syncDevice(2);

      expect(await fx.device2.services.tagDao.findByTask(taskId), isEmpty);
    });

    test('TaskTag 的 id 是派生的 <task>~<tag>，map 往返不丢字段', () {
      final TaskTag link = TaskTag.of(taskId: 't1', tagId: 'g1');
      expect(link.id, 't1~g1');
      final TaskTag back = TaskTag.fromMap(link.toMap());
      expect(back.taskId, 't1');
      expect(back.tagId, 'g1');
      expect(back.modifiedTime, isNotNull);
    });
  });

  group('偏好 / 凭据镜像', () {
    late SyncTestFixture fx;

    setUp(() async => fx = await SyncTestFixture.create());
    tearDown(() async => fx.dispose());

    test('编码能还原各类型（bool / int / double / 列表 / 字符串）', () {
      expect(decodeSettingValue(encodeSettingValue(true))!.value, isTrue);
      expect(decodeSettingValue(encodeSettingValue(7))!.value, 7);
      expect(decodeSettingValue(encodeSettingValue(1.5))!.value, 1.5);
      expect(decodeSettingValue(encodeSettingValue(<String>['a', 'b']))!.value,
          <String>['a', 'b']);
      expect(decodeSettingValue(encodeSettingValue('x'))!.value, 'x');
      expect(decodeSettingValue('{坏数据'), isNull);
    });

    test('WebDAV 应用密码永不进表', () async {
      final InMemorySecureStore secure =
          InMemorySecureStore(<String, String>{
        'sync.webdav.password': 'must-not-leak',
        'chaoxing.cookie': 'u=1',
      });
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final SyncedSettingsMirror mirror =
          SyncedSettingsMirror(db: fx.device1.db, secure: secure);

      await mirror.pushToTable();

      final List<Map<String, Object?>> rows =
          await fx.device1.db.query(kSettingTable);
      final List<String> ids =
          rows.map((Map<String, Object?> r) => r['id']! as String).toList();
      expect(ids, contains('secret~chaoxing.cookie'));
      expect(ids, isNot(contains('secret~sync.webdav.password')),
          reason: '云盘钥匙传上云等于自毁');
    });

    test('同步开关本身不进表（A 关了不该把 B 也关掉）', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'sync.enabled': true,
        'ui.showBadges': false,
      });
      final SyncedSettingsMirror mirror = SyncedSettingsMirror(
          db: fx.device1.db, secure: InMemorySecureStore());

      await mirror.pushToTable();

      final List<Map<String, Object?>> rows =
          await fx.device1.db.query(kSettingTable);
      final List<String> ids =
          rows.map((Map<String, Object?> r) => r['id']! as String).toList();
      expect(ids, contains('pref~ui.showBadges'));
      expect(ids, isNot(contains('pref~sync.enabled')));
    });

    test('值没变就不写行（空轮询不制造上传意图）', () async {
      SharedPreferences.setMockInitialValues(
          <String, Object>{'ui.showBadges': true});
      final SyncedSettingsMirror mirror = SyncedSettingsMirror(
          db: fx.device1.db, secure: InMemorySecureStore());

      expect(await mirror.pushToTable(), 1);
      expect(await mirror.pushToTable(), 0);
    });

    test('表 → 源：远端合并后的值写回 prefs 与凭据库', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final InMemorySecureStore secure = InMemorySecureStore();
      final SyncedSettingsMirror mirror = SyncedSettingsMirror(
          db: fx.device1.db, secure: secure);

      await fx.device1.db.insert(kSettingTable, <String, Object?>{
        'id': 'pref~ui.defaultTab',
        'value': encodeSettingValue('course'),
        'modified_time': 1,
      });
      await fx.device1.db.insert(kSettingTable, <String, Object?>{
        'id': 'secret~answer.ai.p1.key',
        'value': encodeSettingValue('sk-test'),
        'modified_time': 1,
      });

      final int applied = await mirror.applyToSources();

      final SharedPreferences p = await SharedPreferences.getInstance();
      expect(p.getString('ui.defaultTab'), 'course');
      expect(secure.entries['answer.ai.p1.key'], 'sk-test');
      expect(applied, 2);
    });

    test('两端各改不同偏好 → 同步后两边都有对方的（真跑一轮引擎）', () async {
      SharedPreferences.setMockInitialValues(
          <String, Object>{'ui.showBadges': false});
      final SyncedSettingsMirror m1 = SyncedSettingsMirror(
        db: fx.device1.db,
        secure: InMemorySecureStore(),
      );
      await m1.pushToTable();
      await SyncEngine(
        backend: fx.backend,
        db: fx.device1.db,
        settingsMirror: m1,
      ).sync();

      // 设备2 这边换一套 prefs（模拟另一台设备自己的设置）。
      SharedPreferences.setMockInitialValues(
          <String, Object>{'trash.purgeDays': 7});
      final SyncedSettingsMirror m2 = SyncedSettingsMirror(
        db: fx.device2.db,
        secure: InMemorySecureStore(),
      );
      await SyncEngine(
        backend: fx.backend,
        db: fx.device2.db,
        settingsMirror: m2,
      ).sync();

      final List<Map<String, Object?>> rows =
          await fx.device2.db.query(kSettingTable);
      final Set<String> ids =
          rows.map((Map<String, Object?> r) => r['id']! as String).toSet();
      expect(ids, containsAll(<String>['pref~ui.showBadges', 'pref~trash.purgeDays']),
          reason: '设备2 应同时持有自己与设备1 的偏好');
    });
  });
}

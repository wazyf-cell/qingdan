/// 批 2②③④ 的回归测试：墓碑每轮只列一次、类型不匹配跳过、过期墓碑回收、
/// 空轮询不读整表。
///
/// 全部用真文件 IO（SyncTestFixture 的 LocalFolderBackend），只把 backend 与
/// stateWriter 包一层计数/故障壳——这两处是「请求次数」与「是否读整表」唯一
/// 可观测的接缝，不包就只能靠猜。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/sync/sync_backend.dart';
import 'package:qingdan/sync/sync_engine.dart';
import 'package:qingdan/sync/sync_serializer.dart';
import 'package:qingdan/sync/sync_state_writer.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';

import 'sync_test_fixture.dart';

void main() {
  late SyncTestFixture fx;

  setUp(() async {
    fx = await SyncTestFixture.create();
  });

  tearDown(() async {
    await fx.dispose();
  });

  /// 往云端直接写一份墓碑文件（模拟另一台设备删掉了某实体）。
  Future<void> putTombstone(String entityId, String type, int deletedAtMs) {
    return fx.backend.put(
      tombstoneRemotePath(entityId),
      encodeTombstoneJson(entityType: type, deletedAtMs: deletedAtMs),
    );
  }

  test('② 一轮同步只列一次 tombstones（不是每个类型各列一遍）', () async {
    final _CountingBackend counting = _CountingBackend(fx.backend);
    await SyncEngine(backend: counting, db: fx.device1.db).sync();

    expect(counting.listCount('tombstones'), 1,
        reason: '8 个实体类型共用同一份墓碑目录，只该列一次');
    // 实体目录仍是逐类型各列一次（各类型内容不同，不能合并）。
    expect(counting.listCount('entities/task'), 1);
  });

  test('② 墓碑类型不匹配时跳过，不误删同 id 的其它类型实体', () async {
    final String id = (await fx.device1.tasks.create(title: '别删我')).id;
    await fx.syncDevice(1);

    // 墓碑说「list 类型删了 id」，但本地这个 id 是 task。
    await putTombstone(id, 'list', DateTime.now().toUtc().millisecondsSinceEpoch);

    final report = await fx.syncDevice(1);
    expect(report.errors, isEmpty);
    expect(await fx.device1.taskRow(id), isNotNull,
        reason: '墓碑 type=list 不能删掉 task 行');
  });

  test('③ 超过 30 天的远端墓碑被回收（文件消失）', () async {
    final DateTime now = DateTime.now().toUtc();
    await putTombstone(
      'old-deleted-id',
      'task',
      now.subtract(const Duration(days: 31)).millisecondsSinceEpoch,
    );

    final report = await fx.syncDevice(1);

    expect(report.errors, isEmpty);
    expect(fx.cloudFileTree(), isNot(contains('tombstones/old-deleted-id.json')));
  });

  test('③ 未到 30 天的墓碑保留', () async {
    final DateTime now = DateTime.now().toUtc();
    await putTombstone(
      'fresh-deleted-id',
      'task',
      now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
    );

    final report = await fx.syncDevice(1);

    expect(report.errors, isEmpty);
    expect(fx.cloudFileTree(), contains('tombstones/fresh-deleted-id.json'));
  });

  test('③ 回收失败不删（记 warnings，下一轮再试）', () async {
    final DateTime now = DateTime.now().toUtc();
    await putTombstone(
      'stuck-deleted-id',
      'task',
      now.subtract(const Duration(days: 31)).millisecondsSinceEpoch,
    );

    final _FailingDeleteBackend failing = _FailingDeleteBackend(fx.backend);
    final report = await SyncEngine(backend: failing, db: fx.device1.db).sync();

    expect(report.warnings, isNotEmpty, reason: '删除失败必须进报告');
    // 关键：不能记进 errors。协调器把「errors 非空」当整轮失败并退避重试，
    // 一条删不掉的过期墓碑会让每次同步都显示失败——数据其实早对齐了。
    expect(report.errors, isEmpty, reason: '回收失败是清理问题，不是同步失败');
    expect(fx.cloudFileTree(), contains('tombstones/stuck-deleted-id.json'),
        reason: '删失败就不能当删掉了');
  });

  test('④ 空轮询不重读整表：无意图时每类型只读一次（用于推导），不读第二次', () async {
    await fx.device1.tasks.create(title: '先同步一次');
    await fx.syncDevice(1);

    // 第二次同步：本地无改动、云端无改动 → intents 全空。
    final _CountingWriter writer = _CountingWriter();
    final report = await SyncEngine(
      backend: fx.backend,
      db: fx.device1.db,
      writer: writer,
    ).sync();

    expect(report.uploaded, 0);
    expect(report.downloaded, 0);
    expect(writer.readAllRowsCalls, kEntityTypes.length,
        reason: '只有推导阶段那一次；推送阶段重读整表已被空轮询短路掉');
  });
}

/// 只数 `list()` 次数的后端壳。
class _CountingBackend extends SyncBackend {
  _CountingBackend(this._inner);

  final SyncBackend _inner;
  final Map<String, int> _lists = <String, int>{};

  int listCount(String namespace) => _lists[namespace] ?? 0;

  @override
  Future<void> ensureReady() => _inner.ensureReady();

  @override
  Future<List<RemoteObject>> list(String namespace) {
    _lists[namespace] = (_lists[namespace] ?? 0) + 1;
    return _inner.list(namespace);
  }

  @override
  Future<({List<int> bytes, String? etag})> get(String path) => _inner.get(path);

  @override
  Future<String?> put(String path, List<int> bytes, {String? ifMatchEtag}) =>
      _inner.put(path, bytes, ifMatchEtag: ifMatchEtag);

  @override
  Future<void> delete(String path, {String? ifMatchEtag}) =>
      _inner.delete(path, ifMatchEtag: ifMatchEtag);

  @override
  Future<BackendCapabilities> capabilities() => _inner.capabilities();
}

/// 墓碑删除必失败的后端壳（验证「失败不删」）。
class _FailingDeleteBackend extends _CountingBackend {
  _FailingDeleteBackend(super.inner);

  @override
  Future<void> delete(String path, {String? ifMatchEtag}) {
    if (path.startsWith('tombstones/')) {
      throw StateError('模拟删除失败：$path');
    }
    return super.delete(path, ifMatchEtag: ifMatchEtag);
  }
}

/// 只数 `readAllRows` 次数的写入器壳。
class _CountingWriter extends SyncStateWriter {
  int readAllRowsCalls = 0;

  @override
  Future<Map<String, Map<String, Object?>>> readAllRows(
    Database db,
    String type,
  ) {
    readAllRowsCalls++;
    return super.readAllRows(db, type);
  }
}

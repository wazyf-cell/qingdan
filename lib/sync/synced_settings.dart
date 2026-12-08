/// 偏好与凭据的同步镜像（2026-12-08 主人定案：除 WebDAV 应用密码外全部同步）。
///
/// 做法：把 prefs / 系统凭据库里的键值**镜像**进 `synced_settings` 表，让它变成
/// 同步引擎眼里的一个普通实体（`kEntityTypes` 里的 `setting`）。推拉、三路合并、
/// 墓碑全部复用既有引擎，不另开同步通道。
///
/// 一轮同步的前后各做一件事：
/// 1. [pushToTable]：源（prefs/凭据库）→ 表。只有值变了才更新行与 `modified_time`，
///    否则每轮都会判「有变更」→ 死循环上传。
/// 2. [applyToSources]：表 → 源。远端合并后的值写回 prefs/凭据库；同样只在
///    不一致时写，避免把本地改动再抖一遍。
///
/// 两条硬约束：
/// - **WebDAV 应用密码永不进表**（[kSecretDenyList]）：它是同步本身所需的凭据，
///   传上云等于把云盘钥匙放进云盘；
/// - 设备本地簿记（上次拉取时间、课表指纹）不镜像：它们描述的是**这台设备**
///   的节奏，同步过去只会让另一台设备少拉一次。
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';

import 'secure_store.dart';

/// 同步实体类型名与表名（`kEntityTable` / `kEntityTypes` 里用同一对）。
const String kSettingEntityType = 'setting';
const String kSettingTable = 'synced_settings';

/// 镜像进表的 prefs 键前缀之外的一切；这里列的是**不镜像**的。
const Set<String> kPrefDenyList = <String>{
  // 设备本地节奏：同步过去会让另一台设备跳过它自己该拉的那一次。
  'jiaowu.lastFetchAt',
  'jiaowu.fingerprint',
  // 同步开关本身：A 关掉同步会把 B 也关掉，B 之后改的东西再也传不回来，
  // 两端从此单向甚至完全停摆。开关是「这台设备要不要连」的决定，不是数据。
  'sync.enabled',
};

/// 不镜像的凭据键。WebDAV 应用密码是同步的前提，传上云即自毁。
const Set<String> kSecretDenyList = <String>{'sync.webdav.password'};

/// 表里的 `id`：`pref~<key>` 或 `secret~<key>`。加前缀是因为两类键同表。
///
/// 分隔符用 `~` 不用 `:`：id 会成为云端文件名，Windows 不允许冒号。
String settingIdForPref(String key) => 'pref~$key';
String settingIdForSecret(String key) => 'secret~$key';

/// 值 + 类型一起存：表里只有一列 TEXT，回写 prefs 时要知道原类型。
/// 形如 `{"t":"bool","v":true}`；字符串也走同一形状，不搞特例。
String encodeSettingValue(Object? value) {
  final Map<String, Object?> box = switch (value) {
    final bool v => <String, Object?>{'t': 'bool', 'v': v},
    final int v => <String, Object?>{'t': 'int', 'v': v},
    final double v => <String, Object?>{'t': 'double', 'v': v},
    final List<String> v => <String, Object?>{'t': 'strlist', 'v': v},
    _ => <String, Object?>{'t': 'string', 'v': value?.toString() ?? ''},
  };
  return jsonEncode(box);
}

/// [encodeSettingValue] 的逆过程。解不开返回 null（远端脏数据不该炸同步）。
({String type, Object? value})? decodeSettingValue(String raw) {
  try {
    final Map<String, Object?> box =
        (jsonDecode(raw) as Map<Object?, Object?>).cast<String, Object?>();
    return (type: box['t'] as String? ?? 'string', value: box['v']);
  } on Object {
    return null;
  }
}

/// 一轮同步前后调用的镜像器。无状态（每次从参数拿 db/prefs/secure）。
class SyncedSettingsMirror {
  const SyncedSettingsMirror({
    required this.db,
    required this.secure,
    this.prefs,
  });

  final Database db;
  final SecureStore secure;

  /// 测试注入用；生产省略，每次现取。
  final SharedPreferences? prefs;

  Future<SharedPreferences> _prefsInstance() async =>
      prefs ?? await SharedPreferences.getInstance();

  /// 源 → 表。返回写了几行（0 = 没有变化，不产生上传意图）。
  Future<int> pushToTable({DateTime? now}) async {
    final SharedPreferences p = await _prefsInstance();
    final int stamp =
        (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch;
    final Map<String, String> existing = await _readTable();

    int written = 0;
    // `SharedPreferences` 没有 getAll，只有 getKeys + 逐类型读。
    for (final String key in p.getKeys()) {
      if (kPrefDenyList.contains(key)) continue;
      final Object? value = p.get(key);
      if (value == null) continue;
      final String id = settingIdForPref(key);
      final String encoded = encodeSettingValue(value);
      if (existing[id] == encoded) continue;
      await _writeRow(id, encoded, stamp);
      written++;
    }

    final Map<String, String> secrets = await secure.readAll();
    for (final MapEntry<String, String> e in secrets.entries) {
      if (kSecretDenyList.contains(e.key)) continue;
      if (e.value.isEmpty) continue;
      final String id = settingIdForSecret(e.key);
      final String encoded = encodeSettingValue(e.value);
      if (existing[id] == encoded) continue;
      await _writeRow(id, encoded, stamp);
      written++;
    }
    return written;
  }

  /// 表 → 源。返回写回了几项。
  ///
  /// 只在值不同时写：本地刚改过、远端还没合进来的键不该被覆盖成旧值——
  /// 合并已经由引擎做完，这里拿到的就是合并后的终态。
  Future<int> applyToSources() async {
    final SharedPreferences p = await _prefsInstance();
    final Map<String, String> rows = await _readTable();
    int applied = 0;

    for (final MapEntry<String, String> e in rows.entries) {
      final String id = e.key;
      final int sep = id.indexOf('~');
      if (sep <= 0) continue;
      final String kind = id.substring(0, sep);
      final String key = id.substring(sep + 1);
      final ({String type, Object? value})? box = decodeSettingValue(e.value);
      if (box == null) continue;

      if (kind == 'pref') {
        if (kPrefDenyList.contains(key)) continue;
        if (encodeSettingValue(p.get(key)) == e.value) continue;
        await _writePref(p, key, box.type, box.value);
        applied++;
      } else if (kind == 'secret') {
        if (kSecretDenyList.contains(key)) continue;
        final String value = box.value?.toString() ?? '';
        if (value.isEmpty) continue;
        if (await secure.read(key) == value) continue;
        await secure.write(key, value);
        applied++;
      }
    }
    return applied;
  }

  Future<void> _writePref(
      SharedPreferences p, String key, String type, Object? value) async {
    switch (type) {
      case 'bool':
        await p.setBool(key, value == true);
      case 'int':
        await p.setInt(key, (value as num?)?.toInt() ?? 0);
      case 'double':
        await p.setDouble(key, (value as num?)?.toDouble() ?? 0);
      case 'strlist':
        await p.setStringList(
            key, (value as List<Object?>?)?.map((Object? v) => '$v').toList() ??
                const <String>[]);
      default:
        await p.setString(key, value?.toString() ?? '');
    }
  }

  Future<Map<String, String>> _readTable() async {
    final List<Map<String, Object?>> rows = await db.query(kSettingTable);
    return <String, String>{
      for (final Map<String, Object?> r in rows)
        r['id']! as String: (r['value'] as String?) ?? '',
    };
  }

  Future<void> _writeRow(String id, String value, int stamp) =>
      db.insert(
        kSettingTable,
        <String, Object?>{
          'id': id,
          'value': value,
          'modified_time': stamp,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
}

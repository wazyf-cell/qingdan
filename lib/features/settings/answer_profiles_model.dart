// ignore_for_file: prefer_initializing_formals — 命名参数不能以 _ 开头
/// AI 答题配置的本地存储：多份配置、一份生效；Key 只进系统凭据库。
///
/// 配置本体（名称/协议/URL/模型）存 SharedPreferences——它是这台设备的使用习惯，
/// 不进数据库、不参与同步；Key 走 [SecureStore]（Windows 凭据管理器 / Android
/// Keystore），与云盘密码、学习通 Cookie 同一铁律。UI 只与本模型交互，不碰存储。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/sync/secure_store.dart';

class AnswerProfilesModel extends ChangeNotifier {
  AnswerProfilesModel({required SecureStore secure, SharedPreferences? prefs})
      : _secure = secure,
        _prefs = prefs;

  static const String kProfilesKey = 'answer.ai.profiles';
  static const String kActiveKey = 'answer.ai.active';

  final SecureStore _secure;
  final SharedPreferences? _prefs;

  List<AiProfile> profiles = const <AiProfile>[];
  String? activeId;

  AiProfile? get active {
    final String? id = activeId;
    if (id == null) return null;
    for (final AiProfile p in profiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> load() async {
    final SharedPreferences p = await _instance();
    final String? raw = p.getString(kProfilesKey);
    profiles = <AiProfile>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List) {
          profiles = <AiProfile>[
            for (final Object? e in decoded)
              if (e is Map) AiProfile.fromJson(e.cast<String, Object?>()),
          ];
        }
      } on FormatException {
        // 手改坏了就当作空表，不炸设置页。
        profiles = <AiProfile>[];
      }
    }
    activeId = p.getString(kActiveKey);
    if (activeId != null && active == null) activeId = null;
    notifyListeners();
  }

  Future<void> upsert(AiProfile profile) async {
    final List<AiProfile> next = <AiProfile>[...profiles];
    final int at = next.indexWhere((AiProfile p) => p.id == profile.id);
    if (at >= 0) {
      next[at] = profile;
    } else {
      next.add(profile);
      activeId ??= profile.id;
    }
    profiles = next;
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String id) async {
    profiles =
        <AiProfile>[for (final AiProfile p in profiles) if (p.id != id) p];
    if (activeId == id) activeId = profiles.isEmpty ? null : profiles.first.id;
    await _secure.delete('answer.ai.$id.key');
    notifyListeners();
    await _persist();
  }

  Future<void> setActive(String id) async {
    if (activeId == id) return;
    activeId = id;
    notifyListeners();
    await _persist();
  }

  /// 写 Key：空串等于删除。
  Future<void> setKey(String id, String key) async {
    final String value = key.trim();
    if (value.isEmpty) {
      await _secure.delete('answer.ai.$id.key');
    } else {
      await _secure.write('answer.ai.$id.key', value);
    }
    notifyListeners();
  }

  Future<String> keyOf(String id) async =>
      (await _secure.read('answer.ai.$id.key')) ?? '';

  Future<bool> hasKey(String id) async => (await keyOf(id)).isNotEmpty;

  Future<void> _persist() async {
    final SharedPreferences p = await _instance();
    await p.setString(
        kProfilesKey,
        jsonEncode(<Map<String, Object?>>[
          for (final AiProfile profile in profiles) profile.toJson(),
        ]));
    final String? id = activeId;
    if (id == null) {
      await p.remove(kActiveKey);
    } else {
      await p.setString(kActiveKey, id);
    }
  }

  Future<SharedPreferences> _instance() async =>
      _prefs ?? await SharedPreferences.getInstance();

  /// 生成一个稳定的新 id（时间戳 + 序号，够本地唯一）。
  String newId() =>
      'p${DateTime.now().microsecondsSinceEpoch}${profiles.length}';
}

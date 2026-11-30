// ignore_for_file: prefer_initializing_formals — 命名参数不能以 _ 开头
/// 题库（脚本源）配置的本地存储：多份配置、一份生效、AI 兜底开关。
///
/// 与 AI 配置同一套规矩：配置本体进 SharedPreferences（本机使用习惯，不同步），
/// 令牌只进系统凭据库。题库按需现查，不缓存答案——老师改题后缓存只会害人。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/sync/secure_store.dart';

class AnswerBankModel extends ChangeNotifier {
  AnswerBankModel({required SecureStore secure, SharedPreferences? prefs})
      : _secure = secure,
        _prefs = prefs;

  static const String kProfilesKey = 'answer.bank.profiles';
  static const String kActiveKey = 'answer.bank.active';
  static const String kAiFallbackKey = 'answer.bank.aiFallback';

  final SecureStore _secure;
  final SharedPreferences? _prefs;

  List<AnswerBankProfile> banks = const <AnswerBankProfile>[];
  String? activeId;

  /// 题库搜不到时是否让 AI 补答（设计 §5.3，默认开）。
  bool aiFallback = true;

  AnswerBankProfile? get active {
    final String? id = activeId;
    if (id == null) return null;
    for (final AnswerBankProfile p in banks) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 当前是否有一份启用的题库可查。
  bool get hasActive => active?.enabled == true && active!.url.trim().isNotEmpty;

  /// 真正参与查题的题库，按查询顺序排列：优先的那份排最前，其余按列表顺序。
  ///
  /// 多份可以同时用——依次查，第一份命中就用；只想用一份就把别的停用。
  List<AnswerBankProfile> get queryables {
    final List<AnswerBankProfile> on = <AnswerBankProfile>[
      for (final AnswerBankProfile p in banks)
        if (p.enabled && p.url.trim().isNotEmpty) p,
    ];
    final String? id = activeId;
    if (id == null || on.length < 2) return on;
    on.sort((AnswerBankProfile a, AnswerBankProfile b) {
      if (a.id == id) return -1;
      if (b.id == id) return 1;
      return banks.indexOf(a).compareTo(banks.indexOf(b));
    });
    return on;
  }

  /// 是否至少有一份可查的题库。
  bool get hasQueryable => queryables.isNotEmpty;

  Future<void> load() async {
    final SharedPreferences p = await _instance();
    final String? raw = p.getString(kProfilesKey);
    banks = <AnswerBankProfile>[];
    if (raw != null && raw.isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(raw);
        if (decoded is List) {
          banks = <AnswerBankProfile>[
            for (final Object? e in decoded)
              if (e is Map) AnswerBankProfile.fromJson(e.cast<String, Object?>()),
          ];
        }
      } on FormatException {
        banks = const <AnswerBankProfile>[];
      }
    }
    activeId = p.getString(kActiveKey);
    if (activeId != null && active == null) activeId = null;
    aiFallback = p.getBool(kAiFallbackKey) ?? true;
    notifyListeners();
  }

  Future<void> upsert(AnswerBankProfile profile) async {
    final List<AnswerBankProfile> next = <AnswerBankProfile>[...banks];
    final int at = next.indexWhere((AnswerBankProfile p) => p.id == profile.id);
    if (at >= 0) {
      next[at] = profile;
    } else {
      next.add(profile);
      activeId ??= profile.id;
    }
    banks = next;
    notifyListeners();
    await _persist();
  }

  Future<void> remove(String id) async {
    banks = <AnswerBankProfile>[
      for (final AnswerBankProfile p in banks)
        if (p.id != id) p,
    ];
    if (activeId == id) activeId = banks.isEmpty ? null : banks.first.id;
    await _secure.delete('answer.bank.$id.key');
    notifyListeners();
    await _persist();
  }

  Future<void> setActive(String id) async {
    if (activeId == id) return;
    activeId = id;
    notifyListeners();
    await _persist();
  }

  Future<void> setAiFallback(bool value) async {
    if (aiFallback == value) return;
    aiFallback = value;
    notifyListeners();
    final SharedPreferences p = await _instance();
    await p.setBool(kAiFallbackKey, value);
  }

  Future<void> setEnabled(AnswerBankProfile p, bool enabled) =>
      upsert(p.copyWith(enabled: enabled));

  /// 写令牌：空串等于删除。
  Future<void> setToken(String id, String token) async {
    final String value = token.trim();
    if (value.isEmpty) {
      await _secure.delete('answer.bank.$id.key');
    } else {
      await _secure.write('answer.bank.$id.key', value);
    }
    notifyListeners();
  }

  Future<String> tokenOf(String id) async =>
      (await _secure.read('answer.bank.$id.key')) ?? '';

  Future<bool> hasToken(String id) async => (await tokenOf(id)).isNotEmpty;

  Future<void> _persist() async {
    final SharedPreferences p = await _instance();
    await p.setString(
      kProfilesKey,
      jsonEncode(<Map<String, Object?>>[
        for (final AnswerBankProfile profile in banks) profile.toJson(),
      ]),
    );
    final String? id = activeId;
    if (id == null) {
      await p.remove(kActiveKey);
    } else {
      await p.setString(kActiveKey, id);
    }
  }

  Future<SharedPreferences> _instance() async =>
      _prefs ?? await SharedPreferences.getInstance();

  String newId() =>
      'b${DateTime.now().microsecondsSinceEpoch}${banks.length}';
}

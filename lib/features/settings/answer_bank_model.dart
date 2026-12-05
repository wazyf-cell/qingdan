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
import 'package:qingdan/domain/answer_bank_chain.dart';
import 'package:qingdan/domain/answer_mode.dart';
import 'package:qingdan/sync/secure_store.dart';

class AnswerBankModel extends ChangeNotifier {
  AnswerBankModel({required SecureStore secure, SharedPreferences? prefs})
      : _secure = secure,
        _prefs = prefs;

  static const String kProfilesKey = 'answer.bank.profiles';
  static const String kActiveKey = 'answer.bank.active';

  /// 旧版的布尔开关：只保留读取（迁移用），不再写入。
  static const String kAiFallbackKey = 'answer.bank.aiFallback';
  static const String kModeKey = 'answer.bank.mode';

  final SecureStore _secure;
  final SharedPreferences? _prefs;

  List<AnswerBankProfile> banks = const <AnswerBankProfile>[];
  String? activeId;

  /// 最近一次查题时每份题库的状态（命中 / 空 / 超时 / 报错 / 跳过）。
  ///
  /// 纯内存、不落库：只用来在设置页画一个状态点，重启后自然消失——
  /// 上次能不能查通是运行时事实，不是配置。
  List<BankLinkReport> lastReports = const <BankLinkReport>[];

  void setLastReports(List<BankLinkReport> reports) {
    lastReports = reports;
    notifyListeners();
  }

  /// 某份题库最近一次的状态；没查过就是 null。
  BankLinkState? lastStateOf(String id) {
    for (final BankLinkReport r in lastReports) {
      if (r.id == id) return r.state;
    }
    return null;
  }

  /// 答题来源模式（三选一，默认「题库 + AI 兜底」）。
  AnswerMode mode = AnswerMode.bankThenAi;

  /// 旧接口：等价于「题库查不到时让 AI 补答」。
  ///
  /// 现在只是 [mode] 的一个视图，读写都落到模式下，不做第二份真值——
  /// 两个开关各存一份迟早会打架。
  bool get aiFallback => mode == AnswerMode.bankThenAi;

  Future<void> setAiFallback(bool value) =>
      setMode(value ? AnswerMode.bankThenAi : AnswerMode.bankOnly);

  Future<void> setMode(AnswerMode value) async {
    if (mode == value) return;
    mode = value;
    notifyListeners();
    final SharedPreferences p = await _instance();
    await p.setString(kModeKey, value.name);
  }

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

  /// 真正参与查题的题库，按查询顺序排列：优先的那份排最前，其余按
  /// [AnswerBankProfile.order] 升序（相同再按列表顺序）。
  ///
  /// 多份可以同时用——依次查，第一份命中就用；只想用一份就把别的停用。
  List<AnswerBankProfile> get queryables {
    final List<AnswerBankProfile> on = <AnswerBankProfile>[
      for (final AnswerBankProfile p in banks)
        if (p.enabled && p.url.trim().isNotEmpty) p,
    ];
    if (on.length < 2) return on;
    final String? id = activeId;
    final Map<String, int> at = <String, int>{
      for (int i = 0; i < banks.length; i++) banks[i].id: i,
    };
    on.sort((AnswerBankProfile a, AnswerBankProfile b) {
      if (id != null && a.id == id) return -1;
      if (id != null && b.id == id) return 1;
      final int byOrder = a.order.compareTo(b.order);
      if (byOrder != 0) return byOrder;
      return (at[a.id] ?? 0).compareTo(at[b.id] ?? 0);
    });
    return on;
  }

  /// 上移（[delta] 为 -1）或下移（+1）一份题库，随后把 order 重排成 0..n-1。
  ///
  /// 只有星标「优先」不够用：10 个库时用户没法控制第 2 到第 10 个谁先查。
  Future<void> reorder(String id, int delta) async {
    final int at = banks.indexWhere((AnswerBankProfile p) => p.id == id);
    if (at < 0) return;
    final int to = at + delta;
    if (to < 0 || to >= banks.length) return;
    final List<AnswerBankProfile> next = <AnswerBankProfile>[...banks];
    final AnswerBankProfile moved = next.removeAt(at);
    next.insert(to, moved);
    banks = <AnswerBankProfile>[
      for (int i = 0; i < next.length; i++) next[i].copyWith(order: i),
    ];
    notifyListeners();
    await _persist();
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
    // 新键优先；没有就按旧布尔迁移一次（true = 题库 + AI，false = 仅题库）。
    // 旧键不删：万一回退到旧版本，那边还读得到自己的值。
    final String? modeName = p.getString(kModeKey);
    mode = modeName != null
        ? AnswerMode.fromName(modeName)
        : ((p.getBool(kAiFallbackKey) ?? true)
            ? AnswerMode.bankThenAi
            : AnswerMode.bankOnly);
    notifyListeners();
  }

  Future<void> upsert(AnswerBankProfile profile) async {
    final List<AnswerBankProfile> next = <AnswerBankProfile>[...banks];
    final int at = next.indexWhere((AnswerBankProfile p) => p.id == profile.id);
    if (at >= 0) {
      next[at] = profile;
    } else {
      // 新加的排在最后：已有的 order 可能已经被「上移/下移」改成 0..n-1，
      // 沿用 profile.order（默认 0）会让新库插到队伍最前面。
      next.add(profile.copyWith(order: next.length));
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

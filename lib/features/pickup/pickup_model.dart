// ignore_for_file: prefer_initializing_formals — 命名参数不能以 _ 开头
/// 取件码的本地状态：三档打开策略 + 自己导入的站点。
///
/// 只存**导入的那部分**（`pickup.sites`，schema 1 的 JSON 数组），不存整份生效
/// 列表——内置 7 条始终以 `kPickupSites` 为准，这样以后版本改了内置链接，用户
/// 不用手动再导入一遍。生效列表 = `mergePickupSites(内置, 导入)`，「恢复内置
/// 7 条」就是清空导入表。
///
/// 不进数据库、不参与同步：这是这台设备的跳转习惯（装了什么 App、习惯用哪个
/// 浏览器），同步过去只会互相覆盖。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/pickup_import.dart';
import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/domain/pickup_sites.dart';

class PickupModel extends ChangeNotifier {
  PickupModel({SharedPreferences? prefs}) : _prefs = prefs;

  /// 打开策略，值取 `PickupRouteMode.name`（与 `SettingsModel` 存 `ShellTab.name` 一致）。
  static const String kRouteModeKey = 'pickup.routeMode';

  /// 用户导入的站点（schema 1 的 JSON 数组），与内置按 id 合并。
  static const String kImportedSitesKey = 'pickup.sites';

  /// 是否把「取件」放成底部导航的第 5 个页签，默认关。
  ///
  /// 关掉时整页不出现，清单页右上角那个图标照旧在——两条入口共用同一份数据。
  static const String kShowAsTabKey = 'pickup.showAsTab';

  final SharedPreferences? _prefs;

  PickupRouteMode routeMode = PickupRouteMode.auto;

  /// 取件页是否作为底部导航页签显示，持久化键见 [kShowAsTabKey]。
  bool showAsTab = false;

  /// 导入的站点，持久化原文见 [kImportedSitesKey]。
  List<PickupSite> imported = const <PickupSite>[];

  /// 上次读本地原文时有几条站点没解析出来（一次性提示，设置页取走即清）。
  ///
  /// 以前这里直接丢掉错误：prefs 被手改过或旧版本写坏了，用户只会看到
  /// 「我加的站点不见了」，没有任何线索。文案只带条数——站点原文里可能有
  /// 查询串，不进日志也不进界面。
  String? badDataHint;

  void clearBadDataHint() {
    if (badDataHint == null) return;
    badDataHint = null;
    notifyListeners();
  }

  /// 弹层实际渲染的列表：内置在前、导入的新 id 在后，同 id 用导入的覆盖。
  List<PickupSite> get sites => mergePickupSites(kPickupSites, imported);

  /// 有自定义站点时才需要提示「恢复内置」。
  bool get hasCustomSites => imported.isNotEmpty;

  /// 这条站点是不是用户自己加/改过的（不在内置清单里，或覆盖了内置同名 id）。
  bool isCustom(String id) => imported.any((PickupSite s) => s.id == id);

  Future<void> load() async {
    final SharedPreferences p = await _instance();
    routeMode = PickupRouteMode.fromStorage(p.getString(kRouteModeKey));
    showAsTab = p.getBool(kShowAsTabKey) ?? false;
    final String? raw = p.getString(kImportedSitesKey);
    imported = const <PickupSite>[];
    badDataHint = null;
    if (raw != null && raw.isNotEmpty) {
      // 存坏了（手改 prefs / 旧版本）就当没有自定义站点，不炸设置页也不炸弹层。
      final PickupImportResult parsed = parsePickupSitesJson(raw);
      imported = parsed.sites;
      if (parsed.hasErrors) {
        // 只记条数与错误条目的序号，不打原文：站点链接可能带查询串/令牌。
        debugPrint('取件自定义站点有 ${parsed.errors.length} 条读不出来，已跳过');
        badDataHint = '有 ${parsed.errors.length} 条自定义取件站点读不出来，已跳过';
      }
    }
    notifyListeners();
  }

  Future<void> setRouteMode(PickupRouteMode mode) async {
    if (routeMode == mode) return;
    routeMode = mode;
    notifyListeners();
    await (await _instance()).setString(kRouteModeKey, mode.storageValue);
  }

  /// 开关底部导航的第 5 个页签。切页签由调用方处理（这里只改状态、落盘）。
  Future<void> setShowAsTab(bool value) async {
    if (showAsTab == value) return;
    showAsTab = value;
    notifyListeners();
    await (await _instance()).setBool(kShowAsTabKey, value);
  }

  /// 删掉一条自己导入的站点。
  ///
  /// 删的是导入表里的那条：覆盖过内置的删掉后回落到内置原文，纯自建的删掉后
  /// 就没了。内置 7 条本身删不动（不在导入表里，这里直接返回）。
  Future<void> removeSite(String id) async {
    final List<PickupSite> next =
        imported.where((PickupSite s) => s.id != id).toList();
    if (next.length == imported.length) return;
    imported = next;
    notifyListeners();
    if (next.isEmpty) {
      await (await _instance()).remove(kImportedSitesKey);
    } else {
      await _persist();
    }
  }

  /// 导入一段 schema 1 的 JSON。解析失败的条目跳过、其余照常合并。
  ///
  /// 返回解析结果，界面据此显示「合并了几条、哪几条不对」。什么都没解析出来
  /// 时不写库，免得把已有导入冲成空表。
  Future<PickupImportResult> importSites(String raw) async {
    final PickupImportResult parsed = parsePickupSitesJson(raw);
    if (parsed.sites.isEmpty) return parsed;
    imported = mergePickupSites(imported, parsed.sites);
    notifyListeners();
    await _persist();
    return parsed;
  }

  /// 清空导入表，回到内置 7 条（内置的覆盖也随之失效）。
  Future<void> resetToBuiltIn() async {
    if (imported.isEmpty) return;
    imported = const <PickupSite>[];
    notifyListeners();
    await (await _instance()).remove(kImportedSitesKey);
  }

  Future<void> _persist() async {
    final String raw = jsonEncode(<Map<String, Object?>>[
      for (final PickupSite s in imported) pickupSiteToJson(s),
    ]);
    await (await _instance()).setString(kImportedSitesKey, raw);
  }

  Future<SharedPreferences> _instance() async =>
      _prefs ?? await SharedPreferences.getInstance();
}

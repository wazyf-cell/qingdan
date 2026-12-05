/// 取件码本地状态：策略与导入站点各自落盘、重启后仍是同一份。
///
/// 关键不变量：只存**导入的那部分**，生效列表永远是「内置 7 条 + 导入」合并的
/// 结果——升级换了内置链接，用户不用再导一遍；「恢复内置」就是清空导入表。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/pickup_import.dart';
import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';

Future<PickupModel> _load() async {
  final SharedPreferences p = await SharedPreferences.getInstance();
  final PickupModel m = PickupModel(prefs: p);
  await m.load();
  return m;
}

String _json(List<Map<String, Object?>> sites) =>
    jsonEncode(<String, Object?>{'schema': 1, 'sites': sites});

Map<String, Object?> _entry({
  required String id,
  String group = 'pickup',
  String label = '自定义',
  String web = 'https://example.com/x',
}) =>
    <String, Object?>{
      'id': id,
      'group': group,
      'label': label,
      'package': 'com.example.$id',
      'web': web,
      'deepLinks': <String>['$id://open'],
      'color': '#123456',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('默认：自动档 + 内置 7 条，没有自定义', () async {
    final PickupModel m = await _load();
    expect(m.routeMode, PickupRouteMode.auto);
    expect(m.sites, hasLength(kPickupSites.length));
    expect(m.hasCustomSites, isFalse);
    expect(m.imported, isEmpty);
  });

  test('改档位立即生效并落盘，重启后仍是同一档', () async {
    final PickupModel first = await _load();
    await first.setRouteMode(PickupRouteMode.browserOnly);
    expect(first.routeMode, PickupRouteMode.browserOnly);

    final PickupModel second = await _load();
    expect(second.routeMode, PickupRouteMode.browserOnly);
  });

  test('档位没变不重复写盘（避免无谓的通知与 IO）', () async {
    final PickupModel m = await _load();
    int notified = 0;
    m.addListener(() => notified++);

    await m.setRouteMode(PickupRouteMode.auto); // 与默认相同
    expect(notified, 0);
    expect(m.routeMode, PickupRouteMode.auto);

    await m.setRouteMode(PickupRouteMode.deepLinkOnly);
    expect(notified, 1);
  });

  test('存了个认不出的档位：按自动读回来，不炸', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      PickupModel.kRouteModeKey: 'browser_only', // 原包写法，不是本应用的格式
    });
    final PickupModel m = await _load();
    expect(m.routeMode, PickupRouteMode.auto);
  });

  test('导入新 id：追加在内置之后，落盘后重启仍在', () async {
    final PickupModel first = await _load();
    final PickupImportResult r = await first.importSites(
        _json(<Map<String, Object?>>[_entry(id: 'mystation', label: '我的驿站')]));

    expect(r.errors, isEmpty);
    expect(r.sites, hasLength(1));
    expect(first.hasCustomSites, isTrue);
    expect(first.sites, hasLength(kPickupSites.length + 1));
    expect(first.sites.last.id, 'mystation');
    expect(first.sites.last.label, '我的驿站');

    final PickupModel second = await _load();
    expect(second.hasCustomSites, isTrue);
    expect(second.sites.last.id, 'mystation');
    expect(second.sites.last.label, '我的驿站');
    expect(second.sites.last.deepLinks, <String>['mystation://open']);
    expect(second.sites.last.color, 0xFF123456);
  });

  test('导入内置同 id：覆盖那条但总数不变，且留在原位置', () async {
    final PickupModel m = await _load();
    final String firstId = kPickupSites.first.id;
    await m.importSites(_json(<Map<String, Object?>>[
      _entry(id: firstId, label: '我改过的菜鸟'),
    ]));

    expect(m.sites, hasLength(kPickupSites.length));
    expect(m.sites.first.id, firstId);
    expect(m.sites.first.label, '我改过的菜鸟');
  });

  test('两次导入累加，第二次的新 id 接在后面', () async {
    final PickupModel m = await _load();
    await m.importSites(_json(<Map<String, Object?>>[_entry(id: 'one')]));
    await m.importSites(_json(<Map<String, Object?>>[_entry(id: 'two')]));

    expect(m.sites.map((PickupSite s) => s.id).toList().sublist(
          kPickupSites.length,
        ), <String>['one', 'two']);
  });

  test('什么都没解析出来：不写库、不冲掉已有导入', () async {
    final PickupModel m = await _load();
    await m.importSites(_json(<Map<String, Object?>>[_entry(id: 'keep')]));

    final PickupImportResult bad = await m.importSites('{坏 json');
    expect(bad.sites, isEmpty);
    expect(bad.hasErrors, isTrue);
    expect(m.imported.map((PickupSite s) => s.id).toList(), <String>['keep'],
        reason: '解析失败不该把已有的自定义站点清掉');

    final PickupModel reloaded = await _load();
    expect(reloaded.imported.map((PickupSite s) => s.id).toList(),
        <String>['keep']);
  });

  test('恢复内置：清空导入表并删键，重启后仍是 7 条', () async {
    final PickupModel m = await _load();
    await m.importSites(_json(<Map<String, Object?>>[_entry(id: 'gone')]));
    expect(m.hasCustomSites, isTrue);

    await m.resetToBuiltIn();
    expect(m.hasCustomSites, isFalse);
    expect(m.sites, hasLength(kPickupSites.length));

    final SharedPreferences p = await SharedPreferences.getInstance();
    expect(p.getString(PickupModel.kImportedSitesKey), isNull);

    final PickupModel reloaded = await _load();
    expect(reloaded.hasCustomSites, isFalse);
  });

  test('没有自定义时调恢复内置是空操作，不通知', () async {
    final PickupModel m = await _load();
    int notified = 0;
    m.addListener(() => notified++);
    await m.resetToBuiltIn();
    expect(notified, 0);
  });

  test('存坏了（手改 prefs）：当没有自定义站点，不抛', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      PickupModel.kImportedSitesKey: 'not json at all',
    });
    final PickupModel m = await _load();
    expect(m.imported, isEmpty);
    expect(m.sites, hasLength(kPickupSites.length));
  });

  test('通知在状态变好之前发出（界面读到的是新值）', () async {
    final PickupModel m = await _load();
    PickupRouteMode? seen;
    m.addListener(() => seen = m.routeMode);

    await m.setRouteMode(PickupRouteMode.deepLinkOnly);
    expect(seen, PickupRouteMode.deepLinkOnly);
  });

  test('页签开关默认关；打开后落盘，重启仍是开', () async {
    final PickupModel first = await _load();
    expect(first.showAsTab, isFalse, reason: '默认不进底部导航');

    await first.setShowAsTab(true);
    expect(first.showAsTab, isTrue);

    final PickupModel second = await _load();
    expect(second.showAsTab, isTrue);

    await second.setShowAsTab(false);
    final PickupModel third = await _load();
    expect(third.showAsTab, isFalse);
  });

  test('页签开关没变不重复写盘', () async {
    final PickupModel m = await _load();
    int notified = 0;
    m.addListener(() => notified++);

    await m.setShowAsTab(false); // 与默认相同
    expect(notified, 0);

    await m.setShowAsTab(true);
    expect(notified, 1);
  });

  test('删除自建站点：从导入表移除并落盘', () async {
    final PickupModel m = await _load();
    await m.importSites(_json(<Map<String, Object?>>[
      _entry(id: 'one'),
      _entry(id: 'two'),
    ]));
    expect(m.sites, hasLength(kPickupSites.length + 2));

    await m.removeSite('one');
    expect(m.imported.map((PickupSite s) => s.id).toList(), <String>['two']);
    expect(m.sites, hasLength(kPickupSites.length + 1));

    final PickupModel reloaded = await _load();
    expect(reloaded.imported.map((PickupSite s) => s.id).toList(),
        <String>['two']);
  });

  test('删掉最后一条自建：导入键也一并删掉', () async {
    final PickupModel m = await _load();
    await m.importSites(_json(<Map<String, Object?>>[_entry(id: 'only')]));

    await m.removeSite('only');
    expect(m.hasCustomSites, isFalse);
    expect(m.sites, hasLength(kPickupSites.length));

    final SharedPreferences p = await SharedPreferences.getInstance();
    expect(p.getString(PickupModel.kImportedSitesKey), isNull);
  });

  test('删掉覆盖内置的那条：回落到内置原文', () async {
    final PickupModel m = await _load();
    final PickupSite builtIn = kPickupSites.first;
    await m.importSites(_json(<Map<String, Object?>>[
      _entry(id: builtIn.id, label: '我改过的'),
    ]));
    expect(m.sites.first.label, '我改过的');

    await m.removeSite(builtIn.id);
    expect(m.isCustom(builtIn.id), isFalse);
    expect(m.sites.first.label, builtIn.label);
  });

  test('删内置 id（没导入过）：空操作，不通知', () async {
    final PickupModel m = await _load();
    int notified = 0;
    m.addListener(() => notified++);

    await m.removeSite(kPickupSites.first.id);
    expect(notified, 0);
    expect(m.sites, hasLength(kPickupSites.length));
  });

  test('本地原文里有坏条目：好条目照常生效，坏的不静默丢弃（批 1⑤）', () async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    final String good = jsonEncode(_entry(id: 'good'));
    // 第二条只有 id：缺必填字段，解析器会记一条错误并跳过。
    await p.setString(PickupModel.kImportedSitesKey,
        '{"schema":1,"sites":[$good,{"id":""}]}');

    final PickupModel m = PickupModel(prefs: p);
    await m.load();

    expect(m.imported.map((PickupSite s) => s.id), <String>['good'],
        reason: '好条目不能因为同文件里有坏条目就一起丢');
    expect(m.badDataHint, isNotNull, reason: '丢了东西就必须说一声');
    expect(m.badDataHint, contains('1 条'));
    expect(m.badDataHint, isNot(contains('http')),
        reason: '提示文案不许回显站点原文（可能带查询串）');

    m.clearBadDataHint();
    expect(m.badDataHint, isNull);
  });
}

/// 取件码站点目录的导入：吃来源包 `assets/sites.json` 的原格式（schema 1）。
///
/// 为什么不复刻原包的 `OPC1:<crc32hex>:<base64>` 剪贴板口令：那是它给自己的
/// 两个安装之间传数据用的私有格式，crc32 只做完整性、没有防篡改，换个 App
/// 还要多维护一套编解码。直接吃上游仓库的 `sites.json` 更划算——上游加站点时
/// 整段粘进来就能合并，人也能读懂，出错了知道哪一行不对。
///
/// 只做解析与按 id 合并，不碰 IO；存不存、存哪儿由 `PickupModel` 决定。
library;

import 'dart:convert';

import 'package:qingdan/domain/pickup_sites.dart';

/// 解析结果：成功的站点 + 逐条的错误说明。
///
/// 不抛异常：用户粘进来的一整段里有一条写错，不该让另外六条一起失败。
class PickupImportResult {
  const PickupImportResult({required this.sites, required this.errors});

  /// 解析成功的站点，顺序与 JSON 里一致。
  final List<PickupSite> sites;

  /// 人类可读的错误，每条都带上是第几条、哪个字段。
  final List<String> errors;

  bool get isEmpty => sites.isEmpty;
  bool get hasErrors => errors.isNotEmpty;
}

/// 解析 schema 1 的站点目录。
///
/// 接受两种形态：带 `{"schema":1,"sites":[...]}` 外壳的整份文件，或者只有
/// `[...]` 的裸数组（用户从别处摘一段条目时最常见）。
PickupImportResult parsePickupSitesJson(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException catch (e) {
    return PickupImportResult(
      sites: const <PickupSite>[],
      errors: <String>['不是合法的 JSON：${e.message}'],
    );
  }

  final Object? list = switch (decoded) {
    final List<Object?> l => l,
    final Map<String, Object?> m => m['sites'],
    _ => null,
  };
  if (list is! List<Object?>) {
    return const PickupImportResult(
      sites: <PickupSite>[],
      errors: <String>['没找到站点数组：顶层应是 {"schema":1,"sites":[…]} 或直接 […]'],
    );
  }

  final List<PickupSite> sites = <PickupSite>[];
  final List<String> errors = <String>[];
  final Set<String> seen = <String>{};

  for (int i = 0; i < list.length; i++) {
    final Object? entry = list[i];
    final String at = '第 ${i + 1} 条';
    if (entry is! Map<String, Object?>) {
      errors.add('$at：不是对象');
      continue;
    }
    final _Parsed parsed = _parseSite(entry, at);
    if (parsed.error != null) {
      errors.add(parsed.error!);
      continue;
    }
    final PickupSite site = parsed.site!;
    if (!seen.add(site.id)) {
      errors.add('$at：id「${site.id}」重复，已跳过后面这条');
      continue;
    }
    sites.add(site);
  }

  return PickupImportResult(sites: sites, errors: errors);
}

/// 按 [id] 合并：同 id 的用 [incoming] 覆盖，新 id 追加到末尾。
///
/// 顺序刻意保留 [base] 的位置——用户改了一条内置站点的链接，它应该还在原来
/// 那一格，而不是跳到列表最后。新加的自定义站点按 JSON 里的先后排在内置之后。
List<PickupSite> mergePickupSites(
  List<PickupSite> base,
  List<PickupSite> incoming,
) {
  final Map<String, PickupSite> incomingById = <String, PickupSite>{
    for (final PickupSite s in incoming) s.id: s,
  };
  final List<PickupSite> merged = <PickupSite>[];
  final Set<String> placed = <String>{};
  for (final PickupSite s in base) {
    merged.add(incomingById[s.id] ?? s);
    placed.add(s.id);
  }
  // 剩下的都是 base 里没有的新 id，按 incoming 原顺序接在后面。
  for (final PickupSite s in incoming) {
    if (placed.add(s.id)) merged.add(s);
  }
  return merged;
}

/// 模板里的那一条站点（`group` 已按参数填好）。
///
/// id 按组区分：弹窗里连点两个「插入模板」时，两条要能同时活下来；同名 id
/// 会被解析器当成重复条跳掉，等于第二次插入白插。
Map<String, Object?> pickupTemplateSiteJson(PickupGroup group) =>
    <String, Object?>{
      'id': group == PickupGroup.pickup ? 'my_station' : 'my_pending_station',
      'group': group.name,
      'label': '我的驿站',
      'hint': group == PickupGroup.pickup ? '取件身份码' : '待取列表',
      'monogram': '我',
      'color': '#445566',
      'package': 'com.example.app',
      'deepLinks': <String>['example://pickup'],
      'web': 'https://example.com/pickup',
    };

/// 一段能直接改的站点骨架，`group` 已按参数填好。
///
/// 弹窗的「插入模板」与设置页的「格式示例」共用这一份，两处给的样例才不会漂；
/// 骨架本身能被 [parsePickupSitesJson] 原样吃下（`pickup_import_test` 钉住了）。
String pickupSiteTemplateJson(PickupGroup group) =>
    const JsonEncoder.withIndent('  ').convert(<String, Object?>{
      'schema': 1,
      'sites': <Map<String, Object?>>[pickupTemplateSiteJson(group)],
    });

/// 往一段已有的站点 JSON 里追加一条模板，仍返回一份**合法**的 schema 1 文档。
///
/// 两段完整的 `{"schema":1,…}` 用换行拼起来不是 JSON，粘进弹窗就解析不了；
/// 所以这里先解析现有文本，把新条目并进 `sites` 数组再整段重写。
/// 现有文本解析不了时返回 null——调用方据此保留原文，不覆盖用户写了一半的东西。
String? appendPickupTemplate(String current, PickupGroup group) {
  final PickupImportResult parsed = parsePickupSitesJson(current);
  if (parsed.sites.isEmpty) return null;
  final Map<String, Object?> entry = pickupTemplateSiteJson(group);
  // 同一组连点两下会撞 id，撞了第二条会被解析器当重复条跳掉，等于白插一次。
  // 这里给后插的那条编号：my_station → my_station_2 → my_station_3 …
  final Set<String> taken = <String>{for (final PickupSite s in parsed.sites) s.id};
  final String baseId = entry['id']! as String;
  String id = baseId;
  for (int n = 2; taken.contains(id); n++) {
    id = '${baseId}_$n';
  }
  entry['id'] = id;
  final List<Map<String, Object?>> sites = <Map<String, Object?>>[
    for (final PickupSite s in parsed.sites) pickupSiteToJson(s),
    entry,
  ];
  return const JsonEncoder.withIndent('  ')
      .convert(<String, Object?>{'schema': 1, 'sites': sites});
}

/// 一条站点写回 schema 1 的形状（字段名与原包 `sites.json` 一致）。
///
/// 只用于把导入表存进 SharedPreferences——存原文更简单，但用户导入的是「合并
/// 后」的结果，存结构化的这份才能保证下次读出来还是同一个列表。
Map<String, Object?> pickupSiteToJson(PickupSite site) => <String, Object?>{
      'id': site.id,
      'group': site.group.name,
      'label': site.label,
      'hint': site.hint,
      'monogram': site.monogram,
      'color': '#${(site.color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
      'package': site.packageName,
      'deepLinks': site.deepLinks,
      'web': site.web,
      'openAppOnDeepLinkMiss': site.openAppOnDeepLinkMiss,
    };

class _Parsed {
  const _Parsed.site(this.site) : error = null;
  const _Parsed.fail(this.error) : site = null;

  final PickupSite? site;
  final String? error;
}

_Parsed _parseSite(Map<String, Object?> m, String at) {
  String? str(String key) {
    final Object? v = m[key];
    return v is String ? v.trim() : null;
  }

  final String? id = str('id');
  if (id == null || id.isEmpty) return _Parsed.fail('$at：缺 id');
  if (!RegExp(r'^[a-z0-9_]+$').hasMatch(id)) {
    return _Parsed.fail('$at：id「$id」只能用 a-z 0-9 _');
  }

  final String? groupRaw = str('group');
  final PickupGroup? group = switch (groupRaw) {
    'pickup' => PickupGroup.pickup,
    'pending' => PickupGroup.pending,
    _ => null,
  };
  if (group == null) {
    return _Parsed.fail('$at：group 只能是 pickup 或 pending，实际是「$groupRaw」');
  }

  final String? label = str('label');
  if (label == null || label.isEmpty) return _Parsed.fail('$at：缺 label');

  final String? packageName = str('package');
  if (packageName == null || !packageName.contains('.')) {
    return _Parsed.fail('$at：package 应是包名（含点），实际是「$packageName」');
  }

  final String? web = str('web');
  if (web == null) return _Parsed.fail('$at：缺 web');
  final Uri? webUri = Uri.tryParse(web);
  if (webUri == null ||
      !(webUri.isScheme('http') || webUri.isScheme('https')) ||
      webUri.host.isEmpty) {
    return _Parsed.fail('$at：web 必须是完整的 http/https 地址，实际是「$web」');
  }

  final Object? rawLinks = m['deepLinks'];
  final List<String> deepLinks = <String>[];
  if (rawLinks != null) {
    if (rawLinks is! List<Object?>) return _Parsed.fail('$at：deepLinks 应是数组');
    for (final Object? link in rawLinks) {
      if (link is! String || link.trim().isEmpty) {
        return _Parsed.fail('$at：deepLinks 里有空项或非字符串');
      }
      final String trimmed = link.trim();
      final String? scheme = Uri.tryParse(trimmed)?.scheme;
      if (scheme == null || scheme.isEmpty) {
        return _Parsed.fail('$at：深链「$trimmed」没有 scheme');
      }
      deepLinks.add(trimmed);
    }
  }

  final int? color = _parseColor(str('color'));
  if (color == null) {
    return _Parsed.fail('$at：color 应是 #RRGGBB，实际是「${str('color')}」');
  }

  final String hint = str('hint') ?? '';
  final String monogram = _firstRune(str('monogram') ?? label);
  final Object? openOnMiss = m['openAppOnDeepLinkMiss'];

  return _Parsed.site(
    PickupSite(
      id: id,
      group: group,
      label: label,
      hint: hint.isEmpty ? label : hint,
      monogram: monogram,
      color: color,
      packageName: packageName,
      deepLinks: List<String>.unmodifiable(deepLinks),
      web: web,
      // 原包默认 true；显式写 false 才关掉。
      openAppOnDeepLinkMiss: openOnMiss is bool ? openOnMiss : true,
    ),
  );
}

/// `#RRGGBB` / `#AARRGGBB` / 不带井号的六位都认。认不出返回 null。
int? _parseColor(String? raw) {
  if (raw == null) return null;
  String hex = raw.trim();
  if (hex.startsWith('#')) hex = hex.substring(1);
  if (hex.length != 6 && hex.length != 8) return null;
  final int? rgb = int.tryParse(hex, radix: 16);
  if (rgb == null) return null;
  return hex.length == 6 ? 0xFF000000 | rgb : rgb;
}

/// 取第一个字符（按 rune 取，避免把 emoji 或中文拆坏）。
String _firstRune(String s) {
  final String t = s.trim();
  if (t.isEmpty) return '?';
  return String.fromCharCode(t.runes.first);
}

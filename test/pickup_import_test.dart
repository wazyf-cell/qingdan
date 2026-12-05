/// sites.json（schema 1）解析与按 id 合并的验收。
///
/// 这份测试同时是格式文档：哪些字段必填、缺了报什么话、同 id 覆盖落在原位置。
/// 上游取件 App 更新站点目录时，整段粘进来应当能过这里。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/pickup_import.dart';
import 'package:qingdan/domain/pickup_sites.dart';

/// 一条最小可用站点：只覆盖要改的键，省得每处都写十行。
Map<String, Object?> _entry({
  String id = 'demo', String group = 'pickup', String label = '示例',
  String package = 'com.example.demo', Object? web = 'https://example.com/pickup',
  Object? deepLinks = const <String>['demo://one'], String color = '#112233',
  Object? openAppOnDeepLinkMiss, String? hint, String? monogram,
}) => <String, Object?>{
  'id': id, 'group': group, 'label': label, 'package': package, 'web': web,
  'deepLinks': deepLinks, 'color': color,
  'openAppOnDeepLinkMiss': ?openAppOnDeepLinkMiss, 'hint': ?hint,
  'monogram': ?monogram,
};

String _envelope(List<Map<String, Object?>> sites) =>
    jsonEncode(<String, Object?>{'schema': 1, 'sites': sites});

void main() {
  group('解析', () {
    test('带 schema 外壳的整份文件能解析，字段逐一落到 PickupSite', () {
      final PickupImportResult r = parsePickupSitesJson(_envelope(<Map<String, Object?>>[
        _entry(
          id: 'cainiao_custom',
          group: 'pending',
          label: '菜鸟自定义',
          package: 'com.cainiao.wireless',
          web: 'https://example.com/cn',
          deepLinks: const <String>['cainiao://a', 'cainiao://b'],
          color: '#AABBCC',
          hint: '自定义提示',
          monogram: '菜',
        ),
      ]));

      expect(r.errors, isEmpty);
      expect(r.sites, hasLength(1));
      final PickupSite s = r.sites.single;
      expect(s.id, 'cainiao_custom');
      expect(s.group, PickupGroup.pending);
      expect(s.label, '菜鸟自定义');
      expect(s.hint, '自定义提示');
      expect(s.monogram, '菜');
      expect(s.color, 0xFFAABBCC);
      expect(s.packageName, 'com.cainiao.wireless');
      expect(s.deepLinks, <String>['cainiao://a', 'cainiao://b']);
      expect(s.web, 'https://example.com/cn');
      expect(s.openAppOnDeepLinkMiss, isTrue);
    });

    test('裸数组也能解析（用户从别处摘一段条目）', () {
      final PickupImportResult r = parsePickupSitesJson(
          jsonEncode(<Map<String, Object?>>[_entry()]));
      expect(r.errors, isEmpty);
      expect(r.sites.single.id, 'demo');
    });

    test('不是 JSON：报一句人话，不抛异常', () {
      final PickupImportResult r = parsePickupSitesJson('{不是 json');
      expect(r.sites, isEmpty);
      expect(r.hasErrors, isTrue);
      expect(r.errors.single, startsWith('不是合法的 JSON'));
    });

    test('顶层不是数组也没有 sites：明确指出该长什么样', () {
      final PickupImportResult r = parsePickupSitesJson('{"schema":1}');
      expect(r.sites, isEmpty);
      expect(r.errors.single, contains('sites'));
    });

    test('一条写错不影响其余条，错误按「第 N 条」编号', () {
      final PickupImportResult r =
          parsePickupSitesJson(_envelope(<Map<String, Object?>>[
        _entry(id: 'ok1'),
        _entry(id: 'bad', group: 'nope'),
        _entry(id: 'ok2'),
      ]));

      expect(r.sites.map((PickupSite s) => s.id).toList(),
          <String>['ok1', 'ok2']);
      expect(r.errors, hasLength(1));
      expect(r.errors.single, contains('第 2 条'));
      expect(r.errors.single, contains('pickup 或 pending'));
    });

    test('缺 id / id 含非法字符都会被挡下', () {
      final PickupImportResult r =
          parsePickupSitesJson(jsonEncode(<Map<String, Object?>>[
        _entry(id: ''),
        _entry(id: 'Bad-Id'),
      ]));
      expect(r.sites, isEmpty);
      expect(r.errors, hasLength(2));
      expect(r.errors[0], contains('缺 id'));
      expect(r.errors[1], contains('a-z 0-9 _'));
    });

    test('web 必须是 http/https 且带主机', () {
      for (final Object? bad in <Object?>[
        'ftp://example.com',
        'https://',
        'example.com/pickup',
        null,
      ]) {
        final PickupImportResult r = parsePickupSitesJson(
            jsonEncode(<Map<String, Object?>>[_entry(web: bad)]));
        expect(r.sites, isEmpty, reason: 'web=$bad 不该通过');
        expect(r.errors.single, contains('web'), reason: 'web=$bad');
      }
    });

    test('deepLinks 里有空项或没 scheme 的字符串都算错', () {
      // 两种情况报的话不同：结构错（不是数组 / 空项）说 deepLinks，
      // 内容错（缺 scheme）点出那一条链接——所以分别断言关键词。
      for (final (Object? bad, String keyword) in <(Object?, String)>[
        (<String>[''], 'deepLinks'),
        (<String>['no-scheme-here'], 'scheme'),
        (<String>['ok://a', ''], 'deepLinks'),
        ('not-a-list', 'deepLinks'),
      ]) {
        final PickupImportResult r = parsePickupSitesJson(
            jsonEncode(<Map<String, Object?>>[_entry(deepLinks: bad)]));
        expect(r.sites, isEmpty, reason: 'deepLinks=$bad');
        expect(r.errors.single, contains(keyword), reason: 'deepLinks=$bad');
      }
    });

    test('color 认 #RRGGBB、#AARRGGBB 与裸六位，认不出就报错', () {
      int colorOf(String raw) => parsePickupSitesJson(
              jsonEncode(<Map<String, Object?>>[_entry(color: raw)]))
          .sites
          .single
          .color;

      expect(colorOf('#112233'), 0xFF112233);
      expect(colorOf('112233'), 0xFF112233);
      expect(colorOf('#80112233'), 0x80112233);

      final PickupImportResult bad = parsePickupSitesJson(
          jsonEncode(<Map<String, Object?>>[_entry(color: '#12345')]));
      expect(bad.sites, isEmpty);
      expect(bad.errors.single, contains('color'));
    });

    test('同一次导入里 id 重复：留第一条，后面报重复', () {
      final PickupImportResult r =
          parsePickupSitesJson(jsonEncode(<Map<String, Object?>>[
        _entry(id: 'dup', label: '第一条'),
        _entry(id: 'dup', label: '第二条'),
      ]));
      expect(r.sites.single.label, '第一条');
      expect(r.errors.single, contains('重复'));
    });

    test('缺 hint 用 label 顶、缺 monogram 取 label 首字', () {
      final PickupSite s = parsePickupSitesJson(
              jsonEncode(<Map<String, Object?>>[_entry(label: '京东快递')]))
          .sites
          .single;
      expect(s.hint, '京东快递');
      expect(s.monogram, '京');
    });

    test('openAppOnDeepLinkMiss 显式 false 才关掉，其它一律 true', () {
      bool flagOf(Object? raw) => parsePickupSitesJson(jsonEncode(
              <Map<String, Object?>>[_entry(openAppOnDeepLinkMiss: raw)]))
          .sites
          .single
          .openAppOnDeepLinkMiss;

      expect(flagOf(false), isFalse);
      expect(flagOf(true), isTrue);
      expect(flagOf('false'), isTrue, reason: '非布尔值不猜，按原包默认');
      expect(flagOf(null), isTrue);
    });
  });

  group('合并', () {
    const PickupSite a = PickupSite(
      id: 'a',
      group: PickupGroup.pickup,
      label: 'A',
      hint: 'a',
      monogram: 'A',
      color: 0xFF000001,
      packageName: 'com.example.a',
      deepLinks: <String>['a://'],
      web: 'https://example.com/a',
    );
    const PickupSite b = PickupSite(
      id: 'b',
      group: PickupGroup.pending,
      label: 'B',
      hint: 'b',
      monogram: 'B',
      color: 0xFF000002,
      packageName: 'com.example.b',
      deepLinks: <String>['b://'],
      web: 'https://example.com/b',
    );
    const PickupSite aNew = PickupSite(
      id: 'a',
      group: PickupGroup.pickup,
      label: 'A2',
      hint: 'a2',
      monogram: 'A',
      color: 0xFF000001,
      packageName: 'com.example.a',
      deepLinks: <String>['a://new'],
      web: 'https://example.com/a2',
    );
    const PickupSite c = PickupSite(
      id: 'c',
      group: PickupGroup.pickup,
      label: 'C',
      hint: 'c',
      monogram: 'C',
      color: 0xFF000003,
      packageName: 'com.example.c',
      deepLinks: <String>['c://'],
      web: 'https://example.com/c',
    );

    test('同 id 覆盖但留在原位置（改内置链接不该跳到列表末尾）', () {
      final List<PickupSite> merged =
          mergePickupSites(<PickupSite>[a, b], <PickupSite>[aNew]);
      expect(merged.map((PickupSite s) => s.id).toList(), <String>['a', 'b']);
      expect(merged.first.label, 'A2');
    });

    test('新 id 按 incoming 顺序追加在后面', () {
      final List<PickupSite> merged =
          mergePickupSites(<PickupSite>[a, b], <PickupSite>[c, aNew]);
      expect(merged.map((PickupSite s) => s.id).toList(),
          <String>['a', 'b', 'c']);
      expect(merged.first.label, 'A2');
    });

    test('空 incoming 原样返回（导入没解析出东西时不能冲掉已有）', () {
      final List<PickupSite> merged =
          mergePickupSites(<PickupSite>[a, b], const <PickupSite>[]);
      expect(merged.map((PickupSite s) => s.id).toList(), <String>['a', 'b']);
    });

    test('内置 7 条被同 id 覆盖后，总数仍是 7', () {
      final PickupImportResult r = parsePickupSitesJson(jsonEncode(
          <Map<String, Object?>>[
        _entry(id: kPickupSites.first.id, label: '我改过的菜鸟'),
      ]));
      final List<PickupSite> merged =
          mergePickupSites(kPickupSites, r.sites);
      expect(merged, hasLength(kPickupSites.length));
      expect(merged.first.label, '我改过的菜鸟');
      expect(merged.first.id, kPickupSites.first.id);
    });
  });

  group('写回', () {
    test('pickupSiteToJson 能原样再解析回来（导入表存盘的往返）', () {
      final PickupSite original = parsePickupSitesJson(_envelope(<Map<String, Object?>>[
        _entry(
          id: 'roundtrip',
          group: 'pending',
          label: '往返',
          web: 'https://example.com/rt',
          deepLinks: const <String>['rt://a', 'rt://b'],
          color: '#334455',
          openAppOnDeepLinkMiss: false,
        ),
      ])).sites.single;

      final PickupImportResult back = parsePickupSitesJson(
          jsonEncode(<Map<String, Object?>>[pickupSiteToJson(original)]));

      expect(back.errors, isEmpty);
      final PickupSite s = back.sites.single;
      expect(s.id, original.id);
      expect(s.group, original.group);
      expect(s.label, original.label);
      expect(s.hint, original.hint);
      expect(s.monogram, original.monogram);
      expect(s.color, original.color);
      expect(s.packageName, original.packageName);
      expect(s.deepLinks, original.deepLinks);
      expect(s.web, original.web);
      expect(s.openAppOnDeepLinkMiss, isFalse);
    });
  });
}

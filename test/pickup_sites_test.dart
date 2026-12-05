import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/domain/pickup_sites.dart';

/// 取件码站点目录的纯数据验收：id 唯一（界面 key 与测试锚点都靠它）、
/// 网页兜底必须是 https、打开顺序必须与原包 `AbstractC0000a.m12i()` 一致
/// （深链自上而下 → 启动 App → 网页）。
void main() {
  test('七条内置站点，id 唯一且非空', () {
    expect(kPickupSites, hasLength(7));
    final Set<String> ids = <String>{};
    for (final PickupSite site in kPickupSites) {
      expect(site.id, isNotEmpty);
      expect(ids.add(site.id), isTrue, reason: '${site.id} 重复了');
    }
  });

  test('两组分别是「取件码」3 条、「待取快递」4 条，顺序照抄原包', () {
    final List<String> pickup = <String>[
      for (final PickupSite s in kPickupSites)
        if (s.group == PickupGroup.pickup) s.id,
    ];
    final List<String> pending = <String>[
      for (final PickupSite s in kPickupSites)
        if (s.group == PickupGroup.pending) s.id,
    ];

    expect(pickup, <String>['cainiao', 'taobao', 'pinduoduo']);
    expect(pending, <String>['taobao_pending', 'pinduoduo_pending', 'jd', 'xhs']);
    expect(PickupGroup.pickup.title, '取件码');
    expect(PickupGroup.pending.title, '待取快递');
  });

  test('每条站点的必填项都齐全，网页兜底是 https', () {
    for (final PickupSite site in kPickupSites) {
      expect(site.label, isNotEmpty, reason: site.id);
      expect(site.hint, isNotEmpty, reason: site.id);
      expect(site.monogram, isNotEmpty, reason: site.id);
      expect(site.packageName, contains('.'), reason: site.id);
      expect(site.deepLinks, isNotEmpty, reason: site.id);
      expect(site.web, startsWith('https://'), reason: site.id);
      expect(site.webHost, isNotEmpty, reason: site.id);
    }
  });

  test('深链的 scheme 都是非空字符串（Kotlin 侧要靠它解析）', () {
    for (final PickupSite site in kPickupSites) {
      for (final String link in site.deepLinks) {
        final String? scheme = Uri.tryParse(link)?.scheme;
        expect(scheme, isNotNull, reason: '$link 解析不出 scheme');
        expect(scheme, isNotEmpty, reason: '$link 的 scheme 为空');
      }
    }
  });

  test('打开顺序：深链原样自上而下 → 启动 App → 网页', () {
    for (final PickupSite site in kPickupSites) {
      final List<PickupOpenStep> steps = pickupOpenSteps(site);

      // 前 N 步是深链，顺序与目录里写的一模一样（淘宝的 taobao:// 与 tbopen://
      // 是同一页面的两个入口，顺序换了就改变了实际行为）。
      for (int i = 0; i < site.deepLinks.length; i++) {
        expect(steps[i].kind, PickupStepKind.deepLink, reason: site.id);
        expect(steps[i].value, site.deepLinks[i], reason: site.id);
      }
      // 之后是启动 App，最后一步永远是网页兜底。
      expect(steps[site.deepLinks.length].kind, PickupStepKind.launchApp,
          reason: site.id);
      expect(steps[site.deepLinks.length].value, site.packageName,
          reason: site.id);
      expect(steps.last.kind, PickupStepKind.web, reason: site.id);
      expect(steps.last.value, site.web, reason: site.id);
      expect(steps, hasLength(site.deepLinks.length + 2), reason: site.id);
    }
  });

  test('关掉「深链失败后启动 App」时，少掉那一步但网页兜底还在', () {
    const PickupSite site = PickupSite(
      id: 'x',
      group: PickupGroup.pickup,
      label: 'X',
      hint: 'h',
      monogram: 'X',
      color: 0xFF000000,
      packageName: 'com.example.x',
      deepLinks: <String>['x://a'],
      web: 'https://example.com/x',
      openAppOnDeepLinkMiss: false,
    );

    expect(
      pickupOpenSteps(site).map((PickupOpenStep s) => s.kind).toList(),
      <PickupStepKind>[PickupStepKind.deepLink, PickupStepKind.web],
    );
  });

  test('toString 带上步骤类型，排查时能看懂日志', () {
    const PickupOpenStep step = PickupOpenStep(PickupStepKind.deepLink, 'jd://');
    expect(step.toString(), 'deepLink:jd://');
  });
}

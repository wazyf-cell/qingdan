/// 三档打开策略的纯逻辑验收：每档该试哪几步、顺序如何、存下来的值怎么还原。
///
/// 语义对齐来源包 2.3.2 的 `route_mode`（`p000o/AbstractC0000a.java:17` 读、
/// `p000o/C0010k.java:29` 写）。这里只钉 qingdan 侧的映射，不去读原包。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/domain/pickup_sites.dart';

const PickupSite _site = PickupSite(
  id: 'demo',
  group: PickupGroup.pickup,
  label: '示例',
  hint: '示例页面',
  monogram: '示',
  color: 0xFF112233,
  packageName: 'com.example.demo',
  deepLinks: <String>['demo://one', 'demo://two'],
  web: 'https://example.com/pickup',
);

List<PickupStepKind> _kinds(List<PickupOpenStep> steps) =>
    <PickupStepKind>[for (final PickupOpenStep s in steps) s.kind];

void main() {
  test('三档的顺序与文案', () {
    expect(PickupRouteMode.values, <PickupRouteMode>[
      PickupRouteMode.auto,
      PickupRouteMode.deepLinkOnly,
      PickupRouteMode.browserOnly,
    ]);
    expect(
      PickupRouteMode.values.map((PickupRouteMode m) => m.title).toList(),
      <String>['自动', '仅深链', '仅浏览器'],
    );
    for (final PickupRouteMode m in PickupRouteMode.values) {
      expect(m.hint, isNotEmpty, reason: m.name);
    }
  });

  test('自动：深链自上而下 → 启动 App → 网页', () {
    final List<PickupOpenStep> steps =
        pickupOpenSteps(_site, PickupRouteMode.auto);
    expect(_kinds(steps), <PickupStepKind>[
      PickupStepKind.deepLink,
      PickupStepKind.deepLink,
      PickupStepKind.launchApp,
      PickupStepKind.web,
    ]);
    expect(steps.map((PickupOpenStep s) => s.value).toList(), <String>[
      'demo://one',
      'demo://two',
      'com.example.demo',
      'https://example.com/pickup',
    ]);
  });

  test('自动：站点关掉「失败后启动 App」时少一步，网页兜底仍在', () {
    const PickupSite noApp = PickupSite(
      id: 'demo',
      group: PickupGroup.pickup,
      label: '示例',
      hint: 'h',
      monogram: '示',
      color: 0xFF112233,
      packageName: 'com.example.demo',
      deepLinks: <String>['demo://one'],
      web: 'https://example.com/pickup',
      openAppOnDeepLinkMiss: false,
    );
    expect(
      _kinds(pickupOpenSteps(noApp, PickupRouteMode.auto)),
      <PickupStepKind>[PickupStepKind.deepLink, PickupStepKind.web],
    );
  });

  test('仅深链：只有深链，没有启动 App、也没有网页', () {
    final List<PickupOpenStep> steps =
        pickupOpenSteps(_site, PickupRouteMode.deepLinkOnly);
    expect(_kinds(steps), <PickupStepKind>[
      PickupStepKind.deepLink,
      PickupStepKind.deepLink,
    ]);
    expect(steps.map((PickupOpenStep s) => s.value).toList(),
        <String>['demo://one', 'demo://two']);
  });

  test('仅浏览器：只有网页一步，不唤起 App', () {
    final List<PickupOpenStep> steps =
        pickupOpenSteps(_site, PickupRouteMode.browserOnly);
    expect(steps, hasLength(1));
    expect(steps.single.kind, PickupStepKind.web);
    expect(steps.single.value, 'https://example.com/pickup');
  });

  test('不传档位按自动（弹层读不到模型时的默认行为）', () {
    expect(_kinds(pickupOpenSteps(_site)),
        _kinds(pickupOpenSteps(_site, PickupRouteMode.auto)));
  });

  test('storageValue 就是枚举名，往返不丢档', () {
    for (final PickupRouteMode m in PickupRouteMode.values) {
      expect(m.storageValue, m.name);
      expect(PickupRouteMode.fromStorage(m.storageValue), m);
    }
  });

  test('存的值认不出（旧版本 / 手改 prefs）一律回退自动', () {
    expect(PickupRouteMode.fromStorage(null), PickupRouteMode.auto);
    expect(PickupRouteMode.fromStorage(''), PickupRouteMode.auto);
    expect(PickupRouteMode.fromStorage('AUTO'), PickupRouteMode.auto);
    expect(PickupRouteMode.fromStorage('deep_link_only'), PickupRouteMode.auto,
        reason: '原包的小写带下划线写法不是 qingdan 的存储格式');
  });
}

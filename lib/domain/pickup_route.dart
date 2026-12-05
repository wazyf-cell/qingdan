/// 取件码的打开策略与打开步骤（纯逻辑，无 IO）。
///
/// 三档语义照抄来源包 `相关来源或素材/Downloadsbase(1).apk`（校园取件助手 2.3.2）
/// 的 `route_mode`：`p000o/AbstractC0000a.java:17` 读它，`p000o/C0010k.java:29`
/// 写它，文案取自该包 `res/values/strings.xml` 的 `mode_auto` / `mode_deep_link_only`
/// / `mode_browser_only` 三条。
///
/// 原包把三档存成小写字符串（`auto` / `deep_link_only` / `browser_only`）；
/// 这里用枚举的 `name`，与 `SettingsModel` 存 `ShellTab.name` 的做法一致。
library;

import 'package:qingdan/domain/pickup_sites.dart';

/// 点一条取件入口时走哪条路。
enum PickupRouteMode {
  /// 深链 → 启动 App → 浏览器（默认，原包的「自动」）。
  auto('自动', '优先直达取件码页面，失败时打开 App，再失败用浏览器。'),

  /// 只试深链，失败什么都不做——最安静，不会把人拽到登录页。
  deepLinkOnly('仅深链', '只尝试深链，失败了什么都不做，最安静。'),

  /// 直接开网页，不唤起 App。
  browserOnly('仅浏览器', '不唤起 App，直接用浏览器打开网页版。');

  const PickupRouteMode(this.title, this.hint);

  /// 界面上显示的名字（自动 / 仅深链 / 仅浏览器）。
  final String title;

  /// 一句话说明这一档会做什么、代价是什么。
  final String hint;

  /// 存进 SharedPreferences 的值。读回未知值时由调用方回退到 [auto]。
  String get storageValue => name;

  /// 从存下来的字符串还原；不认识的一律当 [auto]（手改 prefs / 旧版本残留）。
  static PickupRouteMode fromStorage(String? raw) {
    for (final PickupRouteMode mode in PickupRouteMode.values) {
      if (mode.name == raw) return mode;
    }
    return PickupRouteMode.auto;
  }
}

/// 打开一步的类型。顺序执行，任一步成功即停。
enum PickupStepKind {
  /// 深链：交给系统按 scheme 找 App，找不到会抛 ActivityNotFound。
  deepLink,

  /// 直接启动包名对应的 App 首页（不指定页面）。
  launchApp,

  /// 系统浏览器。
  web,
}

/// 一步：类型 + 要打开的值（深链 URI / 包名 / 网页地址）。
class PickupOpenStep {
  const PickupOpenStep(this.kind, this.value);

  final PickupStepKind kind;
  final String value;

  @override
  String toString() => '${kind.name}:$value';
}

/// 点一次某个站点，按 [mode] 该试哪些步骤。
///
/// 纯函数，方便单测钉住顺序。调用方逐条执行，第一条返回 true 就停。
/// [mode] 为 null 时按 [PickupRouteMode.auto]——弹层读不到模型（纯 UI 测试）
/// 时与真机默认行为一致。
List<PickupOpenStep> pickupOpenSteps(
  PickupSite site, [
  PickupRouteMode? mode,
]) {
  final PickupRouteMode route = mode ?? PickupRouteMode.auto;
  return switch (route) {
    // 深链自上而下原样保留（同一页面的不同入口，换顺序就换了实际行为）。
    PickupRouteMode.auto => <PickupOpenStep>[
        for (final String link in site.deepLinks)
          PickupOpenStep(PickupStepKind.deepLink, link),
        if (site.openAppOnDeepLinkMiss)
          PickupOpenStep(PickupStepKind.launchApp, site.packageName),
        PickupOpenStep(PickupStepKind.web, site.web),
      ],
    PickupRouteMode.deepLinkOnly => <PickupOpenStep>[
        for (final String link in site.deepLinks)
          PickupOpenStep(PickupStepKind.deepLink, link),
      ],
    PickupRouteMode.browserOnly => <PickupOpenStep>[
        PickupOpenStep(PickupStepKind.web, site.web),
      ],
  };
}

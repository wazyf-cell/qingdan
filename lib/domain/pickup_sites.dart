/// 取件码快捷入口的站点目录（纯数据 + 打开顺序，无 IO）。
///
/// 来源：`相关来源或素材/Downloadsbase(1).apk`（校园取件助手 2.3.2，
/// `io.github.openpickup.plus`）反编译产物 `.tmp/openpickup/src`：
///  - 目录数据：`resources/assets/sites.json`（schema 1，7 条，两组）
///  - 站点模型：`p000o/C0012m.java`（id / group / label / hint / monogram /
///    color / package / deepLinks / web / openAppOnDeepLinkMiss 十个字段）
///  - 打开策略：`p000o/AbstractC0000a.java` 的 `m12i()`（深链自上而下逐条试，
///    全失败后启动 App，再失败才落网页）→ 见 `pickup_route.dart`
///
/// 只搬数据结构与打开顺序。原包的签名自检（防重打包）、`OPC1:` 剪贴板口令、
/// 8 格小组件、主题与毛玻璃设置一概不搬——那些是它作为独立 App 的外壳，
/// 在 qingdan 里没有对应位置，也没有用户价值。
///
/// 站点可达性最后核对：2026-12-05（沿用原包 2.3.2 的链接，未逐条真机复验；
/// 页面路径由各平台自己改版，打不开时按 `web` 兜底即可）。
library;

/// 两组：`pickup` 取件身份码，`pending` 待取快递列表。
enum PickupGroup {
  pickup('取件码'),
  pending('待取快递');

  const PickupGroup(this.title);

  final String title;
}

/// 一个取件入口。字段与来源 APK 的 `C0012m` 一一对应，顺序也照抄，
/// 这样以后再对一遍原包时不用来回猜谁是谁。
class PickupSite {
  const PickupSite({
    required this.id,
    required this.group,
    required this.label,
    required this.hint,
    required this.monogram,
    required this.color,
    required this.packageName,
    required this.deepLinks,
    required this.web,
    this.openAppOnDeepLinkMiss = true,
  });

  /// 稳定标识，同时用作界面 key（`pickup-site-<id>`）与测试锚点。
  final String id;
  final PickupGroup group;

  /// 平台名（菜鸟驿站 / 淘宝 / 拼多多 / 京东 / 小红书）。
  final String label;

  /// 这一行到底能拿到什么（「取件身份码」「末端驿站待取列表」）。
  final String hint;

  /// 圆角方块里的单字，原包用它代替各家 logo（不拷第三方图标资源）。
  final String monogram;

  /// 品牌色，`0xAARRGGBB`。
  final int color;

  /// Android 包名。深链全失败时用它启动 App 首页。
  final String packageName;

  /// 深链候选，自上而下试。同一条目的多个深链是同一页面的不同入口
  /// （例如淘宝的 `taobao://` 与 `tbopen://`），不是不同页面。
  final List<String> deepLinks;

  /// 浏览器兜底地址。
  final String web;

  /// 深链全失败后是否先尝试启动 App 再落网页。原包 7 条全为 true。
  final bool openAppOnDeepLinkMiss;

  /// 网页兜底的主机名，界面上用来告诉用户「会跳到哪」。
  String get webHost => Uri.tryParse(web)?.host ?? web;
}

/// 七条内置站点，顺序照抄原包 `sites.json`（同组内先菜鸟后淘宝/拼多多）。
const List<PickupSite> kPickupSites = <PickupSite>[
  PickupSite(
    id: 'cainiao',
    group: PickupGroup.pickup,
    label: '菜鸟驿站',
    hint: '取件身份码',
    monogram: '菜',
    color: 0xFF1F7AFF,
    packageName: 'com.cainiao.wireless',
    deepLinks: <String>['cainiao://desktop/station_code'],
    web: 'https://market.m.taobao.com/app/cn-yz/multi-activity/'
        'authCode.html?bizEntry=ALIPAY_GUOGUO',
  ),
  PickupSite(
    id: 'taobao',
    group: PickupGroup.pickup,
    label: '淘宝',
    hint: '取件码页面',
    monogram: '淘',
    color: 0xFFFF5000,
    packageName: 'com.taobao.taobao',
    deepLinks: <String>[
      'taobao://m.taobao.com/tbopen/index.html?h5Url=https%3A%2F%2Fpages-fast'
          '.m.taobao.com%2Fwow%2Fz%2Funiapp%2F1011717%2Flast-mile-fe%2F'
          'end-collect-platform%2Fidentity-code%3Fx-ssr%3Dtrue',
      'tbopen://m.taobao.com/tbopen/index.html?h5Url=https%3A%2F%2Fpages-fast'
          '.m.taobao.com%2Fwow%2Fz%2Funiapp%2F1011717%2Flast-mile-fe%2F'
          'end-collect-platform%2Fidentity-code%3Fx-ssr%3Dtrue',
    ],
    web: 'https://pages-fast.m.taobao.com/wow/z/uniapp/1011717/last-mile-fe/'
        'end-collect-platform/identity-code?x-ssr=true',
  ),
  PickupSite(
    id: 'pinduoduo',
    group: PickupGroup.pickup,
    label: '拼多多',
    hint: '买菜取件身份码',
    monogram: '拼',
    color: 0xFFE22E1F,
    packageName: 'com.xunmeng.pinduoduo',
    deepLinks: <String>[
      'pinduoduo://com.xunmeng.pinduoduo/mdkd/package?tab=ID_CODE'
          '&entry_source=11&refer_page_name=login&refer_page_sn=10169',
      'pinduoduo://com.xunmeng.pinduoduo/mdkd/package?tab=ID_CODE&entry_source=11',
      'pinduoduo://com.xunmeng.pinduoduo/mdkd/package',
    ],
    web: 'https://m.pinduoduo.net/mdkd/package?entry_source=18'
        '&extra_params=from_wx_jump%3D1&p_channel=0',
  ),
  PickupSite(
    id: 'taobao_pending',
    group: PickupGroup.pending,
    label: '淘宝',
    hint: '末端驿站待取列表',
    monogram: '淘',
    color: 0xFFFF5000,
    packageName: 'com.taobao.taobao',
    deepLinks: <String>[
      'taobao://m.taobao.com/tbopen/index.html?h5Url=https%3A%2F%2Fpages-fast'
          '.m.taobao.com%2Fwow%2Fz%2Funiapp%2F1100333%2Flast-mile-fe%2F'
          'm-end-school-tab%2Fhome',
      'tbopen://m.taobao.com/tbopen/index.html?h5Url=https%3A%2F%2Fpages-fast'
          '.m.taobao.com%2Fwow%2Fz%2Funiapp%2F1100333%2Flast-mile-fe%2F'
          'm-end-school-tab%2Fhome',
    ],
    web: 'https://pages-fast.m.taobao.com/wow/z/uniapp/1100333/last-mile-fe/'
        'm-end-school-tab/home',
  ),
  PickupSite(
    id: 'pinduoduo_pending',
    group: PickupGroup.pending,
    label: '拼多多',
    hint: '订单待取',
    monogram: '拼',
    color: 0xFFE22E1F,
    packageName: 'com.xunmeng.pinduoduo',
    deepLinks: <String>['pinduoduo://com.xunmeng.pinduoduo/mdkd/package'],
    web: 'https://m.pinduoduo.net/mdkd/package?entry_source=18'
        '&extra_params=from_wx_jump%3D1&p_channel=0',
  ),
  PickupSite(
    id: 'jd',
    group: PickupGroup.pending,
    label: '京东',
    hint: '我的订单 · 待取包裹',
    monogram: '京',
    color: 0xFFE1251B,
    packageName: 'com.jingdong.app.mall',
    deepLinks: <String>[
      'openjd://virtual?params=%7B%22category%22%3A%22jump%22%2C%22des%22%3A'
          '%22orderlist%22%7D',
    ],
    web: 'https://order.jd.com/center/list.action',
  ),
  PickupSite(
    id: 'xhs',
    group: PickupGroup.pending,
    label: '小红书',
    hint: '待取快递',
    monogram: '红',
    color: 0xFFFF2442,
    packageName: 'com.xingin.xhs',
    deepLinks: <String>['xhsdiscover://'],
    web: 'https://www.xiaohongshu.com/',
  ),
];

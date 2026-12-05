import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:qingdan/domain/pickup_route.dart';
import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/features/pickup/pickup_model.dart';
import 'package:qingdan/features/pickup/pickup_sheet.dart';
import 'package:qingdan/theme/app_theme.dart';

/// 取件码弹层的界面验收：七条入口都在、两组标题都在、点「打开」按
/// 「深链 → 启动 App → 网页」逐级降级、成功即关、全失败才提示网页地址；
/// 三档策略各自该走哪几步、失败时该不该出声。
///
/// 两条通道分别 mock：`qingdan/pickup` 管深链与启动 App，`qingdan/system`
/// 管网页兜底——这正是实现里拆两条通道的分界，测试也在同一处分家。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel pickupChannel = MethodChannel('qingdan/pickup');
  const MethodChannel systemChannel = MethodChannel('qingdan/system');
  final List<MethodCall> pickupCalls = <MethodCall>[];
  final List<MethodCall> systemCalls = <MethodCall>[];

  void mockPickup(Object? Function(MethodCall call) reply) {
    pickupCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pickupChannel, (MethodCall call) async {
      pickupCalls.add(call);
      return reply(call);
    });
  }

  void mockSystem(Object? Function(MethodCall call) reply) {
    systemCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(systemChannel, (MethodCall call) async {
      systemCalls.add(call);
      return reply(call);
    });
  }

  void clearMocks() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pickupChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(systemChannel, null);
  }

  tearDown(clearMocks);

  /// 平台只能在本体内改：`testWidgets` 在 body 返回后立刻校验 foundation
  /// 调试变量已复原，放在 `tearDown` 里改已经太晚。
  Future<void> onAndroid(Future<void> Function() body) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  /// 宿主：清单页页头的第 4 个按钮换成这里的一枚普通按钮，行为一致。
  /// 传了 model 就挂 provider（真机由 `main.dart` 的 MultiProvider 挂）；
  /// 不传时走「读不到模型」的分支，用来钉默认降级。
  Widget host({PickupModel? model}) {
    final Widget app = MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext c) => Center(
            child: TextButton(
              key: const ValueKey<String>('open-sheet'),
              onPressed: () => showPickupSheet(c),
              child: const Text('取件码入口'),
            ),
          ),
        ),
      ),
    );
    if (model == null) return app;
    return ChangeNotifierProvider<PickupModel>.value(value: model, child: app);
  }

  Future<PickupModel> modelWith(PickupRouteMode mode) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final PickupModel m =
        PickupModel(prefs: await SharedPreferences.getInstance());
    await m.load();
    await m.setRouteMode(mode);
    return m;
  }

  Future<void> openSheet(WidgetTester tester, {PickupModel? model}) async {
    // 放大测试画布：面板固定 0.62 屏高，默认 600dp 画布会把后几条挤到视口外，
    // 而 ListView 只建可见项，找 key 会假失败。
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(host(model: model));
    await tester.tap(find.byKey(const ValueKey<String>('open-sheet')));
    await tester.pumpAndSettle();
  }

  String modeLine(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey<String>('pickup-sheet-mode')))
      .data!;

  testWidgets('弹层列出七条入口与两组标题', (WidgetTester tester) async {
    await onAndroid(() async {
      mockPickup((_) => false);
      mockSystem((_) => false);

      await openSheet(tester);

      for (final PickupSite site in kPickupSites) {
        expect(find.byKey(ValueKey<String>('pickup-site-${site.id}')),
            findsOneWidget,
            reason: '缺了 ${site.id}');
        expect(find.byKey(ValueKey<String>('pickup-open-${site.id}')),
            findsOneWidget,
            reason: '${site.id} 没有打开按钮');
      }
      // 「取件码」既是面板标题也是第一组标题，所以是两处。
      expect(find.text('取件码'), findsNWidgets(2));
      expect(find.text('待取快递'), findsOneWidget);
      // 每行说明里带上网页兜底的主机名，用户点之前就知道会去哪。
      expect(find.textContaining('网页兜底 market.m.taobao.com'), findsOneWidget);
    });
  });

  testWidgets('读不到模型时按自动档，标题下一行说清这一下走哪条路',
      (WidgetTester tester) async {
    await onAndroid(() async {
      mockPickup((_) => true);
      mockSystem((_) => true);

      await openSheet(tester);
      expect(modeLine(tester), contains('自动'));
      expect(modeLine(tester), contains('深链'));
    });
  });

  testWidgets('仅浏览器：只开网页，绝不碰 App 通道', (WidgetTester tester) async {
    await onAndroid(() async {
      mockPickup((_) => true); // 就算能唤起也不该唤起
      mockSystem((_) => true);

      await openSheet(tester, model: await modelWith(PickupRouteMode.browserOnly));
      expect(modeLine(tester), contains('仅浏览器'));

      await tester
          .tap(find.byKey(const ValueKey<String>('pickup-open-cainiao')));
      await tester.pumpAndSettle();

      expect(pickupCalls, isEmpty, reason: '仅浏览器不该调深链/启动 App');
      expect(systemCalls, hasLength(1));
      expect(systemCalls.single.arguments,
          <String, String>{'url': kPickupSites.first.web});
      expect(find.byKey(const ValueKey<String>('pickup-site-cainiao')),
          findsNothing);
    });
  });

  testWidgets('仅深链成功：只试第一条深链就关弹层', (WidgetTester tester) async {
    await onAndroid(() async {
      mockPickup((_) => true);
      mockSystem((_) => true);

      await openSheet(
          tester, model: await modelWith(PickupRouteMode.deepLinkOnly));
      expect(modeLine(tester), contains('仅深链'));

      await tester
          .tap(find.byKey(const ValueKey<String>('pickup-open-cainiao')));
      await tester.pumpAndSettle();

      expect(pickupCalls, hasLength(1));
      expect(pickupCalls.single.arguments,
          <String, String>{'url': 'cainiao://desktop/station_code'});
      expect(systemCalls, isEmpty);
      expect(find.byKey(const ValueKey<String>('pickup-site-cainiao')),
          findsNothing);
    });
  });

  testWidgets('仅深链全失败：安静地什么都不做，不弹错误、不落网页',
      (WidgetTester tester) async {
    await onAndroid(() async {
      mockPickup((_) => false);
      mockSystem((_) => true); // 网页能开也不该开

      await openSheet(
          tester, model: await modelWith(PickupRouteMode.deepLinkOnly));
      await tester
          .tap(find.byKey(const ValueKey<String>('pickup-open-cainiao')));
      await tester.pumpAndSettle();

      expect(systemCalls, isEmpty, reason: '这一档的设计就是不兜底');
      expect(find.textContaining('没打开'), findsNothing,
          reason: '仅深链的失败是设计内的安静');
      expect(find.byKey(const ValueKey<String>('pickup-site-cainiao')),
          findsOneWidget);
    });
  });

  testWidgets('第一条深链就打开成功：只调一次深链并关掉弹层',
      (WidgetTester tester) async {
    await onAndroid(() async {
      mockPickup((_) => true);
      mockSystem((_) => true);

      await openSheet(tester, model: await modelWith(PickupRouteMode.auto));
      await tester
          .tap(find.byKey(const ValueKey<String>('pickup-open-cainiao')));
      await tester.pumpAndSettle();

      expect(pickupCalls, hasLength(1));
      expect(pickupCalls.single.method, 'openUrl');
      expect(pickupCalls.single.arguments,
          <String, String>{'url': 'cainiao://desktop/station_code'});
      expect(systemCalls, isEmpty, reason: '成功了就不该再走网页');
      expect(find.byKey(const ValueKey<String>('pickup-site-cainiao')),
          findsNothing,
          reason: '打开成功应当关掉弹层');
    });
  });

  testWidgets('深链与启动 App 都失败时落到网页，成功同样关弹层',
      (WidgetTester tester) async {
    await onAndroid(() async {
      mockPickup((_) => false); // 没装菜鸟 / 包可见性没配对
      mockSystem((_) => true);

      await openSheet(tester, model: await modelWith(PickupRouteMode.auto));
      await tester
          .tap(find.byKey(const ValueKey<String>('pickup-open-cainiao')));
      await tester.pumpAndSettle();

      expect(pickupCalls.map((MethodCall c) => c.method).toList(),
          <String>['openUrl', 'launchPackage']);
      expect(systemCalls, hasLength(1));
      expect(systemCalls.single.method, 'openUrl');
      expect(systemCalls.single.arguments,
          <String, String>{'url': kPickupSites.first.web});
      expect(find.byKey(const ValueKey<String>('pickup-site-cainiao')),
          findsNothing);
    });
  });

  testWidgets('三步全失败：弹层留着，提示里给出网页地址（不假装打开了）',
      (WidgetTester tester) async {
    await onAndroid(() async {
      mockPickup((_) => false);
      mockSystem((_) => false);

      await openSheet(tester, model: await modelWith(PickupRouteMode.auto));
      await tester
          .tap(find.byKey(const ValueKey<String>('pickup-open-cainiao')));
      await tester.pump(); // SnackBar 入场

      expect(find.byKey(const ValueKey<String>('pickup-site-cainiao')),
          findsOneWidget,
          reason: '全失败不该关弹层，用户还要能再试别的');
      expect(find.textContaining('没打开'), findsOneWidget);
      expect(find.textContaining(kPickupSites.first.web), findsOneWidget);
    });
  });

  testWidgets('桌面（非 Android）上点打开也不会抛，走的是同一条失败提示',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      mockPickup((_) => true); // 就算原生侧说能开，平台短路也会挡掉
      mockSystem((_) => true);

      await openSheet(tester);
      await tester.tap(find.byKey(const ValueKey<String>('pickup-open-jd')));
      await tester.pump();

      expect(pickupCalls, isEmpty);
      expect(systemCalls, isEmpty);
      expect(find.textContaining('没打开'), findsOneWidget);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

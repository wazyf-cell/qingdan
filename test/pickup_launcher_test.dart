import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/platform/pickup_launcher.dart';

/// 取件码通道的契约验收：方法名与 `PickupIntents.kt` 的 `when` 分支一一对应、
/// 参数原样带过去、任何异常都吞成 false、非 Android 既不碰通道也不抛。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 通道名在此写死：实现里改了名字，mock 就挂不上，调用直接落到
  // MissingPluginException，等于把「通道名对不对」也一起钉住。
  const MethodChannel channel = MethodChannel('qingdan/pickup');
  final List<MethodCall> calls = <MethodCall>[];

  void mockChannel(Object? Function(MethodCall call) reply) {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      return reply(call);
    });
  }

  void clearMock() =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    clearMock();
  });

  group('Android', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);

    test('两个方法名与参数原样打到原生侧', () async {
      mockChannel((_) => true);

      expect(await PickupLauncher.openUrl('cainiao://desktop/station_code'),
          isTrue);
      expect(await PickupLauncher.launchPackage('com.cainiao.wireless'), isTrue);

      expect(calls.map((MethodCall c) => c.method).toList(),
          <String>['openUrl', 'launchPackage']);
      expect(calls[0].arguments,
          <String, String>{'url': 'cainiao://desktop/station_code'});
      expect(calls[1].arguments,
          <String, String>{'package': 'com.cainiao.wireless'});
    });

    test('原生回 false 与回 null 都算「没打开」', () async {
      mockChannel((MethodCall c) => c.method == 'openUrl' ? false : null);

      expect(await PickupLauncher.openUrl('jd://'), isFalse);
      expect(await PickupLauncher.launchPackage('com.jingdong.app.mall'),
          isFalse);
    });

    test('PlatformException 吞成 false，不冒泡到弹层', () async {
      mockChannel((_) => throw PlatformException(code: 'activity-not-found'));

      await expectLater(
          PickupLauncher.openUrl('taobao://'), completion(isFalse));
    });

    test('通道没人实现（MissingPluginException）同样是 false', () async {
      clearMock();

      await expectLater(
          PickupLauncher.launchPackage('com.taobao.taobao'), completion(isFalse));
    });
  });

  group('非 Android（显式指定平台，不靠测试主机是什么）', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);

    test('一律 false 且一次都不碰通道', () async {
      mockChannel((_) => true); // 原生侧说「能打开」也必须被平台短路挡在前面

      expect(await PickupLauncher.openUrl('taobao://'), isFalse);
      expect(await PickupLauncher.launchPackage('com.taobao.taobao'), isFalse);
      expect(calls, isEmpty);
    });

    test('其它非 Android 平台（linux）也不抛', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      mockChannel((_) => true);

      await expectLater(
          PickupLauncher.openUrl('pinduoduo://'), completion(isFalse));
      expect(calls, isEmpty);
    });
  });
}

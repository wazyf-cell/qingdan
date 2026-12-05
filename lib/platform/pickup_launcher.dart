import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 取件码快捷入口的通道：把「深链 / 启动 App / 网页」三件事交给原生。
///
/// 为什么不是 [SystemIntents.openUrl]：那条通道只放行 http/https（它的入参来自
/// GitHub API 响应），而这里要开的是 `taobao://` / `cainiao://` / `openjd://`
/// 这类只有对应 App 才认的 scheme。两条通道各自收窄白名单，互不污染。
///
/// 契约与 `SystemIntents` 一致：**只返回 bool，永不抛异常**。Windows 上同样会
/// 调到这里（设置/清单页共用一份 Dart 代码），非 Android 一律短路成 false。
class PickupLauncher {
  PickupLauncher._();

  /// 与 `PickupIntents.kt` 的 CHANNEL 成对，改一边必须改另一边。
  static const MethodChannel _ch = MethodChannel('qingdan/pickup');

  static bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  /// 打开一个深链。没有接收方（没装 App / 包可见性未配对）返回 false。
  static Future<bool> openUrl(String url) =>
      _invoke('openUrl', <String, String>{'url': url});

  /// 启动包名对应的 App 首页。没装返回 false。
  static Future<bool> launchPackage(String packageName) =>
      _invoke('launchPackage', <String, String>{'package': packageName});

  static Future<bool> _invoke(String method, Map<String, String> args) async {
    if (!_isAndroid) return false; // 必须先短路再碰通道，否则 Windows 上必抛
    try {
      return await _ch.invokeMethod<bool>(method, args) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

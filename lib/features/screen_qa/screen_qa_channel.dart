/// 截屏搜题的 Dart ↔ Android 通道。
///
/// 方向有两个：
/// - Dart → Android：`start`（申请悬浮窗与截屏授权并起服务）、`stop`、`status`；
/// - Android → Dart：`ask`，悬浮球被点一下、截好图之后由 Kotlin 发起，
///   这里负责从**用户当前生效的 AI 配置**里取协议、模型与 Key 去问模型，
///   把一句话或一句错因交回去。Key 只在 Dart 这一侧读凭据库，不进 Kotlin。
///
/// 之所以把请求放在 Dart：三种协议的请求体、图片格式、超时重试全在
/// `AiAnswerClient` 里，Kotlin 再写一份就会与答题页的结论分叉。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/application/screen_qa_answerer.dart';
import 'package:qingdan/domain/answer_models.dart';

import '../settings/answer_profiles_model.dart';

class ScreenQaChannel {
  static const String kChannelName = 'qingdan/screen_qa';
  static const MethodChannel channel = MethodChannel(kChannelName);

  /// 截屏搜题只有 Android 有：Windows 侧没有悬浮窗与 MediaProjection。
  static bool get supported => defaultTargetPlatform == TargetPlatform.android;

  /// 在启动装配时挂上 `ask` 的处理器。
  ///
  /// 处理器要在**应用启动时**就位，不能等设置页被打开：用户点了悬浮球那一刻，
  /// qingdan 可能已经在后台，设置页早被销毁了。
  static void register({
    required AnswerProfilesModel profiles,
    AiAnswerClient? client,
  }) {
    final ScreenQaAnswerer answerer = ScreenQaAnswerer(client: client);
    channel.setMethodCallHandler((MethodCall call) async {
      if (call.method != 'ask') {
        throw MissingPluginException('${call.method} 不在截屏搜题通道里');
      }
      final Map<Object?, Object?> args =
          (call.arguments as Map?)?.cast<Object?, Object?>() ??
              const <Object?, Object?>{};
      return handleAsk(
        profiles: profiles,
        answerer: answerer,
        imageDataUrl: (args['image'] as String?) ?? '',
        hint: (args['hint'] as String?) ?? '',
      );
    });
  }

  /// `ask` 的实际处理：返回 `{text}` 或 `{error}`。
  ///
  /// 单独抽出来是为了能在单测里直接喂一张假图，不必模拟平台消息。
  static Future<Map<String, Object?>> handleAsk({
    required AnswerProfilesModel profiles,
    required ScreenQaAnswerer answerer,
    required String imageDataUrl,
    String hint = '',
  }) async {
    final String raw = imageDataUrl.trim();
    if (raw.isEmpty) return <String, Object?>{'error': '没有拿到截图'};
    // Kotlin 那边发的是完整 data URL；测试里图省事直接喂 base64 也认。
    final String url =
        raw.startsWith('data:') ? raw : 'data:image/jpeg;base64,$raw';
    final AiProfile? p = profiles.active;
    if (p == null) {
      return <String, Object?>{
        'error': '还没有生效的 AI 配置：先去「设置 · AI 与题库 · AI 答题」添加一份',
      };
    }
    final String key = await profiles.keyOf(p.id);
    if (key.trim().isEmpty && !p.allowsEmptyKey) {
      return <String, Object?>{'error': '「${p.name}」没填 Key，截屏搜题用不了'};
    }
    final ScreenQaReply reply = await answerer.answer(
      profile: p,
      apiKey: key,
      imageDataUrl: url,
      hint: hint,
    );
    final String? err = reply.error;
    if (err != null) return <String, Object?>{'error': err};
    return <String, Object?>{'text': reply.text ?? ''};
  }

  /// 申请权限并起悬浮球。返回 false = 这台设备/这个平台没有这个能力。
  ///
  /// 第一次调用时 Android 会连着弹两个系统界面（悬浮窗权限、截屏授权），
  /// 用户在任意一个点「拒绝」都会回到 false，理由由 Kotlin 侧用 toast 说明。
  static Future<bool> start() async {
    if (!supported) return false;
    try {
      return await channel.invokeMethod<bool>('start') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> stop() async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>('stop');
    } on PlatformException {
      // 服务本来就没起：没什么可做的。
    } on MissingPluginException {
      // 老安装包没有这个通道（升级前）：静默。
    }
  }

  /// 悬浮球是否在跑。取不到就按「没跑」显示。
  static Future<bool> isRunning() async {
    if (!supported) return false;
    try {
      return await channel.invokeMethod<bool>('status') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

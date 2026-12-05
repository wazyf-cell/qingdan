/// AI 答题配置的启动装配（M7.1）。
///
/// 抽成独立文件，既让 `main.dart` 守住单文件 300 行上限，也把「构造 + 读取失败
/// 降级 + 注册 Provider」收在一处，不在主入口里摊开。
library;

import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'package:qingdan/sync/secure_store.dart';

import 'answer_bank_model.dart';
import 'answer_profiles_model.dart';

/// 构造并加载配置，返回可直接 spread 进 MultiProvider 的 Provider 列表。
/// 读取失败只打一行日志、按空配置继续，不阻塞启动。
///
/// [onProfiles] 在 `load()` 之后回调一次：截屏搜题的通道要在启动时就拿到
/// 同一个配置实例（用户点悬浮球时应用多半已在后台，设置页早没了），
/// 又不能为此把 Provider 列表改成自定义结构。
Future<List<SingleChildWidget>> buildAnswerProviders({
  void Function(AnswerProfilesModel profiles)? onProfiles,
}) async {
  final AnswerProfilesModel model =
      AnswerProfilesModel(secure: SecureStorageStore());
  final AnswerBankModel banks =
      AnswerBankModel(secure: SecureStorageStore());
  try {
    await model.load();
  } catch (e) {
    debugPrint('AI 答题配置读取失败，用空配置：$e');
  }
  try {
    await banks.load();
  } catch (e) {
    debugPrint('题库配置读取失败，用空配置：$e');
  }
  onProfiles?.call(model);
  return <SingleChildWidget>[
    ChangeNotifierProvider<AnswerProfilesModel>.value(value: model),
    ChangeNotifierProvider<AnswerBankModel>.value(value: banks),
  ];
}

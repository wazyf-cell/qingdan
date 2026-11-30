/// 答题会话的装配：把「题库 / AI 两份配置」翻译成 controller 需要的钩子。
///
/// 从答题页拆出：页面只管渲染与按钮，装配在测试里可以单独跑（不碰 WebView）。
library;

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/application/answer_bank_client.dart';
import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_models.dart';

import '../settings/answer_bank_model.dart';
import '../settings/answer_profiles_model.dart';
import 'chaoxing_answer_controller.dart';

/// 装配结果：要么拿到 controller，要么拿一句可直接 toast 的原因。
class AnswerSessionSetup {
  const AnswerSessionSetup({this.controller, this.message});

  final AnswerController? controller;
  final String? message;
}

/// 组装一次答题会话。
///
/// 两条来源各自独立可用：
/// - 题库命中 → 直接用，置信度按命中给满；
/// - 未命中且「AI 兜底」开着、且有生效的 AI 配置 → 问模型；
/// - 两者都没有 → 返回一句提示，不发任何请求。
Future<AnswerSessionSetup> buildAnswerSession({
  required AnswerProfilesModel profiles,
  required AnswerBankModel banks,
  required AnswerPageBridge bridge,
  AiAnswerClient? aiClient,
  AnswerBankClient? bankClient,
  Future<String?> Function(String url)? imageFetcher,
  void Function(String message)? onBankError,
}) async {
  final AiProfile? profile = profiles.active;
  final String apiKey =
      profile == null ? '' : await profiles.keyOf(profile.id);
  final bool hasAi = profile != null && apiKey.isNotEmpty;

  final AnswerBankProfile? bank = banks.hasActive ? banks.active : null;
  BankLookup? lookup;
  if (bank != null) {
    final String token = await banks.tokenOf(bank.id);
    final AnswerBankClient client = bankClient ?? AnswerBankClient();
    bool reported = false;
    lookup = (QuestionSnapshot q) async {
      final BankSearchResult res = await client.search(bank, token, q);
      if (res.hasError) {
        // 题库不可用：交给 AI，不把这题判死；但**必须让用户看见一次**——
        // 静默回落会让整场作答都标成「AI」，看起来像题库配置没生效。
        if (!reported) {
          reported = true;
          onBankError?.call(res.error!);
        }
        return null;
      }
      final BankHit? hit = pickBankHit(q.stem, res.hits);
      if (hit == null) return null;
      return answerFromBank(q, hit);
    };
  }

  // AI 兜底：题库存在时受开关控制；没有题库时它就是主通道，不受开关影响。
  final bool useAi = hasAi && (bank == null || banks.aiFallback);
  if (!useAi && lookup == null) {
    return const AnswerSessionSetup(
        message: '先配好题库，或在「设置 · AI 答题」里添加一份 AI 配置');
  }
  if (!useAi && bank != null && !banks.aiFallback) {
    // 明确关了兜底：题库查不到就是失败，这一句写进说明里，别让用户以为是 bug。
    return AnswerSessionSetup(
      controller: AnswerController(
        bridge: bridge,
        bank: lookup,
      ),
      message: '仅题库作答（AI 兜底已关闭）',
    );
  }
  return AnswerSessionSetup(
    controller: AnswerController(
      client: useAi ? (aiClient ?? AiAnswerClient()) : null,
      profile: useAi ? profile : null,
      apiKey: apiKey,
      bridge: bridge,
      bank: lookup,
      imageFetcher: imageFetcher,
    ),
    message: bank == null ? null : '题库优先，未命中${useAi ? '交给 AI' : '记失败'}',
  );
}

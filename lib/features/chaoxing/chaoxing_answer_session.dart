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

  // 多份题库一起上：按「优先 → 其余」的顺序依次查，第一份命中就用。
  // 只想用一份，就把其余的在设置里停用——停用等于不查，不需要删配置。
  final List<AnswerBankProfile> chain = banks.queryables;
  BankLookup? lookup;
  if (chain.isNotEmpty) {
    final List<(AnswerBankProfile, String)> sources =
        <(AnswerBankProfile, String)>[];
    for (final AnswerBankProfile p in chain) {
      sources.add((p, await banks.tokenOf(p.id)));
    }
    final AnswerBankClient client = bankClient ?? AnswerBankClient();
    final Set<String> reported = <String>{};
    lookup = (QuestionSnapshot q) async {
      for (final (AnswerBankProfile p, String token) in sources) {
        final BankSearchResult res = await client.search(p, token, q);
        if (res.hasError) {
          // 某一库挂了不连累别的库：每份题库的错误只报一次，
          // 静默回落会让整场作答都标成「AI」，看不出是哪份没生效。
          if (reported.add(p.id)) {
            final String who = p.name.trim().isEmpty ? '题库' : p.name.trim();
            onBankError?.call('$who：${res.error}');
          }
          continue;
        }
        final BankHit? hit = pickBankHit(q.stem, res.hits);
        if (hit != null) return answerFromBank(q, hit);
        // 没命中、但题库自己说了原因（凭证为空 / 次数用完）：说一次，
        // 否则整卷都静默走 AI，用户看不出是令牌或额度的问题。
        final String? why = res.notice;
        if (why != null && why.trim().isNotEmpty && reported.add(p.id)) {
          final String who = p.name.trim().isEmpty ? '题库' : p.name.trim();
          onBankError?.call('$who：${why.trim()}');
        }
      }
      return null;
    };
  }

  final bool hasBank = chain.isNotEmpty;
  // AI 兜底：题库存在时受开关控制；没有题库时它就是主通道，不受开关影响。
  final bool useAi = hasAi && (!hasBank || banks.aiFallback);
  if (!useAi && lookup == null) {
    return const AnswerSessionSetup(
        message: '先配好题库，或在「设置 · AI 答题」里添加一份 AI 配置');
  }
  if (!useAi && hasBank && !banks.aiFallback) {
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
    message: hasBank
        ? '题库优先（${chain.length} 份），未命中${useAi ? '交给 AI' : '记失败'}'
        : null,
  );
}

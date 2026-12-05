/// 答题会话的装配：把「题库 / AI 两份配置」翻译成 controller 需要的钩子。
///
/// 从答题页拆出：页面只管渲染与按钮，装配在测试里可以单独跑（不碰 WebView）。
library;

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/application/answer_bank_client.dart';
import 'package:qingdan/domain/answer_bank.dart';
import 'package:qingdan/domain/answer_bank_chain.dart';
import 'package:qingdan/domain/answer_mode.dart';
import 'package:qingdan/domain/answer_models.dart';

import '../settings/answer_bank_model.dart';
import '../settings/answer_profiles_model.dart';
import 'chaoxing_answer_controller.dart';
import 'chaoxing_answer_prefetch.dart';
import 'chaoxing_answer_prefetch_reader.dart';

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
  /// 整卷预取的并行读取器工厂（多开隐藏 WebView）。
  /// null = 只走可见 WebView 串行读。
  Future<IndexReader?> Function(NavParams nav)? openReader,
}) async {
  final AiProfile? profile = profiles.active;
  final String apiKey =
      profile == null ? '' : await profiles.keyOf(profile.id);
  // 本机/局域网的自建网关常常不要 Key（测试连通也是这么发的）：
  // 只有「远端地址 + 空 Key」才算真没配好，否则会与连通测试的结论打架。
  final bool missingKey = profile != null &&
      apiKey.isEmpty &&
      !profile.allowsEmptyKey;
  final bool hasAi = profile != null && !missingKey;

  // 多份题库一起上：按「优先 → order」排好的链三路并行，命中即停。
  // 10 个库串行 × 6 秒 = 60 秒一题，整卷根本跑不完；并行 + 总预算才可控。
  final List<AnswerBankProfile> chain = banks.queryables;
  BankLookup? lookup;
  if (chain.isNotEmpty) {
    final Map<String, String> tokens = <String, String>{};
    for (final AnswerBankProfile p in chain) {
      tokens[p.id] = await banks.tokenOf(p.id);
    }
    final AnswerBankClient client = bankClient ?? AnswerBankClient();
    // 提示分两类：网络/超时这类「库挂了」整场只说一次（10 个库都挂时
    // 逐个弹 10 条没法看）；「令牌无效」这类原话按库各说一次。
    final Set<String> reported = <String>{};
    bool chainErrorShown = false;
    String who(AnswerBankProfile p) => p.name.trim().isEmpty ? '题库' : p.name.trim();
    lookup = (QuestionSnapshot q) async {
      final BankChainResult result = await runBankChain(
        banks: chain,
        parallel: 3,
        perBankTimeout: const Duration(seconds: 6),
        totalBudget: const Duration(seconds: 25),
        query: (AnswerBankProfile p) async {
          final BankSearchResult res =
              await client.search(p, tokens[p.id] ?? '', q);
          if (res.hasError) return BankLinkOutcome(error: res.error);
          final BankHit? hit = pickBankHit(q.stem, res.hits);
          if (hit != null) {
            // 链是「首个非空命中即停」，题型校验必须在这里做完：否则一份
            // 过不了 `checkBankAnswer` 的回话（例如单选回「以上都对」）会掐掉
            // 后面还有正确答案的库，最后无谓地落 AI 或直接记失败。
            final QuestionAnswer? usable =
                answerFromBank(q, hit, label: who(p));
            if (usable != null) return BankLinkOutcome(hits: <BankHit>[hit]);
            return const BankLinkOutcome(notice: '命中但答案对不上题型，按未命中处理');
          }
          // 没命中、但题库自己说了原因（凭证为空 / 次数用完）：带出去说一次，
          // 否则整卷都静默走 AI，用户看不出是令牌或额度的问题。
          final String why = (res.notice ?? '').trim();
          return BankLinkOutcome(notice: why.isEmpty ? null : why);
        },
      );
      banks.setLastReports(result.reports);
      // 每份题库的坏消息只报一次：静默回落会让整场作答都标成「AI」，
      // 看不出是哪份没生效。
      for (final BankLinkReport rep in result.reports) {
        if (rep.state != BankLinkState.error &&
            rep.state != BankLinkState.empty) {
          continue;
        }
        final String msg = (rep.message ?? '').trim();
        if (msg.isEmpty) continue;
        if (rep.state == BankLinkState.error) {
          if (chainErrorShown) continue;
          chainErrorShown = true;
        } else if (!reported.add(rep.id)) {
          continue;
        }
        final AnswerBankProfile p =
            chain.firstWhere((AnswerBankProfile x) => x.id == rep.id);
        onBankError?.call('${who(p)}：$msg');
      }
      final BankHit? hit = result.hit;
      final AnswerBankProfile? from = result.source;
      if (hit == null || from == null) return null;
      return answerFromBank(q, hit, label: who(from));
    };
  }

  final bool hasBank = chain.isNotEmpty;
  // 三模式显式决定谁上场；「有没有题库」不再隐含改变模式。
  final AnswerMode mode = banks.mode;
  final bool wantBank = mode != AnswerMode.aiOnly;
  final bool wantAi = mode != AnswerMode.bankOnly;

  // 模式要求的来源是否真的存在。缺任何一路都只降级、不换模式：
  // 「题库 + AI」在 AI 缺配置时仍然按仅题库跑，反过来也一样。
  final bool useAi = wantAi && hasAi;
  final bool useBank = wantBank && hasBank;

  if (!useAi && !useBank) {
    // 一路都挂不上：不发任何请求，只说清缺哪一样（模式不同，缺的东西不同）。
    return AnswerSessionSetup(
      message: switch (mode) {
        AnswerMode.aiOnly => missingKey
            ? '「${profile.name}」没填 Key，AI 用不了；补上 Key 或换成题库作答'
            : '当前是「仅 AI」，但没有可用的 AI 配置；'
                '去「设置 · AI 答题」加一份，或换成题库作答',
        AnswerMode.bankOnly => '当前是「仅题库」，但还没有启用的题库；'
            '先在下面添加一份，或换成「仅 AI」',
        AnswerMode.bankThenAi => missingKey
            ? '「${profile.name}」没填 Key，AI 用不了；补上 Key 或先配题库'
            : '先配好题库，或在「设置 · AI 答题」里添加一份 AI 配置',
      },
    );
  }
  if (!useBank) {
    // 仅 AI：题库一份都不查（哪怕配了），这一句写清，免得用户以为题库没生效。
    return AnswerSessionSetup(
      controller: AnswerController(
        client: aiClient ?? AiAnswerClient(),
        profile: profile,
        apiKey: apiKey,
        bridge: bridge,
        imageFetcher: imageFetcher,
        openReader: openReader,
      ),
      // 模式是「题库 + AI 兜底」却一路库都没有时，说「按模式跳过」自相矛盾：
      // 用户会以为是自己选错了模式。
      message: mode == AnswerMode.aiOnly
          ? '仅 AI 作答（题库已按模式跳过）'
          : '仅 AI 作答（没有启用的题库，题库查不了）',
    );
  }
  if (!useAi) {
    // 仅题库（或题库 + 兜底但 AI 配不了）：查不到就是失败，不发模型请求。
    return AnswerSessionSetup(
      controller: AnswerController(
        bridge: bridge,
        bank: lookup,
        openReader: openReader,
      ),
      message: missingKey && wantAi
          ? '仅题库作答（${chain.length} 份）：「${profile.name}」没填 Key，AI 兜底用不了'
          : '仅题库作答（${chain.length} 份，查不到直接记失败）',
    );
  }
  return AnswerSessionSetup(
    controller: AnswerController(
      client: aiClient ?? AiAnswerClient(),
      profile: profile,
      apiKey: apiKey,
      bridge: bridge,
      bank: lookup,
      imageFetcher: imageFetcher,
      openReader: openReader,
    ),
    message: '题库优先（${chain.length} 份），未命中交给 AI',
  );
}

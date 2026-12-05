/// 答题来源模式：显式三选一。
///
/// 之前这件事是隐式推出来的——「有没有启用题库」×「AI 兜底开关」两个变量组合出
/// 三种行为，用户要推理才知道自己现在处于哪种。改成一份枚举直说，
/// 每轮作答开始时按它决定谁上场、谁不发请求。
library;

enum AnswerMode {
  aiOnly('仅 AI', '不发题库请求，整卷交给模型'),
  bankOnly('仅题库', '只查题库，查不到的题直接记失败，不发模型请求'),
  bankThenAi('题库 + AI 兜底', '先查题库，查不到再问模型'),
  ;

  const AnswerMode(this.label, this.hint);

  final String label;

  /// 设置页副文案：说清这一档到底发不发请求。
  final String hint;

  /// 未知/缺省一律回到「题库 + AI 兜底」——这是历来默认，也是收益最高的一档。
  static AnswerMode fromName(String? name) => values.firstWhere(
        (AnswerMode m) => m.name == name,
        orElse: () => AnswerMode.bankThenAi,
      );
}

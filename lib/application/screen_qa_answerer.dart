/// 截屏搜题的一次问答：整屏截图 → 一条多模态请求 → 可抄的答案。
///
/// 只用现有的 [AiAnswerClient] 与三种协议，不另开一条 HTTP 通道：Key 的读取、
/// 超时与重试、三家协议的图片格式全在那一层，截屏搜题不该有第二套。
///
/// 与答题页的区别只有输入：那边是 DOM 里取出的题干文本（带图的题另附图），
/// 这边只有一张截图，所以 `jsonMode` 关掉——卡片上是给人看的句子，不是
/// 答题卡要解析的 JSON。
library;

import 'package:qingdan/application/ai_answer_client.dart';
import 'package:qingdan/domain/ai_chat_protocol.dart';
import 'package:qingdan/domain/answer_models.dart';
import 'package:qingdan/domain/screen_qa_prompt.dart';

/// 一次截屏搜题的结果：要么有文字，要么有能直接显示的原因，两者必居其一。
class ScreenQaReply {
  const ScreenQaReply({this.text, this.error})
      : assert(text != null || error != null);

  final String? text;
  final String? error;
}

class ScreenQaAnswerer {
  ScreenQaAnswerer({AiAnswerClient? client})
      : _client = client ?? AiAnswerClient();

  final AiAnswerClient _client;

  /// 单次截图最多等多久：45 秒（[AiAnswerClient.kChatTimeout]）+ 一次超时重试。
  ///
  /// 悬浮卡片自己会显示阶段与已等秒数（`ScreenQaCard` 的 ticker），失败时给
  /// 「重试」并复用上一张截图，所以这里不再叠加自己的超时：客户端那一层已经
  /// 限死，超时会以可读的一句话回来，卡片负责把它摆给用户看。
  Future<ScreenQaReply> answer({
    required AiProfile profile,
    required String apiKey,
    required String imageDataUrl,
    String hint = '',
  }) async {
    if (imageDataUrl.trim().isEmpty) {
      return const ScreenQaReply(error: '没有拿到截图');
    }
    try {
      final AiAnswerResult r = await _client.complete(AiChatRequest(
        profile: profile,
        system: kScreenQaSystemPrompt,
        userText: screenQaUserText(hint: hint),
        imageDataUrls: <String>[imageDataUrl],
        // 800 够放「答案 + 一句理由」，多题也能列完；再长卡片就得一直滚。
        maxTokens: 800,
        apiKey: apiKey,
      ));
      final String cleaned = cleanScreenAnswer(r.answer);
      if (cleaned.isEmpty) return const ScreenQaReply(error: '模型返回为空');
      return ScreenQaReply(text: cleaned);
    } on AiAnswerException catch (e) {
      return ScreenQaReply(error: e.message);
    } on Exception catch (e) {
      // 编码/解析这类非 AI 层异常同样折成一句话：悬浮球只能显示文字。
      return ScreenQaReply(error: '请求异常：$e');
    }
  }
}

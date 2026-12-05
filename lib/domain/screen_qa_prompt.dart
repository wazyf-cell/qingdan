/// 「截屏搜题」的提示词与回答整理（纯函数，无 IO，可单测）。
///
/// 与答题页那条链路的分工：那边从 WebView 的 DOM 里拿题干与选项，题目是
/// 结构化文本；这边只有一张整屏截图，谁都可能出现在画面里（聊天通知、状态栏、
/// 我们自己的悬浮球）。所以提示词的第一件事是**划清画面里什么算题目**，
/// 第二件才是给答案。
///
/// 参考来源：`相关来源或素材/屏幕答题助手_5.0.apk` 的
/// `com.qaassistant.screenqa.AiClient#buildOpenAI`（原包 5.0，反编译于
/// 2026-12-05）：它的提示词同样要求「忽略取景框、按钮、版本号等悬浮窗元素」，
/// 并约定「【题目】/【答案】」两段输出。这里保留「忽略界面元素」这一条，
/// 输出改成答题页已有的「答案：…」形状，不再引入第二套格式。
library;

/// 截屏搜题的系统提示词。
const String kScreenQaSystemPrompt = '''
你是学习答题助手。用户给的是一张手机整屏截图，画面里除了题目，还可能有
聊天通知、状态栏、导航栏、按钮和我们自己的悬浮球——这些一律忽略，
只处理屏幕上的题目本身。

输出规则：
1. 选择题：先写正确选项的字母，再写该选项的原文；多选就把字母写全。
2. 判断题：只写「对」或「错」。
3. 填空、名词解释、简答：直接给可以照着抄的答案，不写解题过程。
4. 一道题写作「答案：…」，下一行补一句理由；多道题按「1. 答案：…」逐条列出。
5. 截图里没有题目时，只输出「未识别到题目」。
6. 不要用 Markdown，不要代码块，不要解释你看到了什么界面元素。''';

/// 用户那一侧的文字。`hint` 是用户在卡片或设置里补的一句（可空）。
String screenQaUserText({String hint = ''}) {
  final String extra = hint.trim();
  return extra.isEmpty
      ? '识别截图里的题目并给出答案。'
      : '识别截图里的题目并给出答案。补充要求：$extra';
}

/// 把模型回复收拾成悬浮卡片里能直接看的样子。
///
/// 截屏搜题没有答题卡那一套解析（不需要把字母对到某个选项元素上），所以这里
/// 只做三件事：去掉 Markdown 记号、把多余空行压成一行空行、去掉首尾空白。
/// 模型偶尔会先写一句「好的，我来分析这张截图：」，一并删掉——卡片只有巴掌大，
/// 第一屏必须就是答案。
String cleanScreenAnswer(String raw) {
  String s = raw.replaceAll('\r\n', '\n').trim();
  if (s.isEmpty) return '';

  s = s
      .replaceAll('**', '')
      .replaceAll('__', '')
      .replaceAll('```', '')
      .replaceAll('`', '');
  // 行首的 # 标题、- * + 列表、1. 编号：保留内容，去掉记号。
  // 用 `[ \t]` 而不是 `\s`：`\s` 会连行尾的换行一起吃掉，把答案和列表之间的
  // 空行也吞了，两段本该分开的文字挤成一行。
  s = s.replaceAllMapped(
      RegExp(r'^[ \t]*(?:#{1,6}[ \t]+|[-*+][ \t]+)', multiLine: true),
      (_) => '');

  // 「好的/当然/以下是」这类开场白：只删第一行，不动正文。
  //
  // 删之前先看后面还剩不剩东西：模型有时整句就一行「好的，答案是 A。」，
  // 头一版按前缀一删，整张卡片变成「模型返回为空」——真机上踩到过。
  final List<String> lines = s.split('\n');
  if (lines.isNotEmpty && _isPreamble(lines.first)) {
    final bool hasMore =
        lines.skip(1).any((String l) => l.trim().isNotEmpty);
    if (hasMore) {
      lines.removeAt(0);
      while (lines.isNotEmpty && lines.first.trim().isEmpty) {
        lines.removeAt(0);
      }
    }
  }
  s = lines.join('\n');

  // 连续空行压成一个。
  s = s.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return s.trim();
}

/// 开场白判定：短、并且是「我来看/以下是/好的」这一类，而不是答案本身。
bool _isPreamble(String line) {
  final String t = line.trim();
  if (t.isEmpty || t.length > 24) return false;
  const List<String> heads = <String>[
    '好的',
    '当然',
    '以下是',
    '根据截图',
    '我来',
    '让我们',
    '这张截图',
  ];
  for (final String h in heads) {
    if (t.startsWith(h)) return true;
  }
  return false;
}

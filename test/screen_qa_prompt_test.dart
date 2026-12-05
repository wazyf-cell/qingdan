/// 截屏搜题的提示词与回答整理。
///
/// 卡片只有巴掌大，第一屏必须就是答案：模型爱写的「好的，我来分析这张截图：」、
/// Markdown 粗体、行首 `- ` 都要在显示前清掉；「未识别到题目」这种结论要原样留着。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/screen_qa_prompt.dart';

void main() {
  test('去掉 Markdown 记号与行首列表符，正文不变', () {
    const String raw = '**答案：B 光合作用**\n\n- 叶绿体是场所\n- 光反应在类囊体膜';
    expect(
      cleanScreenAnswer(raw),
      '答案：B 光合作用\n\n叶绿体是场所\n光反应在类囊体膜',
    );
  });

  test('删掉开场白，答案顶上第一行', () {
    const String raw = '好的，我来分析这张截图：\n\n答案：C 线粒体\n理由：供能。';
    expect(cleanScreenAnswer(raw), '答案：C 线粒体\n理由：供能。');
  });

  test('开场白只删第一行，答案里的「根据」不动', () {
    const String raw = '以下是识别结果：\n根据题干，答案：A\n理由：因为…';
    expect(cleanScreenAnswer(raw), '根据题干，答案：A\n理由：因为…');
  });

  test('整句就是「好的，答案是 A」时不能删空：后面没正文就留着', () {
    // 真机上踩到过：模型只回一行、而这一行恰好以「好的」开头，清理逻辑
    // 把它当开场白删掉，卡片变成「模型返回为空」。
    expect(cleanScreenAnswer('好的，答案是 A。'), '好的，答案是 A。');
    expect(cleanScreenAnswer('根据截图，答案是 A。'), '根据截图，答案是 A。');
    // 后面真有正文时才删开场白（上一条测试已经覆盖，这里确认两行形态）。
    expect(cleanScreenAnswer('好的：\n答案：A'), '答案：A');
  });

  test('没识别到题目时原样返回', () {
    expect(cleanScreenAnswer('未识别到题目'), '未识别到题目');
  });

  test('连续空行压成一个，首尾空白去掉', () {
    expect(cleanScreenAnswer('\n\n答案：A\n\n\n\n理由：x\n\n'), '答案：A\n\n理由：x');
  });

  test('补充要求拼在用户文字后面；空补充不留下尾巴', () {
    expect(screenQaUserText(), '识别截图里的题目并给出答案。');
    expect(screenQaUserText(hint: '  只给字母  '),
        '识别截图里的题目并给出答案。补充要求：只给字母');
  });

  test('系统提示词写清三件容易出错的事', () {
    // 1) 截图里有我们自己的悬浮球与通知，不能当成题目；
    // 2) 没有题目时要能明确说「未识别到题目」，而不是硬编一个答案；
    // 3) 不要 Markdown —— 悬浮卡片不渲染它。
    expect(kScreenQaSystemPrompt, contains('忽略'));
    expect(kScreenQaSystemPrompt, contains('未识别到题目'));
    expect(kScreenQaSystemPrompt, contains('不要用 Markdown'));
  });
}

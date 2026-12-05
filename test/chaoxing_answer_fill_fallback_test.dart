/// 单选题「空点」兜底（2026-12-02 HONOR 真机）：字符串级断言。
///
/// 真机那一轮：整卷 49 题只填了 11 题，第 6 题报「点击后选中「无」，目标 C，
/// 隐藏域「」」，第 11 题随后「无法前进（下一题与答题卡都没生效）」，第 12–49
/// 题整段没填。原因两条：
///  1. 换页后页面还没绑上 `$(".Answer").click(...)`，`clickIt` 是空点；
///  2. 空点后隐藏域 `#answer<qid>` 是空的，页面据此判「没作答」，卡住「下一题」。
///
/// 项目没有 JS 运行时，所以这里钉两件事：等待就绪与手动兜底**确实写在脚本里**，
/// 且兜底照抄的是页面 handler 的语义（清同组 class → 加 class → 写隐藏域 →
/// `changeAnswered()`），不是另一套猜测。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_fill_prelude.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_fill_scripts.dart';

/// 去整行 `//` 注释后的正文（说明里故意写着旧写法，不能当代码断言）。
String _codeOf(String js) => js
    .split('\n')
    .where((String line) => !line.trimLeft().startsWith('//'))
    .join('\n');

void main() {
  final String prelude = kFillPreludeJs;
  final String js = kFillSingleQuestionJs;

  group('等待页面脚本就绪', () {
    test('waitJq 轮询 window.jQuery，最多等到 1.2 秒', () {
      expect(prelude, contains('const waitJq = async function () {'));
      expect(prelude, contains("if (typeof window.jQuery === 'function') { return true; }"));
      expect(prelude, contains('for (let i = 0; i < 12; i++)'));
      expect(prelude, contains('await sleep(100);'));
    });

    test('三条选项分支都先等 jQuery 再点', () {
      // 共用选项、阅读理解、单选/多选/判断——三处点击都依赖页面自己的
      // handler，少一处就还留着一条空点路径。
      expect('await waitJq();'.allMatches(js).length, 3);
    });
  });

  group('空点兜底 hardSelect', () {
    test('先点击、后兜底：兜底排在点击循环之后', () {
      final int clickLoop = js.indexOf('if (await clickIt(sp)) { clicked++; }');
      final int fallback = js.indexOf('if (hardSelect(sp, all, multi)) { clicked++; }');
      expect(clickLoop, greaterThanOrEqualTo(0));
      expect(fallback, greaterThan(clickLoop),
          reason: '兜底必须在点击之后：点击能生效时不该再动 DOM');
    });

    test('兜底只在「点了也没选上」时动手', () {
      final int fallback = js.indexOf('if (hardSelect(sp, all, multi)) { clicked++; }');
      final String before = js.substring(fallback - 120, fallback);
      expect(before, contains('if (!sp || isSel(sp)) { continue; }'));
    });

    test('兜底照抄页面语义：清同组、加 class、写隐藏域、changeAnswered', () {
      expect(prelude, contains('const hardSelect = function (sp, group, isMulti) {'));
      // 单选清同组（多选不能清，否则每选一项都会把上一项抹掉）
      expect(prelude, contains('if (!isMulti) {'));
      expect(prelude, contains("x.classList.remove('checked');"));
      // 加 class：多选模板要加 dxchecked，单选/判断加 checked
      expect(prelude, contains("sp.classList.contains('dxcheck') ? 'dxchecked' : 'checked'"));
      // 写隐藏域：页面「下一题」就是靠它判断有没有作答
      expect(prelude, contains("const inp = document.getElementById(id) ||"));
      expect(prelude, contains('inp.value = letter;'));
      // 让页面自己重算状态
      expect(prelude, contains("if (typeof changeAnswered === 'function') { changeAnswered(); }"));
    });

    test('判定判断题不盲写隐藏域', () {
      // 判断题的 data 是 true/false，不是 answer<qid>；猜错就是错误答案。
      // 兜底只在真拿到元素时写，拿不到就只亮 class（上面两处断言已锁）。
      expect(prelude, contains('if (id) {'));
    });

    test('兜底后仍以真实选中态判成功（不看 clicked）', () {
      final int fallback = js.indexOf('if (hardSelect(sp, all, multi)) { clicked++; }');
      final int okAt = js.indexOf('const ok = multi');
      expect(okAt, greaterThan(fallback));
      expect(js.substring(fallback, okAt), isNot(contains('clicked >')));
    });
  });

  group('不碰提交', () {
    test('兜底段不含 submitForm / 交卷', () {
      final int at = prelude.indexOf('const hardSelect = function (sp, group, isMulti) {');
      final String block = prelude.substring(at);
      final String code = _codeOf(block);
      for (final String word in <String>['submitForm', '交卷', '提交作业']) {
        expect(code.contains(word), isFalse, reason: '兜底段出现了「$word」');
      }
    });
  });
}

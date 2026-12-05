/// 边界：本组测试是**字符串级断言**，只验证「判定口径确实写在
/// `kFillOneQuestionJs` 这段 JS 源码里」，不验证 JS 的运行时行为
/// （项目没有 JS 运行时，也不为此引入依赖）。
///
/// 真机行为与 2026-12-01 的回归背景（整卷页处于「未达到及格线，请重做」时，
/// 点选项只高亮、不选中，隐藏域 `answer{qid}` 也不写值；旧口径
/// `ok = clicked > 0 || satisfied` 把空点报成成功）见
/// `开发文档/01-变更日志/变更日志-2026-12-01.md`。
///
/// 这组断言的价值：新口径一旦被改回 `clicked > 0`，或 `curOk` 不再读隐藏域、
/// 失败文案丢失「重做」提示，都会在这里立刻红，而不必等到真机跑一轮整卷。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:qingdan/features/chaoxing/chaoxing_answer_scripts.dart';

/// 去掉整行 `//` 注释后的脚本正文。
///
/// 为什么需要：修复说明里**故意**保留了旧表达式 `ok = clicked > 0 || satisfied`
/// 作对照。直接扫全文会把这行注释误判成「旧口径还在」，所以「旧口径已删除」
/// 这类否定断言只针对去注释后的代码正文；肯定断言（新口径存在）仍扫全文，
/// 因为它本就该出现在代码里。
String _codeOf(String js) => js
    .split('\n')
    .where((String line) => !line.trimLeft().startsWith('//'))
    .join('\n');

void main() {
  final String js = kFillOneQuestionJs;

  group('ok 判定口径', () {
    test('成功判定只认 satisfied || curOk，旧口径已删除', () {
      // 去注释后的代码正文：否定断言只看它，避免把修复说明里的旧表达式
      // 当作「口径回退」误报（见文件顶部 _codeOf 的说明）。
      final String code = _codeOf(js);

      // 核心口径：这是 2026-12-01 修复的全部意义——成功必须绑定「页面确实
      // 处于目标状态」，而不是「我们点过东西」。断言出现即锁定判定表达式。
      expect(js, contains('ok: satisfied || curOk'));

      // 回归护栏：旧表达式 `clicked > 0 || satisfied` 只要重新出现在代码里，
      // 就说明「点过 = 成功」的空点误报被改回来了（真机 41 成功、页面零变化）。
      expect(code.contains('clicked > 0 || satisfied'), isFalse);

      // 更宽的护栏：任何以 `ok: clicked` 开头的写法都意味着点击次数直接
      // 决定成功与否，即口径被回退，同样一律不允许。
      expect(code.contains('ok: clicked'), isFalse);
    });

    test('curOk 从隐藏域 answer{qid} 的当前值推导', () {
      // curOk 的输入必须是页面隐藏域 `answer{qid}`：这个域是超星页面自己
      // 记录「该题当前答案」的地方，页面自绘选中态时只有它能证明已作答。
      // 选择器里必须拼的是 'answer' + qid，换成别的字段 curOk 就失去意义。
      expect(js, contains("document.getElementById('answer' + qid)"));

      // 隐藏域被取出后必须落到 cur 上，且空值安全（hid 不存在时取空串），
      // 否则 curOk 会在无隐藏域的题型上抛异常。
      expect(js, contains("const cur = hid ? String(hid.value || '') : '';"));

      // curOk 的完整表达式：有目标字母 + 隐藏域值归一化后包含目标字母串。
      // 归一化保证大小写/分隔符差异（如页面写 "A,B"、答案是 "AB"）不算失败。
      // 用双引号包字符串：JS 里的 join('') 含单引号，单引号 Dart 字面量会
      // 在 join( 处截断、被相邻字面量悄悄拼成 join()（实测踩过）。
      expect(
          js,
          contains(
              "const curOk = letters.length > 0 && norm(cur).indexOf(norm(letters.join(''))) >= 0;"));

      // 顺序也重要：先读隐藏域得到 cur，再算 curOk。若顺序反了，cur 尚未
      // 赋值，curOk 恒为 false（或依赖陈旧值），口径形同虚设。
      expect(js.indexOf('const cur = hid ?'), lessThan(js.indexOf('const curOk =')));
    });

    test('detail 分支同样以 satisfied || curOk 为准', () {
      // 汇总文案的成败判断必须与 ok 同源；只改 ok 不改 detail 的话，红队
      // 层面会出现「ok=false 但 detail 说成功」的自相矛盾，排查更难。
      expect(js, contains('detail: (satisfied || curOk)'));
    });

    test('失败文案包含「页面没选中」与「重做」提示', () {
      // 真机上「点了没选中」是整卷重做状态的典型表现，文案必须点名这一
      // 现象，而不是笼统报错，否则用户无法判断是脚本问题还是页面状态问题。
      expect(js, contains('页面没选中'));

      // 「重做」是可执行的出口：用户看到提示能直接在页面点「重做」恢复
      // 作答。文案丢了这个词，等于告诉用户失败了却不给出路。
      expect(js, contains('重做'));

      // 两者必须在同一句失败文案里（而不是散落两处），这样点击过但未选中
      // 的分支才同时具备「现象 + 出口」，也防止有人只删掉其一。
      expect(js,
          contains('次但页面没选中：这道题现在不能作答（试试点页面里的「重做」）'));
    });

    test('clicked 仍作为诊断字段返回，但不再参与成功判定', () {
      // clicked 不是成功依据，但必须保留：真机排查时靠它区分「零点击」
      // （没找到选项/已选中）与「点击了但页面没反应」（重做状态）。
      // 断言字段存在，防止修复时把诊断信息一并删除。
      expect(js, contains('clicked: clicked,'));

      // 与之对照：clicked 只出现在返回体里，不出现在 ok 判定表达式中。
      // 两条合起来才是完整口径——诊断可留，判定不可用。
      expect(_codeOf(js).contains('ok: clicked'), isFalse);
    });
  });

  group('单选/多选两条路径的 satisfied 校验', () {
    test('多选路径按目标集合逐项点选/取消', () {
      // 多选分支的存在本身要先锁定，否则下面的 satisfied 顺序断言无从谈起。
      expect(js, contains("if (p.type === 'multiple')"));

      // 多选的目标集合由 want 表推导（字母小写归一），这是「该点哪些」的
      // 唯一依据；改为其它来源（如直接比对字符串）会引入大小写/乱序错误。
      expect(js, contains('const should = !!want[letterOf(o).toLowerCase()];'));

      // 目标未选则点；非目标已选则取消。两条动作都计数并等待页面保存，
      // 缺任一分支都会留下错误选中态，后续 satisfied 校验必然失败。
      expect(js, contains('if (should && !on) { o.click(); clicked++; await waitSave(); }'));
      expect(js, contains('if (!should && on) { o.click(); clicked++; await waitSave(); }'));
    });

    test('单选/判断路径先定位选项、确认未选才点击', () {
      // 单选/判断走 else 分支，按字母找选项（findOpt 兼有文本兜底）。
      // 这条断言确保该路径仍存在，没有被多选逻辑吞并。
      expect(js, contains('const o = findOpt(letters[i]);'));

      // 点击前必须检查 isSelected：addChoice 是 toggle 语义，不加判断就会
      // 把已选中的目标再点一次变成取消，这是幂等性的关键。
      expect(js, contains('if (o && !isSelected(o)) { o.click(); clicked++; await waitSave(); }'));
    });

    test('satisfied 校验位于两条路径之后，两者共用同一口径', () {
      // 位置关系证明 satisfied 是「点完之后」的复核，而不是点击前的预判。
      // 若有人把它挪进某条分支内部，多选/单选就会有一条失去校验。
      final int multipleAt = js.indexOf("if (p.type === 'multiple')");
      final int singleClickAt =
          js.indexOf('if (o && !isSelected(o)) { o.click(); clicked++; await waitSave(); }');
      final int satisfiedAt = js.indexOf('let satisfied = letters.length === 0;');

      expect(multipleAt, greaterThanOrEqualTo(0));
      expect(singleClickAt, greaterThan(multipleAt));
      expect(satisfiedAt, greaterThan(singleClickAt));
      expect(js.indexOf('ok: satisfied || curOk'), greaterThan(satisfiedAt));
    });

    test('satisfied 逐字母复核「选项存在且处于选中态」', () {
      // 无目标字母时视为已满足（无需点击）——重跑路径依赖它，避免把
      // 「本来就没什么可点」误判为失败。
      expect(js, contains('let satisfied = letters.length === 0;'));

      // 逐字母复核：任一目标选项找不到或未选中，即判 satisfied=false 并
      // 立即跳出。这条是「页面真的变了吗」的唯一硬校验，也是 2026-12-01
      // 修复后与旧口径的分界线，必须逐字符存在。
      expect(js, contains('if (!o || !isSelected(o)) { satisfied = false; break; }'));
    });
  });

  group('偶发未选中补偿', () {
    test('判定前补一轮幂等重击，且只补一轮', () {
      // 2026-12-02 HONOR 真机：第 2 题（多选 AC）点了 2 次页面全空，
      // 重跑同题即成功——页面保存握手偶发滞后。补偿必须满足三点：
      // 1) 只在「有目标字母但还没全选中」时触发；
      // 2) 只点未选中的目标（幂等，不会把已选中的点掉）；
      // 3) 只补一轮，避免「待重做」页（点击只闪、永不选中）把耗时翻倍。
      expect(js, contains('const missingLetters = function () {'));
      expect(js, contains('if (letters.length > 0 && missingLetters().length > 0) {'));

      // 补偿块必须在 satisfied 复核之前：补完之后再判，才算真的复核过。
      final int retryAt = js.indexOf('const missingLetters = function () {');
      final int satisfiedAt = js.indexOf('let satisfied = letters.length === 0;');
      expect(retryAt, greaterThanOrEqualTo(0));
      expect(satisfiedAt, greaterThan(retryAt));

      // 补偿里也只点未选中的目标，保证重跑不会取消已选项。
      final String retryBlock = js.substring(retryAt, satisfiedAt);
      expect(retryBlock, contains('if (o && !isSelected(o)) { o.click(); clicked++; await waitSave(); }'));
      // 且只允许这一处点击：多出来的裸 click 会把已选中的选项点掉。
      expect('o.click()'.allMatches(retryBlock).length, 1);
    });

    test('缺失判定按 findOpt + isSelected 复核，不依赖 clicked 计数', () {
      // 「点了多少次」不能当成功依据（2026-12-01 的教训）；补偿同样只认
      // 目标选项的真实选中态。
      final int retryAt = js.indexOf('const missingLetters = function () {');
      final String retryBlock = js.substring(retryAt, retryAt + 400);
      expect(retryBlock, contains('findOpt(l)'));
      expect(retryBlock, contains('isSelected(o)'));
      expect(retryBlock.contains('clicked > 0'), isFalse);
    });
  });
}

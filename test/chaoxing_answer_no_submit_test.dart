/// 源码级护栏：答题脚本**永不提交**（M7.5 §3.8）。
///
/// 为什么是源码级：项目没有 JS 运行时，填充脚本的行为没法在单测里跑。但「提交」
/// 这件事只有一种可能——脚本里出现一次交卷调用。所以直接扫脚本源码：只要四个
/// 脚本文件里没有 `submitForm(` / `交卷` / `提交作业` / `提交试卷` 的**代码**
/// 出现，就证明这条链路不可能替用户交卷。
///
/// 为什么必须剥注释：这些文件的文件头**故意**写着「绝不点交卷」，注释里也解释
/// 「落库发生在页面自己的 submitForm(true, cb)」。直接扫全文会把说明文字当成
/// 违规调用，所以先剥掉整行注释与块注释，只对代码正文断言。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 参与断言的脚本源码（相对包根，测试 cwd 即包根）。
///
/// 清单口径不是「题里点名的两个填充脚本」，而是**所有装着注入 JS 常量的文件**
/// （`grep "const String k.*Js"` 的结果）：注入点每多一个，交卷就多一条可能的
/// 路径，漏一个等于这条护栏有洞。
const List<String> _scriptFiles = <String>[
  'lib/features/chaoxing/chaoxing_answer_scripts.dart',
  'lib/features/chaoxing/chaoxing_answer_fill_scripts.dart',
  'lib/features/chaoxing/chaoxing_answer_fill_prelude.dart',
  'lib/features/chaoxing/chaoxing_answer_page_scripts.dart',
  'lib/features/chaoxing/chaoxing_answer_single_scripts.dart',
  'lib/features/chaoxing/chaoxing_answer_prefetch.dart',
  'lib/features/chaoxing/chaoxing_answer_probe.dart',
  'lib/features/chaoxing/chaoxing_answer_restart.dart',
  'lib/features/chaoxing/chaoxing_answer_webview.dart',
];

/// 剥掉整行注释（`//`、`///`）、块注释行（`/*`、`*`、`*/`）后的代码正文。
///
/// 只按**整行**判断，不做行内截断：脚本里有 `http://` 这类字面量，按行内
/// `//` 切会把 URL 拦腰砍断，反而制造假阳性/假阴性。
String _codeOf(String source) => source
    .split('\n')
    .where((String line) {
      final String t = line.trimLeft();
      return !(t.startsWith('//') ||
          t.startsWith('/*') ||
          t.startsWith('*/') ||
          t.startsWith('*'));
    })
    .join('\n');

void main() {
  group('答题脚本不提交', () {
    for (final String path in _scriptFiles) {
      group(path.split('/').last, () {
        late final String code;

        setUpAll(() {
          final File f = File(path);
          expect(f.existsSync(), isTrue, reason: '$path 不存在，路径变了要同步改断言');
          code = _codeOf(f.readAsStringSync());
        });

        test('不调用 submitForm（页面自己的保存流程除外）', () {
          // 页面在「下一题」里自己调 `submitForm(true, cb)` 保存本题，那是页面
          // 行为，不是我们注入的。我们的脚本一次都不该调它——调了就可能是交卷。
          expect(code.contains('submitForm('), isFalse,
              reason: '$path 的代码里出现了 submitForm(，可能是交卷调用');
        });

        test('不出现交卷字样', () {
          for (final String word in <String>['交卷', '提交作业', '提交试卷', '交作业']) {
            expect(code.contains(word), isFalse,
                reason: '$path 的代码里出现了「$word」');
          }
        });
      });
    }

    test('注释里仍然写着「不提交」的口径（防止说明被一并删掉）', () {
      // 断言的目标不是注释本身，而是「这条约束有人记得」。真有人删掉脚本里的
      // 交卷调用却顺手删了说明，至少这里还能提醒下一轮改代码的人。
      final String fill =
          File('lib/features/chaoxing/chaoxing_answer_fill_scripts.dart')
              .readAsStringSync();
      expect(fill.contains('绝不点'), isTrue);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/chaoxing/chaoxing_answer_restart.dart';

/// 「这卷还没重做」这道闸门：对话框三个出口、点按结果解析、JS 的守卫条件。
void main() {
  Future<RedoChoice?> pick(WidgetTester tester, String label) async {
    RedoChoice? got;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext ctx) => TextButton(
          onPressed: () async => got = await askRedoPaper(ctx),
          child: const Text('开跑'),
        ),
      ),
    ));
    await tester.tap(find.text('开跑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    return got;
  }

  testWidgets('选「我自己去点」→ 中止（cancel）', (WidgetTester tester) async {
    expect(await pick(tester, '我自己去点'), RedoChoice.cancel);
  });

  testWidgets('选「帮我点重做」→ 代点（auto）', (WidgetTester tester) async {
    expect(await pick(tester, '帮我点重做'), RedoChoice.auto);
  });

  testWidgets('选「仍然作答」→ 照跑（force）', (WidgetTester tester) async {
    expect(await pick(tester, '仍然作答'), RedoChoice.force);
  });

  test('点按结果只认 ok:true，别的都当没点成', () {
    expect(redoClicked('{"ok":true}'), isTrue);
    expect(redoClicked('{"ok":false,"why":"no-button"}'), isFalse);
    expect(redoClicked('{"ok":false,"why":"no-redo"}'), isFalse);
    expect(redoClicked('不是 JSON'), isFalse);
    expect(redoClicked('[1]'), isFalse);
    expect(redoClicked(null), isFalse);
  });

  test('JS 先在页头确认是待重做卷，再去找「重做」按钮', () {
    expect(kClickRedoButtonJs, contains('未达到及格线'));
    expect(kClickRedoButtonJs, contains('请重做'));
    expect(kClickRedoButtonJs, contains('重做'));
    expect(kClickRedoButtonJs, contains('no-button'));
  });
}

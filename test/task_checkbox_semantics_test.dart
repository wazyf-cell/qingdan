// 批 3③：勾选框的读屏语义（可勾选状态 + 动作名）。
//
// 18dp / 16dp 的纯色方块对 TalkBack 是空的：只念得出旁边那行标题，
// 勾没勾、点一下会怎样全靠猜。这里钉住 checked 状态、标签与 tap 动作。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/features/tasks/task_checkbox.dart';
import 'package:qingdan/theme/app_theme.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: Center(child: child)),
        ),
      );

  testWidgets('TaskCheckbox 未完成：hasCheckedState + 未勾 + 可点击', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    bool tapped = false;
    await pump(tester,
        TaskCheckbox(completed: false, onToggle: () => tapped = true));

    expect(
      tester.getSemantics(find.byType(TaskCheckbox)),
      matchesSemantics(
        label: '未完成',
        hint: '双击标记完成',
        hasCheckedState: true,
        isChecked: false,
        hasTapAction: true,
      ),
    );

    // 手势本身照旧可用（语义只是补一层，不改交互）。
    await tester.tap(find.byType(TaskCheckbox));
    await tester.pump();
    expect(tapped, isTrue);
    handle.dispose();
  });

  testWidgets('TaskCheckbox 已完成：isChecked 为真，提示改成取消', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pump(tester, TaskCheckbox(completed: true, onToggle: () {}));

    expect(
      tester.getSemantics(find.byType(TaskCheckbox)),
      matchesSemantics(
        label: '已完成',
        hint: '双击取消完成',
        hasCheckedState: true,
        isChecked: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('SubtaskCheckbox 同样带可勾选状态与动作', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    bool tapped = false;
    await pump(tester,
        SubtaskCheckbox(completed: false, onToggle: () => tapped = true));

    expect(
      tester.getSemantics(find.byType(SubtaskCheckbox)),
      matchesSemantics(
        label: '子任务未完成',
        hint: '双击标记完成',
        hasCheckedState: true,
        isChecked: false,
        hasTapAction: true,
      ),
    );

    await tester.tap(find.byType(SubtaskCheckbox));
    await tester.pump();
    expect(tapped, isTrue);
    handle.dispose();
  });
}

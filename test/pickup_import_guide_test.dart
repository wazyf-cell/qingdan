/// 设置 · 取件码 → 「导入什么 / 怎么导入」三行说明 + 可折叠的格式示例。
///
/// 用户的原话是「导入什么怎么导入也要给出提示在这个取件码页面」，所以三行都得
/// 在页面上直接看得见，示例则折叠起来（不占版面，但能一键复制）。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:qingdan/domain/pickup_import.dart';
import 'package:qingdan/domain/pickup_sites.dart';
import 'package:qingdan/features/settings/pickup_import_guide.dart';
import 'package:qingdan/theme/app_theme.dart';

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: const Scaffold(
      body: SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: PickupImportGuide(),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('三行说明都在页面上，不用展开就能看到', (WidgetTester tester) async {
    await _pump(tester);

    expect(find.byKey(const ValueKey<String>('pickup-guide-format')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pickup-guide-group')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('pickup-guide-merge')),
        findsOneWidget);
    expect(find.textContaining('sites.json'), findsOneWidget);
    expect(find.textContaining('pickup（取件码）'), findsOneWidget);
    expect(find.textContaining('按 id 合并'), findsOneWidget);
  });

  testWidgets('示例默认折叠，展开后两组各一份可复制的骨架',
      (WidgetTester tester) async {
    await _pump(tester);

    expect(find.byKey(const ValueKey<String>('pickup-example-pickup')),
        findsNothing);

    await tester.tap(find.text('格式示例'));
    await tester.pumpAndSettle();

    for (final PickupGroup group in PickupGroup.values) {
      expect(find.byKey(ValueKey<String>('pickup-example-${group.name}')),
          findsOneWidget,
          reason: '${group.name} 的示例没出来');
      expect(find.byKey(ValueKey<String>('pickup-copy-${group.name}')),
          findsOneWidget);
    }
    // 示例内容与弹窗「插入模板」给的是同一份字符串。
    final SelectableText example = tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('pickup-example-pending')));
    expect(example.data, pickupSiteTemplateJson(PickupGroup.pending));
    expect(parsePickupSitesJson(example.data!).errors, isEmpty);
  });

  testWidgets('点「复制」把这段 JSON 放进剪贴板并回执',
      (WidgetTester tester) async {
    // 测试环境没有真剪贴板：截住平台通道，同时把写进去的内容收下来。
    final List<Object?> clipboard = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map<Object?, Object?>)['text']);
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    await _pump(tester);
    await tester.tap(find.text('格式示例'));
    await tester.pumpAndSettle();

    await tester.tap(
        find.byKey(const ValueKey<String>('pickup-copy-pickup')));
    await tester.pumpAndSettle();

    expect(find.text('已复制这段 JSON'), findsOneWidget);
    expect(clipboard.single, pickupSiteTemplateJson(PickupGroup.pickup));
  });
}

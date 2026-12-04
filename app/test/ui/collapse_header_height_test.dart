import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/section_header.dart';

/// 「高级」那条折叠带子的高度（用户 2026-10-14：「高级所在的条太高了，需要缩小
/// 一些高度，否则会显得突兀」）。
///
/// 36 → 28：刷图编辑器、设置页、背包共用同一个 `CollapsibleHeader`，改一处全变小。
/// 钉死的三件事：**值是 28**、**实际渲染就是 28**、**矮下去之后文字仍居中不截断**。
void main() {
  const key = ValueKey<String>('advanced-toggle');

  Future<void> pumpHeader(WidgetTester tester, {required bool expanded}) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildLightTheme(),
      home: Scaffold(
        body: Column(
          children: <Widget>[
            CollapsibleHeader(
              key: key,
              title: '高级',
              expanded: expanded,
              onToggle: () {},
            ),
          ],
        ),
      ),
    ));
  }

  test('Rows.collapseHeader = 28', () {
    expect(Rows.collapseHeader, 28,
        reason: '「高级」那条带子从 36 收到 28（用户要求：太高、显得突兀）');
    expect(Rows.collapseHeader, lessThan(Rows.tabRow),
        reason: '折叠带子不该比普通行（标签行 30）还高');
  });

  testWidgets('CollapsibleHeader 收起态：实际高度 = 28，标题竖直居中、不截断',
      (tester) async {
    await pumpHeader(tester, expanded: false);
    expect(tester.getSize(find.byKey(key)).height, Rows.collapseHeader);
    expect(tester.takeException(), isNull);

    final head = tester.getRect(find.byKey(key));
    final title = tester.getRect(find.text('高级'));
    expect((title.center.dy - head.center.dy).abs(), lessThanOrEqualTo(1.0),
        reason: '标题要竖直居中，不能偏上或偏下');
    expect(title.height, lessThanOrEqualTo(head.height));
    expect(title.width, lessThan(head.width),
        reason: '文字没被裁掉（截断会变成 ellipsis 或直接溢出）');
    // 右侧的「展开 / 收起」提示还在，标题也没把它挤掉。
    expect(find.text('展开'), findsOneWidget);
  });

  testWidgets('CollapsibleHeader 展开态：高度同样是 28（只有内容变高，带子不变）',
      (tester) async {
    await pumpHeader(tester, expanded: false);
    final collapsed = tester.getSize(find.byKey(key)).height;
    await pumpHeader(tester, expanded: true);
    expect(find.text('收起'), findsOneWidget);
    expect(tester.getSize(find.byKey(key)).height, collapsed);
    expect(collapsed, 28);
    expect(tester.takeException(), isNull);
  });
}
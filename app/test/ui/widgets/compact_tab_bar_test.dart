import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/tokens.dart';
import 'package:zm5/ui/widgets/compact_tab_bar.dart';

/// 洗练配置里的标签条（阵盘 / 法宝 / 翅膀）：**紧凑单行**，不做成全部展开。
///
/// 用户 2026-10-22：要日常页「二级 tab」那种细条 —— 一行放不下就靠两边箭头翻页，
/// 不换行、不把列表挤走。
void main() {
  final items = <CompactTabItem>[
    for (var i = 1; i <= 12; i++) CompactTabItem(key: 'g$i', label: '阵盘$i · 5'),
  ];

  Widget host({
    required String selected,
    required ValueChanged<String> onSelected,
    double width = 380,
  }) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        // 高度不写死：tab 条自己只有一行高，写死会被父约束拉满（SizedBox 不反向撑）。
        child: SizedBox(
          width: width,
          child: CompactTabBar(
            keyPrefix: 'test-tab',
            items: items,
            selectedKey: selected,
            onSelected: onSelected,
          ),
        ),
      ),
    ),
  );

  Rect tabRect(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey<String>('test-tab-$key')));

  IconButton arrow(WidgetTester tester, String dir) => tester.widget<IconButton>(
    find.byKey(ValueKey<String>('test-tab-arrow-$dir')),
  );

  testWidgets('12 个标签只占一行，高度就是一行（不展开）', (tester) async {
    await tester.pumpWidget(host(selected: 'g1', onSelected: (_) {}));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(CompactTabBar)).height,
      Rows.tabRow,
      reason: '整条 tab 只占一行（同日常页二级 tab）',
    );
    expect(tabRect(tester, 'g12').top, tabRect(tester, 'g1').top);
    expect(tester.takeException(), isNull);
  });

  testWidgets('左侧箭头一开始置灰；右侧箭头能一路翻到最后一个标签并选中', (tester) async {
    String selected = 'g1';
    await tester.pumpWidget(
      host(selected: selected, onSelected: (k) => selected = k),
    );
    await tester.pumpAndSettle();

    expect(arrow(tester, 'left').onPressed, isNull, reason: '一开始在最左端');

    final right = find.byKey(const ValueKey<String>('test-tab-arrow-right'));
    expect(arrow(tester, 'right').onPressed, isNotNull);

    // 点箭头翻页（桌面横向滚轮不好用，箭头才是正路），直到最后一个露出来。
    for (var i = 0; i < 10; i++) {
      if (arrow(tester, 'right').onPressed == null) break;
      await tester.tap(right);
      await tester.pumpAndSettle();
    }
    expect(arrow(tester, 'right').onPressed, isNull, reason: '翻到底该置灰');

    final last = tabRect(tester, 'g12');
    expect(last.left, greaterThanOrEqualTo(0));
    expect(last.right, lessThanOrEqualTo(380));

    await tester.tap(find.byKey(const ValueKey<String>('test-tab-g12')));
    await tester.pumpAndSettle();
    expect(selected, 'g12');
    expect(tester.takeException(), isNull);
  });

  testWidgets('标签少时不出箭头（不占位，宽度全给标签）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 380,
            child: CompactTabBar(
              keyPrefix: 'test-tab',
              items: items.take(2).toList(),
              selectedKey: 'g1',
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('test-tab-arrow-left')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('test-tab-arrow-right')),
      findsNothing,
    );
    expect(
      tester.getSize(find.byType(CompactTabBar)).height,
      Rows.tabRow,
    );
  });
}

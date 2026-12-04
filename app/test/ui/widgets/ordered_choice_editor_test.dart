import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/widgets/ordered_choice_editor.dart';

/// `TaskParamKind.order` 的两栏编辑器：左侧全部候选、右侧有序选中。
///
/// 项数文案已去掉；搜索默认收起成小按钮，点开才展开；清空按钮在右栏。
void main() {
  const param = TaskParam(
    key: 'priority',
    label: '优先级',
    kind: TaskParamKind.order,
    options: <String>['1级宝石盒', '万能强化石', '2级宝石盒'],
    optionValues: <Object?>['1级宝石盒', '万能强化石', '2级宝石盒'],
    optionGroups: <String>['彻悟 · 轮回', '彻悟 · 轮回', '无量 · 圆满'],
  );

  testWidgets('两栏直接可见：加入两个 → 拖拽排序 → 清空', (tester) async {
    List<Object?> value = <Object?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => OrderChoiceEditor(
              param: param,
              value: value,
              onChanged: (v) => setState(() => value = v),
            ),
          ),
        ),
      ),
    );

    // 项数文案已全部去掉；默认搜索框收起，只有一个搜索小按钮。
    expect(find.byKey(const ValueKey<String>('order-search-toggle')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('order-search')), findsNothing);

    // 点搜索按钮 → 输入框就地展开；点输入框里的叉号 → 清空并收起。
    await tester.tap(find.byKey(const ValueKey<String>('order-search-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('order-search')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('order-search-clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('order-search')), findsNothing);
    expect(find.byKey(const ValueKey<String>('order-search-toggle')),
        findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('order-candidate-1级宝石盒')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('order-candidate-2级宝石盒')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('order-priority-1级宝石盒')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('order-priority-2级宝石盒')),
      findsOneWidget,
    );

    // 优先级行自带拖拽手柄；这里直接触发 ReorderableListView 的排序回调，
    // 避免 widget 测试里模拟拖拽手势的抖动。
    expect(
      find.byKey(const ValueKey<String>('order-drag-2级宝石盒')),
      findsOneWidget,
    );
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderItem!(1, 0);
    await tester.pumpAndSettle();
    expect(value, <Object?>['2级宝石盒', '1级宝石盒']);

    // 清空在右栏标题右侧。
    final clear = find.byKey(const ValueKey<String>('order-clear'));
    expect(clear, findsOneWidget);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(value, isEmpty);
  });
}

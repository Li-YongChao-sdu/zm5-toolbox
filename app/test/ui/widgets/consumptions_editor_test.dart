import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/consumptions_editor.dart';

void main() {
  testWidgets('道具/关卡/数字同一行；点关卡弹出完整选择器', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildLightTheme(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 520,
            child: ConsumptionsEditor(
              param: const TaskParam(
                key: 'consumptions',
                label: '道具消耗',
                kind: TaskParamKind.consumptions,
              ),
              options: const <String>['101001001'],
              targets: const <ConsumptionTarget>[
                ConsumptionTarget('1', '第 1 关 · 入口'),
                ConsumptionTarget('2', '第 2 关 · 随机房间 1'),
                ConsumptionTarget('3', '第 3 关 · BOSS（结算）'),
              ],
              value: const <Object?>[
                <String, Object?>{
                  'itemId': '101001001',
                  'target': '2',
                  'count': 1,
                  'atPct': 80,
                  'atJitterPct': 10,
                  'countJitterPct': 0,
                },
              ],
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('consumption-target-0')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('consumption-item-0')),
        findsOneWidget);
    // 标签在统一表头里，完整显示一次。
    expect(find.text('道具'), findsOneWidget);
    expect(find.text('使用关卡'), findsOneWidget);
    expect(find.text('数量'), findsOneWidget);
    expect(find.text('时间%'), findsOneWidget);
    expect(find.text('时间抖动'), findsOneWidget);
    // 数量抖动已删（2026-10-25）：道具用完就进 CD，抖数量没意义。
    expect(find.text('数量抖动'), findsNothing);
    final itemH = tester
        .getSize(find.byKey(const ValueKey<String>('consumption-item-0')))
        .height;
    final targetH = tester
        .getSize(find.byKey(const ValueKey<String>('consumption-target-0')))
        .height;
    final fieldH = tester
        .getSize(find.byKey(const ValueKey<String>('consumption-count-0')))
        .height;
    expect(itemH, closeTo(fieldH, 0.1), reason: '道具框和数字框要同高');
    expect(targetH, closeTo(fieldH, 0.1), reason: '关卡框和数字框要同高');
    expect(tester.takeException(), isNull);

    // 点短标签才打开完整关卡选择器；长名称在弹窗里完整显示。
    await tester.tap(find.byKey(const ValueKey<String>('consumption-target-0')));
    await tester.pumpAndSettle();
    expect(find.text('选择使用关卡'), findsOneWidget);
    expect(find.text('第 2 关 · 随机房间 1'), findsOneWidget);
    expect(find.text('第 3 关 · BOSS（结算）'), findsOneWidget);
    await tester.tap(find.text('第 3 关 · BOSS（结算）'));
    await tester.pumpAndSettle();
    expect(find.text('选择使用关卡'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

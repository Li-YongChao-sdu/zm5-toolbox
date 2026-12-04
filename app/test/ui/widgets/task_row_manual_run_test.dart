import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/widgets/daily/task_row.dart';

/// 右侧任务行：**已完成时是否还允许点 ▶**（用户 2026-11-11）。
///
/// 四态与芯片不变，只放开按钮：允许 → 可点；不允许 → 照旧置灰。
void main() {
  DailyTaskInfo task() => const DailyTaskInfo(
    type: 'bag_sell_items',
    title: '道具出售',
    description: '',
    group: '日常',
    routes: <String>[],
    params: <TaskParam>[],
    executabilityRules: <String>[],
  );

  Widget host(ExecutabilityResult eval) => MaterialApp(
    home: Scaffold(
      body: DailyTaskRow(
        info: task(),
        eval: eval,
        canRun: true,
        onAdd: () {},
        onRun: () {},
        onDetail: (_, _) {},
      ),
    ),
  );

  IconButton runBtn(WidgetTester tester) => tester.widget<IconButton>(
    find.byKey(const ValueKey<String>('daily-task-run-bag_sell_items')),
  );

  testWidgets('已完成 + 允许手动再跑 → ▶ 可点，芯片仍是「已完成」', (tester) async {
    const eval = ExecutabilityResult(
      executable: true,
      reasons: <String>[],
      completed: true,
      stateWord: '已完成',
      manualRunOnCompleted: true,
    );
    await tester.pumpWidget(host(eval));

    expect(runBtn(tester).onPressed, isNotNull);
    expect(find.text('已完成'), findsOneWidget);
    expect(find.byTooltip('今天已经做过了，仍可手动再跑一次'), findsOneWidget);
  });

  testWidgets('已完成 + 不允许 → ▶ 仍然置灰', (tester) async {
    const eval = ExecutabilityResult(
      executable: true,
      reasons: <String>[],
      completed: true,
      stateWord: '已完成',
    );
    await tester.pumpWidget(host(eval));

    expect(runBtn(tester).onPressed, isNull);
    expect(find.text('已完成'), findsOneWidget);
  });
}

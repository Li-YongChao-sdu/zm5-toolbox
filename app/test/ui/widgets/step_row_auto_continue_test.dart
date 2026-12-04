import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/services/run_trace.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/daily/step_row.dart';

void main() {
  testWidgets('无参数但可候领的任务仍显示配置按钮', (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: DailyStepRow(
            index: 0,
            step: PlanStep(taskType: 'weekend_online'),
            title: '周末在线',
            danger: false,
            status: StepStatus.pending,
            completed: false,
            info: const TaskInfo(
              type: 'weekend_online',
              title: '周末在线',
              description: '',
              background: TaskBackgroundMode.waitClaim,
            ),
            onParams: () => opened = true,
            onRemove: () {},
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('plan-step-params-0')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('plan-step-params-0')));
    expect(opened, isTrue);
  });

  testWidgets('星斗幻境有参数也不显示设置按钮与可点摘要', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: DailyStepRow(
            index: 0,
            step: PlanStep(taskType: 'star_maze'),
            title: '星斗幻境',
            danger: false,
            status: StepStatus.pending,
            completed: false,
            info: const TaskInfo(
              type: 'star_maze',
              title: '星斗幻境',
              description: '',
              params: <TaskParam>[
                TaskParam(key: 'battleSec', label: '单场时长', def: 20),
              ],
            ),
            onParams: () {},
            onRemove: () {},
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey<String>('plan-step-params-0')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('plan-step-summary-0')),
      findsNothing,
    );
  });
}

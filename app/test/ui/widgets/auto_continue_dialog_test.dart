import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/widgets/dialogs/param_dialog.dart';

void main() {
  testWidgets('无参数候领任务只显示一行「后台」开关', (tester) async {
    final auto = ValueNotifier<bool>(true);
    Map<String, Object?>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showParamDialog(
                  context,
                  info: const TaskInfo(
                    type: 'weekend_online',
                    title: '周末在线',
                    description: '',
                    background: TaskBackgroundMode.waitClaim,
                  ),
                  autoContinue: auto,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('auto-continue')), findsOneWidget);
    expect(find.text('后台'), findsOneWidget);
    expect(find.text('没跑完时自动继续'), findsNothing);
    expect(find.textContaining('候领：'), findsNothing);
    expect(find.textContaining('没有要填的参数'), findsNothing);
    expect(auto.value, isTrue);

    await tester.tap(find.byKey(const ValueKey<String>('auto-continue')));
    await tester.pump();
    expect(auto.value, isFalse);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result, isEmpty);
    expect(auto.value, isFalse);
  });

  testWidgets('无参数候领任务走统一入口也会弹配置框，并返回开关值', (tester) async {
    TaskConfigResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showTaskConfigDialog(
                  context,
                  info: const TaskInfo(
                    type: 'weekend_online',
                    title: '周末在线',
                    description: '',
                    background: TaskBackgroundMode.waitClaim,
                  ),
                  mode: ParamDialogMode.add,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('auto-continue')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('auto-continue')));
    await tester.pump();
    await tester.tap(find.text('加入'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.params, isEmpty);
    expect(result!.autoContinue, isFalse);
  });

  testWidgets('后台开关缩在按钮栏左侧：和「取消」同一行，尺寸紧凑', (tester) async {
    final auto = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showParamDialog(
                context,
                info: const TaskInfo(
                  type: 'weekend_online',
                  title: '周末在线',
                  description: '',
                  background: TaskBackgroundMode.cycle,
                ),
                autoContinue: auto,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final sw = tester.getRect(
      find.byKey(const ValueKey<String>('auto-continue')),
    );
    final cancel = tester.getRect(find.text('取消'));
    // 同一行（垂直居中对齐），且在「取消」左边。
    expect((sw.center.dy - cancel.center.dy).abs(), lessThan(8));
    expect(sw.right, lessThan(cancel.left));
    // 窄：开关本体不超过 32 高（原来 SwitchListTile 是 48+）。
    expect(sw.height, lessThanOrEqualTo(32));
    // 简洁开关：文案就在开关里，同一行、水平居中。
    final label = tester.getRect(find.text('后台'));
    expect(label.left, greaterThanOrEqualTo(sw.left));
    expect(label.right, lessThanOrEqualTo(sw.right));
    expect((label.center.dy - sw.center.dy).abs(), lessThan(8));
  });
}

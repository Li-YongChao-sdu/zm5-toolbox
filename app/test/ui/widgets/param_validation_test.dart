import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/widgets/dialogs/param_dialog.dart';

/// 参数弹窗的「必填校验」：点确定时提示，不关闭；改对后才返回参数。
///
/// 用户 2026-10-20：许愿池没配优先级 / 幻兽没选幻兽 → 不允许加入方案 / 不允许执行，
/// 在点确定那一刻提示。
void main() {
  testWidgets('validator 不通过 → 显示提示、弹窗不关；改对后才返回', (tester) async {
    Map<String, Object?>? result;
    final info = TaskInfo(
      type: 't',
      title: '测试任务',
      description: '',
      params: <TaskParam>[
        TaskParam(
          key: 'x',
          label: '数字',
          kind: TaskParamKind.int,
          min: 0,
          max: 10,
          validator: (v) => asInt(v['x']) == 1 ? null : '请填 1',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showParamDialog(
                  context,
                  info: info,
                  mode: ParamDialogMode.edit,
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(result, isNull, reason: '校验失败时不能关闭弹窗');
    expect(
      find.byKey(const ValueKey<String>('param-validate-error')),
      findsOneWidget,
    );
    expect(find.text('请填 1'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey<String>('field-x')), '1');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!['x'], 1);
    expect(find.text('测试任务'), findsNothing);
  });
}

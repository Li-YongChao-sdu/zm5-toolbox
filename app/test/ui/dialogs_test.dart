import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/dialogs.dart';
import 'package:zm5/ui/widgets/hint_icon.dart';

/// 参数弹窗的**标题区**不再挂「模式说明」问号。
///
/// 用户 2026-10-14：「『只作用于本次运行，不写入方案』和『保存后写入方案里的
/// 这一步』的这种问号需要删除，没必要，不需要为了增加问号而增加」。
///
/// 但**参数行自己 label 旁的说明问号要留着** —— 那些是这个参数到底怎么用的
/// 真实解释，不是凑数的话术。
void main() {
  /// 一个**没有**任何 hint 的参数：整个弹窗里不该出现任何问号。
  const noHint = TaskInfo(
    type: 'plain',
    title: '样例任务',
    description: '没有任何参数说明的样例',
    params: <TaskParam>[
      TaskParam(
          key: 'a', label: '甲', kind: TaskParamKind.int, def: 1, min: 0, max: 9),
    ],
  );

  /// 带 hint 的参数：只该有**这一个**问号（label 旁那个），标题旁没有。
  const oneHint = TaskInfo(
    type: 'hinted',
    title: '带说明的样例',
    description: '参数带说明',
    params: <TaskParam>[
      TaskParam(
          key: 'b',
          label: '乙',
          kind: TaskParamKind.int,
          def: 1,
          min: 0,
          max: 9,
          hint: '这一项到底怎么用'),
    ],
  );

  Future<void> open(
    WidgetTester tester,
    TaskInfo info, {
    ParamDialogMode mode = ParamDialogMode.add,
  }) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildLightTheme(),
      home: Builder(
        builder: (ctx) => Center(
          child: TextButton(
            onPressed: () => showParamDialog(ctx, info: info, mode: mode),
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  /// 三种模式各自的「按下去会发生什么」原话 —— 都不该再出现（连问号里也没有）。
  const notes = <String>[
    '这一步会写进当前方案，之后每次一键日常都会跑。',
    '只作用于这一次运行，不会写进方案。',
    '保存后写回方案里的这一步。',
  ];

  /// 各模式的确认按钮文案（`ParamDialogMode.okLabel` 是库内私有扩展，测试里写死）。
  const okLabels = <ParamDialogMode, String>{
    ParamDialogMode.add: '加入',
    ParamDialogMode.run: '运行',
    ParamDialogMode.edit: '保存',
  };

  testWidgets('标题旁没有「模式说明」问号（add / run / edit 三种模式都没有）',
      (tester) async {
    for (final mode in ParamDialogMode.values) {
      await open(tester, noHint, mode: mode);
      expect(find.byType(Dialog), findsOneWidget);
      // `noHint` 里那个 int 参数没有说明，但**取值范围**折进了它的问号
      // （`_intRangeHint`）—— 所以允许 **一个** 问号，且它必须是范围，不是模式说明。
      expect(find.byTooltip('范围 0 ~ 9'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget,
          reason: '$mode 模式：只允许 int 行那个范围问号，标题旁不该再有模式说明问号');
      for (final note in notes) {
        expect(find.byTooltip(note), findsNothing,
            reason: '$mode 模式的模式说明不该再出现在任何 Tooltip 里');
      }
      // 标题与确认按钮照旧（只删问号，不动别的）。
      expect(find.textContaining('样例任务 · '), findsOneWidget);
      expect(find.text(okLabels[mode]!), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('参数行自己的说明问号保留（只删标题那个）', (tester) async {
    await open(tester, oneHint, mode: ParamDialogMode.run);

    expect(find.byTooltip('这一项到底怎么用\n范围 0 ~ 9'), findsOneWidget,
        reason: '真实的参数解释要留着（范围折进同一问号）');
    expect(find.byIcon(Icons.help_outline), findsOneWidget,
        reason: '只有一个问号：参数 label 旁那个');
    // 它挂在参数行里，不在标题行里。
    final labelRow = find.ancestor(
      of: find.text('乙'),
      matching: find.byType(Row),
    );
    expect(
      find.descendant(of: labelRow.first, matching: find.byIcon(Icons.help_outline)),
      findsOneWidget,
    );
  });

  testWidgets('HintIcon：点一下（tap）就弹出提示文案，热区 ≥28dp（手机上点得到）',
      (tester) async {
    const msg = '手机上点得到的说明';
    await tester.pumpWidget(MaterialApp(
      theme: buildLightTheme(),
      home: const Scaffold(body: Center(child: HintIcon(msg))),
    ));

    // 点之前不显示。
    expect(find.text(msg), findsNothing);

    // 点击热区够大（≥28dp）—— 原来 13dp 的图标在手机上点不准。
    final size = tester.getSize(find.byType(HintIcon));
    expect(size.width, greaterThanOrEqualTo(HintIcon.hitSize));
    expect(size.height, greaterThanOrEqualTo(HintIcon.hitSize));

    // 点一下就弹出（不再是只认长按的 Tooltip）。
    await tester.tap(find.byType(HintIcon));
    await tester.pumpAndSettle();
    expect(find.text(msg), findsOneWidget, reason: '点击后 tooltip 文案要可见');
    expect(find.byTooltip(msg), findsOneWidget);
  });
}
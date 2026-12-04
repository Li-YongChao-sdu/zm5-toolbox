import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/hint_icon.dart';
import 'package:zm5/ui/widgets/param_form.dart';

/// 参数表单的**排布**约束（用户 2026-10-22 报：镇妖塔「挑战层数」下拉框太宽）。
///
/// 背景：`_choiceRow` 原来一律用 `Expanded` 包下拉 —— 闭合状态的框会被强行拉到
/// 整行剩余宽度，「第 16 层」这种四字文案也占掉大半行。`TaskParam.fitWidth`
/// 原本只改了**弹出菜单**的宽度，框本身没变，所以截图里看着还是很宽。
void main() {
  TaskParam choice({required bool fitWidth}) => TaskParam(
        key: 'layer',
        label: '挑战层数',
        kind: TaskParamKind.choice,
        wide: true,
        fitWidth: fitWidth,
        options: const <String>['第 16 层', '第 15 层（需战力 77w）'],
        optionValues: const <Object?>[16, 15],
        def: 16,
      );

  Future<void> pumpForm(WidgetTester tester, TaskParam p) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TaskParamForm(
              params: <TaskParam>[p],
              values: <String, Object?>{'layer': p.def},
              onChanged: (_, _) {},
              onCommit: () {},
              labelWidth: 80,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('fitWidth 的下拉框按内容收窄，不铺满整行', (tester) async {
    await pumpForm(tester, choice(fitWidth: true));
    final box = tester.getSize(find.byKey(const ValueKey<String>('choice-layer')));
    // 「第 16 层」+ 箭头 ≈ 90~130；铺满整行会是 800+（1000 宽 - label - 边距）。
    expect(box.width, lessThan(260),
        reason: '短文案不该被 Expanded 拉到整行宽（用户报的截图就是这样）');
    expect(box.width, greaterThan(60), reason: '至少要把文案和箭头放下');
  });

  testWidgets('不声明 fitWidth 的下拉保持原来的整行宽度（其余表单不受影响）', (tester) async {
    await pumpForm(tester, choice(fitWidth: false));
    final box = tester.getSize(find.byKey(const ValueKey<String>('choice-layer')));
    expect(box.width, greaterThan(400), reason: '这些表单本来就要整行铺满');
  });

  testWidgets('int 输入框与 label / 单位垂直居中，数字水平居中', (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const p = TaskParam(
      key: 'times',
      label: '挑战轮数',
      kind: TaskParamKind.int,
      def: 5,
      min: 0,
      max: 99,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TaskParamForm(
              params: const <TaskParam>[p],
              values: const <String, Object?>{'times': 5},
              onChanged: (_, _) {},
              onCommit: () {},
              labelWidth: 80,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final field = find.byKey(const ValueKey<String>('int-times'));
    expect(tester.takeException(), isNull, reason: '输入框不能溢出 / 裁切');
    final editable = tester.widget<EditableText>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );
    expect(editable.textAlign, TextAlign.center, reason: '数字要水平居中');
    final dy = tester.getCenter(field).dy;
    final labelDy = tester
        .getCenter(find.byKey(const ValueKey<String>('label-times')))
        .dy;
    final unitDy = tester.getCenter(find.text('次')).dy;
    expect((labelDy - dy).abs(), lessThan(1.5), reason: '要和左侧 label 垂直居中');
    expect((unitDy - dy).abs(), lessThan(1.5), reason: '要和右侧单位垂直居中');
  });

  // 时光能量兑换「紧凑两件套」（用户 2026-11-12 拍板）：一行里
  // `label ? [次数框] [换满]`，问号贴着 label、框和换满只隔 8dp。
  const exchange = TaskParam(
    key: 'exchangeTimes',
    label: '时光能量兑换次数',
    kind: TaskParamKind.exchange,
    def: 0,
    min: 0,
    max: 99,
    hint: '免费次数跑完后，再用时光能量多换几次',
  );

  Future<void> pumpExchange(
    WidgetTester tester, {
    Map<String, Object?> initial = const <String, Object?>{},
    void Function(String key, Object? value)? onChanged,
  }) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final values = <String, Object?>{
      'exchangeTimes': 3,
      'exchangeFull': false,
      ...initial,
    };    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Padding(
              padding: const EdgeInsets.all(16),
              child: TaskParamForm(
                params: const <TaskParam>[exchange],
                values: values,
                onChanged: (k, v) {
                  onChanged?.call(k, v);
                  setState(() => values[k] = v);
                },
                onCommit: () {},
                labelWidth: 80,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('兑换行：问号贴着 label，框和换满同一行、只隔 8dp', (tester) async {
    await pumpExchange(tester);
    final label = find.byKey(const ValueKey<String>('label-exchangeTimes'));
    expect(find.text('时光能量兑换次数'), findsOneWidget);
    // 问号画在 label 块**里面**（不再是右边单独悬着的一枚）。
    expect(
      find.descendant(of: label, matching: find.byType(HintIcon)),
      findsOneWidget,
      reason: '提示按钮必须和 label 在一起（用户 2026-11-12）',
    );
    final field = find.byKey(const ValueKey<String>('field-exchangeTimes'));
    final full = find.byKey(const ValueKey<String>('switch-exchangeFull'));
    final dyField = tester.getCenter(field).dy;
    final dyFull = tester.getCenter(full).dy;
    final dyLabel = tester.getCenter(label).dy;
    expect((dyFull - dyField).abs(), lessThan(2), reason: '框和换满同一行');
    expect((dyLabel - dyField).abs(), lessThan(2), reason: 'label 与控件垂直居中');
    // 两件之间只有 8dp 缝（以前 label + 开关是两行，控件也隔得很远）。
    final gap = tester.getTopLeft(full).dx - tester.getTopRight(field).dx;
    expect(gap, closeTo(8, 0.5), reason: '控件之间收紧，读起来是一件事');
    expect(tester.takeException(), isNull);
  });

  testWidgets('兑换行：开「换满」写进隐藏键 exchangeFull，次数框置灰', (tester) async {
    final changed = <String, Object?>{};
    await pumpExchange(
      tester,
      onChanged: (k, v) => changed[k] = v,
    );
    await tester.tap(find.byKey(const ValueKey<String>('switch-exchangeFull')));
    await tester.pump();
    // 「换满」没有自己的行，值只能由这枚开关写进兄弟键。
    expect(changed['exchangeFull'], isTrue);
    final greyed = find.ancestor(
      of: find.byKey(const ValueKey<String>('field-exchangeTimes')),
      matching: find.byWidgetPredicate(
        (w) => w is Opacity && w.opacity < 1,
      ),
    );
    expect(greyed, findsOneWidget, reason: '换满时次数框置灰，不再误导还能填');
    // 再点一下关掉：柜台要回去。
    await tester.tap(find.byKey(const ValueKey<String>('switch-exchangeFull')));
    await tester.pump();
    expect(changed['exchangeFull'], isFalse);
  });
}

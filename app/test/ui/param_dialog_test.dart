import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/dialogs.dart';

/// 参数弹窗（用户 2026-10-13 反馈：**别用拖动条，用输入框**；弹窗要好看）。
void main() {
  /// 找一个 Tooltip 文案**包含**某段文字的控件（范围折进问号后，文案会与说明拼接）。
  Finder tooltipContaining(String s) => find.byWidgetPredicate(
        (w) => w is Tooltip && (w.message ?? '').contains(s),
        description: '含「$s」的 Tooltip',
      );

  const info = TaskInfo(
    type: 'demo',
    title: '登高采菊',
    description: '重阳节活动：每日免费次数全跑',
    group: '活动',
    sub: '活动玩法',
    routes: <String>[],
    params: <TaskParam>[
      TaskParam(
        key: 'score',
        label: '分数',
        def: 100,
        min: 0,
        max: 100,
        hint: '黄菊按分数阶梯给：每 10 分 1 朵，100 分封顶 10 朵',
      ),
      TaskParam(
        key: 'times',
        label: '次数',
        def: 3,
        min: 1,
        max: 10,
        hint: '每日免费次数（配置 freeNum=3）',
      ),
      TaskParam(key: 'flag', label: '开关', kind: TaskParamKind.bool, def: false),
    ],
  );

  Future<Map<String, Object?>?> openDialog(WidgetTester tester) async {
    Map<String, Object?>? out;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                out = await showParamDialog(
                  ctx,
                  info: info,
                  mode: ParamDialogMode.edit,
                  // 底层渲染引擎的副标题完全由调用方决定（默认空）；这里显式传，
                  // 验证 shell 能渲染任务说明。
                  subtitle: info.description,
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
    return out;
  }

  testWidgets('数字参数是**输入框**，不是拖动条', (tester) async {
    await openDialog(tester);

    expect(find.text('分数'), findsOneWidget);
    expect(find.text('次数'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.byType(Slider), findsNothing);

    // 取值范围**不再铺在行内**（两列半格塞不下），折进 label 旁的问号 Tooltip。
    expect(find.text('范围 0 ~ 100'), findsNothing);
    expect(tooltipContaining('范围 0 ~ 100'), findsOneWidget);
    expect(find.text('范围 1 ~ 10'), findsNothing);
    expect(tooltipContaining('范围 1 ~ 10'), findsOneWidget);
  });

  testWidgets('弹窗带任务说明与分组卡片（不是一堆裸控件）', (tester) async {
    await openDialog(tester);
    expect(find.text('登高采菊 · 参数'), findsOneWidget);
    expect(find.text('重阳节活动：每日免费次数全跑'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  });

  testWidgets('敲进超范围的数字 → 取值被 clamp 到上限', (tester) async {
    await openDialog(tester);

    await tester.enterText(find.byType(TextFormField).first, '9999');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    // 弹窗关掉了：再开一次看存进去的值。
    Map<String, Object?>? out;
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final tf = tester.widget<TextFormField>(find.byType(TextFormField).first);
    expect(tf.initialValue, '100');
    expect(out, isNull, reason: '只是回看，不必再取值');
  });

  testWidgets('清空输入框不写坏值（保持原值）', (tester) async {
    await openDialog(tester);
    final before = tester.widget<TextFormField>(find.byType(TextFormField).first);
    await tester.enterText(find.byType(TextFormField).first, '');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(before.initialValue, '100');
  });

  // ---------------------------------------------- edit 模式：在「已存值」上改
  //
  // 用户 2026-10-25 反馈（bug#1）：方案步骤的设置重开后内容会变 —— 保存时按当前
  // 表单重建整份参数，缺值的键拿 `def` 补、此刻不可见的键直接丢，于是「上次没存
  // 进去的键」被固化成当时的默认值。下面三条钉住新口径：**打开 → 保存不动已存值**。

  /// 打开一个带初值的 edit 弹窗，返回取值口（弹窗关掉之后才能读到结果）。
  Future<Map<String, Object?>? Function()> openEdit(
    WidgetTester tester, {
    required TaskInfo taskInfo,
    required Map<String, Object?> current,
  }) async {
    Map<String, Object?>? out;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                out = await showParamDialog(
                  ctx,
                  info: taskInfo,
                  mode: ParamDialogMode.edit,
                  current: current,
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
    return () => out;
  }

  testWidgets('edit：什么都不改直接保存 → 返回的 map 与进参完全相等', (tester) async {
    // `mid` 是 schema 里没有、只在步骤里原样保留的键（如左栏刷图的关卡）——
    // 旧实现只写"此刻看得见的声明项"，会把它丢掉。
    const current = <String, Object?>{
      'score': 42,
      'times': 7,
      'flag': true,
      'mid': 5,
    };
    final out = await openEdit(tester, taskInfo: info, current: current);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(out(), current,
        reason: '打开后没动任何值 → 返回的 map 必须原样等于进参（不补默认值、不漏键）');
  });

  testWidgets('edit：此刻不可见的键仍原样带回（不被丢弃、也不被默认值顶掉）',
      (tester) async {
    final hiddenInfo = TaskInfo(
      type: 'hidden_demo',
      title: '隐形键样例',
      description: '',
      params: <TaskParam>[
        const TaskParam(key: 'score', label: '分数', def: 100, min: 0, max: 100),
        const TaskParam(key: 'times', label: '次数', def: 3, min: 1, max: 10),
        // 「层数」这类键会因为天数 / 关卡变化而暂时不显示；默认值本身也会变。
        TaskParam(
          key: 'layer',
          label: '层数',
          def: 1,
          min: 1,
          max: 20,
          visibleWhen: (_) => false,
        ),
      ],
    );
    const current = <String, Object?>{'score': 55, 'times': 4, 'layer': 9};
    final out = await openEdit(tester, taskInfo: hiddenInfo, current: current);

    expect(find.text('层数'), findsNothing, reason: '这一项此刻确实不可见');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(out()!['layer'], 9,
        reason: '不可见 ≠ 没存过：已存的值要原样带回，不能丢、也不能换成 def');
    expect(out(), current);
  });

  testWidgets('edit：只有用户真改过的键才被覆盖', (tester) async {
    const current = <String, Object?>{
      'score': 42,
      'times': 7,
      'flag': true,
      'mid': 5,
    };
    final out = await openEdit(tester, taskInfo: info, current: current);

    await tester.enterText(find.byType(TextFormField).first, '88');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(out(), <String, Object?>{
      'score': 88,
      'times': 7,
      'flag': true,
      'mid': 5,
    }, reason: '改过的键写新值，其余（含 schema 外的 mid）保持已存值');
  });

  // ---------------------------------------------- 纯运行态参数（transient）
  //
  // 神汪卡的操作面板是纯运行态：弹窗里只是操作按钮，值不写进方案、不落盘。

  const transientInfo = TaskInfo(
    type: 'transient_demo',
    title: '运行态面板样例',
    description: '',
    params: <TaskParam>[
      TaskParam(key: 'score', label: '分数', def: 100, min: 0, max: 100),
      TaskParam(
        key: 'panel',
        label: '操作面板',
        def: 0,
        min: 0,
        max: 1,
        transient: true,
      ),
    ],
  );

  testWidgets('edit：transient 键即使以前存过，保存时也从结果里剔掉', (tester) async {
    const current = <String, Object?>{'score': 42, 'panel': 'old'};
    final out = await openEdit(tester, taskInfo: transientInfo, current: current);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(out(), <String, Object?>{'score': 42},
        reason: '面板只活在弹窗里，不能写回方案');
  });

  testWidgets('add：transient 键不参与结果组装', (tester) async {
    Map<String, Object?>? out;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                out = await showParamDialog(
                  ctx,
                  info: transientInfo,
                  mode: ParamDialogMode.add,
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
    await tester.tap(find.text('加入'));
    await tester.pumpAndSettle();

    expect(out, <String, Object?>{'score': 100});
  });
}

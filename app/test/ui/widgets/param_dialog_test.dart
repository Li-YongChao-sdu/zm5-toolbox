import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/dialogs.dart';

/// 通用「任务参数」对话框（所有日常任务共用）。
///
/// 这组用例盯三件事：
/// ① **行为没变** —— 三种模式各自的标题 / 按钮 / 返回值，取消不产出参数；
/// ② **窄屏可用** —— 手机竖屏 411x914 不溢出、宽度受约束（用户点名「联盟贡献」太丑，
///    因为它只有一个参数、对话框里全是空白）；
/// ③ **无参数时给空状态**，而不是弹一个空框子。
void main() {
  /// 找一个 Tooltip 文案**包含**某段文字的控件（int 的范围折进问号后，文案会与
  /// 原有说明拼接成多行）。
  Finder tooltipContaining(String s) => find.byWidgetPredicate(
    (w) => w is Tooltip && (w.message ?? '').contains(s),
    description: '含「$s」的 Tooltip',
  );

  /// 单参数样例（用户点名「太丑」的那种只有一个 choice 的任务形态）。
  const TaskInfo unionDevote = TaskInfo(
    type: 'union_devote',
    title: '联盟贡献',
    description: '',
    params: <TaskParam>[
      TaskParam(
        key: 'devoteId',
        label: '捐献类型',
        kind: TaskParamKind.choice,
        options: <String>['灵魂', '点券'],
        optionValues: <Object?>[1, 2],
        def: 1,
      ),
    ],
  );

  /// 多参数样例：基础（int / choice / bool）+ 高级（int），用于看对齐与分组。
  const TaskInfo multi = TaskInfo(
    type: 'multi',
    title: '多参数样例',
    description: '带基础与高级参数的样例任务',
    params: <TaskParam>[
      TaskParam(
        key: 'times',
        label: '次数',
        kind: TaskParamKind.int,
        def: 3,
        min: 1,
        max: 10,
        hint: '一共跑几次',
      ),
      TaskParam(
        key: 'mode',
        label: '档位',
        kind: TaskParamKind.choice,
        options: <String>['甲', '乙'],
        optionValues: <Object?>[1, 2],
        def: 1,
        hint: '选哪种',
      ),
      TaskParam(
        key: 'extra',
        label: '额外一次',
        kind: TaskParamKind.bool,
        def: true,
        hint: '跑完再补一次',
      ),
      TaskParam(
        key: 'jitter',
        label: '时间抖动',
        kind: TaskParamKind.int,
        def: 1,
        min: 0,
        max: 5,
        advanced: true,
      ),
    ],
  );

  const TaskInfo noParams = TaskInfo(
    type: 'mail',
    title: '领取邮件',
    description: '把邮件里的东西领出来',
  );

  /// 挂一个只有「打开」按钮的宿主：拿到挂在 MaterialApp 下的 context。
  Future<void> pumpHost(
    WidgetTester tester,
    void Function(BuildContext) onOpen,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: Builder(
          builder: (ctx) => Center(
            child: TextButton(
              onPressed: () => onOpen(ctx),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
  }

  /// 弹窗本体（`Dialog`）的实际盒子：宽度断言看它，而不是看整个路由。
  Size dialogBox(WidgetTester tester) {
    final material = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first;
    return tester.getSize(material);
  }

  Future<void> openAt(WidgetTester tester, Size size) async {
    // 改**视口本身**：只改 MediaQuery 或套 SizedBox 都无效（会被父约束压回
    // 默认 800x600），而 LayoutBuilder 读的是父级 BoxConstraints。
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  // ------------------------------------------------------------ 三种模式

  testWidgets('add 模式：标题带「加入方案」，确认后返回参数', (tester) async {
    Map<String, Object?>? got;
    var done = false;
    await pumpHost(tester, (ctx) async {
      got = await showParamDialog(
        ctx,
        info: unionDevote,
        mode: ParamDialogMode.add,
      );
      done = true;
    });

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('联盟贡献 · 加入方案'), findsOneWidget);
    expect(find.text('加入'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('捐献类型'), findsOneWidget);

    await tester.tap(find.text('加入'));
    await tester.pumpAndSettle();

    expect(done, isTrue);
    expect(got, <String, Object?>{'devoteId': 1});
  });

  testWidgets('run 模式：标题带「本次运行」，确认后返回参数', (tester) async {
    Map<String, Object?>? got;
    var done = false;
    await pumpHost(tester, (ctx) async {
      got = await showParamDialog(
        ctx,
        info: unionDevote,
        mode: ParamDialogMode.run,
      );
      done = true;
    });

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('联盟贡献 · 本次运行'), findsOneWidget);
    expect(find.text('运行'), findsOneWidget);

    await tester.tap(find.text('运行'));
    await tester.pumpAndSettle();

    expect(done, isTrue);
    expect(got, <String, Object?>{'devoteId': 1});
  });

  testWidgets('edit 模式：标题带「参数」，初值取 current', (tester) async {
    Map<String, Object?>? got;
    var done = false;
    await pumpHost(tester, (ctx) async {
      got = await showParamDialog(
        ctx,
        info: unionDevote,
        current: const <String, Object?>{'devoteId': 2},
      );
      done = true;
    });

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('联盟贡献 · 参数'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    // current 里的档位要真的落到控件上。
    expect(find.text('点券'), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(done, isTrue);
    expect(got, <String, Object?>{'devoteId': 2});
  });

  // ------------------------------------------------------------ 取消 / 兜底

  testWidgets('取消：不返回参数（返回 null，调用方据此不动方案）', (tester) async {
    Map<String, Object?>? got;
    var done = false;
    await pumpHost(tester, (ctx) async {
      got = await showParamDialog(ctx, info: unionDevote);
      done = true;
    });

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(done, isTrue);
    expect(got, isNull);
  });

  testWidgets('脏初值：越界 int 与认不出的 choice 都不炸，弹窗原样返回已存值', (tester) async {
    Map<String, Object?>? got;
    var done = false;
    await pumpHost(tester, (ctx) async {
      got = await showParamDialog(
        ctx,
        info: multi,
        // times 超上限、mode 根本不是可选项 —— 老存档里出现这种脏值时不能崩。
        current: const <String, Object?>{'times': 9999, 'mode': '丙'},
      );
      done = true;
    });

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '脏初值不应让弹窗崩');
    // 认不出的档位退回首项，下拉不显示空白。
    expect(find.text('甲'), findsOneWidget);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(done, isTrue);
    // 2026-10-25 起 edit 模式 =「在已存值上改」：没改过的键原样透传，**不再**给缺失的
    // 声明项补默认值（那样会把"当时的默认值"固化进方案，重开就变成别的内容 —— bug#1）。
    // 所以这里只钉"脏值不被偷偷改写、也不崩"，不再要求 map 盖住每个声明项。
    // 显示层仍有兜底：下拉退回首项、输入框夹回区间，界面不会开天窗。
    expect(got!['times'], 9999);
    expect(got!['mode'], '丙');
    expect(got!.keys, <String>['times', 'mode'], reason: 'edit 模式不补默认值、不丢已存键');
  });

  testWidgets('edit：改关卡/难度时联动默认值也随保存结果写回', (tester) async {
    const params = <TaskParam>[
      TaskParam(
        key: 'nightmare',
        label: '噩梦',
        kind: TaskParamKind.bool,
        def: false,
      ),
      TaskParam(
        key: 'clearSec',
        label: '刷图时间',
        kind: TaskParamKind.int,
        def: 10,
      ),
      TaskParam(
        key: 'jitterSec',
        label: '时间抖动',
        kind: TaskParamKind.int,
        def: 2,
      ),
      TaskParam(
        key: 'useMagicWeaponCnt',
        label: '法宝次数',
        kind: TaskParamKind.int,
        def: 1,
      ),
      TaskParam(
        key: 'useMagicWeaponCntJitter',
        label: '法宝抖动',
        kind: TaskParamKind.int,
        def: 0,
      ),
      TaskParam(
        key: 'useBossCardCnt',
        label: 'Boss卡次数',
        kind: TaskParamKind.int,
        def: 0,
      ),
      TaskParam(
        key: 'useBossCardCntJitter',
        label: 'Boss卡抖动',
        kind: TaskParamKind.int,
        def: 1,
      ),
    ];
    final spec = DungeonConfigSpec(
      selectionKey: 'nightmare',
      midOf: (v) => v['nightmare'] == true ? 2 : 1,
      targetMids: (v) => <int>[v['nightmare'] == true ? 2 : 1],
      defaultsFor: (mid) => (sec: mid == 2 ? 20 : 10, jitterSec: 2),
      combatDefaultsFor: (mid) => mid == 2
          ? (magicBase: 2, magicJitter: 1, bossBase: 1, bossJitter: 1)
          : (magicBase: 1, magicJitter: 0, bossBase: 0, bossJitter: 1),
    );
    final info = TaskInfo(
      type: 'editable_dungeon',
      title: '刷图样例',
      description: '',
      params: params,
      dungeonConfigFor: (_) => spec,
    );
    Map<String, Object?>? got;
    await pumpHost(tester, (ctx) async {
      got = await showParamDialog(
        ctx,
        info: info,
        mode: ParamDialogMode.edit,
        ctx: DailyContext(
          slot: SlotInfo(index: 0),
          serverTime: DateTime(2026, 10, 25),
          catalog: FunctionOpenCatalog(),
          questMap: const <int, dynamic>{},
          passedLevels: const <int, int>{},
          monthCardData: null,
          liveness: 0,
        ),
        current: const <String, Object?>{
          'nightmare': false,
          'clearSec': 10,
          'jitterSec': 2,
          'useMagicWeaponCnt': 1,
          'useMagicWeaponCntJitter': 0,
          'useBossCardCnt': 0,
          'useBossCardCntJitter': 1,
        },
      );
    });

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('switch-nightmare')));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(got?['nightmare'], isTrue);
    expect(got?['clearSec'], 20, reason: '切换难度后，新默认值必须一起保存');
    expect(got?['useMagicWeaponCnt'], 2);
    expect(got?['useMagicWeaponCntJitter'], 1);
  });

  // ---------------------------------------------------------------- 空状态

  testWidgets('没有可填参数：给一句友好空状态，不是空白框', (tester) async {
    Map<String, Object?>? got;
    var done = false;
    await pumpHost(tester, (ctx) async {
      got = await showParamDialog(ctx, info: noParams);
      done = true;
    });

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('领取邮件 · 参数'), findsOneWidget);
    expect(find.textContaining('没有要填的参数'), findsOneWidget);
    // 空状态里不该还挂着一个 Switch / Slider 之类的表单控件。
    expect(find.byType(Slider), findsNothing);
    expect(find.byType(Switch), findsNothing);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(done, isTrue);
    expect(got, isEmpty);
  });

  // ---------------------------------------------------------------- 窄屏

  testWidgets('411x914：参数弹窗不溢出，宽度受约束', (tester) async {
    await openAt(tester, const Size(411, 914));
    await pumpHost(tester, (ctx) => showParamDialog(ctx, info: multi));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull, reason: '411dp 竖屏不应有布局溢出');

    final box = dialogBox(tester);
    expect(box.width, lessThanOrEqualTo(411), reason: '不能超出可用宽度');
    expect(box.width, greaterThan(0));
    expect(box.height, lessThanOrEqualTo(914));

    // 表单确实渲染出来了（不能因为「塞不下」就静默丢掉）。
    expect(find.text('次数'), findsOneWidget);
    expect(find.text('档位'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  });

  testWidgets('411x914：参数表单改单列（label 不再被压成一两个字）', (tester) async {
    await openAt(tester, const Size(411, 914));
    await pumpHost(tester, (ctx) => showParamDialog(ctx, info: multi));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final x1 = tester.getTopLeft(find.text('次数')).dx;
    final x2 = tester.getTopLeft(find.text('档位')).dx;
    expect(x2, x1, reason: '单列时两行 label 左缘对齐');
    expect(
      tester.getTopLeft(find.text('档位')).dy,
      greaterThan(tester.getTopLeft(find.text('次数')).dy),
      reason: '第二项应排在下面，而不是被塞进右侧半格',
    );
    // 输入框完整落在屏幕内（右侧不被裁）。
    final field = find.byKey(const ValueKey<String>('int-times'));
    expect(field, findsOneWidget);
    expect(tester.getRect(field).right, lessThanOrEqualTo(411));
  });

  testWidgets('411x914：参数很多时内容区内部滚动，不把对话框顶出屏幕', (tester) async {
    await openAt(tester, const Size(411, 914));
    final many = TaskInfo(
      type: 'many',
      title: '参数很多',
      description: '一屏放不下',
      params: <TaskParam>[
        for (var i = 0; i < 12; i++)
          TaskParam(
            key: 'p$i',
            label: '参数 $i',
            kind: TaskParamKind.int,
            def: i + 1,
            min: 1,
            max: 20,
            hint: '第 $i 项的说明文字',
          ),
      ],
    );
    await pumpHost(tester, (ctx) => showParamDialog(ctx, info: many));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(dialogBox(tester).height, lessThanOrEqualTo(914));

    await tester.drag(find.byType(Dialog), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('宽屏：对话框宽度有上限，不会拉成一条横幅', (tester) async {
    await openAt(tester, const Size(1400, 900));
    await pumpHost(tester, (ctx) => showParamDialog(ctx, info: unionDevote));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(dialogBox(tester).width, lessThanOrEqualTo(400));
    expect(dialogBox(tester).width, greaterThan(270));
  });

  // ------------------------------------------------------------ 表单排版

  testWidgets('两列网格：同列 label 左对齐、控件与 label 同排', (tester) async {
    await pumpHost(tester, (ctx) => showParamDialog(ctx, info: multi));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    // 两列网格：普通参数一行两格 —— 第一列 label 贴左缘、第二列贴中缝；
    // 同一列（第一列）的 label 左对齐。
    final col1x = tester.getTopLeft(find.text('次数')).dx;
    final col2x = tester.getTopLeft(find.text('档位')).dx;
    expect(col2x, greaterThan(col1x), reason: '第二列应在第一列右侧');
    expect(
      tester.getTopLeft(find.text('额外一次')).dx,
      col1x,
      reason: '同一列（第一列）的 label 应左对齐',
    );

    // bool：简洁开关与 label **同一行**（垂直居中），且在 label 右侧。
    final boolDy = tester.getCenter(find.text('额外一次')).dy;
    final switchFinder = find.byKey(const ValueKey<String>('switch-extra'));
    final switchDy = tester.getCenter(switchFinder).dy;
    expect(
      (boolDy - switchDy).abs(),
      lessThan(4),
      reason: 'bool 的开关应与 label 同一行，实测差 ${(boolDy - switchDy).abs()}',
    );
    expect(
      tester.getCenter(switchFinder).dx,
      greaterThan(tester.getCenter(find.text('额外一次')).dx),
    );

    // choice：下拉（当前值「甲」）与 label 同一行，且在 label 右侧。
    final choiceDy = tester.getCenter(find.text('档位')).dy;
    final ddDy = tester.getCenter(find.text('甲')).dy;
    expect(
      (choiceDy - ddDy).abs(),
      lessThan(4),
      reason: 'choice 的下拉应与 label 同一行',
    );
    expect(
      tester.getTopLeft(find.text('甲')).dx,
      greaterThan(tester.getTopLeft(find.text('档位')).dx),
    );

    // int：输入框与 label 同一行（见 `param/int_field.dart` 的 `_IntField`）。
    final intDy = tester.getCenter(find.text('次数')).dy;
    final fieldDy = tester
        .getCenter(find.byKey(const ValueKey('int-times')))
        .dy;
    expect(
      (intDy - fieldDy).abs(),
      lessThan(6),
      reason: 'int 的输入框应与 label 同一行',
    );

    // 行距收紧：两格一行，行距远小于旧版「标题 + 控件 + 说明」三行堆叠。
    final pitch =
        tester.getTopLeft(find.text('额外一次')).dy -
        tester.getTopLeft(find.text('次数')).dy;
    expect(
      pitch,
      greaterThanOrEqualTo(Gaps.sm),
      reason: '行间要有基本呼吸空间，实测 $pitch',
    );
    expect(pitch, lessThan(64), reason: '同排布局行距应收紧，实测 $pitch');

    // 高级分组有独立小标题，且排在基础项之后。
    expect(find.text('高级'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('高级')).dy,
      greaterThan(tester.getTopLeft(find.text('额外一次')).dy),
    );

    // **「高级」可折叠、默认收起**（用户 2026-10-18）—— 与刷图配置弹窗**共用同一个控件**。
    expect(find.text('时间抖动'), findsNothing, reason: '默认收起 → 高级项看不见（正常不用配）');
    expect(
      find.byKey(const ValueKey<String>('advanced-toggle')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('advanced-body')), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('advanced-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('时间抖动'), findsOneWidget, reason: '展开后高级项才出现');
    expect(find.byKey(const ValueKey<String>('advanced-body')), findsOneWidget);
  });

  testWidgets('字段说明改成问号 Tooltip（不再铺一行小字）', (tester) async {
    await pumpHost(tester, (ctx) => showParamDialog(ctx, info: multi));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    for (final hint in ['一共跑几次', '选哪种', '跑完再补一次']) {
      expect(find.text(hint), findsNothing, reason: '说明不应作为正文铺在控件下');
      expect(
        tooltipContaining(hint),
        findsOneWidget,
        reason: '说明应挂在问号 Tooltip 上',
      );
    }
    expect(find.byIcon(Icons.help_outline), findsWidgets);

    // header 旁的「模式说明」问号已按用户要求删掉（2026-10-14：这种问号没必要，
    // 没必要为了增加问号而增加）；只保留上面这几个**参数自己的**说明问号。
    expect(find.byTooltip('保存后写回方案里的这一步。'), findsNothing);
  });

  testWidgets('宽度自适应：单参数收窄、长标签参数更宽（280~400）', (tester) async {
    await openAt(tester, const Size(1400, 900));

    // 单参数（联盟贡献）→ 按内容收到下限附近。
    await pumpHost(tester, (ctx) => showParamDialog(ctx, info: unionDevote));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final narrow = dialogBox(tester).width;
    expect(narrow, greaterThanOrEqualTo(280));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 长标签参数 → 按内容变宽（不再把「进图时长(秒)」截断）。
    const longLabels = TaskInfo(
      type: 'longlabels',
      title: '长标签样例',
      description: '',
      params: <TaskParam>[
        // 用自定义键（clearSec/jitterSec 是执行细节、任务弹窗会隐藏），这里只测长标签宽度。
        TaskParam(
          key: 'longA',
          label: '进图时长(秒)',
          kind: TaskParamKind.int,
          def: 40,
          min: 0,
          max: 100,
        ),
        TaskParam(
          key: 'longB',
          label: '时间抖动(秒)',
          kind: TaskParamKind.int,
          def: 5,
          min: 0,
          max: 100,
        ),
      ],
    );
    await pumpHost(tester, (ctx) => showParamDialog(ctx, info: longLabels));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final wide = dialogBox(tester).width;
    expect(wide, greaterThan(narrow), reason: '标签更长 → 按内容变宽');
    expect(wide, lessThanOrEqualTo(400));
  });
}

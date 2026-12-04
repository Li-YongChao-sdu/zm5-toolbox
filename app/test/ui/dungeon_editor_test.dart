import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/dungeon_index.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/dungeon_editor.dart';

/// 刷图编辑器：分层 tabs / 表格（关区分隔、置灰）/ 搜索 / 星级列 / 行内 +/▶。
///
/// 2026-10-25 重构后**组件里没有内联表单了**（配置全部在行内按钮弹出的对话框里，
/// 默认值口径见 `dungeon_editor_config_dialog_test.dart`），所以这里只测表格本身：
/// 结构 / 搜索 / 置灰 / 星级 / 任务行 —— 参数表单的行为由 `param_dialog_test` 覆盖。
void main() {
  /// 手机竖屏基准（411x914 dp）。
  const phone = Size(411, 914);

  /// 任务行用的最小上下文 + 引擎（表尾「任务」特殊行的状态文案现算）。
  DailyContext taskCtx() => DailyContext(
    slot: SlotInfo(index: 0, roleLevel: 30),
    serverTime: DateTime(2026, 10, 22),
    catalog: FunctionOpenCatalog(),
    questMap: const {},
    passedLevels: const <int, int>{},
    monthCardData: null,
    liveness: 0,
  );

  DailyTaskInfo tierTask(String type, String title) =>
      DailyTaskInfo.fromTaskInfo(
        TaskInfo(
          type: type,
          title: title,
          description: '',
          group: '副本',
          sub: '天树王',
          bagRewards: const BagRewards.none(),
          statusCopy: TaskStatusCopy.plain,
        ),
      );

  DungeonLevelRow row(
    int id,
    String name, {
    required String tier,
    required String area,
    required int band,
    String daily = '—',
    String reason = '',
    String? gate,
    bool hasStar = false,
    int star = 0,
  }) => DungeonLevelRow(
    id: id,
    name: name,
    tierName: tier,
    areaName: area,
    band: band,
    needLevel: 1,
    prevText: '—',
    dailyText: daily,
    disabledReason: reason,
    // 不传 gate 时按「全部原因都是硬门槛」（保守），与线上构造口径一致。
    gateReason: gate,
    hasStar: hasStar,
    star: star,
  );

  DungeonCatalog catalog() {
    final normal = DungeonTier(name: '普通', difficult: 0);
    final a1 = DungeonAreaGroup(name: '瑶池仙境', bandFrom: 1, bandTo: 4);
    final b1 = DungeonBand(1)..levels.addAll(<DungeonLevelRow>[
      row(1, '碧玉径', tier: '普通', area: '瑶池仙境', band: 1),
      row(2, '邀月廊', tier: '普通', area: '瑶池仙境', band: 1),
    ]);
    final b2 = DungeonBand(2)
      ..levels.add(row(4, '护城弱水', tier: '普通', area: '瑶池仙境', band: 2));
    a1.bands.addAll(<DungeonBand>[b1, b2]);
    final a2 = DungeonAreaGroup(name: '神雷玉府', bandFrom: 5, bandTo: 8);
    a2.bands.add(
      DungeonBand(5)..levels.add(
        row(13, '灵蕴境', tier: '普通', area: '神雷玉府', band: 5, reason: '需 20 级'),
      ),
    );
    normal.areas.addAll(<DungeonAreaGroup>[a1, a2]);

    final elite = DungeonTier(name: '精英', difficult: 1);
    final e1 = DungeonAreaGroup(name: '瑶池仙境', bandFrom: 1, bandTo: 4);
    e1.bands.add(
      DungeonBand(1)..levels.add(
        row(30010, '碧玉径', tier: '精英', area: '瑶池仙境', band: 1, daily: '0/2'),
      ),
    );
    elite.areas.add(e1);

    return DungeonCatalog(<DungeonTier>[normal, elite]);
  }

  /// 10 档的宽目录（复现「右栏一窄、后面几档被遮住」）。
  DungeonCatalog wideCatalog() {
    const names = <String>[
      '普通', '精英', '噩梦', '神兽森林', '万象古树',
      '九宫玄塔', '精英九宫玄塔', '四象宝塔', '七宝玲珑塔', '天树王',
    ];
    final tiers = <DungeonTier>[];
    for (var i = 0; i < names.length; i++) {
      final t = DungeonTier(name: names[i], difficult: i);
      final a = DungeonAreaGroup(name: '${names[i]}图', bandFrom: 1, bandTo: 1);
      a.bands.add(
        DungeonBand(1)..levels.add(
          row(1 + i, '${names[i]}第一关', tier: names[i], area: '${names[i]}图', band: 1),
        ),
      );
      t.areas.add(a);
      tiers.add(t);
    }
    return DungeonCatalog(tiers);
  }

  /// 含「有星级概念」关卡的档位（id 1 已 3 星、id 2 未通关）。
  DungeonCatalog starCatalog() {
    final normal = DungeonTier(name: '普通', difficult: 0);
    final a1 = DungeonAreaGroup(name: '瑶池仙境', bandFrom: 1, bandTo: 1);
    a1.bands.add(
      DungeonBand(1)..levels.addAll(<DungeonLevelRow>[
        row(1, '碧玉径', tier: '普通', area: '瑶池仙境', band: 1, hasStar: true, star: 3),
        row(2, '邀月廊', tier: '普通', area: '瑶池仙境', band: 1, hasStar: true),
      ]),
    );
    normal.areas.add(a1);
    return DungeonCatalog(<DungeonTier>[normal]);
  }

  Future<void> pump(
    WidgetTester tester, {
    void Function(Map<String, Object?>, DungeonEditorSubmit)? onSubmit,
    int selected = 0,
    DungeonCatalog? cat,
    bool compact = false,
    Size size = const Size(900, 700),
    EdgeInsets mediaPadding = EdgeInsets.zero,
    List<DailyTaskInfo> tierTasks = const <DailyTaskInfo>[],
    ExecutabilityEngineBase? taskEngine,
    DailyContext? taskCtx,
    void Function(DailyTaskInfo)? onTaskAdd,
    void Function(DailyTaskInfo)? onTaskRun,
  }) async {
    Widget home = Scaffold(
      body: SizedBox(
        width: size.width,
        height: size.height,
        child: DungeonRunEditor(
          catalog: cat ?? catalog(),
          selectedLevelId: selected,
          submitKinds: const <DungeonEditorSubmit>[
            DungeonEditorSubmit.add,
            DungeonEditorSubmit.run,
          ],
          onSubmit: onSubmit ?? (_, _) {},
          // 表格本身不消费 schema；这里给个最小 TaskInfo 满足契约。
          configFor: (mid) => (
            info: const TaskInfo(
              type: 'dungeon_run',
              title: '刷图',
              description: '',
            ),
            ctx: null,
          ),
          compact: compact,
          tierTasks: tierTasks,
          taskEngine: taskEngine,
          taskCtx: taskCtx,
          onTaskAdd: onTaskAdd,
          onTaskRun: onTaskRun,
        ),
      ),
    );
    if (mediaPadding != EdgeInsets.zero) {
      home = MediaQuery(
        data: MediaQueryData(size: size, padding: mediaPadding),
        child: home,
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: buildLightTheme(), home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('分层：档位 tab 带计数；大地图标题在表内；不画关区线', (tester) async {
    await pump(tester, selected: 1);

    expect(find.text('普通 4'), findsOneWidget);
    expect(find.text('精英 1'), findsOneWidget);
    // 大地图是表内小标题（名字 + 已通 n/m），不占一行 tab
    expect(find.text('瑶池仙境'), findsOneWidget);
    expect(find.text('神雷玉府'), findsOneWidget);
    expect(find.textContaining('已通 '), findsNWidgets(2));

    expect(find.text('碧玉径'), findsWidgets);
    expect(find.text('邀月廊'), findsOneWidget);
    expect(find.text('护城弱水'), findsOneWidget);
    expect(find.text('灵蕴境'), findsOneWidget);
    expect(find.text('需 20 级'), findsOneWidget); // 置灰原因进「状态」列
    expect(find.text('可刷'), findsWidgets);
    expect(find.textContaining('关区'), findsNothing);
    // 已删的旧列
    expect(find.text('需要等级'), findsNothing);
    expect(find.text('前置'), findsNothing);
    expect(find.text('今日'), findsNothing);

    await tester.tap(find.text('精英 1'));
    await tester.pumpAndSettle();
    expect(find.text('可刷 · 0/2'), findsOneWidget, reason: '状态列 = 可刷 · 次数提示');
  });

  testWidgets('置灰行的 +/▶ 不可用（可刷行可用）', (tester) async {
    await pump(tester);

    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey<String>('dungeon-row-add-1')),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey<String>('dungeon-row-add-13')),
          )
          .onPressed,
      isNull,
      reason: '硬门槛不过（需 20 级）：+ 与 ▶ 都置灰',
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey<String>('dungeon-row-run-13')),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('今日次数已满：+ 仍可点（配置行为），只有 ▶ 置灰', (tester) async {
    // 用户 2026-10-30：精英关打满 2 次后，整行连「加入方案」都点不了 ——
    // 配置跟「今天还能不能打」无关，任务行的「+」本来就恒可点。
    final elite = DungeonTier(name: '精英', difficult: 1);
    final area = DungeonAreaGroup(name: '瑶池仙境', bandFrom: 1, bandTo: 1);
    area.bands.add(
      DungeonBand(1)..levels.add(
        row(
          30010,
          '碧玉径',
          tier: '精英',
          area: '瑶池仙境',
          band: 1,
          daily: '剩余 0',
          reason: '今日次数已满（2/2）',
          gate: '',
        ),
      ),
    );
    elite.areas.add(area);
    await pump(tester, cat: DungeonCatalog(<DungeonTier>[elite]));

    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey<String>('dungeon-row-add-30010')),
          )
          .onPressed,
      isNotNull,
      reason: '今天打满了照样能加进方案（明天跑）',
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey<String>('dungeon-row-run-30010')),
          )
          .onPressed,
      isNull,
      reason: '今天次数用尽 → 本次运行不发包',
    );
    expect(find.text('今日次数已满（2/2）'), findsOneWidget, reason: '状态列如实说明原因');
  });

  testWidgets('搜索：只过滤当前档位；关卡名 / id / 大地图名都能搜', (tester) async {
    await pump(tester);
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();

    // 普通 / 精英 都有「碧玉径」，只出当前档位那一条
    await tester.enterText(
      find.byKey(const ValueKey<String>('dungeon-search')),
      '碧玉',
    );
    await tester.pumpAndSettle();
    expect(find.text('碧玉径'), findsOneWidget);
    expect(find.text('邀月廊'), findsNothing);
    expect(find.text('护城弱水'), findsNothing);

    // 关卡 id 也能搜
    await tester.enterText(
      find.byKey(const ValueKey<String>('dungeon-search')),
      '4',
    );
    await tester.pumpAndSettle();
    expect(find.text('护城弱水'), findsOneWidget);

    // 大地图名也能搜（限当前档位）
    await tester.enterText(
      find.byKey(const ValueKey<String>('dungeon-search')),
      '神雷',
    );
    await tester.pumpAndSettle();
    expect(find.text('灵蕴境'), findsOneWidget);

    // 清空 → 恢复完整列表
    await tester.enterText(
      find.byKey(const ValueKey<String>('dungeon-search')),
      '',
    );
    await tester.pumpAndSettle();
    expect(find.text('碧玉径'), findsWidgets);
    expect(find.text('灵蕴境'), findsOneWidget);
  });

  testWidgets('表头：就地展开搜索框不把表头顶高，下面内容也不被顶开', (tester) async {
    await pump(tester);
    final head = find.byKey(const ValueKey<String>('dungeon-table-head'));
    expect(head, findsOneWidget);
    final h0 = tester.getSize(head).height;
    final areaTop0 = tester.getTopLeft(find.text('瑶池仙境')).dy;
    final rowTop0 = tester.getTopLeft(find.text('碧玉径').first).dy;

    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('dungeon-search')), findsOneWidget);
    expect(tester.getSize(head).height, h0, reason: '表头高度固定');
    expect(tester.getTopLeft(find.text('瑶池仙境')).dy, areaTop0);
    expect(tester.getTopLeft(find.text('碧玉径').first).dy, rowTop0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('安卓状态栏 padding 不会在表头下面再补一块空白', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(900, 700);
    addTearDown(tester.view.reset);
    await pump(tester, mediaPadding: const EdgeInsets.only(top: 24, bottom: 34));

    final headBottom = tester
        .getBottomLeft(find.byKey(const ValueKey<String>('dungeon-table-head')))
        .dy;
    final areaTop = tester.getTopLeft(find.text('瑶池仙境')).dy;
    expect(
      areaTop - headBottom,
      lessThan(20),
      reason: '只该有标题自己的 7dp 留白，实测 ${(areaTop - headBottom).toStringAsFixed(1)}dp',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('档位 10 个 + 窄栏：翻页箭头常驻、到头自动置灰，最后一档照样能点', (tester) async {
    await pump(tester, cat: wideCatalog(), size: phone);
    final left = find.byKey(const ValueKey<String>('dungeon-tier-left'));
    final right = find.byKey(const ValueKey<String>('dungeon-tier-right'));
    expect(left, findsOneWidget);
    expect(right, findsOneWidget);

    // 一开始停在最左：往左没得翻（置灰），往右可以。
    expect(tester.widget<IconButton>(left).onPressed, isNull);
    expect(tester.widget<IconButton>(right).onPressed, isNotNull);

    await tester.tap(right);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(left).onPressed, isNotNull, reason: '翻过去之后要能翻回来');

    // 一路翻到底：右箭头自动置灰，最后一档可见可点。
    for (var i = 0; i < 12; i++) {
      if (tester.widget<IconButton>(right).onPressed == null) break;
      await tester.tap(right);
      await tester.pumpAndSettle();
    }
    expect(tester.widget<IconButton>(right).onPressed, isNull, reason: '翻到头右箭头自动置灰');

    await tester.tap(find.text('天树王 1'));
    await tester.pumpAndSettle();
    expect(find.text('天树王第一关'), findsOneWidget, reason: '窄栏下也不能丢档位');
    expect(tester.takeException(), isNull);
  });

  testWidgets('星级列：档位里有「有星级概念」的关才出现；未通关留空', (tester) async {
    await pump(tester);
    expect(find.text('星级'), findsNothing, reason: '没有星级概念的档位不显示这一列');

    await pump(tester, cat: starCatalog(), selected: 1);
    expect(find.text('星级'), findsOneWidget);
    expect(find.text('★★★'), findsOneWidget, reason: 'id1 已达 3 星');
    expect(find.textContaining('★'), findsOneWidget, reason: '未通关那一格留空');
  });

  testWidgets('档位任务行：表尾「任务」小节、状态、+/▶ 触发宿主回调', (tester) async {
    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    var added = 0;
    var ran = 0;
    await pump(
      tester,
      tierTasks: <DailyTaskInfo>[tierTask('sky_tree', '噩梦天树王')],
      taskEngine: engine,
      taskCtx: taskCtx(),
      onTaskAdd: (_) => added++,
      onTaskRun: (_) => ran++,
    );

    expect(find.text('任务'), findsOneWidget);
    expect(find.text('噩梦天树王'), findsOneWidget);
    expect(find.text('可执行'), findsOneWidget);

    final addBtn = find.byKey(const ValueKey<String>('dungeon-task-add-sky_tree'));
    final runBtn = find.byKey(const ValueKey<String>('dungeon-task-run-sky_tree'));
    expect(tester.widget<IconButton>(runBtn).onPressed, isNotNull);

    await tester.tap(addBtn);
    await tester.pumpAndSettle();
    expect(added, 1);
    await tester.tap(runBtn);
    await tester.pumpAndSettle();
    expect(ran, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('档位任务行：搜索命中任务名 → 任务行跟在结果后面；只命中关卡则不出现', (tester) async {
    final engine = ExecutabilityEngine(FunctionOpenCatalog());
    await pump(
      tester,
      tierTasks: <DailyTaskInfo>[tierTask('sky_tree', '噩梦天树王')],
      taskEngine: engine,
      taskCtx: taskCtx(),
    );

    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('dungeon-search')),
      '天树',
    );
    await tester.pumpAndSettle();
    expect(find.text('噩梦天树王'), findsOneWidget);
    expect(find.text('碧玉径'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey<String>('dungeon-search')),
      '碧玉',
    );
    await tester.pumpAndSettle();
    expect(find.text('碧玉径'), findsOneWidget);
    expect(find.text('噩梦天树王'), findsNothing);
  });
}

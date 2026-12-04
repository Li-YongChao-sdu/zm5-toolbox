import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/bootstrap.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/gameinfo.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/gameinfo/cg1.dart';
import 'package:zm5/gameinfo/service.dart';
import 'package:zm5/gameinfo/snapshot.dart';
import 'package:zm5/gameinfo/source.dart';
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/dungeon_index.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/dungeon_editor.dart';

/// 刷图「参数配置」对话框的尺寸（用户 2026-10-14第二次反馈：「界面还是太大，
/// 需要继续缩小」）。
///
/// 760×560 → **620×460**。这一组钉四件事：
/// ① 尺寸常量 = 620×460；② 日常页弹出来的**真**对话框就是这么大；
/// ③ 紧凑形态内部的 tab 行 / 表头行 / 关卡行都比铺满形态矮一档（收起档位按钮
///    不再被挤爆）；④ 右侧「刷图」tab 铺满形态**不受影响**（表头行仍是
///    `Rows.tabRow`，字号没变）。
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_dlg'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  // ---------------------------------------------------------------- 常量

  test('Density.dungeonEditorDialog = 620x460', () {
    expect(Density.dungeonEditorDialog, const Size(620, 460));
    expect(Density.dungeonEditorDialog.width, lessThan(760));
    expect(Density.dungeonEditorDialog.height, lessThan(560));
  });

  // ------------------------------------------------- 紧凑形态 vs 铺满形态

  DungeonLevelRow row(int id, String name, String tier, String area, int band,
          {int need = 1, String prev = '—', String daily = '—', String reason = ''}) =>
      DungeonLevelRow(
        id: id,
        name: name,
        tierName: tier,
        areaName: area,
        band: band,
        needLevel: need,
        prevText: prev,
        dailyText: daily,
        disabledReason: reason,
      );

  /// 一个够用的目录（两个档位 / 两个关区 / 若干关卡）。
  DungeonCatalog catalog() {
    final normal = DungeonTier(name: '普通', difficult: 0);
    final a1 = DungeonAreaGroup(name: '瑶池仙境', bandFrom: 1, bandTo: 4);
    final b1 = DungeonBand(1)..levels.addAll(<DungeonLevelRow>[
        row(1, '碧玉径', '普通', '瑶池仙境', 1),
        row(2, '邀月廊', '普通', '瑶池仙境', 1, need: 5, prev: '碧玉径'),
      ]);
    final b2 = DungeonBand(2)..levels.add(row(4, '护城弱水', '普通', '瑶池仙境', 2));
    a1.bands.addAll(<DungeonBand>[b1, b2]);
    normal.areas.addAll(<DungeonAreaGroup>[a1]);

    final elite = DungeonTier(name: '精英', difficult: 1);
    final e1 = DungeonAreaGroup(name: '瑶池仙境', bandFrom: 1, bandTo: 4);
    final eb = DungeonBand(1)
      ..levels.add(row(30010, '碧玉径', '精英', '瑶池仙境', 1, daily: '0/2'));
    e1.bands.add(eb);
    elite.areas.addAll(<DungeonAreaGroup>[e1]);

    return DungeonCatalog(<DungeonTier>[normal, elite]);
  }

  List<TaskParam> params() => <TaskParam>[
        const TaskParam(key: 'mid', label: '关卡', kind: TaskParamKind.int),
        const TaskParam(key: 'times', label: '刷图次数',
            kind: TaskParamKind.int, def: 1, min: 1, max: 999),
        const TaskParam(key: 'clearSec', label: '刷图时间',
            kind: TaskParamKind.int, def: 30, min: 1, max: 3600),
        const TaskParam(key: 'intervalSec', label: '刷图间隔',
            kind: TaskParamKind.int, def: 0, min: 0, max: 3600),
        const TaskParam(key: 'jitterSec', label: '时间抖动',
            kind: TaskParamKind.int, def: 5, min: 0, max: 600, advanced: true),
      ];

  /// 按**对话框里的真实形态**摆一遍（`Dialog` + `SizedBox` + 紧凑编辑器）。
  Future<void> pumpInDialog(WidgetTester tester,
      {required bool compact, Size? size}) async {
    final s = size ?? Density.dungeonEditorDialog;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        theme: buildLightTheme(),
        home: Scaffold(
          body: Center(
            child: Dialog(
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: s.width,
                height: s.height,
                child: DungeonRunEditor(
                  catalog: catalog(),
                  selectedLevelId: 1,
                  submitKinds: const <DungeonEditorSubmit>[
                    DungeonEditorSubmit.add,
                  ],
                  onSubmit: (_, _) {},
                  configFor: (mid) => (
                    info: TaskInfo(
                      type: 'dungeon_run',
                      title: '刷图',
                      description: '',
                      params: params(),
                    ),
                    ctx: null,
                  ),
                  compact: compact,
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder levelRow() => find.ancestor(
      of: find.text('碧玉径').first, matching: find.byType(InkWell));

  testWidgets('紧凑形态：620x460 里不溢出；表头行 / 关卡行都比铺满形态矮',
      (tester) async {
    await pumpInDialog(tester, compact: true);
    expect(tester.takeException(), isNull,
        reason: '缩小后的对话框里表格/配置/按钮都不该溢出（RenderFlex overflow）');

    final head = tester.getSize(find.byKey(const ValueKey<String>('dungeon-table-head')));
    final compactRowH = tester.getSize(levelRow()).height;
    expect(head.height, lessThan(Rows.tabRow),
        reason: '紧凑形态的关卡表头行要收一档（不是铺满的 30）');
    expect(compactRowH, lessThan(Rows.tabRow),
        reason: '紧凑形态的关卡行要收一档');

    // 铺满形态（右侧「刷图」tab）：同一尺寸下也不崩，且表头行 / 行高保持原样。
    await pumpInDialog(tester, compact: false);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(const ValueKey<String>('dungeon-table-head'))).height,
        Rows.tabRow,
        reason: '这次缩小不能波及右侧铺满形态：表头行仍是 Rows.tabRow');
    final fullRowH = tester.getSize(levelRow()).height;
    expect(compactRowH, lessThan(fullRowH), reason: '紧凑形态关卡行必须更矮');
  });

  testWidgets('紧凑形态：档位横排也收一档，不被挤爆', (tester) async {
    await pumpInDialog(tester, compact: true);
    // 档位 tab 条是整行（两侧翻页箭头 + 中间可横滚的档位片）。标签形如「普通 3」。
    final tierStrip = find
        .ancestor(
            of: find.text('普通 3'), matching: find.byType(SizedBox))
        .first;
    expect(tester.getSize(tierStrip).height, lessThan(Rows.tabRow),
        reason: '档位横排的行高在紧凑形态下要收一档');
    expect(tester.takeException(), isNull);
  });

  // ------------------------------------------------ 日常页弹出的真对话框

  Account withDungeonStep() => Account(
        id: 'acc1',
        label: '主号',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: <SlotInfo>[
          SlotInfo(
            index: 0,
            status: 1,
            roleName: '悟空',
            roleLevel: 30,
            // 方案里直接放一步「刷图」：这样左侧步骤行才有「参数配置」入口。
            plans: <SlotPlan>[
              SlotPlan(
                id: SlotInfo.defaultPlanId,
                name: '默认方案',
                // 2026-11-03 重构：刷图步骤 = 刷图项（如噩梦）。
                steps: <PlanStep>[
                  PlanStep(taskType: 'dungeon_nightmare', params: <String, Object?>{}),
                ],
              ),
            ],
          ),
        ],
      );

  Future<AppRuntime> buildRuntime(WidgetTester tester) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      await repos.putAccount(withDungeonStep());
      final accounts =
          AccountService(repos: repos, log: log, snapshots: SnapshotService());
      final registry = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) async =>
            throw StateError('widget test 不碰网络'),
        log: log,
      );
      rt = AppRuntime(
        store: store,
        repos: repos,
        settings: settings,
        log: log,
        events: events,
        guard: GuardRules.empty,
        clock: const SystemClock(),
        accounts: accounts,
        snapshots: SnapshotService(),
        runs: RunService(
          repos: repos,
          settings: settings,
          accounts: accounts,
          snapshots: SnapshotService(),
          log: log,
          events: events,
          clock: const SystemClock(),
          guard: GuardRules.empty,
          registry: registry,
        ),
        registry: registry,
        dataDir: tmp.path,
        functionOpenCatalog: FunctionOpenCatalog(),
        executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
        gameInfo: await _readyGameInfo(tmp.path, log),
      );
    });
    return rt;
  }

  testWidgets('日常页：刷图「参数配置」= 关卡摘要 + 统一配置表单（不再塞关卡表）',
      (tester) async {
    final rt = await buildRuntime(tester);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [runtimeProvider.overrideWithValue(rt)],
      child: MaterialApp(theme: buildTheme(), home: const Shell()),
    ));
    await tester.pump(const Duration(milliseconds: 50));
    final c = ProviderScope.containerOf(tester.element(find.byType(Shell)),
        listen: false);
    final accs = c.read(accountsProvider);
    c.read(workspaceProvider.notifier).setAccount(accs.first.id);
    rt.registry
        .saveState(accs.first.id)
        .enter(0, const <String, Object?>{'info': <String, Object?>{}});
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();

    // 方案步骤行 →「参数配置」→ 弹的是刷图项编辑器（模式 + 关卡表 + 材料）。
    expect(find.byTooltip('参数配置'), findsOneWidget);
    await tester.tap(find.byTooltip('参数配置'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    // 刷图项配置 = 同一个任务配置对话框。测试环境的配置表是空的 →
    // 编辑器按设计显示「没有关卡」的空状态（有表时是模式 + 关卡表 + 材料）。
    expect(find.text('噩梦 · 参数'), findsOneWidget);
    expect(find.text('配置表里没有这个玩法的关卡'), findsOneWidget);
    expect(find.byType(DungeonRunEditor), findsNothing,
        reason: '日常页已没有档位刷图编辑器（2026-11-03 重构）');
    final box = tester.getSize(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first,
    );
    expect(box.width, lessThan(920),
        reason: '刷图项弹窗按最宽档给（关卡表 6 列），但不顶满屏');
    expect(tester.takeException(), isNull, reason: '统一配置对话框不该溢出');
  });
}

/// 构造一个已就绪（hotTablesReady=true）的 GameInfoService：写一张占位 bundle。
Future<GameInfoService> _readyGameInfo(String dataDir, Logger log) async {
  final store = GameInfoStore(
    '$dataDir${Platform.pathSeparator}gameinfo',
    tmpDir: '$dataDir${Platform.pathSeparator}tmp',
  );
  await store.writeLatest(
    state: GameInfoState(
      version: '4750',
      display: 'V47.5',
      resourceDate: '20261008',
      swfName: 'v4750.swf',
      fetchedAt: DateTime(2026, 10, 12),
    ),
    tables: <String, Object?>{
      for (final n in Cg1Bundle.hotTables) n: <String, Object?>{},
    },
  );
  final gi = GameInfoService(
    store: store,
    source: GameInfoSource(),
    log: log,
    clock: const SystemClock(),
  );
  await gi.init();
  return gi;
}
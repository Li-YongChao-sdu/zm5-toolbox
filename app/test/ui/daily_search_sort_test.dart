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
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/pages/daily_page.dart';
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';

/// ⑦ 按状态排序（可完成 → 已完成 → 不能完成）
/// ⑧ 两级分组（L1 / L2）+ 整个日常的搜索框 + 下拉结果 + 点一条跳到该任务所在分组
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_dsearch'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  Account withSlot() => Account(
        id: 'acc1',
        label: '主号',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: [
          SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30),
        ],
      );

  Future<AppRuntime> buildRuntime(WidgetTester tester) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store =
          JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      await repos.putAccount(withSlot());
      final accountSvc = AccountService(
          repos: repos, log: log, snapshots: SnapshotService());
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
        accounts: accountSvc,
        snapshots: SnapshotService(),
        runs: RunService(
          repos: repos,
          settings: settings,
          accounts: accountSvc,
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
        // 占位 bundle 让 hotTablesReady=true（这些测试不依赖配置内容）。
        gameInfo: await _readyGameInfo(tmp.path, log),
      );
    });
    return rt;
  }

  Future<void> pumpDaily(WidgetTester tester, AppRuntime rt,
      {Size size = const Size(1440, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [runtimeProvider.overrideWithValue(rt)],
        child: MaterialApp(theme: buildTheme(), home: const Shell()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final c = ProviderScope.containerOf(tester.element(find.byType(Shell)),
        listen: false);
    final accs = c.read(accountsProvider);
    c.read(workspaceProvider.notifier).setAccount(accs.first.id);
    rt.registry
        .saveState(accs.first.id)
        .enter(0, const <String, Object?>{'info': <String, Object?>{}});
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();
  }

  /// 构造一个只用于排序/搜索纯函数测试的 DailyTaskInfo。
  DailyTaskInfo info(String type, String title, String group,
          {String sub = '', String description = '说明'}) =>
      DailyTaskInfo(
        type: type,
        title: title,
        description: description,
        group: group,
        sub: sub,
        routes: const <String>[],
        params: const <TaskParam>[],
        executabilityRules: const <String>[],
      );

  // ==================================================================
  // ⑦ 排序（纯函数）
  // ==================================================================

  /// 造一个「就是这一态」的判定结果（`state` 只读这四个 flag，别的一概不参与）。
  ExecutabilityResult at(ExecState s) => switch (s) {
        ExecState.executable => ExecutabilityResult.success,
        ExecState.pending => const ExecutabilityResult(
            executable: false,
            reasons: <String>[],
            pending: true,
            stateWord: '待完成',
          ),
        ExecState.completed => const ExecutabilityResult(
            executable: true,
            reasons: <String>[],
            completed: true,
            stateWord: '已完成',
          ),
        ExecState.blocked => ExecutabilityResult.fail(<String>['未加入联盟']),
      };

  List<String> order(List<DailyTaskInfo> l, Map<String, ExecState> st) =>
      sortDailyByStatus(l, <String, ExecutabilityResult>{
        for (final e in st.entries) e.key: at(e.value),
      }).map((i) => i.type).toList();

  group('dailyStatusRank：可执行 0 / 待完成 1 / 已完成 2 / 不可执行 3', () {
    test('四档各归各位（排序直接读 state，不自己再判 flags）', () {
      expect(dailyStatusRank(at(ExecState.executable)), 0);
      expect(dailyStatusRank(at(ExecState.pending)), 1);
      expect(dailyStatusRank(at(ExecState.completed)), 2);
      expect(dailyStatusRank(at(ExecState.blocked)), 3);
    });

    test('pending 与 reasons 同时成立 → 算「不可执行」档（红），不是待完成档', () {
      const mixed = ExecutabilityResult(
        executable: false,
        reasons: <String>['未加入联盟'],
        pending: true,
        stateWord: '不可执行',
      );
      expect(mixed.state, ExecState.blocked);
      expect(dailyStatusRank(mixed), 3);
    });
  });

  group('ExecutabilityResult.state：单一的四态身份', () {
    test('什么都没成立 → 可执行', () {
      expect(ExecutabilityResult.success.state, ExecState.executable);
    });

    test('completed 与 pending 同时成立 → 已完成（完成压过待完成）', () {
      const e = ExecutabilityResult(
        executable: false,
        reasons: <String>[],
        completed: true,
        pending: true,
        stateWord: '已完成',
      );
      expect(e.state, ExecState.completed);
    });

    test('pending 与 reasons 同时成立 → 不可执行（真门槛压过待完成）', () {
      const e = ExecutabilityResult(
        executable: false,
        reasons: <String>['未购买月卡'],
        pending: true,
        stateWord: '不可执行',
      );
      expect(e.state, ExecState.blocked);
    });

    test('completed + activityBlocked + reasons → 不可执行（活动窗压过完成态）', () {
      const e = ExecutabilityResult(
        executable: false,
        reasons: <String>['活动已结束'],
        completed: true,
        activityBlocked: true,
        stateWord: '不可执行',
      );
      expect(e.state, ExecState.blocked);
    });

    test('只有 completed → 已完成', () {
      const e = ExecutabilityResult(
        executable: true,
        reasons: <String>[],
        completed: true,
        stateWord: '已完成',
      );
      expect(e.state, ExecState.completed);
    });

    test('只有 pending → 待完成', () {
      expect(at(ExecState.pending).state, ExecState.pending);
    });
  });

  group('sortDailyByStatus：可执行 → 待完成 → 已完成 → 不可执行', () {
    test('用户 2026-10-22 的口径：四档各一条，乱序输入按档位排好', () {
      final l = <DailyTaskInfo>[
        info('d_blocked', '不可执行', '丁'),
        info('c_done', '已完成', '丙'),
        info('b_pending', '待完成', '乙'),
        info('a_ok', '可执行', '甲'),
      ];
      expect(
        order(l, {
          'd_blocked': ExecState.blocked,
          'c_done': ExecState.completed,
          'b_pending': ExecState.pending,
          'a_ok': ExecState.executable,
        }),
        <String>['a_ok', 'b_pending', 'c_done', 'd_blocked'],
      );
    });

    test('待完成排在已完成之前（不再把已完成压在待完成上面）', () {
      final l = <DailyTaskInfo>[
        info('done', '已完成', '甲'),
        info('todo', '待完成', '甲'),
      ];
      expect(
        order(l, {'done': ExecState.completed, 'todo': ExecState.pending}),
        <String>['todo', 'done'],
      );
    });

    test('不可执行永远垫底（不再和待完成混成一档）', () {
      final l = <DailyTaskInfo>[
        info('blocked_first', '不可执行', '甲'),
        info('pending', '待完成', '甲'),
        info('blocked_last', '不可执行', '甲'),
      ];
      expect(
        order(l, {
          'blocked_first': ExecState.blocked,
          'pending': ExecState.pending,
          'blocked_last': ExecState.blocked,
        }),
        <String>['pending', 'blocked_first', 'blocked_last'],
        reason: '两档分开；同档内保持原顺序',
      );
    });

    test('同档内保持原顺序（稳定）', () {
      final l = <DailyTaskInfo>[
        info('x', 'X', '甲'),
        info('y', 'Y', '甲'),
        info('z', 'Z', '甲'),
      ];
      expect(
        order(l, {
          'x': ExecState.executable,
          'y': ExecState.executable,
          'z': ExecState.executable,
        }),
        <String>['x', 'y', 'z'],
      );
      // 全部同档时，输入顺序就是输出顺序
      expect(
        order(l, {
          'x': ExecState.blocked,
          'y': ExecState.blocked,
          'z': ExecState.blocked,
        }),
        <String>['x', 'y', 'z'],
      );
    });

    test('空列表不炸', () {
      expect(
        sortDailyByStatus(
            const <DailyTaskInfo>[], const <String, ExecutabilityResult>{}),
        isEmpty,
      );
    });
  });


  // ==================================================================
  // ⑦′ 两级分组（纯函数）
  // ==================================================================
  group('dailyGroupsOf / dailySubsOf：两级分组', () {
    test('一级分组按 kDailyGroups 顺序，只留有任务的组', () {
      final l = <DailyTaskInfo>[
        info('a', 'A', '每日', sub: '每日领取'),
        info('b', 'B', '副本', sub: '其他'),
        info('c', 'C', '每日', sub: 'Buff祝福'),
      ];
      expect(dailyGroupsOf(l), <String>['副本', '每日'],
          reason: '顺序跟 kDailyGroups 走，而不是输入顺序');
    });

    test('二级按 kDailySubs 声明顺序，未声明的按首现顺序补在后面', () {
      final l = <DailyTaskInfo>[
        info('a', 'A', '每日', sub: '每日领取'),
        info('b', 'B', '每日', sub: '任务'),
        info('c', 'C', '每日', sub: 'Buff祝福'),
        info('d', 'D', '每日', sub: '未知子组'),
      ];
      expect(dailySubsOf('每日', l), <String>['每日领取', 'Buff祝福', '任务', '未知子组']);
    });

    test('没有二级的组返回空（如「宠物」）', () {
      final l = <DailyTaskInfo>[info('p', 'P', '宠物')];
      expect(dailySubsOf('宠物', l), isEmpty);
    });

    test('副本：任务 sub 与档位同名（天树王）→ 不重复铺二级', () {
      final l = <DailyTaskInfo>[
        info('d', '刷图', '副本', sub: '其他'),
        info('s', '噩梦天树王', '副本', sub: '天树王'),
      ];
      // 「天树王」档位 tab 已由刷图编辑器承载，任务挂在其下同屏展示
      //（right_pane._content），再铺一个同名小片会出现两个「天树王」tab。
      expect(
        dailySubsOf('副本', l, tierNames: <String>['十殿', '天树王']),
        <String>['其他'],
      );
      // 不传 tierNames（其它调用方 / 老行为）→ 原样返回。
      expect(dailySubsOf('副本', l), <String>['其他', '天树王']);
    });

    test('位置标签：有二级给「一级 · 二级」，没有只给一级', () {
      expect(dailyGroupLabel(info('a', 'A', '每日', sub: '每日领取')), '每日 · 每日领取');
      expect(dailyGroupLabel(info('b', 'B', '宠物')), '宠物');
    });
  });

  // ==================================================================
  // ⑧ 搜索匹配（纯函数）
  // ==================================================================
  group('matchDailyTasks：任务名 / 一级分组 / 二级分组 / 说明', () {
    final l = <DailyTaskInfo>[
      info('union_devote', '联盟贡献', '每日', sub: '社交', description: '进行联盟捐献'),
      info('apprentice_data', '师徒学艺', '每日', sub: '社交', description: '向师父学习技艺'),
      info('dungeon_run', '刷图', '副本', description: '模拟通关单人副本'),
    ];

    test('空关键词 / 全空白 → 不显示结果', () {
      expect(matchDailyTasks(l, ''), isEmpty);
      expect(matchDailyTasks(l, '   '), isEmpty);
    });

    test('按任务名命中', () {
      expect(matchDailyTasks(l, '联盟').map((i) => i.type), <String>['union_devote']);
      expect(matchDailyTasks(l, '刷图').map((i) => i.type), <String>['dungeon_run']);
    });

    test('按一级 / 二级分组命中', () {
      expect(matchDailyTasks(l, '社交').map((i) => i.type).toList(),
          <String>['union_devote', 'apprentice_data']);
      expect(matchDailyTasks(l, '副本').map((i) => i.type), <String>['dungeon_run']);
    });

    test('按说明命中', () {
      expect(matchDailyTasks(l, '捐献').map((i) => i.type), <String>['union_devote']);
      expect(matchDailyTasks(l, '模拟通关').map((i) => i.type), <String>['dungeon_run']);
    });

    test('大小写不敏感；查不到就是空', () {
      expect(matchDailyTasks(l, ' 联盟 ').map((i) => i.type), <String>['union_devote']);
      expect(matchDailyTasks(l, '不存在的任务'), isEmpty);
    });
  });

  // ==================================================================
  // ⑧ 搜索入口 + 结果浮层 + 跳转（真 Shell）
  // ==================================================================
  group('日常搜索：入口嵌在 L1 行里，结果浮层，点结果跳到该任务所在分组', () {
    Finder searchToggle() =>
        find.byKey(const ValueKey<String>('daily-search-toggle'));
    Finder searchField() => find.byKey(const ValueKey<String>('daily-search'));

    /// 当前 L1（顶层 TabBar）选中的下标。
    int l1Index(WidgetTester tester) =>
        tester.widget<TabBar>(find.byType(TabBar)).controller!.index;

    testWidgets('默认收起为小图标、嵌在 L1 行右侧（不占页面顶部一整行）',
        (tester) async {
      final rt = await buildRuntime(tester);
      await pumpDaily(tester, rt);

      // 默认只有一个小图标，输入框根本不占垂直高度（旧版是顶部整行 TextField）。
      expect(searchToggle(), findsOneWidget);
      expect(searchField(), findsNothing,
          reason: '默认收起 —— 不再吃页面顶部一整行');

      // 与 TabBar 同一行、且在 TabBar 右侧 —— 说明它嵌进了 L1 行，不是挂最上面。
      final tb = tester.getRect(find.byType(TabBar));
      final tr = tester.getRect(searchToggle());
      expect(tr.left, greaterThanOrEqualTo(tb.right - 1),
          reason: '搜索入口应在 TabBar 右侧');
      expect(tr.center.dy, greaterThanOrEqualTo(tb.top));
      expect(tr.center.dy, lessThanOrEqualTo(tb.bottom));

      // 点开 → 就地展开一个窄输入框，仍在 L1 行里。
      await tester.tap(searchToggle());
      await tester.pumpAndSettle();
      expect(searchField(), findsOneWidget);
      expect(tester.getSize(searchField()).width, lessThanOrEqualTo(200),
          reason: '展开的是窄输入框，不是通栏');
      final fr = tester.getRect(searchField());
      expect(fr.center.dy, greaterThanOrEqualTo(tb.top));
      expect(fr.center.dy, lessThanOrEqualTo(tb.bottom));

      // 清空 → 收起（把空间还给 L1 行）。
      await tester.enterText(searchField(), '联盟');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('daily-hit-union_devote')),
          findsOneWidget);
      await tester.tap(find.byTooltip('清除'));
      await tester.pumpAndSettle();
      expect(searchField(), findsNothing, reason: '清空后收起');
      expect(find.byKey(const ValueKey<String>('daily-hit-union_devote')),
          findsNothing);
    });

    testWidgets('输入任务名出结果；点结果跳到它所在的一级组 + 二级', (tester) async {
      final rt = await buildRuntime(tester);
      await pumpDaily(tester, rt);

      // 初始停在第一个一级组「副本」。
      expect(l1Index(tester), 0);

      await tester.tap(searchToggle());
      await tester.pumpAndSettle();
      final field = searchField();
      expect(field, findsOneWidget);

      // 搜全名：只搜「联盟」会同时命中「联盟贡献」和「联盟药园」两条。
      await tester.enterText(field, '联盟贡献');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('daily-hit-union_devote')),
          findsOneWidget);
      // 结果副标题 = 「一级 · 二级」。
      expect(find.text('每日 · 社交'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('daily-hit-union_devote')));
      await tester.pumpAndSettle();

      // 跳到一级组「每日」+ 二级「社交」，并列出该任务。
      // 「全部」前置占 0 位，真实分组在 TabController 里的下标 = kDailyGroups 下标 +1。
      expect(l1Index(tester), kDailyGroups.indexOf('每日') + 1,
          reason: '联盟贡献在「每日 · 社交」里');
      expect(find.byKey(const ValueKey<String>('daily-task-row-union_devote')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('daily-hit-union_devote')),
          findsNothing, reason: '跳完要收掉结果列表');
    });

    testWidgets('搜「刷图」→ 点结果回到「副本」；搜不到时给一句空状态', (tester) async {
      final rt = await buildRuntime(tester);
      await pumpDaily(tester, rt);

      // 先跳到「每日·社交」，再用搜索跳回「副本」。
      await tester.tap(find.text('每日').first);
      await tester.pumpAndSettle();
      expect(l1Index(tester), kDailyGroups.indexOf('每日') + 1);

      await tester.tap(searchToggle());
      await tester.pumpAndSettle();
      await tester.enterText(searchField(), '噩梦');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('daily-hit-dungeon_nightmare')));
      await tester.pumpAndSettle();
      expect(l1Index(tester), kDailyGroups.indexOf('副本') + 1);

      // 重新展开再搜：搜不到 → 空状态（不是一片空白）
      await tester.tap(searchToggle());
      await tester.pumpAndSettle();
      await tester.enterText(searchField(), '不存在的任务名');
      await tester.pumpAndSettle();
      expect(find.textContaining('没有匹配'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('411dp 竖屏：展开搜索框不溢出', (tester) async {
      final rt = await buildRuntime(tester);
      await pumpDaily(tester, rt, size: const Size(411, 914));

      await tester.tap(searchToggle());
      await tester.pumpAndSettle();
      await tester.enterText(searchField(), '联盟');
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: '411dp 展开搜索不应溢出');
      expect(find.byKey(const ValueKey<String>('daily-hit-union_devote')),
          findsOneWidget);
    });
  });
}

/// 构造一个已就绪（hotTablesReady=true）的 GameInfoService：写一张占位 bundle。
/// 顶层函数（避免在 runAsync 闭包里引用类方法的解析问题）。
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

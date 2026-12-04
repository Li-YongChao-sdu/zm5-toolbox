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
import 'package:zm5/domain/panel_facts.dart';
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
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/pages/daily_page.dart';
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/daily/list_pane.dart';
import 'package:zm5/ui/widgets/daily/right_pane.dart';
import 'package:zm5/ui/widgets/daily/step_list.dart';
import 'package:zm5/ui/widgets/zm5_switch.dart';

/// 日常页新交互：两级分组（L1 TabBar + L2 小片）+ 行内「增加 / 运行」
/// + 方案步骤摘要 chip + `⋮`。
void main() {
  late Directory tmp;

  /// 顶层（L1）分组 tab。
  Finder l1Tab(String name) =>
      find.descendant(of: find.byType(TabBar), matching: find.text(name));

  /// 二级（L2）小片选择器里的一项。
  Finder l2Chip(String name) => find.descendant(
      of: find.byKey(const ValueKey<String>('daily-sub-row')),
      matching: find.text(name));

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_daily'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  /// 整档：在联盟里（`league.leagueId` 非空）→「联盟贡献」可执行
  /// （否则被 `inUnion` 挡）。
  const slotInfo = <String, Object?>{
    'league': <String, Object?>{'leagueId': '1'},
  };

  Account withSlot({List<PlanStep> steps = const <PlanStep>[]}) => Account(
        id: 'acc1',
        label: '主号',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: [
          SlotInfo(
            index: 0,
            status: 1,
            roleName: '悟空',
            roleLevel: 30,
            plans: [
              SlotPlan(
                id: SlotInfo.defaultPlanId,
                name: '默认方案',
                steps: List<PlanStep>.of(steps),
              ),
            ],
          ),
        ],
      );

  /// **天树王档测试用的最小配置表**：`DungeonHelper` type 4 一行 + 对应 `Dungeon` 行
  /// → 右栏「副本」出现「天树王」档位（里面的关卡表才挂得上噩梦天树王任务行）。
  Object? Function(String) skyTreeTables() => (t) => switch (t) {
        'Dungeon' => <String, Object?>{
            '700101': <String, Object?>{
              'id': 700101,
              'name': '天树王·小树苗',
              'difficult': 3,
              'isShowList': 0,
            },
          },
        'DungeonHelper' => <String, Object?>{
            '700101': <String, Object?>{
              'id': 700101,
              'type': 4,
              'shareDailyDungeonId': '-1',
            },
          },
        _ => null,
      };

  Future<AppRuntime> buildRuntime(WidgetTester tester,
      {Object? Function(String)? tables,
      List<PlanStep> steps = const <PlanStep>[]}) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      await repos.putAccount(withSlot(steps: steps));
      final accounts =
          AccountService(repos: repos, log: log, snapshots: SnapshotService());
      final registry = SessionRegistry(
        connector: (Account a, {bool freshLogin = false}) async =>
            throw StateError('widget test 不碰网络'),
        log: log,
      );
      // 可执行性读**会话存档镜像**（存档的唯一权威源 §0.3）：整档喂进镜像；
      // 不再写 `SlotInfo.info` 副本（2026-10-17 收口）。
      registry.saveState('acc1').enter(0, <String, Object?>{
        'code': 200,
        'info': slotInfo,
      });
      final runs = RunService(
        repos: repos,
        settings: settings,
        accounts: accounts,
        snapshots: SnapshotService(),
        log: log,
        events: events,
        clock: const SystemClock(),
        guard: GuardRules.empty,
        registry: registry,
      );
      // 总是构造 gameInfo：把要喂的 hotTables 写成**在线快照 bundle**（模拟已下载，
      // 新方案 hotTables 只从 bundle 读），generatedTables 走 baseline。
      final giStore = GameInfoStore(
        '${tmp.path}${Platform.pathSeparator}gameinfo',
        tmpDir: '${tmp.path}${Platform.pathSeparator}tmp',
      );
      final hot = <String, Object?>{
        if (tables != null)
          for (final n in Cg1Bundle.hotTables)
            if (tables(n) is Map<String, Object?>) n: tables(n)!,
      };
      // 不依赖配置内容的用例：放一张空占位表，让 hotTablesReady=true（结构照常渲染）。
      if (hot.isEmpty) hot['FunctionOpen'] = <String, Object?>{};
      await giStore.writeLatest(
        state: GameInfoState(
          version: '4750',
          display: 'V47.5',
          resourceDate: '20261008',
          swfName: 'v4750.swf',
          fetchedAt: DateTime(2026, 10, 12),
        ),
        tables: hot,
      );
      final gameInfo = GameInfoService(
        store: giStore,
        source: GameInfoSource(),
        log: log,
        clock: const SystemClock(),
        baseline: (name) async {
          final v = tables?.call(name);
          return v is Map<String, Object?> ? v : <String, Object?>{};
        },
      );
      await gameInfo.init();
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
        runs: runs,
        registry: registry,
        dataDir: tmp.path,
        functionOpenCatalog: FunctionOpenCatalog(),
        executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
        gameInfo: gameInfo,
      );
    });
    return rt;
  }

  Future<void> pumpShell(WidgetTester tester, AppRuntime rt,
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
    // 日常页读「全局当前账号·当前存档」——默认取第一个账号的第一个占用档。
    final c = ProviderScope.containerOf(tester.element(find.byType(Shell)),
        listen: false);
    final accs = c.read(accountsProvider);
    if (accs.isNotEmpty) {
      c.read(workspaceProvider.notifier).setAccount(accs.first.id);
      final occ = accs.first.slots.where((s) => s.occupied);
      if (occ.isNotEmpty && rt.registry.enteredSlot(accs.first.id) == null) {
        // 「当前档」= 会话里进入的档 → 直接进档（与生产 `enterSlot` 等价）。
        rt.registry.saveState(accs.first.id).enter(
          occ.first.index,
          const <String, Object?>{'info': <String, Object?>{}},
        );
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  // 用户 2026-10-17 报的「UI 刷新不及时」的**端到端**回归：一条只改「面板事实」的
  // 回包（领邮件）必须让**当前这一屏**当场重算 —— 旧写法里这一路压根不进通知账本，
  // 领完还显示「可执行」，要等下一次别的动作才被"顺带"刷新。
  testWidgets('端到端：领邮件后邮件任务状态当场由「可执行」翻成「不可执行」', (tester) async {
    final rt = await buildRuntime(tester);
    // 进档后补拉到的邮件面板事实（生产里是 `slot_ops.enterSlot` 那一步做的）。
    rt.registry.saveState('acc1').setPanelFacts(PanelFacts()
      ..mail = <String, Object?>{
        'mails': <Object?>[
          {'id': 7, 'subType': 'item'},
        ],
      });

    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();
    // 邮件在「每日 · 每日领取」里。
    await tester.tap(l1Tab('每日'));
    await tester.pumpAndSettle();
    await tester.tap(l2Chip('每日领取'));
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey<String>('daily-task-row-mail'));
    // 列表懒构建：先把邮件这一行滚进视口（每次断言前都滚一次 —— 重算后列表
    // 可能回到顶部，不在视口里的行会被回收，找不到）。
    Future<void> showRow() => tester.scrollUntilVisible(row, 120,
        scrollable: find.descendant(
            of: find.byKey(const ValueKey<String>('daily-task-list')),
            matching: find.byType(Scrollable)));
    Future<List<String?>> rowTexts() async => tester
        .widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)))
        .map((t) => t.data)
        .toList();

    await showRow();
    expect(find.textContaining('有 1 封待领'), findsOneWidget,
        reason: '有附件邮件 → 邮件任务标「可执行」');

    // 领邮件：官方 `MailManager.removeData(mailId)` —— 回包里**没有任何 info 增量**。
    rt.registry.saveState('acc1').applyResponse(
        'scene.mailHandler.getAndRemoveMail',
        <String, Object?>{'code': 200, 'mailId': 7});
    await tester.pumpAndSettle();

    await showRow();
    expect(find.textContaining('无邮件可领'), findsOneWidget,
        reason: '只动面板事实也必须让这一屏当场重算（旧写法一条通知都不发）；'
            '邮件行当前文本 = ${await rowTexts()}');
    expect(find.textContaining('有 1 封待领'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('日常页：两级分组 + 增加弹窗「加入方案」→ 步骤出现摘要 chip', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);

    await tester.tap(find.text('日常'));
    await tester.pump(const Duration(milliseconds: 50));

    // 右栏顶层（L1）分组：副本 / 竞技 / 宠物 / 活动 / 每日 / 操作。
    expect(l1Tab('副本'), findsOneWidget);
    expect(l1Tab('竞技'), findsOneWidget);
    expect(l1Tab('宠物'), findsOneWidget);

    // 到「每日 · 社交」→ 任务表里出现「联盟贡献」。
    await tester.tap(l1Tab('每日'));
    await tester.pumpAndSettle();
    await tester.tap(l2Chip('社交'));
    await tester.pumpAndSettle();
    expect(find.text('联盟贡献'), findsWidgets);

    // 联盟贡献只剩灵魂档、没有可配参数 → 点「加入方案」直接写进方案，不再弹窗。
    await tester
        .tap(find.byKey(const ValueKey<String>('daily-task-add-union_devote')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('联盟贡献 · 加入方案'), findsNothing);
    expect(find.text('联盟贡献'), findsWidgets, reason: '方案里出现该步骤');
    expect(find.text('默认'), findsWidgets, reason: '没有参数 → 摘要「默认」');

    // 表头运行已收成定时右边的小图标，不再有大号「运行本方案」。
    expect(find.byKey(const ValueKey<String>('plan-run')), findsOneWidget);
    expect(find.text('运行本方案'), findsNothing);

    // 方案步骤行 = 拖拽手柄 + 移除图标；没有参数可配 → 不显示配置按钮。
    expect(find.byIcon(Icons.more_vert), findsNothing);
    expect(find.byIcon(Icons.drag_indicator), findsWidgets);
    expect(
      find.byKey(const ValueKey<String>('plan-step-params-0')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('plan-step-remove-0')),
      findsOneWidget,
    );
    expect(find.byTooltip('移除'), findsOneWidget);
  });

  testWidgets('候领任务现在能领：点运行也先弹后台确认框', (tester) async {
    final rt = await buildRuntime(tester);
    // 给每日任务一份可执行状态；这样「永久时装」是 waitClaim 且现在能领。
    rt.registry.saveState('acc1').enter(0, <String, Object?>{
      'code': 200,
      'info': <String, Object?>{
        'dailyTaskSpecial': <String, Object?>{},
      },
    });
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(l1Tab('活动'));
    await tester.pumpAndSettle();
    await tester.tap(l2Chip('新手福利'));
    await tester.pumpAndSettle();

    final run = find.byKey(
      const ValueKey<String>('daily-task-run-daily_task_gift'),
    );
    expect(tester.widget<IconButton>(run).onPressed, isNotNull);
    await tester.tap(run);
    await tester.pump(const Duration(milliseconds: 50));

    // 「现在能领」不再跳过弹框：这一趟未必领得完（后面还有要到时间的档位），
    // 所以只要按钮能点，就先问一次要不要后台继续。
    expect(find.text('永久时装 · 本次运行'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('auto-continue')),
      findsOneWidget,
    );
  });

  testWidgets('无参数候领任务：加入时弹配置框，后台开关默认关、不直接入后台', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(l1Tab('活动'));
    await tester.pumpAndSettle();
    await tester.tap(l2Chip('新手福利'));
    await tester.pumpAndSettle();

    final add = find.byKey(
      const ValueKey<String>('daily-task-add-daily_task_gift'),
    );
    expect(add, findsOneWidget);
    await tester.tap(add);
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('永久时装 · 加入方案'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('auto-continue')),
      findsOneWidget,
    );
    // 不碰开关直接点「加入」：默认关，步骤记下 false，也不进后台队列。
    await tester.tap(find.text('加入'));
    await tester.pump(const Duration(milliseconds: 50));

    final plan = rt.repos.account('acc1')!.slots.first.plans.first;
    expect(plan.steps.first.taskType, 'daily_task_gift');
    expect(plan.steps.first.autoContinue, isFalse);

    // 加入方案不等于直接进后台：后台队列里此时没有这条任务。
    expect(
      rt.background.queueItems.where(
        (q) => q.taskType == 'daily_task_gift',
      ),
      isEmpty,
    );

    // 方案里的配置按钮读已保存的设定值：开关应为 false。
    await tester.tap(
      find.byKey(const ValueKey<String>('plan-step-params-0')),
    );
    await tester.pump(const Duration(milliseconds: 50));
    // 后台开关现在是简洁版开关（文案在开关里），不再是整行的 SwitchListTile。
    final swFinder = find.ancestor(
      of: find.byKey(const ValueKey<String>('auto-continue')),
      matching: find.byType(Zm5SlimToggle),
    );
    var sw = tester.widget<Zm5SlimToggle>(swFinder);
    expect(sw.value, isFalse);

    // 手动打开开关：弹窗内开关当场翻成 true（保存后的写回走真实文件 IO，
    // widget 测试的 fakeAsync 等不到，写回逻辑由 background_service_test 覆盖）。
    await tester.tap(find.byKey(const ValueKey<String>('auto-continue')));
    await tester.pumpAndSettle();
    sw = tester.widget<Zm5SlimToggle>(swFinder);
    expect(sw.value, isTrue);
  });

  testWidgets('勾了后台开关再加入：步骤记下 true，但仍不立即进后台队列',
      (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(l1Tab('活动'));
    await tester.pumpAndSettle();
    await tester.tap(l2Chip('新手福利'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('daily-task-add-daily_task_gift')),
    );
    await tester.pump(const Duration(milliseconds: 50));

    // 先把后台开关打开，再点加入。
    await tester.tap(find.byKey(const ValueKey<String>('auto-continue')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入'));
    await tester.pump(const Duration(milliseconds: 50));

    // 步骤记住了「要后台继续」，但加入当下不进队列——要等方案执行到它、没跑完才入队。
    final plan = rt.repos.account('acc1')!.slots.first.plans.first;
    expect(plan.steps.first.autoContinue, isTrue);
    expect(
      rt.background.queueItems
          .where((q) => q.taskType == 'daily_task_gift'),
      isEmpty,
    );
  });

  testWidgets('日常页：活动任务在「活动 · 活动玩法」里（不在「福利」里）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(l1Tab('活动'));
    await tester.pumpAndSettle();
    await tester.tap(l2Chip('活动玩法'));
    await tester.pumpAndSettle();

    // 二级分组下的任务表里能看到任务名。
    expect(find.text('登高采菊'), findsWidgets);

    // 它**不在**每日里（活动与每日分开）。
    await tester.tap(l1Tab('每日'));
    await tester.pumpAndSettle();
    await tester.tap(l2Chip('每日领取'));
    await tester.pumpAndSettle();
    expect(find.text('登高采菊'), findsNothing);
  });

  // ------------------------------------------------------------ 左右滑切 tab
  //
  // 用户 2026-10-19：手机上要能左右滑切换 tab（不用去点顶部那排小字）。

  testWidgets('411x914：内容区左滑切到下一个 tab；右滑回上一个', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt, size: const Size(411, 914));
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();

    int groupIndex() =>
        tester.widget<TabBar>(find.byType(TabBar).first).controller!.index;

    // 「宠物」不分二级 → 左滑一格必然跨到下一个一级分组，断言确定。
    await tester.tap(l1Tab('宠物'));
    await tester.pumpAndSettle();
    final at = groupIndex();

    final pane = tester.getRect(find.byType(DailyRightPane));
    // 从内容区（避开顶部两行 tab）往左拖。日志是**停靠**在内容区底部的
    // （用户 2026-10-30），不盖内容、也不吃页面手势，所以从下部起手也安全。
    await tester.dragFrom(
      Offset(pane.center.dx, pane.bottom - 60),
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    expect(groupIndex(), at + 1, reason: '左滑 = 下一个 tab');

    await tester.dragFrom(
      Offset(pane.center.dx, pane.bottom - 60),
      const Offset(120, 0),
    );
    await tester.pumpAndSettle();
    expect(groupIndex(), at, reason: '右滑 = 上一个 tab');
    expect(tester.takeException(), isNull);
  });

  // ---------------------------------------------------------------- 搜索入口
  //
  // 用户 2026-10-14：搜索框弹出后没有叉号 → 展开后关不掉，只能自己敲键盘再删光。
  // 现在**刚展开就带叉号**，点它 = 清空关键词 + 收起入口（回到小图标状态）。

  testWidgets('日常页：搜索框一展开就有叉号；点它清空关键词并收起入口', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey<String>('daily-search-toggle'));
    final field = find.byKey(const ValueKey<String>('daily-search'));
    final clear = find.byKey(const ValueKey<String>('daily-search-clear'));
    expect(toggle, findsOneWidget);
    expect(field, findsNothing);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(field, findsOneWidget);
    expect(clear, findsOneWidget, reason: '刚展开（还没打字）就必须有关闭用的叉号，否则关不掉搜索入口');

    // 打完字、有结果浮层时，叉号仍在 → 一键清空。
    await tester.enterText(field, '联盟');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('daily-hit-union_devote')),
        findsOneWidget);
    expect(clear, findsOneWidget);

    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('daily-hit-union_devote')),
        findsNothing,
        reason: '点叉 = 清空关键词，结果浮层随之消失');
    expect(field, findsNothing, reason: '点叉同时收起搜索入口（回到小图标状态）');
    expect(toggle, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // 展开搜索框**不得把 tab 行顶高**（用户 2026-10-14）。
  //
  // 与 `dungeon_editor.dart` 的关卡表头同一个毛病：输入框一插进来整行变高，
  // 上面的分隔线与下面的列表都被顶开。日常页这边把整行钉成固定高度
  // （`daily-tab-head`，= `Tab` 的 28 + 2px 指示条），输入框自己压进这 30px 里。
  testWidgets('日常页：展开搜索框不改变 tab 行高度（不再撑高整行）', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();

    final head = find.byKey(const ValueKey<String>('daily-tab-head'));
    expect(head, findsOneWidget);
    final collapse = tester.getSize(head);
    expect(collapse.height, tester.getSize(find.byType(TabBar)).height,
        reason: '收起态：整行应与 tab 自身等高，搜索入口不占额外高度');

    await tester.tap(find.byKey(const ValueKey<String>('daily-search-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('daily-search')), findsOneWidget);
    expect(tester.getSize(head).height, collapse.height,
        reason: '展开搜索框不应把 tab 行顶高');
    expect(tester.takeException(), isNull);
  });

  // 与账号页「添加账号」同一病根（2026-10-12 安卓模拟器实测崩溃链的第 2 处）：
  // `await showDialog` 返回时关闭过渡还在播，此时 dispose controller 会把
  // element tree 打坏（Tried to build dirty widget in the wrong build scope）。
  testWidgets('新建方案：保存后的关闭动画期间不得再碰已销毁的 controller', (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pump(const Duration(milliseconds: 50));

    // 安卓特有前置：输入框有焦点 → 软键盘弹出。
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();

    // 「新建方案」现为顶栏 + 图标（key = plan-new），直接点它。
    await tester.tap(find.byKey(const ValueKey<String>('plan-new')));
    await tester.pumpAndSettle();
    // 精确到**对话框里**那个输入框：日常页顶部现在也有一个搜索框，
    // 直接 `find.byType(TextField)` 会命中两个（Too many elements）。
    await tester.enterText(
      find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField)),
      '崩溃复现方案',
    );

    await tester.tap(find.text('创建'));
    await tester.pump(); // pop 生效 → 实现里立刻 dispose

    // 关闭过渡仍在播时软键盘收起 → MediaQuery 变化 → 整树重建 → 命中已销毁 controller。
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull,
        reason: '关闭动画仍在播放时 dispose controller，会把 element tree 打坏');

    await tester.pumpAndSettle();
    expect(find.text('崩溃复现方案'), findsOneWidget, reason: '方案确实建出来了');
  });

  // ------------------------------------------------- 方案：重命名 / 删到 0 个
  // 方案级「重命名 / 删除」挂在**方案下拉每个 item 的行尾图标**上
  // （用户 2026-10-31：弹出菜单里直接管方案，不用先选中）。

  testWidgets('日常页：方案下拉 item 行尾可重命名（点图标弹改名框，不切当前方案）',
      (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pump(const Duration(milliseconds: 50));

    // 先建出第二个方案，让下拉里有两项可挑（newPlan 会自动切到新方案，
    // 所以建完先切回「默认方案」，保证点的是**别的**方案的行尾图标）。
    await tester.tap(find.byKey(const ValueKey<String>('plan-new')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField)),
      '二号方案',
    );
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('plan-selector')));
    await tester.pumpAndSettle();
    // 菜单打开时触发框 + 菜单项同文字会命中两个，用 .last 点菜单里那一个。
    await tester.tap(find.text('默认方案').last);
    await tester.pumpAndSettle();

    // 展开下拉：两项各挂一个「重命名方案」图标。
    await tester.tap(find.byKey(const ValueKey<String>('plan-selector')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('重命名方案'), findsNWidgets(2));
    expect(find.byTooltip('删除方案'), findsNWidgets(2));

    // 点**第二项**（二号方案）的铅笔 → 只弹改名框，不切当前方案。
    await tester.tap(find.byTooltip('重命名方案').last);
    await tester.pumpAndSettle();
    expect(find.text('重命名方案'), findsOneWidget, reason: '改名框标题');
    await tester.enterText(
      find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField)),
      '改名方案',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    // 当前方案仍是「默认方案」（点行尾图标 ≠ 选中那一项）。
    expect(find.text('默认方案'), findsOneWidget);
    // 重新展开下拉：第二项已显示新名。
    await tester.tap(find.byKey(const ValueKey<String>('plan-selector')));
    await tester.pumpAndSettle();
    expect(find.text('改名方案'), findsOneWidget);
    // 收菜单：点菜单里那一个「默认方案」（触发框里还有同文字的一份，用 .last）。
    await tester.tap(find.text('默认方案').last);
    await tester.pumpAndSettle();
  });

  testWidgets('日常页：方案下拉 item 行尾可删除（确认框后方案消失）',
      (tester) async {
    final rt = await buildRuntime(tester);
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pump(const Duration(milliseconds: 50));

    // 建出第二个方案再删它（默认方案得留着跑后面的页面；
    // newPlan 会自动切到新方案 → 建完先切回「默认方案」）。
    await tester.tap(find.byKey(const ValueKey<String>('plan-new')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField)),
      '二号方案',
    );
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('plan-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认方案').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('plan-selector')));
    await tester.pumpAndSettle();
    // 点第二项的垃圾桶 → 确认框 → 删除。
    await tester.tap(find.byTooltip('删除方案').last);
    await tester.pumpAndSettle();
    expect(find.text('删除方案「二号方案」？'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    // 菜单已关：触发框只显示「默认方案」这一项。
    expect(find.text('默认方案'), findsOneWidget);
    // 重新展开下拉：那一项没了，当前方案没被动过（触发框 + 菜单项共两处）。
    await tester.tap(find.byKey(const ValueKey<String>('plan-selector')));
    await tester.pumpAndSettle();
    expect(find.text('二号方案'), findsNothing);
    expect(find.text('默认方案'), findsNWidgets(2));
    await tester.tap(find.text('默认方案').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  // 第 4 态「待完成」（黄，沙漏）：芯片配色 + 图标直接可见（不靠整页跑起来）。
  testWidgets('状态芯片：待完成 = 黄底沙漏（非红/禁行、非蓝/对勾）', (tester) async {
    const pending = ExecutabilityResult(
      executable: false,
      reasons: <String>[],
      pending: true,
      stateWord: '待完成',
      suffix: '活跃度还差 20 点',
    );
    late Zm5Colors zc;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (ctx) {
            zc = ctx.zc;
            return const Scaffold(
              body: Center(child: StatusChip(eval: pending)),
            );
          },
        ),
      ),
    );
    expect(find.byIcon(Icons.hourglass_empty), findsOneWidget);
    expect(find.byIcon(Icons.block), findsNothing,
        reason: '待完成不是「不可执行」，不该用禁行图标');
    expect(find.byIcon(Icons.check_circle), findsNothing,
        reason: '待完成不是「已完成」，不该用对勾');
    final text = tester.widget<Text>(find.text('待完成 · 活跃度还差 20 点'));
    expect(text.style!.color, zc.warn, reason: '待完成用黄色（zc.warn）');
  });

  // 用户 2026-10-22 报的问题：`pending` 与 `reasons` 同时成立时，文案是红色的
  // 「不可执行」，芯片却还是黄色沙漏 —— 现在配色统一听 `eval.state`。
  testWidgets('状态芯片：pending 与 reasons 同时成立 → 红色禁行（跟状态词一致）',
      (tester) async {
    const mixed = ExecutabilityResult(
      executable: false,
      reasons: <String>['未加入联盟'],
      pending: true,
      stateWord: '不可执行',
      suffix: '未加入联盟',
    );
    late Zm5Colors zc;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (ctx) {
            zc = ctx.zc;
            return const Scaffold(
              body: Center(child: StatusChip(eval: mixed)),
            );
          },
        ),
      ),
    );
    expect(mixed.state, ExecState.blocked, reason: '真门槛压过待完成');
    expect(find.byIcon(Icons.block), findsOneWidget, reason: '不可执行 = 禁行');
    expect(find.byIcon(Icons.hourglass_empty), findsNothing,
        reason: '不能再画黄色沙漏（文案说的是「不可执行」）');
    final text = tester.widget<Text>(find.text('不可执行 · 未加入联盟'));
    expect(text.style!.color, zc.danger, reason: '配色与状态词同源');
  });

  // 2026-11-03 重构：「副本」组没有二级 tab —— 每个刷图项（含噩梦天树王 sky_tree
  // 这类独立任务）都是同一张表里的一行（名字 + 状态 + 行内 +/▶）。
  testWidgets('副本组一张表：「噩梦天树王」是一行；点 ▶ 触发运行', (tester) async {
    final rt = await buildRuntime(tester, tables: skyTreeTables());
    // 前置关 700301 已通关（否则 SkyTreeRule 判「需先通关…」，▶ 会置灰）。
    rt.registry.saveState('acc1').enter(0, <String, Object?>{
      'info': <String, Object?>{
        'league': slotInfo['league'],
        'dungeon': <String, Object?>{
          '700301': <String, Object?>{'passNum': 1},
        },
      },
    });
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();
    await tester.tap(l1Tab('副本'));
    await tester.pumpAndSettle();

    // 没有二级 tab 了（旧档位小片已拆）。
    expect(find.byKey(const ValueKey<String>('daily-sub-row')), findsNothing);
    // 表内行：名字 + 行内按钮（▶ 可用 = 可执行）。
    expect(find.text('噩梦天树王'), findsOneWidget);
    final runBtn =
        find.byKey(const ValueKey<String>('daily-task-run-sky_tree'));
    expect(runBtn, findsOneWidget);
    expect(tester.widget<IconButton>(runBtn).onPressed, isNotNull);

    // 点 ▶ → 触发运行：该任务带参数（times / 单局时长…）→ 先弹参数弹窗。
    await tester.tap(runBtn);
    await tester.pumpAndSettle();
    expect(find.text('噩梦天树王 · 本次运行'), findsOneWidget,
        reason: '运行入口通到 `_runTask`（它自带参数弹窗）');
    expect(tester.takeException(), isNull);
  });

  // ------------------------------------------------- 任务配置 / 方案配置分离
  //
  // 用户 2026-10-24 拍板：
  // * **右侧任务库 + 单独运行 = 任务默认值** —— 不看方案里存了什么；
  // * **左侧方案清单 + 方案编辑 = 这一步落盘的参数**。

  testWidgets('方案清单：每一步用自己那份 stepParams 生成上下文', (tester) async {
    final rt = await buildRuntime(tester);
    final plan = SlotPlan(
      id: 'plan:param-split',
      name: '参数分离方案',
      steps: <PlanStep>[
        PlanStep(
          taskType: 'dungeon_run',
          params: <String, Object?>{'mid': 700101, 'times': 2},
        ),
        PlanStep(
          taskType: 'dungeon_run',
          params: <String, Object?>{'mid': 700102, 'times': 3},
        ),
      ],
    );
    final slot = SlotInfo(
      index: 0,
      status: 1,
      roleName: '悟空',
      roleLevel: 30,
      plans: <SlotPlan>[plan],
    );

    // 记录每一步实际拿到的参数 —— 断言「是自己的，不是空的、也不是上一步的」。
    final seen = <Map<String, Object?>>[];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: DailyStepList(
            account: withSlot(),
            slot: slot,
            plan: plan,
            engine: rt.executabilityEngine,
            runtime: rt,
            revision: 'test',
            contextForStep: (params) {
              seen.add(params);
              return rt.registry.saveState('acc1').buildContext(
                    slotInfo: slot,
                    catalog: rt.functionOpenCatalog,
                    hasStudent: false,
                    stepParams: params,
                  );
            },
            onReorder: (_, _) {},
            onRemoveStep: (_) {},
            onOpenParamDialog: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(seen, isNotEmpty, reason: '每步都要按自己的参数生成上下文');
    // 列表懒构建可能重算，次数不固定；关键是**只出现这两份参数**，没有空 Map /
    // 也不存在「第二步拿到第一步参数」的串味。
    for (final p in seen) {
      expect(
        identical(p, plan.steps[0].params) ||
            identical(p, plan.steps[1].params),
        isTrue,
        reason: '传给 contextForStep 的必须是某一步自己的 params（实际：$p）',
      );
    }
    expect(seen.any((p) => identical(p, plan.steps[0].params)), isTrue);
    expect(seen.any((p) => identical(p, plan.steps[1].params)), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('右侧任务库：不读方案里存的 stepParams / stepParamsByType', (tester) async {
    final configuredWish = <String, Object?>{'priority': 2};
    final configuredPet = <String, Object?>{
      'petCollect': <Object?>[],
    };
    final rt = await buildRuntime(
      tester,
      steps: <PlanStep>[
        PlanStep(taskType: 'wish_pool', params: configuredWish),
        PlanStep(taskType: 'pet_collect', params: configuredPet),
        PlanStep(
          taskType: 'dungeon_run',
          params: <String, Object?>{'mid': 700101, 'times': 1},
        ),
      ],
    );
    await pumpShell(tester, rt);
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();

    // 方案里确实配了值（否则「ctx 为空」不能说明任何事）。
    final plan = rt.repos.account('acc1')!.slots.first.plans.first;
    expect(plan.steps, hasLength(3));
    expect(plan.steps.first.params, isNotEmpty);

    // 任务库上下文：显式任务库态，**不带任何方案配置**。
    final right = tester.widget<DailyRightPane>(find.byType(DailyRightPane));
    expect(right.ctx.taskCatalog, isTrue);
    expect(right.ctx.stepParams, isEmpty,
        reason: '任务库 = 任务默认值，不看方案里存的刷图 / 镇妖塔 / 噩梦参数');
    expect(right.ctx.stepParamsByType, isEmpty,
        reason: '任务库不读方案里按任务类型存的配置（许愿池 / 灵宠采集等）');

    // 左侧清单的上下文同样**不带参数**（用户 2026-11-07 拍板：四态不读配置）——
    // contextForStep 收到步骤参数，但只用来区分缓存键；构建出的上下文是无参世界，
    // 配置只影响 run（跑前检查与日志按 step.params 判）。
    final list = tester.widget<DailyListPane>(find.byType(DailyListPane));
    final perStep = list.contextForStep(plan.steps[2].params);
    expect(perStep.stepParams, isEmpty, reason: '四态上下文不带步骤参数');
    expect(perStep.stepParamsByType, isEmpty,
        reason: '四态上下文不读方案里按任务类型存的配置');
    expect(tester.takeException(), isNull);
  });

  // 用户 2026-11-04：主线可以加多次（不同关卡分开配），其他任务仍每类一条。
  // 2026-11-11：消耗品使用也放开（不同道具清单分开配）。
  // 2026-11-13：道具出售也放开（不同出售清单分开配）。
  test('增加校验：主线 / 消耗品使用 / 道具出售可重复加入，其他任务每类一条', () {
    final main = getDailyTaskInfo('dungeon_main')!;
    final elite = getDailyTaskInfo('dungeon_elite')!;
    final mail = getDailyTaskInfo('mail')!;
    final consume = getDailyTaskInfo('consumable_use')!;
    final sell = getDailyTaskInfo('bag_sell_items')!;
    final steps = <PlanStep>[
      PlanStep(taskType: 'dungeon_main'),
      PlanStep(taskType: 'dungeon_elite'),
      PlanStep(taskType: 'mail'),
      PlanStep(taskType: 'consumable_use'),
      PlanStep(taskType: 'bag_sell_items'),
    ];
    expect(dailyTaskAddBlocked(steps, main), isNull, reason: '主线例外');
    expect(dailyTaskAddBlocked(steps, consume), isNull, reason: '消耗品使用例外');
    expect(dailyTaskAddBlocked(steps, sell), isNull, reason: '道具出售例外');
    expect(dailyTaskAddBlocked(steps, elite), contains('清单里已有'));
    expect(dailyTaskAddBlocked(steps, mail), contains('清单里已有'));
    expect(dailyTaskAddBlocked(const <PlanStep>[], main), isNull);
  });
}

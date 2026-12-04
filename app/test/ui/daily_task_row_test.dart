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
import 'package:zm5/tasks/mail.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/pages/daily_page.dart';
import 'package:zm5/ui/shell.dart';
import 'package:zm5/ui/theme.dart';
import 'package:zm5/ui/widgets/daily/task_row.dart';

/// 日常页**任务行**（右栏分类 tab 里每一行）的四件事：
///
/// 1. 「增加 / 运行」只留图标（tooltip 讲人话），两按钮之间用统一间距；
/// 2. **不可执行 / 已完成 → 运行置灰**（点不动），「增加」永远可用；
/// 3. 任务下面那行灰字补充说明收进**问号提示**，行里不再铺正文、行高随之变矮；
/// 4. 状态芯片四态都对；`detail` 带换行时只显示第一行、点一下看全文。
///
/// **可执行性怎么造**：真机上「可执行 / 不可执行」取决于服务端存档（进档才拿得到）。
/// 这里不去铺一整套存档，而是给引擎换一份 `FunctionOpenCatalogBase`：
/// * `_LockedCatalog` —— `union` 功能判为未解锁 → 「联盟贡献」不可执行；
/// * `_OkCatalog`     —— 一律解锁 → 「联盟贡献」可执行。
/// 「已完成」用**运行时槽信息**造（`everyDaySetting.leagueDevote ≥ 1`，落盘时
/// `JsonRepos` 会把它存进会话内存层，进页就能读到）—— 不碰任务层文案。
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_row'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  /// 「邮件」任务定义里那句说明（`tasks/mail.dart`，**直接取任务定义**，
  /// 不手抄 —— 文案会随「面向用户」审计调整，抄死字符串必腐）。
  /// 它**不该**再作为正文出现在行里 —— 只许出现在问号的 tooltip 里。
  final mailDesc = MailTask().info.description;

  /// 不可执行时芯片写的「为什么不能跑」（本测试自造，不依赖任务层）。
  const lockReason = '未加入联盟';

  /// 默认整档：在联盟里（`league.leagueId` 非空）→「联盟贡献」可执行
  /// （否则被 `inUnion` 挡）。
  const defaultInfo = <String, Object?>{
    'league': <String, Object?>{'leagueId': '1'},
  };

  Account acc() => Account(
        id: 'acc1',
        label: '主号',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: <SlotInfo>[
          SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30),
        ],
      );

  Future<AppRuntime> buildRuntime(
    WidgetTester tester, {
    required FunctionOpenCatalogBase catalog,
    Map<String, Object?>? info,
  }) async {
    late AppRuntime rt;
    await tester.runAsync(() async {
      final store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
      await store.load();
      final log = Logger()..minLevel = LogLevel.error;
      final repos = JsonRepos(store);
      final settings = SettingsRepo(store);
      final events = EngineEvents();
      await repos.putAccount(acc());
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
        'info': info ?? defaultInfo,
      });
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
        executabilityEngine: ExecutabilityEngine(catalog),
        gameInfo: await _readyGameInfo(tmp.path, log),
      );
    });
    return rt;
  }

  /// 进日常页 → 切到某个**二级分组**（里面是普通任务行）。
  ///
  /// 视口给得**足够高**（1600）—— 已完成 / 不可执行的行会被排到列表末尾，
  /// 矮视口下 `ListView` 懒构建不到它们，`find` 就找不到（不是没渲染）。
  Future<void> pumpDaily(
    WidgetTester tester,
    AppRuntime rt, {
    String group = '每日',
    String sub = '社交',
  }) async {
    tester.view.physicalSize = const Size(1440, 1600);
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
    // 本用例的 `buildRuntime` 已经把整档喂进会话镜像（默认 `defaultInfo`）——
    // 「当前档」已在会话里；这里只切「当前账号」，**不要**再进档（会覆盖预置整档）。
    c.read(workspaceProvider.notifier).setAccount(accs.first.id);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('日常'));
    await tester.pumpAndSettle();
    // 两级分组：顶层 tab（L1）→ 二级小片（L2）。
    await tester.tap(find.descendant(
        of: find.byType(TabBar), matching: find.text(group)));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey<String>('daily-sub-row')),
        matching: find.text(sub)));
    await tester.pumpAndSettle();
  }

  Finder row(String type) => find.byKey(ValueKey<String>('daily-task-row-$type'));
  Finder addBtn(String type) =>
      find.byKey(ValueKey<String>('daily-task-add-$type'));
  Finder runBtn(String type) =>
      find.byKey(ValueKey<String>('daily-task-run-$type'));

  IconButton iconBtn(WidgetTester tester, Finder f) =>
      tester.widget<IconButton>(f);

  // ------------------------------------------------------------------ (7)

  testWidgets('「增加 / 运行」只留图标：tooltip 讲人话，行里不再有这两个字',
      (tester) async {
    final rt = await buildRuntime(tester, catalog: _OkCatalog());
    await pumpDaily(tester, rt);

    expect(addBtn('union_devote'), findsOneWidget);
    expect(runBtn('union_devote'), findsOneWidget);
    expect(find.byTooltip('加入方案'), findsWidgets);
    expect(find.byTooltip('运行一次'), findsWidgets,
        reason: '图标含义不直观 → tooltip 必须给人话（UI-STYLE §图标按钮）');

    expect(find.text('增加'), findsNothing, reason: '「增加」的字要去掉，只留图标');
    expect(find.text('运行'), findsNothing, reason: '「运行」的字要去掉，只留图标');
  });

  testWidgets('两个图标按钮之间的间距 = Gaps.iconGroup（且不顶高行）',
      (tester) async {
    final rt = await buildRuntime(tester, catalog: _OkCatalog());
    await pumpDaily(tester, rt);

    final gap = tester.getTopLeft(runBtn('union_devote')).dx -
        tester.getBottomRight(addBtn('union_devote')).dx;
    expect(gap, Gaps.iconGroup,
        reason: '并排图标按钮的间距统一走 Gaps.iconGroup，不各写各的数字');
    expect(Gaps.iconGroup, greaterThan(Gaps.xs),
        reason: '用户要求「略微加大」：比原先的 Gaps.xs 宽');
    expect(tester.getSize(row('union_devote')).height, lessThanOrEqualTo(36.0),
        reason: '图标化之后不该把行高顶高');
  });

  // ------------------------------------------------------------------ (8)

  testWidgets('不可执行的行：运行置灰（onPressed == null）；增加照常可点',
      (tester) async {
    final rt = await buildRuntime(tester, catalog: _LockedCatalog());
    await pumpDaily(tester, rt);

    expect(find.textContaining(lockReason), findsWidgets,
        reason: '状态芯片要写清为什么不能跑');

    expect(iconBtn(tester, runBtn('union_devote')).onPressed, isNull,
        reason: '不可执行 → 运行按钮置灰、点不动');
    expect(iconBtn(tester, addBtn('union_devote')).onPressed, isNotNull,
        reason: '「增加」不受可执行性影响');
  });

  testWidgets('已完成的行：显示「已完成」，运行同样置灰', (tester) async {
    // `everyDaySetting.leagueDevote ≥ 1` → 联盟捐献今天已经做过。
    final rt = await buildRuntime(
      tester,
      catalog: _OkCatalog(),
      info: <String, Object?>{
        'everyDaySetting': <String, Object?>{'leagueDevote': 1},
      },
    );
    await pumpDaily(tester, rt);

    expect(find.textContaining('已完成'), findsWidgets);
    expect(iconBtn(tester, runBtn('union_devote')).onPressed, isNull,
        reason: '今天已经做过 → 不用再跑，运行置灰');
    expect(iconBtn(tester, addBtn('union_devote')).onPressed, isNotNull);
  });

  testWidgets('可执行的行：运行可点（不能一律置灰）', (tester) async {
    final rt = await buildRuntime(tester, catalog: _OkCatalog());
    await pumpDaily(tester, rt);

    // 全解锁下「联盟贡献」可执行 → 运行按钮 enabled。
    expect(iconBtn(tester, runBtn('union_devote')).onPressed, isNotNull);
    expect(iconBtn(tester, runBtn('union_devote')).tooltip, '运行一次');
  });

  // ------------------------------------------------------------------ (9)

  testWidgets('补充说明收进问号提示：行里不再铺那行灰字', (tester) async {
    final rt = await buildRuntime(tester, catalog: _OkCatalog());
    // 邮件在「每日 · 每日领取」里 —— 交到这一组才看得到它那一行。
    await pumpDaily(tester, rt, group: '每日', sub: '每日领取');

    expect(find.descendant(of: row('mail'), matching: find.text(mailDesc)),
        findsNothing,
        reason: '补充说明不再作为行内正文出现');
    expect(find.byKey(const ValueKey<String>('daily-task-hint-mail')),
        findsOneWidget,
        reason: '标题右侧要有问号图标');
    expect(find.byTooltip(mailDesc), findsOneWidget,
        reason: '说明全文收进问号的 Tooltip');
  });

  testWidgets('任务行去掉第二行说明后变矮（≤ 36）', (tester) async {
    final rt = await buildRuntime(tester, catalog: _OkCatalog());
    await pumpDaily(tester, rt);

    expect(tester.getSize(row('union_devote')).height, lessThanOrEqualTo(36.0),
        reason: '原来标题 + 一行 11px 说明 ≈ 40；去掉说明后要明显更矮，且不留空行');
    expect(tester.takeException(), isNull);
  });

  testWidgets('状态芯片：超长原因固定单行，不再把行撑高', (tester) async {
    // 手机宽度才走「单行省略」分支（桌面保持旧的可换行形态）。
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(411, 914);
    addTearDown(tester.view.reset);
    final eval = ExecutabilityResult.fail(
        <String>['需 36 级', '阵容不足 3 只']);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 150, child: StatusChip(eval: eval)),
        ),
      ),
    ));

    final chip = find.byType(StatusChip);
    expect(tester.getSize(chip).height, lessThan(28),
        reason: '长原因必须单行省略，不能把一行撑成三四行高');
    // 点一下就弹全文（不再挂 Tooltip，手机不需要长按）。
    expect(find.text('不可执行 · 需 36 级；阵容不足 3 只'), findsOneWidget,
        reason: '点之前只显示省略后的单行');
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('不可执行 · 需 36 级；阵容不足 3 只'), findsAtLeastNWidgets(2),
        reason: '点一下芯片要弹出全文小浮层');
    expect(find.byTooltip('不可执行 · 需 36 级；阵容不足 3 只'), findsNothing,
        reason: '不再依赖长按 Tooltip');
  });

  // -------------------------------------------------------- 六面芯片

  testWidgets('左竖条配色与芯片同源：pending + reasons → 红（以前是黄的）',
      (tester) async {
    // `pending`（活跃度还不够）与 `reasons`（未加入联盟）同时成立时，状态词是
    // 「不可执行」；竖条以前按 `pending` 判成黄色，与红文案对不上（2026-10-22 报的）。
    const mixed = ExecutabilityResult(
      executable: false,
      reasons: <String>['未加入联盟'],
      pending: true,
      stateWord: '不可执行',
      suffix: '未加入联盟',
    );
    final info = DailyTaskInfo(
      type: 'mixed_state',
      title: '测试任务',
      description: '',
      group: '其他',
      routes: const <String>[],
      params: const <TaskParam>[],
      executabilityRules: const <String>[],
    );
    late Zm5Colors zc;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(
        builder: (ctx) {
          zc = ctx.zc;
          return Scaffold(
            body: DailyTaskRow(
              info: info,
              eval: mixed,
              canRun: true,
              onAdd: () {},
              onRun: () {},
              onDetail: (_, _) {},
            ),
          );
        },
      ),
    ));

    final row = find.byKey(const ValueKey<String>('daily-task-row-mixed_state'));
    final deco = tester.widget<Container>(row).decoration! as BoxDecoration;
    expect((deco.border! as Border).left.color, zc.danger,
        reason: '竖条跟状态词走（不可执行 = 红），不跟 pending 的黄色走');
    expect(find.byIcon(Icons.hourglass_empty), findsNothing);
    expect(find.byIcon(Icons.block), findsOneWidget);
  });

  testWidgets('状态芯片：可执行 / 不可执行+原因 都渲染出来', (tester) async {
    final ok = await buildRuntime(tester, catalog: _OkCatalog());
    await pumpDaily(tester, ok);
    expect(find.textContaining('可执行'), findsWidgets, reason: '可执行态');

    final locked = await buildRuntime(tester, catalog: _LockedCatalog());
    await pumpDaily(tester, locked);
    expect(find.textContaining('不可执行'), findsWidgets, reason: '状态词');
    expect(find.textContaining(lockReason), findsWidgets, reason: '不可执行 + 原因');
    expect(tester.takeException(), isNull);
  });

  // ------------------------------------ 活跃度详情弹层（唯一有详情的任务）

  testWidgets('活跃度详情弹层：summary + 档位行 + tone 着色', (tester) async {
    const detail = TaskDetail(
      <DetailGroup>[
        DetailGroup('日档位', <DetailRow>[
          DetailRow('30 点', '已领', DetailTone.done),
          DetailRow('60 点', '可领', DetailTone.claimable),
          DetailRow('90 点', '还差 30', DetailTone.gap),
        ]),
      ],
      summary: '日 60 点 / 周 0 点',
    );

    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(
        builder: (c) => Center(
          child: ElevatedButton(
            onPressed: () =>
                showTaskDetailPopup(c, const Offset(200, 200), detail),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('日 60 点 / 周 0 点'), findsOneWidget, reason: 'summary');
    expect(find.text('日档位'), findsOneWidget, reason: '组标题');
    expect(find.text('30 点'), findsOneWidget);
    expect(find.text('已领'), findsOneWidget);
    expect(find.text('可领'), findsOneWidget);
    expect(find.text('还差 30'), findsOneWidget);

    // tone 着色：done=info、claimable=ok、gap=warn（取当前主题的语义色，别写死明暗）。
    final zc = Theme.of(tester.element(find.text('日档位')))
        .extension<Zm5Colors>()!;
    Color colorOf(String s) => tester.widget<Text>(find.text(s)).style!.color!;
    expect(colorOf('已领'), zc.info);
    expect(colorOf('可领'), zc.ok);
    expect(colorOf('还差 30'), zc.warn);
  });

  testWidgets('待完成但支持候领的任务：运行按钮可点', (tester) async {
    var ran = false;
    const info = DailyTaskInfo(
      type: 'pending_wait_claim',
      title: '待领取任务',
      description: '',
      group: '每日',
      routes: <String>[],
      params: <TaskParam>[],
      background: TaskBackgroundMode.waitClaim,
      executabilityRules: <String>[],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: DailyTaskRow(
            info: info,
            eval: const ExecutabilityResult(
              executable: false,
              reasons: <String>[],
              pending: true,
              stateWord: '待完成',
            ),
            canRun: true,
            onAdd: () {},
            onRun: () => ran = true,
            onDetail: (_, _) {},
          ),
        ),
      ),
    );
    const key = ValueKey<String>('daily-task-run-pending_wait_claim');
    expect(tester.widget<IconButton>(find.byKey(key)).onPressed, isNotNull);
    await tester.tap(find.byKey(key));
    expect(ran, isTrue);
  });
}

/// 功能全解锁（`union` 可做）——「可执行」态。
class _OkCatalog implements FunctionOpenCatalogBase {
  @override
  Future<void> load() async {}

  @override
  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  }) =>
      UnlockResult.unlocked();

  @override
  ActivityEntry? getActivity(int activityId) => null;
}

/// `union` 判为未解锁（未加入联盟）——「不可执行」态。
class _LockedCatalog implements FunctionOpenCatalogBase {
  @override
  Future<void> load() async {}

  @override
  UnlockResult checkUnlocked({
    required String? functionOpenName,
    required int? activityId,
    required int roleLevel,
    required Map<String, dynamic>? monthCardData,
    required DateTime serverTime,
    required Map<int, dynamic>? questMap,
    required Map<int, int>? passedLevels,
    required bool inUnion,
  }) =>
      UnlockResult.fail('未加入联盟');

  @override
  ActivityEntry? getActivity(int activityId) => null;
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

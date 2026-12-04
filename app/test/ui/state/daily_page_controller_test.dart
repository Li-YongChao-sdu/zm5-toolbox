import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/bootstrap.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/ui/nav.dart';
import 'package:zm5/ui/state/daily_page_controller.dart';

/// 测试用存储：跳过真实落盘。
class _EphemeralStore extends JsonStore {
  _EphemeralStore(super.path);

  @override
  Future<void> save() async {}
}

/// 日常页控制器**直接单测**（构造需 `Ref` → 用 `ProviderContainer`）。
///
/// 覆盖：搜索开合、跳转序号递增、方案解析与回落、方案/清单增删改、运行返回文案、
/// 签到刷新的早退分支。
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_dailyctl'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  Future<AppRuntime> buildRuntime() async {
    final store =
        _EphemeralStore('${tmp.path}${Platform.pathSeparator}store.json');
    await store.load();
    final log = Logger()..minLevel = LogLevel.error;
    final repos = JsonRepos(store);
    final settings = SettingsRepo(store);
    final events = EngineEvents();
    final accounts =
        AccountService(repos: repos, log: log, snapshots: SnapshotService());
    final registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async =>
          throw UnsupportedError('测试不联网'),
      log: log,
    );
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
    return AppRuntime(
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
    );
  }

  /// 建容器 + 控制器（用 `listen` 钉住 autoDispose provider，避免读一次即被回收）。
  Future<({ProviderContainer container, DailyPageController c})> makeController(
    AppRuntime rt, {
    String search = '',
    String planId = '',
  }) async {
    final container =
        ProviderContainer(overrides: [runtimeProvider.overrideWithValue(rt)]);
    addTearDown(container.dispose);
    container.read(dailySearchProvider.notifier).state = search;
    container.read(dailyPlanIdProvider.notifier).state = planId;
    final sub = container.listen(dailyPageControllerProvider, (_, _) {});
    addTearDown(sub.close);
    final c = container.read(dailyPageControllerProvider.notifier);
    return (container: container, c: c);
  }

  Account acc({List<SlotPlan>? plans}) => Account(
        id: 'acc1',
        label: '主号',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: [SlotInfo(index: 0, status: 1, plans: plans)],
      );

  const dungeonInfo = DailyTaskInfo(
    type: 'dungeon',
    title: '刷图',
    description: '',
    group: '副本',
    routes: <String>[],
    params: <TaskParam>[],
    executabilityRules: <String>[],
  );

  test('构造：恢复的搜索词非空 → 直接展开；占用 planId；纯空格不算展开', () async {
    final rt = await buildRuntime();
    final m = await makeController(rt, search: '联盟', planId: 'pX');
    expect(m.c.state.search, '联盟');
    expect(m.c.state.searchOpen, isTrue);
    expect(m.c.state.planId, 'pX');

    final blank = await makeController(rt, search: '   ');
    expect(blank.c.state.searchOpen, isFalse, reason: '纯空白不算展开');
  });

  test('setSearch / setSearchOpen：同步写回跨页 provider 与自身状态', () async {
    final rt = await buildRuntime();
    final m = await makeController(rt);
    expect(m.c.state.searchOpen, isFalse);

    m.c.setSearch('门派');
    expect(m.c.state.search, '门派');
    expect(m.container.read(dailySearchProvider), '门派');

    m.c.setSearchOpen(true);
    expect(m.c.state.searchOpen, isTrue);
  });

  test('jumpToTask：清搜索、收入口、序号逐次 +1', () async {
    final rt = await buildRuntime();
    final m = await makeController(rt, search: '联盟');
    expect(m.c.state.searchOpen, isTrue);

    m.c.jumpToTask(dungeonInfo);
    expect(m.c.state.search, '');
    expect(m.c.state.searchOpen, isFalse, reason: '跳完收掉搜索入口');
    expect(m.c.state.jump, (type: 'dungeon', seq: 1));
    expect(m.container.read(dailySearchProvider), '', reason: '跨页关键词也清掉');

    m.c.jumpToTask(dungeonInfo);
    expect(m.c.state.jump?.seq, 2, reason: '连点同一分栏也要递增，才能触发真的切换');
  });

  test('planOf：命中选中 id；id 落不到 → 回首个；空方案 → null', () async {
    final rt = await buildRuntime();
    final plans = <SlotPlan>[
      SlotPlan(id: 'p1', name: '方案一', steps: <PlanStep>[]),
      SlotPlan(id: 'p2', name: '方案二', steps: <PlanStep>[]),
    ];
    final m = await makeController(rt, planId: 'p2');
    final s = SlotInfo(index: 0, status: 1, plans: plans);
    expect(m.c.planOf(s)?.id, 'p2');

    m.c.selectPlan('nope');
    expect(m.c.planOf(s)?.id, 'p1', reason: '落不到 → 回首个');

    final empty = SlotInfo(index: 0, status: 1, plans: <SlotPlan>[]);
    expect(m.c.planOf(empty), isNull, reason: '0 个方案 → null（不在 build 期偷偷建）');
  });

  test('ensurePlan：空槽补默认方案并返回；非空返回当前方案', () async {
    final rt = await buildRuntime();
    final m = await makeController(rt);
    final empty = SlotInfo(index: 0, status: 1, plans: <SlotPlan>[]);

    final p = m.c.ensurePlan(empty);
    expect(empty.plans.length, 1);
    expect(p.id, SlotInfo.defaultPlanId);
    expect(p.name, '默认方案');

    final s = SlotInfo(
      index: 0,
      status: 1,
      plans: <SlotPlan>[SlotPlan(id: 'p1', name: 'A', steps: <PlanStep>[])],
    );
    expect(m.c.ensurePlan(s).id, 'p1');
  });

  test('selectPlan：写出跨页 provider + 自身状态', () async {
    final rt = await buildRuntime();
    final m = await makeController(rt);
    m.c.selectPlan('p77');
    expect(m.c.state.planId, 'p77');
    expect(m.container.read(dailyPlanIdProvider), 'p77');
  });

  test('newPlan / renamePlan：新建即切到它、都落盘', () async {
    final rt = await buildRuntime();
    final m = await makeController(rt);
    final a = acc(plans: <SlotPlan>[]);
    await rt.accounts.put(a);
    final s = a.slotOrNull(0)!;

    await m.c.newPlan(a, s, '新方案');
    expect(s.plans.length, 1);
    expect(s.plans.single.name, '新方案');
    expect(s.plans.single.id, startsWith('plan'));
    expect(m.c.state.planId, s.plans.single.id);
    expect(m.container.read(dailyPlanIdProvider), s.plans.single.id);
    expect(rt.repos.account('acc1')!.slotOrNull(0)!.plans.single.name, '新方案',
        reason: '新方案要落盘');

    await m.c.renamePlan(a, s.plans.single, '改过的');
    expect(s.plans.single.name, '改过的');
    expect(rt.repos.account('acc1')!.slotOrNull(0)!.plans.single.name, '改过的');
  });

  test('deletePlan：删的正是当前 → 清 planId；删别的 → 保持', () async {
    final rt = await buildRuntime();
    final plans = <SlotPlan>[
      SlotPlan(id: 'p1', name: 'A', steps: <PlanStep>[]),
      SlotPlan(id: 'p2', name: 'B', steps: <PlanStep>[]),
    ];
    final a = acc(plans: plans);
    await rt.accounts.put(a);
    final s = a.slotOrNull(0)!;
    final m = await makeController(rt, planId: 'p1');

    // 删非当前（p2）→ planId 不变。
    await m.c.deletePlan(a, s, s.plans[1]);
    expect(m.c.state.planId, 'p1');
    expect(s.plans.map((p) => p.id), <String>['p1']);

    // 删当前（p1，也是最后一个）→ 允许删到 0，planId 清空。
    await m.c.deletePlan(a, s, s.plans.single);
    expect(s.plans, isEmpty);
    expect(m.c.state.planId, '');
    expect(m.container.read(dailyPlanIdProvider), '');
  });

  test('清单：addStep / removeStep / clearSteps / reorderSteps / setStepParams',
      () async {
    final rt = await buildRuntime();
    final a = acc(plans: <SlotPlan>[
      SlotPlan(id: 'p1', name: 'A', steps: <PlanStep>[]),
    ]);
    await rt.accounts.put(a);
    final s = a.slotOrNull(0)!;
    final plan = s.plans.single;
    final m = await makeController(rt, planId: 'p1');

    await m.c.addStep(a, plan, dungeonInfo, <String, Object?>{'times': 3});
    expect(plan.steps.length, 1);
    expect(plan.steps.single.taskType, 'dungeon');
    expect(plan.steps.single.params['times'], 3);

    await m.c.setStepParams(a, s, 0, <String, Object?>{'times': 5});
    expect(plan.steps.single.params['times'], 5);

    await m.c.addStep(a, plan, dungeonInfo, <String, Object?>{});
    // 把带 times:5 的第 1 步挪到最后一位。
    await m.c.reorderSteps(a, s, plan, 0, 1);
    expect(plan.steps.length, 2);
    expect(plan.steps.last.params['times'], 5, reason: '第 1 步挪到最后一位');

    await m.c.removeStep(a, s, 0);
    expect(plan.steps.length, 1);
    expect(plan.steps.single.params['times'], 5);

    await m.c.clearSteps(a, plan);
    expect(plan.steps, isEmpty);
    expect(rt.repos.account('acc1')!.slotOrNull(0)!.plans.single.steps, isEmpty,
        reason: '清空要落盘');
  });

  test('reorderSteps：过期的拖拽下标直接忽略，不抛异常也不改清单', () async {
    final rt = await buildRuntime();
    final a = acc(plans: <SlotPlan>[
      SlotPlan(id: 'p1', name: 'A', steps: <PlanStep>[]),
    ]);
    await rt.accounts.put(a);
    final s = a.slotOrNull(0)!;
    final plan = s.plans.single;
    final m = await makeController(rt, planId: 'p1');
    await m.c.addStep(a, plan, dungeonInfo, <String, Object?>{'times': 3});

    // 清单只剩 1 步，回调却带着旧下标 3 → 不能 RangeError。
    await m.c.reorderSteps(a, s, plan, 0, 3);
    await m.c.reorderSteps(a, s, plan, 3, 0);
    expect(plan.steps, hasLength(1));
    expect(plan.steps.single.params['times'], 3);
  });

  test('runSteps：返回给 UI 的「已开始」文案（空清单不惊动网络）', () async {
    final rt = await buildRuntime();
    final m = await makeController(rt);
    final a = acc();

    expect(
      m.c.runSteps(a, 0, const <PlanStep>[]),
      '已开始：主号·档0（0 项）',
    );
    expect(
      m.c.runSteps(a, 2, const <PlanStep>[], planName: '刷图'),
      '已开始：主号·档2「刷图」（0 项）',
    );
  });

  test('refreshForumSignin：无当前账号 / 无签到记录源 → 早退、状态不动', () async {
    final rt = await buildRuntime();
    final m = await makeController(rt, search: '联盟', planId: 'p1');
    // 当前账号 provider 依赖全局工作区，此时未选账号 → null。
    await m.c.refreshForumSignin();
    expect(m.c.state.search, '联盟', reason: '早退不改任何状态');
    expect(m.c.state.planId, 'p1');
  });
}

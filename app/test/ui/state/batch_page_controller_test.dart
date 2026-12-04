import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/bootstrap.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/job.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/run.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/ui/state/batch_page_controller.dart';

/// 测试用存储：跳过真实落盘（只读内存态）。
class _EphemeralStore extends JsonStore {
  _EphemeralStore(super.path);

  @override
  Future<void> save() async {}
}

/// 「一键」页控制器**直接单测**（不经过页面 widget）。
///
/// 覆盖：方案选中与回落、目标解析（跳过账号/槽/方案不存在的）、
/// 可运行过滤、触发置忙与引擎收尾回落、方案增删改。
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_batchctl'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 偶发占用 */
    }
  });

  /// 建离线 runtime；[connector] 可注入（默认不联网直接抛；传给 launch 的用例
  /// 注入「永不完成」的连接，免得后台自动收尾干扰断言）。
  Future<({AppRuntime rt, JsonRepos repos})> buildRuntime({
    SessionConnector? connector,
  }) async {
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
      connector: connector ??
          (Account a, {bool freshLogin = false}) async =>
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
    final rt = AppRuntime(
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
    return (rt: rt, repos: repos);
  }

  /// 一个「档0（有档·两个方案）· 档1（空槽）· 档2（有档）· 档3（未探测）」的账号。
  Account seedAccount() => Account(
        id: 'acc1',
        label: '主号',
        username: 'u',
        password: 'p',
        uid: 1,
        token: '1|u|名|1|s',
        slots: [
          SlotInfo(index: 0, status: 1, plans: [
            SlotPlan(id: 'p1', name: '方案一', steps: <PlanStep>[]),
            SlotPlan(
              id: 'p2',
              name: '方案二',
              steps: <PlanStep>[PlanStep(taskType: 'dungeon')],
            ),
          ]),
          SlotInfo(index: 1, status: 0, plans: [
            SlotPlan(
              id: 'p1',
              name: '空槽方案',
              steps: <PlanStep>[PlanStep(taskType: 'dungeon')],
            ),
          ]),
          SlotInfo(index: 2, status: 1, plans: [
            SlotPlan(
              id: 'other',
              name: '别的方案',
              steps: <PlanStep>[PlanStep(taskType: 'dungeon')],
            ),
          ]),
          SlotInfo(index: 3, status: -1),
        ],
      );

  Job seedJob() => Job(id: 'job1', name: '一键方案 1', targets: [
        JobTarget(accountId: 'acc1', slot: 0, planId: 'p2'),
      ]);

  test('selectJob 改选中 id；currentJob：列表里没人 → 回落首个，空列表 → null',
      () async {
    final h = await buildRuntime();
    final c = BatchPageController(
        rt: h.rt, onProgress: (_) {}, initialJobId: 'absent');
    addTearDown(c.dispose);

    c.selectJob('jobX');
    expect(c.state.jobId, 'jobX');

    final jobs = <Job>[
      Job(id: 'a', name: 'A'),
      Job(id: 'b', name: 'B'),
    ];
    // 初始 id 不在列表里 → 回落首个。
    expect(c.currentJob(jobs)?.id, 'a');
    // 选中在列表里 → 命中它。
    c.selectJob('b');
    expect(c.currentJob(jobs)?.id, 'b');
    // 空列表 → null。
    expect(c.currentJob(const <Job>[]), isNull);
  });

  test('resolved：跳过账号/槽/空槽/方案不存在的目标，只留能解析的', () async {
    final h = await buildRuntime();
    final c = BatchPageController(
        rt: h.rt, onProgress: (_) {}, initialJobId: null);
    addTearDown(c.dispose);
    final a = seedAccount();

    final job = Job(id: 'j', name: 'j', targets: [
      JobTarget(accountId: 'acc1', slot: 0, planId: 'p2'), // 命中
      JobTarget(accountId: 'acc1', slot: 0, planId: 'p1'), // 命中（空步骤）
      JobTarget(accountId: 'acc1', slot: 1, planId: 'p1'), // 空槽 status==0 → 跳过
      JobTarget(accountId: 'acc1', slot: 2, planId: 'nope'), // 方案不存在 → 跳过
      JobTarget(accountId: 'acc1', slot: 9, planId: 'p1'), // 槽不存在 → 跳过
      JobTarget(accountId: 'nobody', slot: 0, planId: 'p2'), // 账号不存在 → 跳过
    ]);

    final res = c.resolved(<Account>[a], job);
    expect(res.map((r) => r.plan.id).toList(), <String>['p2', 'p1']);
    expect(res.first.slot.index, 0);
    expect(res.first.account.id, 'acc1');
    // job == null → 空。
    expect(c.resolved(<Account>[a], null), isEmpty);
  });

  test('runnable：只留「有步骤」的目标；toRunTargets 字段映射正确', () async {
    final h = await buildRuntime();
    final c = BatchPageController(
        rt: h.rt, onProgress: (_) {}, initialJobId: null);
    addTearDown(c.dispose);
    final a = seedAccount();
    final job = Job(id: 'j', name: 'j', targets: [
      JobTarget(accountId: 'acc1', slot: 0, planId: 'p2'),
      JobTarget(accountId: 'acc1', slot: 0, planId: 'p1'),
    ]);

    final res = c.resolved(<Account>[a], job);
    expect(res.length, 2);
    final run = c.runnable(res);
    expect(run.length, 1);
    expect(run.single.plan.id, 'p2');

    final ts = c.toRunTargets(run);
    expect(ts.single.account.id, 'acc1');
    expect(ts.single.slot, 0);
    expect(ts.single.planId, 'p2');
    expect(ts.single.planName, '方案二');
    expect(ts.single.steps.length, 1);
  });

  test('runnableTargets：现读账号 + 方案仓库，拼出当前方案的可运行目标', () async {
    final h = await buildRuntime();
    await h.repos.putAccount(seedAccount());
    final job = seedJob();
    await h.repos.putJob(job);
    final c = BatchPageController(
        rt: h.rt, onProgress: (_) {}, initialJobId: job.id);
    addTearDown(c.dispose);

    final ts = c.runnableTargets();
    expect(ts.length, 1);
    expect(ts.single.planId, 'p2');
    expect(ts.single.account.id, 'acc1');
  });

  test('launch：构造期进度按引擎现状；触发置忙 + 「0 / N」；引擎收尾清进度落地忙态',
      () async {
    // 永不完成的连接：launch 起的后台不会自己收尾，断言不受干扰。
    final h = await buildRuntime(
      connector: (Account a, {bool freshLogin = false}) =>
          Completer<GameSession>().future,
    );
    await h.repos.putAccount(seedAccount());
    final job = seedJob();
    await h.repos.putJob(job);

    final progress = <String>[];
    final c = BatchPageController(
        rt: h.rt, onProgress: progress.add, initialJobId: job.id);
    addTearDown(c.dispose);

    // 构造期：引擎没在跑 → 进度空。
    expect(progress, <String>['']);

    final targets = c.runnableTargets();
    expect(targets.length, 1);
    c.launch(targets);

    expect(c.state.busy, isTrue);
    expect(progress.last, '0 / 1');
    expect(h.rt.runs.running, isTrue, reason: 'launch 后引擎进入运行态');

    // 单账号跑完 → 进度写成引擎现状（total=1、completed=0 → '0 / 1'）。
    h.rt.events.emit(const EngineEvent(RunPhase.accountFinish));
    await Future<void>.delayed(Duration.zero);
    expect(progress.last, '0 / 1');

    // 整次收尾 → 清进度 + 落忙态。
    h.rt.events.emit(const EngineEvent(RunPhase.runFinish));
    await Future<void>.delayed(Duration.zero);
    expect(c.state.busy, isFalse);
    expect(progress.last, '');
  });

  test('newJob：按现有数量命名并选中、写进仓库，返回新方案', () async {
    final h = await buildRuntime();
    final c = BatchPageController(
        rt: h.rt, onProgress: (_) {}, initialJobId: null);
    addTearDown(c.dispose);

    final job = await c.newJob();
    expect(job.name, '一键方案 1');
    expect(job.id, startsWith('job'));
    expect(c.state.jobId, job.id);
    expect(h.repos.jobs().map((j) => j.id), <String>[job.id]);

    // 再来一个 → 名字按数量递增。
    final job2 = await c.newJob();
    expect(job2.name, '一键方案 2');
    expect(h.repos.jobs().length, 2);
  });

  test('renameJob / saveJob：改名落盘；保存不动选中', () async {
    final h = await buildRuntime();
    final job = seedJob();
    await h.repos.putJob(job);
    final c = BatchPageController(
        rt: h.rt, onProgress: (_) {}, initialJobId: job.id);
    addTearDown(c.dispose);

    await c.renameJob(job, '改过的名字');
    expect(job.name, '改过的名字');
    expect(h.repos.job(job.id)?.name, '改过的名字', reason: '改名要落盘');

    await c.saveJob(job);
    expect(c.state.jobId, job.id, reason: '保存不动选中');
  });

  test('deleteJob：从仓库移除；删的正是当前选中 → 清选中；删别的也一律重置选中',
      () async {
    final h = await buildRuntime();
    final job = seedJob();
    await h.repos.putJob(job);
    final progress = <String>[];
    final c = BatchPageController(
        rt: h.rt, onProgress: progress.add, initialJobId: job.id);
    addTearDown(c.dispose);
    expect(c.state.jobId, 'job1');

    await c.deleteJob(job);
    expect(h.repos.jobs(), isEmpty, reason: '方案已从仓库移除');
    expect(c.state.jobId, isNull, reason: '删的正是当前选中 → 清选中');

    // 删一个**非当前选中**的方案：控制器一律重置选中（随后由 currentJob 回落首个）。
    final j2 = Job(id: 'job2', name: 'B');
    await h.repos.putJob(j2);
    c.selectJob('job2');
    final j3 = Job(id: 'job3', name: 'C');
    await h.repos.putJob(j3);
    await c.deleteJob(j3);
    expect(c.state.jobId, isNull, reason: 'deleteJob 一律清选中');
    expect(c.currentJob(h.repos.jobs())?.id, 'job2', reason: '清选中后回落列表首个');
  });

  test('runnableTargetsOf / hasRunnable：按**某一份**方案算（左栏每一行的 ▶ 用）',
      () async {
    final h = await buildRuntime();
    await h.repos.putAccount(seedAccount());
    final empty = Job(id: 'jobEmpty', name: '空', targets: [
      JobTarget(accountId: 'acc1', slot: 0, planId: 'p1'), // 有目标但没步骤
    ]);
    final full = seedJob();
    await h.repos.putJob(empty);
    await h.repos.putJob(full);
    final c = BatchPageController(
        rt: h.rt, onProgress: (_) {}, initialJobId: full.id);
    addTearDown(c.dispose);

    expect(c.hasRunnable(full), isTrue);
    expect(c.hasRunnable(empty), isFalse, reason: '清单空 → ▶ 置灰');
    expect(c.runnableTargetsOf(empty), isEmpty);
    expect(c.runnableTargetsOf(null), isEmpty);
  });

  test('launch 记下 jobId：一键页那一行据此认「是我在跑」（⏹ 而不是全灰）', () async {
    final h = await buildRuntime(
      connector: (Account a, {bool freshLogin = false}) =>
          Completer<GameSession>().future,
    );
    await h.repos.putAccount(seedAccount());
    final job = seedJob();
    await h.repos.putJob(job);
    final c = BatchPageController(
        rt: h.rt, onProgress: (_) {}, initialJobId: job.id);
    addTearDown(c.dispose);

    expect(c.launch(c.runnableTargetsOf(job), jobId: job.id), isTrue);
    final control = h.rt.runs.control;
    expect(control.faceOf(jobId: job.id), RunButtonFace.stop);
    expect(control.faceOf(jobId: 'jobOther'), RunButtonFace.disabled);
  });

  test('launch：别的执行（日常页 / 后台）在跑 → 返回 false，且**不许**挂忙态',
      () async {
    final h = await buildRuntime(
      connector: (Account a, {bool freshLogin = false}) =>
          Completer<GameSession>().future,
    );
    await h.repos.putAccount(seedAccount());
    final job = seedJob();
    await h.repos.putJob(job);
    addTearDown(h.rt.runs.dispose);

    // 先占住引擎（模拟「日常页刚点了运行」）：给一个非空步骤，否则 runMany
    // 会过滤掉空清单目标、在 `running = true` 之前就 return。
    unawaited(h.rt.runs.runOne(
      RunTarget(
        account: seedAccount(),
        slot: 0,
        steps: [PlanStep(taskType: 'dungeon')],
      ),
      level: RunLevel.accountPlan,
    ));
    expect(h.rt.runs.running, isTrue);

    final progress = <String>[];
    final c = BatchPageController(
        rt: h.rt, onProgress: progress.add, initialJobId: job.id);
    addTearDown(c.dispose);
    progress.clear();

    expect(c.launch(c.runnableTargetsOf(job), jobId: job.id), isFalse);
    expect(c.state.busy, isFalse, reason: '没跑起来就不能置忙（否则列表永久置灰）');
    expect(progress, isEmpty);
  });
}

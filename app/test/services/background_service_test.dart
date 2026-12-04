import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/job.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/schedule.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/game/session.dart';
import 'package:zm5/gameinfo/service.dart';
import 'package:zm5/gameinfo/snapshot.dart';
import 'package:zm5/gameinfo/source.dart';
import 'package:zm5/protocol/codec.dart' show Msg;
import 'package:zm5/services/account_service.dart';
import 'package:zm5/services/background_service.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/services/run_service.dart';
import 'package:zm5/services/session_registry.dart';
import 'package:zm5/services/snapshot_service.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';
import 'package:zm5/tasks/trigger.dart';
import 'package:zm5/tasks/trigger_registry.dart';

class _FakeTimer implements Timer {
  _FakeTimer(this._cb);

  final void Function(Timer) _cb;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() => _active = false;

  void fire() {
    if (_active) _cb(this);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeSession implements GameSession {
  final StreamController<String> _closed = StreamController<String>.broadcast();
  bool _isClosed = false;
  final List<String> sentRoutes = <String>[];

  @override
  Object? authBody = const <String, Object?>{
    'code': 200,
    'user': <String, Object?>{'uid': 1, 'name': 'A'},
  };

  @override
  int slot = 0;

  @override
  bool get isClosed => _isClosed;

  @override
  Stream<String> get closed => _closed.stream;

  @override
  Stream<Msg> get pushes => const Stream<Msg>.empty();

  @override
  Future<Object?> entry({int index = 0}) async {
    slot = index;
    return const <String, Object?>{'code': 200, 'info': <String, Object?>{}};
  }

  @override
  Future<Object?> request(
    String route,
    Object? body, {
    Duration timeout = const Duration(seconds: 20),
    bool skipSecondPassword = false,
  }) async {
    sentRoutes.add(route);
    return const <String, Object?>{'code': 200};
  }

  @override
  Future<void> close() async {
    if (_isClosed) return;
    _isClosed = true;
    if (!_closed.isClosed) _closed.add('本地关闭');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('假会话不碰成');
}

class _Harness {
  _Harness(this.tmp);

  final Directory tmp;
  late final JsonStore store;
  late final JsonRepos repos;
  late final SettingsRepo settings;
  late final FakeClock clock;
  late final EngineEvents events;
  late final SessionRegistry registry;
  late final RunService runs;
  late final BackgroundService background;
  late final AccountService accounts;
  late final Account account;
  late final SlotPlan plan;

  /// 建过的假会话（断言「有没有额外发请求」用）。
  final List<_FakeSession> sessions = <_FakeSession>[];

  Future<void> dispose() async {
    await background.disposeService();
    await runs.dispose();
    await registry.closeAll();
    repos.dispose();
    await events.close();
  }
}

PlanStep _step(String type, {bool auto = true}) =>
    PlanStep(taskType: type, autoContinue: auto);

/// 测试用触发声明：固定 `nextAt`，只声明给定的信号。
class _FakeTrigger implements TaskTrigger {
  _FakeTrigger({
    this.next,
    this.signals = const <TriggerSignal>{},
  });

  /// null = 下一次交给 `serverTime`（= 现在）。
  final DateTime? next;
  final Set<TriggerSignal> signals;

  @override
  DateTime? nextAt(DailyContext ctx) => next ?? ctx.serverTime;

  @override
  Set<TriggerSignal> wakeOn(DailyContext ctx) => signals;
}

/// 测试用只读读取：记下被读了几次，走一遍只读请求通道。
class _FakeProbe implements TaskProbe {
  _FakeProbe(
    this.calls, {
    this.route = 'scene.test.read',
    this.readRoutes = const <String>{'scene.test.read'},
  });

  final List<String> calls;
  final String route;

  @override
  final Set<String> readRoutes;

  @override
  Future<ProbeResult> read(ProbeContext ctx) async {
    calls.add(ctx.accountId);
    await ctx.request(route);
    return const ProbeResult();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('zm5_bg_v2'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      // Windows 偶发占用
    }
  });

  Future<_Harness> build({
    required DateTime now,
    List<PlanStep> steps = const <PlanStep>[],
    ScheduleConfig? planSchedule,
    List<Job> jobs = const <Job>[],
    // 2026-10-27 起**后台不切档**：只有目标存档已激活（用户正用这个档）才执行。
    // 脚手架默认「用户已登录并进了档0」，要验"没激活就不跑"的用例传 false。
    bool activeSlot = true,
  }) async {
    final h = _Harness(tmp);
    h.clock = FakeClock(now);
    h.store = JsonStore('${tmp.path}${Platform.pathSeparator}store.json');
    await h.store.load();
    h.repos = JsonRepos(h.store);
    h.settings = SettingsRepo(h.store);
    h.events = EngineEvents();
    final log = Logger()..minLevel = LogLevel.error;
    h.account = Account(
      id: 'A',
      label: '号A',
      username: 'u',
      password: 'p',
      uid: 1,
      token: '1|u|名|1|s',
      slots: <SlotInfo>[
        SlotInfo(
          index: 0,
          status: 1,
          roleName: '名',
          roleLevel: 10,
          plans: <SlotPlan>[
            Plan(id: 'p1', name: '方案一', steps: steps, schedule: planSchedule),
          ],
        ),
      ],
    );
    h.plan = h.account.slots[0].plans[0];
    await h.repos.putAccount(h.account);
    for (final j in jobs) {
      await h.repos.putJob(j);
    }
    h.accounts = AccountService(
      repos: h.repos,
      log: log,
      snapshots: SnapshotService(),
      clock: h.clock,
    );
    h.registry = SessionRegistry(
      connector: (Account a, {bool freshLogin = false}) async {
        final s = _FakeSession();
        h.sessions.add(s);
        return s;
      },
      log: log,
      clock: h.clock,
    );
    h.runs = RunService(
      repos: h.repos,
      settings: h.settings,
      accounts: h.accounts,
      snapshots: SnapshotService(),
      log: log,
      events: h.events,
      clock: h.clock,
      guard: GuardRules.empty,
      registry: h.registry,
      timerFactory: (d, cb) => _FakeTimer(cb),
    );
    // 「用户正用着这个存档」：后台只在这种状态下执行（2026-10-27 起不主动切档）。
    if (activeSlot) {
      h.registry
          .saveState(h.account.id)
          .enter(0, <String, Object?>{'code': 200, 'info': <String, Object?>{}});
    }
    final gameInfo = GameInfoService(
      store: GameInfoStore(
        '${tmp.path}${Platform.pathSeparator}gameinfo',
        tmpDir: '${tmp.path}${Platform.pathSeparator}tmp',
      ),
      source: GameInfoSource(),
      log: log,
      clock: h.clock,
      baseline: (name) async => <String, Object?>{},
    );
    final catalog = FunctionOpenCatalog();
    h.background = BackgroundService(
      repos: h.repos,
      settings: h.settings,
      accounts: h.accounts,
      registry: h.registry,
      runs: h.runs,
      log: log,
      clock: h.clock,
      guard: GuardRules.empty,
      engine: ExecutabilityEngine(catalog),
      catalog: catalog,
      gameInfo: gameInfo,
      timerFactory: (d, cb) => _FakeTimer(cb),
    );
    return h;
  }

  Job scheduleJob({
    required String id,
    required DateTime now,
    List<int> weekdays = const <int>[],
  }) => Job(
    id: id,
    name: id,
    trigger: JobTrigger.schedule,
    triggerConfig: ScheduleConfig(times: <String>['08:00'], weekdays: weekdays),
    targets: <JobTarget>[JobTarget(accountId: 'A', slot: 0, planId: 'p1')],
  );

  group('方案定时', () {
    test('日常方案定时会出现在 scheduleStates，未到点不跑', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 7, 59),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['08:00']),
      );
      expect(h.background.scheduleStates, hasLength(1));
      expect(h.background.scheduleStates.first.source, ScheduleSource.plan);
      expect(
        h.background.scheduleStates.first.nextAt,
        DateTime(2026, 10, 23, 8, 0),
      );
      await h.background.tick();
      expect(h.background.scheduleStates.first.lastRunAt, isNull);
      await h.dispose();
    });

    test('同一目标同一分钟：方案定时 + 一键定时只跑一次', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['08:00']),
        jobs: <Job>[scheduleJob(id: 'job1', now: DateTime(2026, 10, 23))],
      );
      expect(h.background.scheduleStates, hasLength(2));
      await h.background.tick();
      final planState = h.background.scheduleStates.firstWhere(
        (s) => s.source == ScheduleSource.plan,
      );
      final jobState = h.background.scheduleStates.firstWhere(
        (s) => s.source == ScheduleSource.job,
      );
      expect(planState.lastRunAt, isNotNull);
      expect(jobState.lastRunAt, isNull);
      expect(jobState.message, contains('同一时间'));
      // 被覆盖的那一条也要把「下次」挪到明天，别停在已过期的 08:00。
      expect(jobState.nextAt, DateTime(2026, 10, 24, 8, 0));
      await h.dispose();
    });

    test('不同分钟各自触发（不误判为重复）', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['08:00']),
        jobs: <Job>[
          Job(
            id: 'job1',
            name: 'job1',
            trigger: JobTrigger.schedule,
            triggerConfig: ScheduleConfig(times: <String>['08:05']),
            targets: <JobTarget>[
              JobTarget(accountId: 'A', slot: 0, planId: 'p1'),
            ],
          ),
        ],
      );
      await h.background.tick();
      final planState = h.background.scheduleStates.firstWhere(
        (s) => s.source == ScheduleSource.plan,
      );
      final jobState = h.background.scheduleStates.firstWhere(
        (s) => s.source == ScheduleSource.job,
      );
      expect(planState.lastRunAt, isNotNull);
      expect(jobState.lastRunAt, isNull);
      h.clock.set(DateTime(2026, 10, 23, 8, 6));
      await h.background.tick();
      expect(jobState.lastRunAt, isNotNull);
      await h.dispose();
    });
  });

  group('后台不切档（2026-10-27）', () {
    test('目标存档未激活：不执行、不切档；进档后自己跑', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['08:00']),
        activeSlot: false,
      );
      await h.background.tick();
      final st = h.background.scheduleStates.single;
      expect(st.lastRunAt, isNull, reason: '用户没在用这个存档 → 不跑（也不把人拽过去）');
      expect(st.message, contains('等待存档激活'));

      // 用户自己进入该档 → 存档变化信号 → 下一轮 tick 正常执行（这次触发没被吞掉）。
      h.registry
          .saveState('A')
          .enter(0, <String, Object?>{'code': 200, 'info': <String, Object?>{}});
      h.background.onSaveStateChanged();
      await h.background.tick();
      expect(h.background.scheduleStates.single.lastRunAt, isNotNull);
      await h.dispose();
    });
  });

  group('删除定时', () {
    test('方案定时删除只清 schedule；一键方案删除改回直接执行', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 7, 0),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['08:00']),
        jobs: <Job>[scheduleJob(id: 'job1', now: DateTime(2026, 10, 23))],
      );
      expect(h.background.scheduleStates, hasLength(2));

      await h.background.deleteSchedule('plan:A:0:p1');
      expect(h.repos.account('A')!.slots[0].plans[0].schedule, isNull);
      expect(
        h.background.scheduleStates.where(
          (s) => s.source == ScheduleSource.plan,
        ),
        isEmpty,
      );

      await h.background.deleteSchedule('job1');
      final job = h.repos.job('job1')!;
      expect(job.trigger, JobTrigger.manual);
      expect(job.triggerConfig, isNull);
      expect(h.background.scheduleStates, isEmpty);
      await h.dispose();
    });
  });

  group('秒级定时', () {
    test('10:00:30 到点才跑，下次是明天同一秒', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 10, 0, 31),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['10:00:30']),
      );
      expect(
        h.background.scheduleStates.single.nextAt,
        DateTime(2026, 10, 24, 10, 0, 30),
        reason: '今天那一次已经过了（10:00:31），下次指向明天 10:00:30',
      );
      await h.background.tick();
      expect(h.background.scheduleStates.single.lastRunAt, isNotNull);
      expect(
        h.background.scheduleStates.single.nextAt,
        DateTime(2026, 10, 24, 10, 0, 30),
      );
      await h.dispose();
    });

    test('同一分钟只跑一次：10:00 跑过，10:20 重启不再跑', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 10, 0, 31),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['10:00:30']),
      );
      await h.background.tick();
      expect(h.background.scheduleStates.single.lastRunAt, isNotNull);
      await Future<void>.delayed(Duration.zero);
      await h.dispose();

      // 同一个 store 重新装配（模拟 10:20 重启）：去重 key 还在落盘里。
      final h2 = await build(
        now: DateTime(2026, 10, 23, 10, 20),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['10:00:30']),
      );
      await h2.background.tick();
      expect(
        h2.background.scheduleStates.single.lastRunAt,
        isNull,
        reason: '同一分钟（10:00）已经跑过，宽限期内不重复执行',
      );
      await h2.dispose();
    });

    test('旧配置 10:00 按 10:00:00 工作', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 9, 59, 59),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['10:00']),
      );
      expect(
        h.background.scheduleStates.single.nextAt,
        DateTime(2026, 10, 23, 10, 0),
      );
      h.clock.set(DateTime(2026, 10, 23, 10, 0, 1));
      await h.background.tick();
      expect(h.background.scheduleStates.single.lastRunAt, isNotNull);
      await h.dispose();
    });
  });

  group('触发声明 / 只读读取', () {
    tearDown(resetTriggerRegistryForTest);

    Future<_Harness> online({
      required DateTime now,
      List<PlanStep> steps = const <PlanStep>[],
    }) async {
      final h = await build(now: now, steps: steps);
      await h.registry.login(h.account);
      // 登录会重建会话镜像（`_dropSession` 清掉存档），所以进档必须放在登录**之后**。
      h.registry
          .saveState(h.account.id)
          .enter(0, <String, Object?>{'code': 200, 'info': <String, Object?>{}});
      h.background.start();
      return h;
    }

    test('没登记触发声明的任务：信号照样唤醒，条目不被丢', () async {
      final h = await online(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      expect(triggerOf('weekend_online'), isNull);
      h.background.ensureQueueForStep(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
      );
      await h.background.tick();
      expect(h.background.queueItems, hasLength(1));
      h.background.onSaveStateChanged();
      await h.background.tick();
      expect(h.background.queueItems, hasLength(1));
      await h.dispose();
    });

    test('只按声明的信号叫醒：没声明就不动它的下次时间', () async {
      final h = await online(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('pet_collect')],
      );
      registerTriggerForTest(
        'pet_collect',
        _FakeTrigger(signals: <TriggerSignal>{TriggerSignal.taskSettled}),
      );
      h.background.ensureQueueForStep(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
      );
      await h.background.tick();
      final before = h.background.queueItems.single.nextAt;
      expect(before, isNotNull, reason: '触发声明给了 nextAt，条目才排得出下一次');

      h.background.onSaveStateChanged(); // saveChanged：没声明
      expect(h.background.queueItems.single.nextAt, before);

      registerTriggerForTest(
        'pet_collect',
        _FakeTrigger(signals: <TriggerSignal>{TriggerSignal.saveChanged}),
      );
      h.background.onSaveStateChanged(); // 声明了 → 清掉下次时间，本轮重算
      expect(h.background.queueItems.single.nextAt, isNull);
      await h.dispose();
    });

    test('登记的 nextAt 决定队列的下次时间（不是引擎的 nextCheckAt）', () async {
      final h = await online(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('pet_collect')],
      );
      final due = h.clock.now().add(const Duration(minutes: 5));
      registerTriggerForTest('pet_collect', _FakeTrigger(next: due));
      h.background.ensureQueueForStep(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
      );
      await h.background.tick();
      // serverTime 与 now 相同 → 差值是 5 分钟，换算回本机就是 now+5min。
      expect(
        h.background.queueItems.single.nextAt,
        h.clock.now().add(const Duration(minutes: 5)),
      );
      await h.dispose();
    });

    test('登记了 probe 的任务：先只读读一次，再按新状态评估', () async {
      final h = await online(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      final reads = <String>[];
      registerProbeForTest('weekend_online', _FakeProbe(reads));
      h.background.ensureQueueForStep(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
      );
      await h.background.tick();
      expect(reads, <String>['A'], reason: '按 taskType 调一次 probe，不写任务分支');
      expect(h.sessions.single.sentRoutes, contains('scene.test.read'));
      await h.dispose();
    });

    test('probe 请求未声明的读取路由：直接拒绝，不碰连接', () async {
      final h = await online(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      final reads = <String>[];
      registerProbeForTest(
        'weekend_online',
        _FakeProbe(
          reads,
          route: 'scene.test.write',
          readRoutes: const <String>{'scene.test.read'},
        ),
      );
      h.background.ensureQueueForStep(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
      );
      await h.background.tick();
      expect(reads, <String>['A']);
      expect(h.sessions.single.sentRoutes, isNot(contains('scene.test.write')));
      await h.dispose();
    });

    test('没登记 probe 的任务：后台评估不额外发任何请求（红线②）', () async {
      final h = await online(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('pet_collect')],
      );
      expect(probeOf('pet_collect'), isNull);
      h.background.ensureQueueForStep(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
      );
      // 第一次 tick 会「进入存档」（官方同构，会补拉面板数据），从第二次起才是纯评估。
      await h.background.tick();
      final before = h.sessions.single.sentRoutes.length;
      await h.background.tick();
      expect(h.sessions.single.sentRoutes.length, before, reason: '评估不发请求');
      await h.dispose();
    });
  });

  group('任务级候领/循环', () {
    test('未完成时入队；关闭 autoContinue 立即移除', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      final step = h.plan.steps.first;
      h.runs.onStepSettled!(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: step,
        completed: false,
        pending: true,
        blocked: false,
        skipped: true,
        ok: true,
        hasNextCheck: true,
      );
      expect(h.background.queueItems, hasLength(1));
      expect(h.background.queueItems.first.mode, TaskBackgroundMode.waitClaim);
      await h.background.setStepAutoContinue(
        accountId: 'A',
        slot: 0,
        planId: 'p1',
        stepIndex: 0,
        enabled: false,
      );
      expect(h.background.queueItems, isEmpty);
      await h.dispose();
    });

    test('候领已完成就结束；循环有下一轮才继续', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online'), _step('pet_collect')],
      );
      final claim = h.plan.steps[0];
      final cycle = h.plan.steps[1];
      h.runs.onStepSettled!(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: claim,
        completed: true,
        pending: false,
        blocked: false,
        skipped: true,
        ok: true,
        hasNextCheck: true,
      );
      expect(h.background.queueItems, isEmpty);
      h.runs.onStepSettled!(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: cycle,
        completed: true,
        pending: false,
        blocked: false,
        skipped: true,
        ok: true,
        hasNextCheck: true,
      );
      expect(h.background.queueItems, hasLength(1));
      expect(h.background.queueItems.first.mode, TaskBackgroundMode.cycle);
      await h.dispose();
    });

    test('阻塞且没有下次时间：保留为「等待条件」，不丢条目', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      h.runs.onStepSettled!(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
        completed: false,
        pending: false,
        blocked: true,
        skipped: true,
        ok: true,
        hasNextCheck: false,
      );
      expect(h.background.queueItems, hasLength(1));
      expect(
        h.background.queueItems.first.phase,
        BackgroundPhase.waitingCondition,
      );
      await h.dispose();
    });

    test('账号离线时队列等待登录，不偷偷重连', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      h.runs.onStepSettled!(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
        completed: false,
        pending: true,
        blocked: false,
        skipped: true,
        ok: true,
        hasNextCheck: true,
      );
      await h.background.tick();
      expect(h.background.queueItems, hasLength(1));
      expect(h.background.queueItems.first.phase, BackgroundPhase.waitingLogin);
      expect(h.registry.isOnline('A'), isFalse);
      await h.dispose();
    });

    test('登录成功后 waitingLogin 立即恢复为 waiting，不再等 30 秒兜底', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      h.background.start();
      h.background.ensureQueueForStep(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
      );
      await h.background.tick();
      expect(h.background.queueItems.single.phase, BackgroundPhase.waitingLogin);

      await h.registry.login(h.account);
      await pumpEventQueue();

      expect(h.background.queueItems.single.phase, BackgroundPhase.waiting);
      expect(h.background.queueItems.single.nextAt, isNull);
      await h.dispose();
    });

    test('加入方案/打开开关时立即入队，后台页可见', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      h.background.ensureQueueForStep(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
      );
      expect(h.background.queueItems, hasLength(1));
      expect(h.background.queueItems.first.taskType, 'weekend_online');
      expect(h.background.queueItems.first.planId, 'p1');
      await h.dispose();
    });

    // 用户 2026-10-25：后台行要和日常页同一套「六面」—— 标题（含职业变体名）、
    // 问号提示、ⓘ 详情；判定与标题都收在服务里（`queueFace`），页面只渲染。
    test('queueFace：标题取解析后的名字，问号提示取任务说明', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      h.background.ensureQueueForStep(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: h.plan.steps.first,
      );
      final key = h.background.queueItems.first.key;
      final face = h.background.queueFace(key);
      expect(face, isNotNull);
      expect(face!.title, '周末在线奖励');
      expect(face.description, isNotEmpty, reason: '后台也要能看问号提示');
      expect(face.eval.stateWord, isNotEmpty);
      expect(h.background.queueFace('不存在的 key'), isNull);
      await h.dispose();
    });

    test('右侧直接运行也能入队（没有方案 id，用条目自带参数）', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      final step = h.plan.steps.first;
      h.runs.onStepSettled!(
        account: h.account,
        slot: 0,
        plan: Plan(id: '', name: '', steps: <PlanStep>[]),
        step: step,
        completed: false,
        pending: true,
        blocked: false,
        skipped: true,
        ok: true,
        hasNextCheck: true,
      );
      expect(h.background.queueItems, hasLength(1));
      expect(h.background.queueItems.first.planId, isEmpty);
      expect(h.background.queueItems.first.title, '周末在线奖励');
      expect(h.background.queueItems.first.params, step.params);
      await h.dispose();
    });

    test('右侧直接运行带临时方案 id 时仍按直接运行入队', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      final step = h.plan.steps.first;
      h.runs.onStepSettled!(
        account: h.account,
        slot: 0,
        // RunService 会给直接运行生成 `daily:<账号>:<档>` 的临时方案 id。
        plan: Plan(id: 'daily:A:0', name: 'A·档0', steps: <PlanStep>[]),
        step: step,
        completed: false,
        pending: true,
        blocked: false,
        skipped: true,
        ok: true,
        hasNextCheck: true,
        direct: true,
      );
      expect(h.background.queueItems, hasLength(1));
      expect(h.background.queueItems.first.planId, isEmpty);
      await h.background.tick();
      expect(h.background.queueItems, hasLength(1));
      expect(
        h.background.queueItems.first.phase,
        BackgroundPhase.waitingLogin,
      );
      await h.dispose();
    });

    test('队列落盘后重启能恢复', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 8, 1),
        steps: <PlanStep>[_step('weekend_online')],
      );
      final step = h.plan.steps.first;
      h.runs.onStepSettled!(
        account: h.account,
        slot: 0,
        plan: h.plan,
        step: step,
        completed: false,
        pending: true,
        blocked: false,
        skipped: true,
        ok: true,
        hasNextCheck: true,
      );
      await Future<void>.delayed(Duration.zero);
      expect(h.settings.taskQueue, hasLength(1));
      await h.dispose();

      // 同一个 store 重新装配：队列从 settings 读回。
      final h2 = await build(
        now: DateTime(2026, 10, 23, 8, 2),
        steps: <PlanStep>[_step('weekend_online')],
      );
      expect(h2.background.queueItems, hasLength(1));
      expect(h2.background.queueItems.first.taskType, 'weekend_online');
      await h2.dispose();
    });
  });

  group('空闲不白刷 UI', () {
    test('空调度/空队列：tick 不通知；pauseAll 通知一次', () async {
      final h = await build(now: DateTime(2026, 10, 23, 8, 1));
      var notified = 0;
      h.background.addListener(() => notified++);
      await h.background.tick();
      expect(notified, 0);
      h.background.pauseAll();
      expect(notified, 1);
      await h.dispose();
    });

    test('连续两次无变化 tick 零通知', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 7, 0),
        steps: <PlanStep>[_step('mail')],
        planSchedule: ScheduleConfig(times: <String>['08:00']),
      );
      var notified = 0;
      h.background.addListener(() => notified++);
      await h.background.tick();
      await h.background.tick();
      expect(notified, 0);
      await h.dispose();
    });

    test('repos 改动脏标记：下次 tick 才重载定时', () async {
      final h = await build(
        now: DateTime(2026, 10, 23, 7, 0),
        steps: <PlanStep>[_step('mail')],
      );
      var notified = 0;
      h.background.addListener(() => notified++);

      h.plan.schedule = ScheduleConfig(times: <String>['09:00']);
      await h.repos.putAccount(h.account);
      await Future<void>.delayed(Duration.zero);
      expect(h.background.scheduleStates, isEmpty);
      expect(notified, 0);

      await h.background.tick();
      expect(h.background.scheduleStates, hasLength(1));
      expect(
        h.background.scheduleStates.first.nextAt,
        DateTime(2026, 10, 23, 9, 0),
      );
      expect(notified, 1);

      await h.repos.putJob(scheduleJob(id: 'job1', now: h.clock.now()));
      await Future<void>.delayed(Duration.zero);
      await h.background.tick();
      expect(h.background.scheduleStates, hasLength(2));
      await h.dispose();
    });
  });
}

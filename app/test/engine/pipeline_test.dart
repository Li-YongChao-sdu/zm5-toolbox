import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/bag.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/bag.dart'
    show BagRoom, BagUsage, kRouteSyncBagWarehouse;
import 'package:zm5/domain/dungeon_bag.dart' show BagCells;
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/run.dart';
import 'package:zm5/engine/events.dart';
import 'package:zm5/engine/gate.dart';
import 'package:zm5/engine/pipeline.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// 一个永远成功 / 永远失败的假任务。
class _FakeTask implements Task {
  _FakeTask(this.type, {this.rewardIds, this.rewardIdsOf, this.reserve});
  final String type;
  final List<String>? rewardIds;

  /// 非空 = 用 `BagRewards.itemsOf`（运行时按上下文现算，见白龙一次性奖励）。
  final List<String> Function(DailyContext)? rewardIdsOf;

  /// 非空 = 声明「材料 / 消耗品背包各留 N 格」（登云梯的天生门槛）。
  final BagReserve? reserve;

  @override
  TaskInfo get info => TaskInfo(
        type: type,
        title: type,
        description: '',
        routes: const [],
        bagRewards: rewardIdsOf != null
            ? BagRewards.itemsOf(rewardIdsOf)
            : (rewardIds == null
                ? null
                : BagRewards.items(rewardIds!)),
        bagReserve: reserve,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    seenClaimConcurrency.add(ctx.dropClaimConcurrency);
    await ctx.request(type, null);
    return const TaskResult.ok('好');
  }
}

/// `_FakeTask` 收到的 `ctx.dropClaimConcurrency`（按顺序）。
final List<int> seenClaimConcurrency = <int>[];

/// 会刷一条「进行中」行、走到结束时把瞬时行删掉的假任务（验日志分层与前缀）。
class _ProgressTask implements Task {
  _ProgressTask(this.type);
  final String type;

  @override
  TaskInfo get info => TaskInfo(type: type, title: type, description: '');

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    ctx.progress(label: type, done: 0, total: 1, phase: '打图中', fraction: 0);
    ctx.finishProgress();
    return const TaskResult.ok('好');
  }
}

/// 会跑 3 轮、每轮开头问一次「还跑吗」的假任务（验「刷完本轮再停」的收尾口径）。
class _MultiRoundTask implements Task {
  _MultiRoundTask(this.type);
  final String type;

  @override
  TaskInfo get info => TaskInfo(type: type, title: type, description: '');

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    var done = 0;
    for (var i = 0; i < 3; i++) {
      if (ctx.stopBeforeNextRound(type, done: done, total: 3)) break;
      await ctx.request('$type#$i', null);
      done++;
    }
    return TaskResult.ok('$type $done/3 轮');
  }
}

/// 空目录，跳过解锁检查。
class _EmptyCatalog implements FunctionOpenCatalogBase {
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
  }) => UnlockResult.success();

  @override
  ActivityEntry? getActivity(int activityId) => null;
}

/// 记录每次 evaluate 看到的 quest 状态（验证增量即时可见）。
class _RecordingEngine implements ExecutabilityEngineBase {
  _RecordingEngine(this.seen);

  final List<int?> seen;

  @override
  ExecutabilityResult evaluate(DailyTaskInfo task, DailyContext ctx) {
    seen.add(ctx.questMap[970001]?['status']);
    return ExecutabilityResult.success;
  }
}

/// 按任务类型返回不同可执行性结果的假引擎（验「已完成 / 待完成 也要跳过」）。
class _FixedEngine implements ExecutabilityEngineBase {
  _FixedEngine(this.resultFor);

  final ExecutabilityResult Function(String type) resultFor;

  @override
  ExecutabilityResult evaluate(DailyTaskInfo task, DailyContext ctx) =>
      resultFor(task.type);
}

/// 第一次（任务前）可执行、第二次（任务后）已完成。
///
/// 用来钉住「`onStepSettled` 必须用任务后的状态」这条回归。
class _CompletedAfterRunEngine implements ExecutabilityEngineBase {
  int calls = 0;

  @override
  ExecutabilityResult evaluate(DailyTaskInfo task, DailyContext ctx) {
    calls++;
    if (calls == 1) return ExecutabilityResult.success;
    return const ExecutabilityResult(
      executable: false,
      reasons: <String>[],
      completed: true,
      stateWord: '已完成',
    );
  }
}

DailyContext ctx0({Map<int, dynamic>? questMap}) => DailyContext(
      slot: SlotInfo(index: 0),
      serverTime: DateTime(2026, 9, 30, 10),
      catalog: _EmptyCatalog(),
      questMap: questMap ?? <int, dynamic>{},
      passedLevels: null,
      monthCardData: null,
      liveness: 0,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  RequestGate gate({
    List<String>? fail,
    List<String>? sent,
    void Function(String route)? onSend,
    Object? Function(String route)? respond,
  }) =>
      RequestGate(
        send: (route, body) async {
          sent?.add(route);
          onSend?.call(route);
          if (fail?.contains(route) ?? false) {
            throw Exception('发包失败');
          }
          return respond?.call(route) ?? <String, Object?>{'code': 200};
        },
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 100,
        minIntervalMs: 0,
      );

  /// 任务类型 → 该任务声明的奖励道具 id（`TaskInfo.bagRewardIds`）。
  final bagRewards = <String, List<String>>{
    'fake.reward': <String>['101022013'],
  };

  /// 运行时才算出奖励的任务（`BagRewards.itemsOf`）：这里固定给一个卡牌道具 id。
  final runtimeRewards = <String, List<String> Function(DailyContext)>{
    'fake.runtime': (_) => <String>['109901001'],
  };

  Future<Run> run({
    required Plan plan,
    RequestGate? g,
    bool Function()? stop,
    List<String> failRoutes = const [],
    DailyContext Function(Map<String, Object?> stepParams)? contextOf,
    ExecutabilityEngineBase? engine,
    PlanStepSettledCallback? onStepSettled,
    int dropClaimConcurrency = 256,
    BagRoom? Function(List<String>)? bagRoomOf,
    BagCells? Function()? bagFreeOf,
    Account? account,
    RunLevel level = RunLevel.accountPlan,
  }) =>
      runPlan(
        account: account ?? Account(id: 'a1', label: '号1', username: 'u'),
        plan: plan,
        gate: g ?? gate(fail: failRoutes),
        log: Logger()..minLevel = LogLevel.error,
        events: EngineEvents(),
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        runId: 'run-1',
        shouldStop: stop,
        lookup: (type) => type.startsWith('fake')
            ? _FakeTask(
                type,
                rewardIds: bagRewards[type],
                rewardIdsOf: runtimeRewards[type],
                reserve: type == 'fake.reserve'
                    ? const BagReserve(material: 1, consume: 1)
                    : null,
              )
            : null,
        executabilityEngine: engine ?? ExecutabilityEngine(_EmptyCatalog()),
        contextOf: contextOf ?? (_) => ctx0(),
        onStepSettled: onStepSettled,
        dropClaimConcurrency: dropClaimConcurrency,
        bagRoomOf: bagRoomOf,
        bagFreeOf: bagFreeOf,
        level: level,
      );

  group('pipeline —— 不做重试，失败也继续', () {
    test('全部成功', () async {
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [PlanStep(taskType: 'fake.a'), PlanStep(taskType: 'fake.b')],
        ),
      );
      expect(r.steps.length, 2);
      expect(r.okCount, 2);
      expect(r.failCount, 0);
      expect(r.isRunning, isFalse);
    });

    test('任务结束后用新状态重评：onStepSettled 不能沿用任务前的 completed', () async {
      final engine = _CompletedAfterRunEngine();
      var contexts = 0;
      bool? settledCompleted;
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [PlanStep(taskType: 'fake.a')],
        ),
        engine: engine,
        contextOf: (_) {
          contexts++;
          return ctx0();
        },
        onStepSettled: (step,
            {required completed,
            required pending,
            required blocked,
            required skipped,
            required ok,
            required hasNextCheck}) {
          settledCompleted = completed;
        },
      );
      expect(r.okCount, 1);
      expect(engine.calls, 2, reason: '任务前 + 任务后各评估一次');
      expect(contexts, 2, reason: '任务后必须重新取当前存档');
      expect(settledCompleted, isTrue, reason: '后台队列应看到任务已完成');
    });

    test('一步失败不影响后续步骤（顺序跑完）', () async {
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [
            PlanStep(taskType: 'fake.a'),
            PlanStep(taskType: 'fake.x'),
            PlanStep(taskType: 'fake.b'),
          ],
        ),
        failRoutes: ['fake.x'],
      );
      expect(r.steps.length, 3, reason: '三步都要跑');
      expect(r.steps.map((s) => s.ok), [true, false, true]);
    });

    test('未注册的任务类型记为失败但继续', () async {
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [
            PlanStep(taskType: 'nope'),
            PlanStep(taskType: 'fake.a'),
          ],
        ),
      );
      expect(r.steps.length, 2);
      expect(r.steps[0].ok, isFalse);
      expect(r.steps[1].ok, isTrue);
    });

    test('disabled 步骤跳过', () async {
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [
            PlanStep(taskType: 'fake.a'),
            PlanStep(taskType: 'fake.b', enabled: false),
          ],
        ),
      );
      expect(r.steps.length, 1);
      expect(r.steps.first.taskType, 'fake.a');
    });

    test('熔断后停止该账号剩余步骤', () async {
      // dailyLimit=2 → 第 3 个请求开始熔断
      final g = RequestGate(
        send: (r, b) async => <String, Object?>{'code': 200},
        log: Logger()..minLevel = LogLevel.error,
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        dailyLimit: 2,
        minIntervalMs: 0,
      );
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [
            for (var i = 0; i < 6; i++) PlanStep(taskType: 'fake.a'),
          ],
        ),
        g: g,
      );
      expect(g.tripped, isTrue);
      expect(r.steps.length, lessThan(6), reason: '熔断后不该跑完 6 步');
      expect(r.steps.length, greaterThanOrEqualTo(2));
    });

    test('用户点了停止 → 不再跑剩余步骤', () async {
      var n = 0;
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [
            for (var i = 0; i < 5; i++) PlanStep(taskType: 'fake.a'),
          ],
        ),
        stop: () => ++n >= 3,
      );
      expect(r.stopped, isTrue);
      expect(r.steps.length, 2);
    });

    // 用户 2026-10-30：除普通关外，多轮任务「刷完本次之后停止」——
    // 正在跑的那一轮必须跑完并结算，下一轮和后续步骤一个包都不发。
    test('步内停止 → Run.stopped、结果行 ⏹、后续步骤不发包', () async {
      final sent = <String>[];
      final msgs = <String>[];
      final log = Logger()..minLevel = LogLevel.debug;
      final sub = log.stream.listen((r) => msgs.add(r.line()));

      var stop = false;
      final r = await runPlan(
        account: Account(id: 'a1', label: '号1', username: 'u'),
        plan: Plan(
          id: 'p',
          name: '日常',
          steps: [
            PlanStep(taskType: 'fake.multi'),
            PlanStep(taskType: 'fake.after'),
          ],
        ),
        gate: RequestGate(
          send: (route, body) async {
            sent.add(route);
            // 用户在第 1 轮**跑完的那一刻**点了停止。
            if (route == 'fake.multi#0') stop = true;
            return <String, Object?>{'code': 200};
          },
          log: Logger()..minLevel = LogLevel.error,
          clock: FakeClock(DateTime(2026, 9, 30, 10)),
          dailyLimit: 100,
          minIntervalMs: 0,
        ),
        log: log,
        events: EngineEvents(),
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        runId: 'run-1',
        shouldStop: () => stop,
        lookup: (type) =>
            type == 'fake.multi' ? _MultiRoundTask(type) : _FakeTask(type),
        executabilityEngine: ExecutabilityEngine(_EmptyCatalog()),
        contextOf: (_) => ctx0(),
      );
      await pumpEventQueue();
      await sub.cancel();
      await log.close();

      expect(sent, <String>['fake.multi#0'],
          reason: '第 1 轮照常跑完；第 2 轮和后续步骤都不许再发包');
      expect(r.stopped, isTrue, reason: '方案头 / 收尾要说「已停止」');
      expect(r.steps, hasLength(1), reason: '后续步骤不再开始');
      expect(r.steps.single.message, contains('已停止'));
      expect(msgs.any((m) => m.contains('不再开始下一轮')), isTrue,
          reason: '轮边界停手要说清「这一轮已经跑完」');
      expect(msgs.any((m) => m.trimRight().endsWith('⏹')), isTrue,
          reason: '被停止的结果行标记是 ⏹，不是 ✅ / ❌');
    });
  });

  group('pipeline —— 上下文增量驱动（官方零每步全量 entry）', () {
    test('每步 contextOf 取一次快照，全程不发 entry 路由', () async {
      final sent = <String>[];
      var calls = 0;
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [PlanStep(taskType: 'fake.a'), PlanStep(taskType: 'fake.b')],
        ),
        g: gate(sent: sent),
        contextOf: (_) {
          calls++;
          return ctx0();
        },
      );
      expect(r.steps.length, 2);
      expect(calls, 2, reason: '每步取一次当前快照');
      expect(sent.contains('connector.entryHandler.entry'), isFalse,
          reason: '官方从不每步拉全量存档');
    });

    test('上一步回包改了权威源 → 下一步 evaluate 立即看到', () async {
      final questMap = <int, dynamic>{
        970001: <String, Object?>{'id': 970001, 'status': 1},
      };
      final seen = <int?>[];
      await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [PlanStep(taskType: 'fake.a'), PlanStep(taskType: 'fake.b')],
        ),
        g: RequestGate(
          send: (route, body) async {
            // 模拟权威源被上一步的回包/推送更新（TaskStateStore 内部同理）。
            if (route == 'fake.a') {
              (questMap[970001] as Map)['status'] = 3;
            }
            return <String, Object?>{'code': 200};
          },
          log: Logger()..minLevel = LogLevel.error,
          clock: FakeClock(DateTime(2026, 9, 30, 10)),
          dailyLimit: 100,
          minIntervalMs: 0,
        ),
        engine: _RecordingEngine(seen),
        contextOf: (_) => ctx0(questMap: questMap),
      );
      expect(seen, [1, 3], reason: '第二步的上下文必须看到第一步造成的状态变化');
    });
  });

  test('事件带定位与结果（任务框点亮用）：planStart / stepStart / stepFinish', () async {
    final events = EngineEvents();
    final got = <EngineEvent>[];
    final sub = events.stream.listen(got.add);

    await runPlan(
      account: Account(id: 'a9', label: '号9', username: 'u'),
      plan: Plan(id: 'p9', name: '日常', steps: [
        PlanStep(taskType: 'fake.a'),
        PlanStep(taskType: 'fake.b'),
      ]),
      gate: gate(),
      log: Logger()..minLevel = LogLevel.error,
      events: events,
      clock: FakeClock(DateTime(2026, 9, 30, 10)),
      runId: 'run-9',
      lookup: _FakeTask.new,
      executabilityEngine: ExecutabilityEngine(_EmptyCatalog()),
      contextOf: (_) => ctx0(),
    );
    // 广播流是异步派发：先让事件跑完再解绑，否则最后一条会丢。
    await pumpEventQueue();
    await sub.cancel();
    await events.close();
    final planStart = got.firstWhere((e) => e.phase == RunPhase.planStart);
    expect(planStart.accountId, 'a9');
    expect(planStart.planId, 'p9');
    expect(planStart.planName, '日常');
    expect(planStart.stepCount, 2);

    final starts = got.where((e) => e.phase == RunPhase.stepStart).toList();
    expect(starts.map((e) => e.stepIndex), [0, 1]);
    expect(starts.first.planId, 'p9');
    expect(starts.first.title, isNotEmpty);

    final finishes = got.where((e) => e.phase == RunPhase.stepFinish).toList();
    expect(finishes, hasLength(2));
    expect(finishes.map((e) => e.stepIndex), [0, 1]);
    expect(finishes.every((e) => e.ok), isTrue);

    final accountFinish =
        got.lastWhere((e) => e.phase == RunPhase.accountFinish);
    expect(accountFinish.planId, 'p9');
  });

  test('掉落领取并发（设置页可调）注入到 TaskContext；默认 256', () async {
    seenClaimConcurrency.clear();
    await run(
      plan: Plan(id: 'p', name: 'n', steps: [PlanStep(taskType: 'fake.a')]),
      dropClaimConcurrency: 5,
    );
    expect(seenClaimConcurrency, <int>[5]);

    seenClaimConcurrency.clear();
    await run(
      plan: Plan(id: 'p', name: 'n', steps: [PlanStep(taskType: 'fake.b')]),
    );
    expect(seenClaimConcurrency, <int>[256], reason: '默认 256');
  });

  // 「背包满」= **运行那一刻**的环境条件（官方也在开局前本地判，
  // `GameHighJumpMediator.as:31`）→ 不做成可执行性规则，改成运行期检查：
  // 判到放不下就 `⏭ 跳过` 这一步，**一个包都不发**。
  group('运行期背包检查（奖励放不下 → 跳过这一步）', () {
    BagRoom room({required bool ok}) => BagRoom(
          ok: ok,
          reason: ok ? '' : '材料背包需要预留1个空格子',
          material: BagUsage(ok ? 10 : 48, 48),
          consume: const BagUsage(19, 25),
        );

    test('放不下 → 跳过，且**不发包**；后续步骤照跑', () async {
      final sent = <String>[];
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [PlanStep(taskType: 'fake.reward'), PlanStep(taskType: 'fake.a')],
        ),
        g: gate(sent: sent),
        bagRoomOf: (_) => room(ok: false),
      );
      expect(r.steps.first.message, contains('背包已满'));
      expect(r.steps.first.message, contains('材料背包需要预留1个空格子'));
      expect(sent, isNot(contains('fake.reward')), reason: '这一包一个都不许发');
      expect(sent, contains('fake.a'), reason: '后续步骤不受影响');
    });

    test('放得下 → 正常跑', () async {
      final sent = <String>[];
      final r = await run(
        plan: Plan(id: 'p', name: 'P', steps: [PlanStep(taskType: 'fake.reward')]),
        g: gate(sent: sent),
        bagRoomOf: (_) => room(ok: true),
      );
      expect(sent, contains('fake.reward'));
      expect(r.okCount, 1);
    });

    test('判不了（null）→ 照跑（不猜）', () async {
      final sent = <String>[];
      await run(
        plan: Plan(id: 'p', name: 'P', steps: [PlanStep(taskType: 'fake.reward')]),
        g: gate(sent: sent),
        bagRoomOf: (_) => null,
      );
      expect(sent, contains('fake.reward'));
    });

    test('任务没声明奖励 id → 不问背包（不会误伤）', () async {
      final asked = <List<String>>[];
      final sent = <String>[];
      await run(
        plan: Plan(id: 'p', name: 'P', steps: [PlanStep(taskType: 'fake.a')]),
        g: gate(sent: sent),
        bagRoomOf: (ids) {
          asked.add(ids);
          return room(ok: false);
        },
      );
      expect(asked, isEmpty);
      expect(sent, contains('fake.a'));
    });

    // 回归 2026-11-09：声明 `BagRewards.itemsOf` 的任务（九尾奖励这类
    // 「发什么要读存档才知道」）以前一律被判 `deferred` → 引擎**不问背包**，
    // 包满照发、撞服务端「道具背包空间不足」整任务中止。现在现算 id 后走同一套判定。
    test('itemsOf（运行时现算 id）→ 照问背包，放不下同样跳过', () async {
      final asked = <List<String>>[];
      final sent = <String>[];
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [PlanStep(taskType: 'fake.runtime')],
        ),
        g: gate(sent: sent),
        bagRoomOf: (ids) {
          asked.add(ids);
          return room(ok: false);
        },
      );
      expect(asked, <List<String>>[
        <String>['109901001'],
      ], reason: 'idsOf 现算出来的 id 要交给背包判定');
      expect(sent, isNot(contains('fake.runtime')));
      expect(r.steps.first.message, contains('背包已满'));
    });

    // 登云梯（云梯闯关）奖励是服务端按层给的，事前算不出 id；但它有官方硬门槛：
    // 材料 / 消耗品背包各留 1 格（`GameHighJumpMediator` 开局前本地判）。
    // 声明 `BagReserve` 后，引擎改用实时空格数判，不靠奖励 id。
    test('BagReserve：材料背包 0 格 → 跳过，且不发包', () async {
      final sent = <String>[];
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [PlanStep(taskType: 'fake.reserve')],
        ),
        g: gate(sent: sent),
        bagFreeOf: () => const BagCells(material: 0, consume: 5),
      );
      expect(r.steps.first.message, contains('材料背包剩 0 格，需留 1 格'));
      expect(sent, isNot(contains('fake.reserve')));
    });

    test('BagReserve：空格够 → 正常跑', () async {
      final sent = <String>[];
      final r = await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [PlanStep(taskType: 'fake.reserve')],
        ),
        g: gate(sent: sent),
        bagFreeOf: () => const BagCells(material: 1, consume: 1),
      );
      expect(sent, contains('fake.reserve'));
      expect(r.okCount, 1);
    });

    test('BagReserve：读不出空格（null）→ 不拦（判不了不猜）', () async {
      final sent = <String>[];
      await run(
        plan: Plan(
          id: 'p',
          name: 'P',
          steps: [PlanStep(taskType: 'fake.reserve')],
        ),
        g: gate(sent: sent),
        bagFreeOf: () => const BagCells(),
      );
      expect(sent, contains('fake.reserve'));
    });
  });

  // 用户 2026-11-06 拍板的**双向**算法（存的方向）：
  // 领物品时格子不够 → 一键入库（材料和消耗品一起存），直到仓库存满 → 继续执行。
  // 取的方向在 `bag_warehouse_helper.ensureItemNeeds`（从仓库 + 背包检索）。
  group('背包满 → 一键入库腾位（双向算法 · 存的方向）', () {
    BagRoom room({int shortMaterial = 1, int shortConsume = 0}) => BagRoom(
          ok: shortMaterial == 0 && shortConsume == 0,
          reason: shortConsume > 0
              ? '消耗品背包需要预留$shortConsume个空格子'
              : (shortMaterial > 0 ? '材料背包需要预留$shortMaterial个空格子' : ''),
          material: BagUsage(48 - shortMaterial, 48),
          consume: const BagUsage(19, 25),
          shortMaterial: shortMaterial,
          shortConsume: shortConsume,
        );

    /// 一键入库的成功回包（搬了 [kinds] 种）。
    Map<String, Object?> synced(int kinds) => <String, Object?>{
          'code': 200,
          'moved': <Object?>[
            for (var i = 0; i < kinds; i++)
              <String, Object?>{'id': 'w$i', 'count': 9},
          ],
        };

    Account account({required bool bagWarehouse}) => Account(
          id: 'a1',
          label: '号1',
          username: 'u',
          slots: <SlotInfo>[
            SlotInfo(
              index: 0,
              slotSettings: SlotSettings(bagWarehouse: bagWarehouse),
            ),
          ],
        );

    final plan = Plan(
      id: 'p',
      name: 'P',
      steps: [PlanStep(taskType: 'fake.reward')],
    );

    test('格子不够 → 先一键入库，腾够了照常跑', () async {
      final sent = <String>[];
      var freed = false;
      final r = await run(
        plan: plan,
        account: account(bagWarehouse: true),
        g: gate(
          sent: sent,
          respond: (route) {
            if (route == kRouteSyncBagWarehouse) {
              freed = true;
              return synced(6);
            }
            return <String, Object?>{'code': 200};
          },
        ),
        bagRoomOf: (_) => room(shortMaterial: freed ? 0 : 2),
      );
      expect(sent.first, kRouteSyncBagWarehouse, reason: '腾位必须在领之前');
      expect(sent, contains('fake.reward'), reason: '腾够了照常领');
      expect(r.steps.first.message, isNot(contains('跳过')));
      expect(r.okCount, 1);
    });

    test('缺的是消耗品格也照样腾（一键入库两袋一起搬）', () async {
      final sent = <String>[];
      var freed = false;
      await run(
        plan: plan,
        account: account(bagWarehouse: true),
        g: gate(
          sent: sent,
          respond: (route) {
            if (route == kRouteSyncBagWarehouse) {
              freed = true;
              return synced(3);
            }
            return <String, Object?>{'code': 200};
          },
        ),
        bagRoomOf: (_) =>
            room(shortMaterial: 0, shortConsume: freed ? 0 : 2),
      );
      expect(sent, contains(kRouteSyncBagWarehouse), reason: '消耗品也能入库');
      expect(sent, contains('fake.reward'));
    });

    test('仓库满（被拒）→ 跳过，并说清"仓库已满"', () async {
      final sent = <String>[];
      final r = await run(
        plan: plan,
        account: account(bagWarehouse: true),
        g: gate(
          sent: sent,
          respond: (route) => route == kRouteSyncBagWarehouse
              ? <String, Object?>{'code': 500, 'error': '仓库已满'}
              : <String, Object?>{'code': 200},
        ),
        bagRoomOf: (_) => room(shortMaterial: 3),
      );
      expect(sent, contains(kRouteSyncBagWarehouse), reason: '先试一次腾位');
      expect(sent, isNot(contains('fake.reward')), reason: '还是放不下 → 不领');
      expect(r.steps.first.message, contains('仓库已满'));
    });

    test('开关关着 → 不腾位（行为与以前完全一致）', () async {
      final sent = <String>[];
      final r = await run(
        plan: plan,
        account: account(bagWarehouse: false),
        g: gate(sent: sent),
        bagRoomOf: (_) => room(shortMaterial: 1),
      );
      expect(sent, isNot(contains(kRouteSyncBagWarehouse)));
      expect(r.steps.first.message, contains('背包已满'));
    });

    test('没接背包镜像（单测 / 探针）→ 不问、不腾位', () async {
      final sent = <String>[];
      await run(
        plan: plan,
        account: account(bagWarehouse: true),
        g: gate(sent: sent),
        bagRoomOf: (_) => null,
      );
      expect(sent, isNot(contains(kRouteSyncBagWarehouse)));
      expect(sent, contains('fake.reward'));
    });
  });

  // 「已完成 / 待完成」也是「不该跑」的态（docs/TASK-FACES.md：待完成=置灰）；
  // 一键日常必须和 UI 同口径 —— 三态都不跑、都不发包。
  group('一键日常跳过口径：不可执行 / 已完成 / 待完成 都跳过', () {
    ExecutabilityResult res({
      bool executable = false,
      List<String> reasons = const <String>[],
      bool completed = false,
      bool pending = false,
      String stateWord = '可执行',
      String suffix = '',
      bool manualRunOnCompleted = false,
    }) =>
        ExecutabilityResult(
          executable: executable,
          reasons: reasons,
          completed: completed,
          pending: pending,
          stateWord: stateWord,
          suffix: suffix,
          manualRunOnCompleted: manualRunOnCompleted,
        );

    test('已完成 → 不跑该步、不发包；后续步骤照跑', () async {
      final sent = <String>[];
      final r = await run(
        plan: Plan(id: 'p', name: 'P', steps: [
          PlanStep(taskType: 'fake.done'),
          PlanStep(taskType: 'fake.a'),
        ]),
        g: gate(sent: sent),
        engine: _FixedEngine((t) => t == 'fake.done'
            ? res(completed: true, stateWord: '已完成', suffix: '今日已领')
            : ExecutabilityResult.success),
      );
      expect(sent, isNot(contains('fake.done')), reason: '已完成这一步一个包都不发');
      expect(sent, contains('fake.a'));
      expect(r.steps.first.message, contains('已完成'));
    });

    test('待完成 → 不跑该步、不发包（后缀写进跳过说明）', () async {
      final sent = <String>[];
      final r = await run(
        plan: Plan(
            id: 'p', name: 'P', steps: [PlanStep(taskType: 'fake.pending')]),
        g: gate(sent: sent),
        engine: _FixedEngine((t) => t == 'fake.pending'
            ? res(pending: true, stateWord: '待完成', suffix: '在线还差 5 分钟')
            : ExecutabilityResult.success),
      );
      expect(sent, isNot(contains('fake.pending')));
      expect(r.steps.first.message, contains('待完成'));
      expect(r.steps.first.message, contains('在线还差 5 分钟'));
    });

    // 用户 2026-11-11：动作类 / 可兑换副本做完后，右侧 ▶ 仍可手动再跑。
    // **只放行直接运行**；方案 / 后台照旧按「已完成」跳过。
    test('已完成 + 允许手动再跑：direct 层真的执行', () async {
      final sent = <String>[];
      final r = await run(
        plan: Plan(id: 'p', name: 'P', steps: [PlanStep(taskType: 'fake.done')]),
        g: gate(sent: sent),
        engine: _FixedEngine((_) =>
            res(completed: true, stateWord: '已完成', manualRunOnCompleted: true)),
        level: RunLevel.direct,
      );
      expect(sent, contains('fake.done'), reason: '直接运行要真的发包');
      expect(r.steps.first.message, isNot(contains('跳过')));
    });

    test('已完成 + 允许手动再跑：方案层仍跳过', () async {
      final sent = <String>[];
      final r = await run(
        plan: Plan(id: 'p', name: 'P', steps: [
          PlanStep(taskType: 'fake.done'),
          PlanStep(taskType: 'fake.a'),
        ]),
        g: gate(sent: sent),
        engine: _FixedEngine((t) => t == 'fake.done'
            ? res(
                completed: true,
                stateWord: '已完成',
                manualRunOnCompleted: true,
              )
            : ExecutabilityResult.success),
      );
      expect(sent, isNot(contains('fake.done')), reason: '方案里已完成仍要跳');
      expect(r.steps.first.message, contains('跳过：已完成'));
      expect(sent, contains('fake.a'));
    });

    test('不可执行（真门槛）→ 仍跳过（回归，不许退化）', () async {
      final sent = <String>[];
      final r = await run(
        plan: Plan(id: 'p', name: 'P', steps: [PlanStep(taskType: 'fake.x')]),
        g: gate(sent: sent),
        engine: _FixedEngine((t) => t == 'fake.x'
            ? res(
                reasons: <String>['未购买月卡'],
                stateWord: '不可执行',
                suffix: '未购买月卡')
            : ExecutabilityResult.success),
      );
      expect(sent, isNot(contains('fake.x')));
      expect(r.steps.first.message, contains('未购买月卡'));
    });

    test('可执行 → 照跑（别把正常步也跳了）', () async {
      final sent = <String>[];
      await run(
        plan: Plan(id: 'p', name: 'P', steps: [PlanStep(taskType: 'fake.a')]),
        g: gate(sent: sent),
        engine: _FixedEngine((_) => res(executable: true)),
      );
      expect(sent, contains('fake.a'));
    });

    test('skipReason 四态：文案只在结果对象一处定义', () {
      expect(res(executable: true).skipReason, isNull);
      expect(
        res(reasons: <String>['未购买月卡', '活动已结束']).skipReason,
        '未购买月卡; 活动已结束',
        reason: '不可执行：原因按原有 `; ` 分隔符拼',
      );
      expect(res(completed: true).skipReason, '已完成');
      expect(
        res(pending: true, suffix: '在线还差 5 分钟').skipReason,
        '待完成：在线还差 5 分钟',
      );
      expect(res(pending: true).skipReason, '待完成', reason: '无后缀只给状态词');
    });
  });

  // 用户 2026-10-20：日志按「执行层」分层 —— 单任务不加前缀；账号方案级加 `[i/N]`；
  // 总方案级在前面再叠 `账号[X]`。层框只在方案级 / 总方案级出现；状态标记一律在行尾。
  group('日志分层：前缀 / 层框 / 标记后置', () {
    Future<List<String>> runAt(RunLevel level,
        {int steps = 2, String label = '号1'}) async {
      final log = Logger()..minLevel = LogLevel.debug;
      final msgs = <String>[];
      final sub = log.stream.listen((r) => msgs.add(r.line()));
      await runPlan(
        account: Account(id: 'a1', label: label, username: 'u'),
        plan: Plan(
          id: 'p',
          name: '日常',
          steps: <PlanStep>[
            for (var i = 0; i < steps; i++) PlanStep(taskType: 'fake.$i'),
          ],
        ),
        gate: gate(),
        log: log,
        events: EngineEvents(),
        clock: FakeClock(DateTime(2026, 9, 30, 10)),
        runId: 'run-1',
        level: level,
        lookup: (type) => type.startsWith('fake') ? _ProgressTask(type) : null,
        executabilityEngine: ExecutabilityEngine(_EmptyCatalog()),
        contextOf: (_) => ctx0(),
      );
      await pumpEventQueue();
      await sub.cancel();
      await log.close();
      return msgs;
    }

    test('单任务：不加前缀、不打层框、任务开始行已删、标记在行尾', () async {
      final msgs = await runAt(RunLevel.direct, steps: 1);
      expect(msgs.any((m) => m.contains('开始日常')), isFalse, reason: '单任务不打层框');
      expect(msgs.any((m) => m.contains('日常结束')), isFalse);
      expect(msgs.any((m) => m.contains('▶ fake.0')), isFalse, reason: '任务开始行已删');
      // 瞬时进度行收尾即删（每条任务只留一条结果行），结果行不带前缀。
      expect(msgs.any((m) => m.contains('· 完成')), isFalse);
      expect(msgs.any((m) => m.contains('▱')), isTrue, reason: '进度刷新本身仍走 UI 流');
      // 标记后置：结果行以 `✅` 收尾（行首不放）。
      final done = msgs.firstWhere((m) => m.contains('✅'));
      expect(done.trimRight().endsWith('✅'), isTrue, reason: '✅ 在行尾');
      expect(done.contains('✅ fake'), isFalse, reason: '✅ 不在行首');
    });

    test('账号方案级：每行带 [i/N] + 有层框；不出现账号前缀', () async {
      final msgs = await runAt(RunLevel.accountPlan, steps: 2);
      expect(msgs.any((m) => m.contains('开始日常：2 个任务 ▶')), isTrue);
      expect(msgs.any((m) => m.contains('日常结束：') && m.contains('■')), isTrue);
      expect(msgs.any((m) => m.contains('[1/2] fake.0')), isTrue);
      expect(msgs.any((m) => m.contains('[2/2] fake.1')), isTrue);
      expect(msgs.any((m) => m.contains('账号[')), isFalse,
          reason: '账号前缀只在总方案级');
    });

    test('总方案级：前缀 = `账号[X] [i/N]`', () async {
      final msgs = await runAt(RunLevel.totalPlan, steps: 2);
      expect(msgs.any((m) => m.contains('账号[号1] [1/2] fake.0')), isTrue);
      expect(msgs.any((m) => m.contains('账号[号1] [2/2] fake.1')), isTrue);
      expect(msgs.any((m) => m.contains('账号[号1] 开始日常：2 个任务 ▶')), isTrue);
    });
  });
}

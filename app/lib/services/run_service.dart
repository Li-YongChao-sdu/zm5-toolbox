import 'dart:async';

import '../auth/http_session.dart';
import '../core/clock.dart';
import '../core/log_events.dart';
import '../core/logger.dart';
import '../core/util.dart';
import '../data/repos.dart';
import '../domain/account.dart';
import '../domain/bag.dart';
import '../domain/dungeon_bag.dart' show BagCells, bagCellsOf;
import '../domain/plan.dart';
import '../domain/reward_text.dart';
import '../domain/run.dart';
import '../domain/ticket.dart';
import '../engine/events.dart';
import '../engine/gate.dart';
import '../engine/pipeline.dart';
import '../engine/scheduler.dart';
import '../game/archive.dart';
import '../game/session.dart';
import '../gameinfo/service.dart';
import '../services/function_open_catalog.dart';
import '../tasks/daily_task.dart';
import '../tasks/service/executability_engine.dart';
import 'account_service.dart';
import 'bag_pause.dart';
import 'forum_signin_record.dart';
import 'props_catalog.dart';
import 'run_trace.dart';
import 'save_state.dart';
import 'session_registry.dart';
import 'snapshot_service.dart';
import 'spend_admission.dart';
import 'template_service.dart';
import 'ticket_ledger.dart';

/// 跑一个目标时的「任务接线」——`_runOne` 装配、`runPlan` 消费的那批回调 / 配置
/// （`contextOf` / `itemNameOf` / `bagRoomOf` / `webPost` …）。
///
/// **纯搬运**：建它只是把那坨内联装接收进 [_buildTaskContext]，各项的值、逻辑
/// 与调用顺序都与原先逐项一致。
typedef _TaskRunWiring = ({
  DailyContext Function(Map<String, Object?> stepParams) contextOf,
  Object? Function(String table)? configOf,
  String? Function(String propId)? itemNameOf,
  int? Function(String itemId)? bagCountOf,
  BagRoom? Function(List<String> itemIds)? bagRoomOf,

  /// **实时**各背包剩余空格（按桶）—— 刷图每轮结束判「下一轮还放得下吗」。
  BagCells? Function()? bagFreeOf,

  /// **实时**存档镜像（只读）：速通能量 / 月卡 buff 等原始字段判据用。
  Object? Function()? saveInfoOf,

  /// 背包满 → 挂起等用户清理（`BagPauseCenter`）。
  Future<bool> Function(String title, String detail)? onBagFull,
  int dropClaimConcurrency,
  Future<String> Function(String url, Map<String, String> form)? webPost,
  ForumSigninRecordBase? forumSigninRecord,
});

/// 一步任务结束后的回调（执行 / 跳过都算）。
typedef StepSettledCallback = void Function({
  required Account account,
  required int slot,
  required Plan plan,
  required PlanStep step,
  required bool completed,
  required bool pending,
  required bool blocked,
  required bool skipped,
  required bool ok,
  required bool hasNextCheck,

  /// true = 右侧「运行一次」直接执行（没有方案 id）；后台队列要用空 id
  /// 才能在下次 tick 找回同一个临时任务，而不是误当成方案步骤。
  bool? direct,
});

/// 「一键日常」的触发 / 停止 / 进度。
///
/// **不做重试**（DEV.md §0 P1 + §0.1）：连接失败 → 记日志 → 下一个账号。
/// （历史上的「重连 1 次」设置项已删除 —— §0.1 明确「在此之前不保留任何相关
/// 代码位」。）
class RunService {
  RunService({
    required this.repos,
    required this.settings,
    required this.accounts,
    required this.snapshots,
    required this.log,
    required this.events,
    required this.clock,
    required this.guard,
    required this.registry,
    this.gameInfo,
    this.templates,
    this.forumSigninRecord,
    this.heartbeatPeriod = const Duration(minutes: 1),
    this.timerFactory = Timer.periodic,
  }) {
    _traceSub = events.stream.listen(trace.onEvent);
    // 在线心跳：会话在线且（至少一档）已进档时起 60 秒定时器 → 通知日常页按
    // **实时镜像**重算六面。在线/退档变化由这两条既有事件源驱动（不新增轮询源）。
    _registrySub = registry.events.listen(_onRegistryEvent);
    _reposSub = repos.changes.listen((_) => _syncHeartbeat());
  }

  /// 在线心跳周期（用户要求「一分钟一刷新」；测试可缩短）。
  final Duration heartbeatPeriod;

  /// 定时器工厂（测试注入假 Timer；默认 [Timer.periodic]）。
  final Timer Function(Duration, void Function(Timer)) timerFactory;

  final JsonRepos repos;
  final SettingsRepo settings;
  final AccountService accounts;
  final SnapshotService snapshots;
  final Logger log;
  final EngineEvents events;
  final Clock clock;
  final GuardRules guard;

  /// 配置表服务（`runtime.gameInfo`）：任务取「配置上限」（如 `Teacher`）用。
  /// 可选 —— 测试可不传（任务会因缺配置而失败，不猜）。
  final GameInfoService? gameInfo;

  /// 刷图设置（默认值模板）服务：运行期按「分类 + 关卡」取每张图的执行细节。
  ///
  /// **必须由组合根（`bootstrap`）显式传入** —— 漏了不会报错，只会表现为
  /// 「刷图设置不生效、每张图都按关卡表默认时长跑」（用户 2026-11-03 七轮报的 bug：
  /// 「开了」模板下主线仍打了 2 分 20 秒）。单测 / 探针可不传。
  final TemplateService? templates;

  /// 论坛签到的当日记录（本机落盘）：任务跑成功时写入；状态规则读它。
  /// 可选 —— 不传则不写记录（等价于没记录 → 不显示「已完成」）。
  final ForumSigninRecordBase? forumSigninRecord;

  /// 逐方案 / 逐步骤执行进度（UI 点亮任务框用；见 [RunTrace]）。
  late final RunTrace trace = RunTrace(clock: clock);

  /// **背包满挂起**的协调器（UI 顶部横幅订阅它；任务侧调
  /// `TaskContext.pauseForBag` → 这里挂起）。
  ///
  /// 一个进程一个：后台队列本来串行执行方案步骤，同一时刻只会有一处挂起。
  final BagPauseCenter bagPause = BagPauseCenter(clock: const SystemClock());

  /// 每一步结束（执行 / 跳过）的统一事件，供后台队列判断“没跑完要不要继续”。
  StepSettledCallback? onStepSettled;

  /// 当前正在执行的「账号·档·方案」目标键（自动调度去重用）。
  final Set<String> activeTargetKeys = <String>{};

  static String targetKey(String accountId, int slot, String planId) =>
      '$accountId|$slot|$planId';

  StreamSubscription<EngineEvent>? _traceSub;
  StreamSubscription<RegistryEvent>? _registrySub;
  StreamSubscription<void>? _reposSub;

  /// 60 秒在线心跳（仅在线 + 已进档时存在）。
  Timer? _heartbeat;

  /// 当前在线的账号 id（由 `registry.events` 维护）。
  final Set<String> _onlineAccounts = <String>{};

  /// 心跳是否在跑（测试断言「只在线时启停」用）。
  bool get heartbeatActive => _heartbeat?.isActive ?? false;

  /// 解绑事件订阅（应用退出时调用）。
  Future<void> dispose() async {
    await _traceSub?.cancel();
    _traceSub = null;
    await _registrySub?.cancel();
    _registrySub = null;
    await _reposSub?.cancel();
    _reposSub = null;
    _heartbeat?.cancel();
    _heartbeat = null;
    trace.dispose();
  }

  /// 通知日常页按**实时镜像**重算六面。**单点通道** —— 心跳 tick 与「回包有变更」
  /// 都走这一条（页面订阅的 `runs.trace` 就是它；不新增第二个 Listenable）。
  void pumpDailyView() => trace.ping();

  void _onRegistryEvent(RegistryEvent e) {
    if (e.online) {
      _onlineAccounts.add(e.accountId);
    } else {
      _onlineAccounts.remove(e.accountId);
    }
    _syncHeartbeat();
  }

  /// 有账号在线、且**已进档**（有整档镜像）→ 起心跳；否则停。
  ///
  /// 「进档才算」对齐官方：在线进度（`OnlineTaskCmd`）靠整档 quest 起算，
  /// 只登录不进档时没有可推导的进度，也就没有要刷新的东西。
  bool get _shouldTick => _onlineAccounts.any(
    (id) => registry.isOnline(id) && registry.saveState(id).entered,
  );

  void _syncHeartbeat() {
    if (_shouldTick) {
      _heartbeat ??= timerFactory(heartbeatPeriod, (_) => _onHeartbeatTick());
    } else {
      _heartbeat?.cancel();
      _heartbeat = null;
    }
  }

  /// **确保「日常视图每分钟重算」的心跳在跑**（幂等）。
  ///
  /// 由组合根在**存档一变**时调（`bootstrap` 的 `MirrorRevisionNotifier`）—— 补上
  /// 「进档」这个真正决定 [_shouldTick] 的触发点：旧写法只在「上线/断线/仓库变更」时
  /// 评估，而"登录 → 自动进档"这条路径里进档发生在评估之后，于是 timer 根本起不来，
  /// 提示只能靠重登刷新（2026-10-17 用户报的「不随时间刷新」）。
  void ensureDailyViewHeartbeat() => _syncHeartbeat();

  void _onHeartbeatTick() {
    if (!_shouldTick) {
      _syncHeartbeat(); // 断线 / 退档 / 退出登录的自愈
      return;
    }
    pumpDailyView();
  }

  /// 在线连接的唯一权威源（P5 长连接）：执行侧只经它上线/复用，
  /// **不负责断开**（只有用户「退出登录」才断）。
  final SessionRegistry registry;

  /// 是否正在执行。
  bool running = false;

  /// 别的执行通道是否正占着（目前只有多人）：多人跑的时候日常不能同时跑，
  /// 否则同一账号会被两条连接顶号、存档镜像互相覆盖。由 `bootstrap` 注入，
  /// 避免 `RunService` 反向依赖 `MultiplayerService`。
  bool Function()? busyElsewhere;

  /// 用户点了「停止」。
  bool stopRequested = false;

  /// **这一次执行是谁发起的**（用户点的 / 后台自动跑的）——见 [RunControl]。
  ///
  /// 后台那一趟（`interactive = false`）只把按钮置灰、不给停止：它要停靠的是
  /// 「停用条目」这个持久状态（要停去「后台」页停），不是一次性的中断信号。
  RunOrigin? origin;

  /// 「执行按钮此刻该长什么样」的唯一来源（四处执行入口都问它，不各写一套 if）。
  RunControl get control =>
      RunControl(running: running, stopping: stopRequested, origin: origin);

  int total = 0;
  int completed = 0;
  String runId = '';

  /// 每个账号「今日」的限流计数（**跨执行 / 跨存档共享**，见 [DailyCounters]）。
  /// 不共享的话每跑一个存档、每点一次运行都从 0 重数，「今日上限」形同虚设。
  final Map<String, DailyCounters> _dailyCounters = <String, DailyCounters>{};

  /// 每个账号一份点券预算账本；`SaveState` 记录今日已花 / 免费次数耗尽，
  /// 这里只保存「已预扣」和跨请求串行额度。
  final Map<String, TicketLedger> _ticketLedgers = <String, TicketLedger>{};

  TicketLedger _ticketLedgerOf(String accountId) => _ticketLedgers.putIfAbsent(
    accountId,
    () => TicketLedger(settings: settings, accountId: accountId, log: log),
  );

  String get progress => total == 0 ? '' : '$completed / $total';

  // ------------------------------------------------------------------

  Future<void> stop() async {
    if (!running) return;
    if (stopRequested) return; // 已经点过：别重复刷日志
    stopRequested = true;
    log.warn('run', alertLine('已请求停止'));
    // 通知界面立刻换脸（⏹ 变灰、tooltip 改「正在停止…」）——
    // 复用既有的单一执行通道，不新增第二个 Listenable（P4）。
    trace.ping();
  }

  /// 执行一批目标（账号 × 存档槽）。**并发只在账号层**（`settings.concurrency`
  /// = 同时跑的账号数）；同一账号的多个档位**串行** —— 连接带同一个 token，
  /// 并发双连接会被服务端顶号互踢（其中一个掉线）。
  ///
  /// 清单为空的目标跳过并记日志（默认清单为空，这是正常态）。
  /// [level] = 本次是**哪一层**触发的（见 `domain/run.dart::RunLevel`）——
  /// 决定日志前缀与「层框」：单任务 / 账号方案级都**不打全局框**（它们的
  /// 是方案层框甚至没有框），只有**总方案级**才打「开始一键日常 / 一键日常结束」。
  Future<List<Run>> runMany({
    required List<RunTarget> targets,
    RunLevel level = RunLevel.totalPlan,

    /// `false` = **后台自动跑的那一趟**（候领 / 循环 / 定时）：按钮只置灰、不给停止
    /// （要停请到「后台」页停用条目，否则停完几秒它又自己跑起来）。
    bool interactive = true,

    /// 这次的**一键方案 id**（一键页左栏每一行的执行按钮据此定位「哪一行」）。
    /// 只有 [RunLevel.totalPlan] 有意义，其余层忽略。
    String jobId = '',
  }) async {
    if (running || (busyElsewhere?.call() ?? false)) {
      log.warn('run', alertLine('已有一次执行在进行中，忽略本次请求'));
      return const <Run>[];
    }
    final todo = <RunTarget>[];
    for (final t in targets) {
      if (t.steps.isEmpty) {
        log.warn('run', alertLine('账号「${t.account.label}」档${t.slot} 清单为空，跳过'));
        continue;
      }
      todo.add(t);
    }
    if (todo.isEmpty) {
      log.warn('run', alertLine('没有可执行的目标'));
      return const <Run>[];
    }

    running = true;
    stopRequested = false;
    origin = _originOf(todo, level, interactive, jobId);
    completed = 0;
    total = todo.length;
    runId = genId('run');

    // 并发只在账号层（信号量按**账号**占位，不是按目标）：同一账号的多个
    // 档位必须串行 —— 每条连接都拿同一个 token 去 auth，并发双连接会被
    // 服务端顶号互踢，其中一个掉线。
    final byAccount = <String, List<RunTarget>>{};
    for (final t in todo) {
      byAccount.putIfAbsent(t.account.id, () => <RunTarget>[]).add(t);
    }

    // 全局框只对**总方案级**打（单任务 / 账号方案级各有自己的层框或无需框）。
    if (level == RunLevel.totalPlan) {
      log.info('run', runStartLine(todo.length));
    }
    events.emit(const EngineEvent(RunPhase.runStart));

    final results = <Run>[];
    final scheduler = Scheduler(limit: settings.concurrency);

    try {
      await Future.wait(<Future<void>>[
        for (final group in byAccount.values)
          scheduler.guard(() async {
            // 组内串行：同账号多档复用**同一条在线连接**（P5 长连接），
            // 串行是防前一档未收尾时下一步的并发发包，不是防双连接。
            for (final t in group) {
              await _runOne(t, results, level);
            }
          }),
      ]);
    } finally {
      running = false;
      origin = null;
      // **不要在这里把 `completed` 补成 `total`**：用户点「停止」时剩下的目标
      // 根本没跑（`_runOne` 提前返回、不计数），补成 total 会让进度显示虚高
      // （「12 / 12」而其实只跑了 3 个）。正常跑完时它本来就等于 total。
    }

    final stopped = stopRequested;
    final ok = results.where((r) => r.failCount == 0).length;
    if (level == RunLevel.totalPlan) {
      // 全局收尾**点名失败的账号**（多账号时才知道该找谁）。
      final failed = <String>[
        for (final r in results)
          if (r.failCount > 0) r.accountLabel,
      ];
      log.info(
        'run',
        runDoneLine(
          results.length,
          ok,
          results.length - ok,
          failedLabels: failed,
          stopped: stopped,
          remaining: (total - completed).clamp(0, total),
        ),
      );
    }
    events.emit(const EngineEvent(RunPhase.runFinish));
    return results;
  }

  /// 只跑一个目标（日常页的「单个运行」/「运行清单」都用它）。
  Future<List<Run>> runOne(
    RunTarget target, {
    RunLevel level = RunLevel.accountPlan,
  }) => runMany(targets: <RunTarget>[target], level: level);

  /// 由本次的目标推出「发起方」：直接执行带上 `taskType` / `mid`
  /// （按钮据此精确定位到「哪一行该变红」），方案级只带 `planId`。
  RunOrigin _originOf(
    List<RunTarget> todo,
    RunLevel level,
    bool interactive,
    String jobId,
  ) {
    final t = todo.first;
    var taskType = '';
    int? mid;
    if (level == RunLevel.direct && t.steps.length == 1) {
      final s = t.steps.first;
      taskType = s.taskType;
      final m = asInt(s.params['mid'], orElse: 0);
      mid = m > 0 ? m : null;
    }
    return RunOrigin(
      level: level,
      interactive: interactive,
      // 总方案级带上一键方案 id（其余层没有这个概念，留空）。
      jobId: level == RunLevel.totalPlan ? jobId : '',
      accountId: t.account.id,
      slot: t.slot,
      // 直接执行的 planId 是内部兜底 id（`daily:账号:档`），不是用户的方案 —— 不参与定位。
      planId: level == RunLevel.direct ? '' : t.planId,
      taskType: taskType,
      mid: mid,
    );
  }

  // ------------------------------------------------------------------

  /// 跑一个目标（账号 × 存档槽）：连接 → 进档 → 跑方案 → 快照 → 落盘。
  /// 连接失败只记日志跳过该目标（P1 不重试）；收尾无论如何都把账号状态落盘
  /// （落盘本身失败也只记日志 —— 不穿透把整批带崩）。
  Future<void> _runOne(RunTarget t, List<Run> results, RunLevel level) async {
    if (stopRequested) return;
    final a = t.account;

    GameSession? session;
    try {
      session = await _ensureOnline(a);
    } on Object catch (e) {
      // 连接失败：记日志 → 下一个目标（P1：不重试）。
      a.lastRunAt = clock.now();
      await repos.putAccount(a);
      // 登录链已经打过一条 ERROR 摘要；这里只记 DEBUG，避免同一失败出现两遍。
      log.debug('run', '账号「${a.label}」连接失败，跳过：$e');
      // 让任务框如实回落成「连接失败」（先报一次 planStart 建条目）。
      events.emit(
        EngineEvent(
          RunPhase.planStart,
          accountId: a.id,
          slot: t.slot,
          planId: t.planId,
          planName: t.planName,
          stepCount: t.steps.length,
        ),
      );
      events.emit(
        EngineEvent(
          RunPhase.accountFinish,
          accountId: a.id,
          slot: t.slot,
          planId: t.planId,
          planName: t.planName,
          ok: false,
          message: '$e',
        ),
      );
      completed++;
      return;
    }

    final targetKey = RunService.targetKey(a.id, t.slot, t.planId);
    activeTargetKeys.add(targetKey);
    try {
      // 连上就刷新存档列表（解析 auth，本地，不发包）。
      await _refreshSlots(a, session);

      // 会话存档镜像（P0：官方 PlayerInfoVO 等价物，registry 持有）。
      final save = registry.saveState(a.id);

      // 进入目标档（官方「选档进入游戏」`EnterRecordCmd`）：**幂等** ——
      // 已在场直接复用，不重读整档；整档进镜像 + 开局资产快照都在里面。
      await accounts.enterSlot(
        a,
        t.slot,
        session: session,
        save: save,
        tables: gameInfo?.table,
      );

      // 跑前资产（镜像现算；跑后同样由镜像 + 增量产出，**不重读 entry**）。
      final before = save.snapshot();

      final gate = _makeGate(session, a, save);

      // 方案身份（P-A-2）：RunTarget 带了就用，否则按「账号·档N」兜底。
      final plan = Plan(
        id: t.planId.isEmpty ? 'daily:${a.id}:${t.slot}' : t.planId,
        name: t.planName.isEmpty ? '${a.label}·档${t.slot}' : t.planName,
        steps: t.steps,
      );

      // 任务接线（contextOf / itemNameOf / bagRoomOf / webPost 等一堆内联 lambda）
      // 收进 [_buildTaskContext]：**纯搬运**，只把装配挪位置，值 / 逻辑不变。
      final wiring = _buildTaskContext(a, t, save);

      final run = await runPlan(
        account: a,
        plan: plan,
        gate: gate,
        log: log,
        events: events,
        clock: clock,
        runId: runId,
        shouldStop: () => stopRequested,
        slot: t.slot,
        level: level,
        executabilityEngine: ExecutabilityEngine(FunctionOpenCatalog()),
        contextOf: wiring.contextOf,
        configOf: wiring.configOf,
        itemNameOf: wiring.itemNameOf,
        bagCountOf: wiring.bagCountOf,
        bagRoomOf: wiring.bagRoomOf,
        bagFreeOf: wiring.bagFreeOf,
        saveInfoOf: wiring.saveInfoOf,
        refreshSaveInfo: () async {
          final bound = registry.online(a.id);
          if (bound == null || !identical(bound, session)) {
            throw StateError('账号连接已变化，停止核查');
          }
          void checkBinding() {
            if (!identical(registry.online(a.id), bound) ||
                registry.enteredSlot(a.id) != t.slot) {
              throw StateError('账号连接或存档已变化，停止核查');
            }
          }

          checkBinding();
          final reply = await bound.entry(index: t.slot);
          checkBinding();
          save.enter(t.slot, reply, authBody: bound.authBody);
          return save.info;
        },
        onBagFull: wiring.onBagFull,
        dropClaimConcurrency: wiring.dropClaimConcurrency,
        // 刷图设置（启用中的默认值模板）：刷图项按「分类 + 关卡」现取执行细节。
        dungeonDefaults: templates == null
            ? null
            : (category, level) => templates!.defaultsFor(category, level),
        // 领到活跃度任务奖励 → 本地把这条任务的 activePoint 加进镜像
        // （官方 `GrowthProxy.commitBack` 的本地累加；`commitQuest` 回包不带
        // `everyDaySetting`，不本地加就得等重登才看到点数 —— 用户 2026-10-25）。
        onLivenessPointGained: save.addLivenessPoint,
        // 接取一条日常任务 → 本地把 `dailyQuestCnt` +1（官方 `TaskProxy.updateDayNum`；
        // 回包没带 `everyDaySetting` 才补，避免同一天第二趟按旧名额重复接）。
        onDailyQuestAccepted: save.addDailyQuestCnt,
        // 任务在运行中改了步骤参数（羽毛洗练：条件达标 → 移到 lock）：
        // 写回同一个 PlanStep 并保存账号，下次进日常页 / 再跑都能看到。
        onStepParamsChanged: (index, params) async {
          if (index < 0 || index >= t.steps.length) return;
          t.steps[index].params = params;
          await accounts.put(a);
        },
        onStepSettled: onStepSettled == null
            ? null
            : (
                step, {
                required completed,
                required pending,
                required blocked,
                required skipped,
                required ok,
                required hasNextCheck,
              }) {
                onStepSettled!(
                  account: a,
                  slot: t.slot,
                  plan: plan,
                  step: step,
                  completed: completed,
                  pending: pending,
                  blocked: blocked,
                  skipped: skipped,
                  ok: ok,
                  hasNextCheck: hasNextCheck,
                  direct: t.planId.isEmpty,
                );
              },
        webPost: wiring.webPost,
        forumSigninRecord: wiring.forumSigninRecord,
      );
      results.add(run);

      // 快照按「账号:槽」记：先记跑前，再记跑后（跑后由增量消费后的镜像
      // 产出，官方同构 —— 不重读整档）→ prev/latest 就位
      final snapKey = t.key;
      await snapshots.record(snapKey, before);
      await snapshots.record(snapKey, save.snapshot());

      a.lastRunAt = clock.now();
    } on Object catch (e) {
      a.lastRunAt = clock.now();
      log.error('run', alertLine('账号「${a.label}」执行异常：$e'));
    } finally {
      activeTargetKeys.remove(targetKey);
      // 收尾落盘失败只记日志：异常从 finally 抛出会穿透 scheduler.guard
      // 把整批 runMany 带崩（别的账号也跑不了）。
      try {
        await repos.putAccount(a);
      } on Object catch (e) {
        log.error('run', alertLine('账号「${a.label}」结果落盘失败（忽略，不中断整批）：$e'));
      }
      // P5：**不关连接** —— 长连接保持在线（累计在线时长类奖励需要在线），
      // 断开只经 SessionRegistry.logout（用户显式退出）或断线事件回落。
      completed++;
    }

    events.emit(
      EngineEvent(
        RunPhase.accountFinish,
        accountId: a.id,
        slot: t.slot,
        planId: t.planId,
        planName: t.planName,
        stepCount: t.steps.length,
      ),
    );
  }

  /// 装配跑一个目标所需的「任务接线」：把 [runPlan] 要的一批回调 / 配置
  /// （`contextOf` / `configOf` / `itemNameOf` / `bagCountOf` / `bagRoomOf` /
  /// `webPost` …）集中到一处。**纯搬运** —— 各项的值、逻辑与原先内联写法逐项一致。
  ///
  /// 参数只取本装配用得到的现有局部变量：[a] 账号、[t] 目标、[save] 会话存档镜像。
  _TaskRunWiring _buildTaskContext(Account a, RunTarget t, SaveState save) {
    return (
      contextOf: (stepParams) => save.buildContext(
        slotInfo: a.slotOrNull(t.slot) ?? SlotInfo(index: t.slot),
        catalog: FunctionOpenCatalog(),
        hasStudent: a.slotOrNull(t.slot)?.hasStudent ?? false,
        tables: gameInfo?.table,
        accountId: a.id,
        hasWebLogin: a.webCookies.isNotEmpty,
        forumSigninRecord: forumSigninRecord,
        // 「按参数才判得了」的规则要读正在跑的那一步的参数（刷图今日次数）。
        stepParams: stepParams,
      ),
      configOf: gameInfo == null ? null : (table) => gameInfo!.table(table),
      // 道具/buff id → 中文名（`PropsCatalog` + `BuffScene` 表 `name` 兜底）：
      // 领奖回包 `give` 末项常是 `type=="buff"`（在线奖励），日志不许打裸 id。
      itemNameOf: (id) => rewardItemName(
        id,
        tables: gameInfo?.table,
        propName: PropsCatalog.instance.nameOf,
      ),
      bagCountOf: (id) => bagItemCount(save.info, id),
      // 「这些道具放得下吗」——底层查询（官方 getHasEmptyByItemIds 同构）：
      // 背包事实来自进档回包（`info.bag`），`isConsume` 来自 `Prop` 表（热表）。
      // 判断不了就返回 null，任务照常跑（不猜）。
      bagRoomOf: (ids) => bagRoomFor(
        save.info,
        ids,
        classOf: (id) => bagClassOf(gameInfo?.table('Prop'), id),
      ),
      // **实时**背包空格（按桶）：与 `bagRoomOf` 同一个 `save.info`，
      // 所以同一次运行里前面的步骤把包装满，后面的轮次立刻看得见。
      bagFreeOf: () => bagCellsOf(
        save.info,
        classOf: (id) => bagClassOf(gameInfo?.table('Prop'), id),
      ),
      // 背包满 → 挂起等人清理（顶部横幅 + 继续/放弃，见 `services/bag_pause.dart`）。
      onBagFull: bagPause.ask,
      // **实时**存档镜像（只读）：速通能量 `info.sweepEnergy` / 月卡 buff `info.buffs`
      // 这类原始字段的判据在这里读（见 `tasks/sweep_guard.dart`）。
      saveInfoOf: () => save.info,
      // 掉落领取并发（设置页可调，默认 16）：注入给刷图这类逐件领取的任务。
      dropClaimConcurrency: settings.dropClaimConcurrency,
      // 网页活动取数接缝：用账号 webCookies 播种一个临时 HttpSession 发表单。
      // cookie 缺失 → webCookies 为空，服务端回 key:100，任务据此友好失败。
      webPost: (url, form) async {
        final s = HttpSession();
        a.webCookies.forEach(s.setCookie);
        try {
          final body = form.entries
              .map(
                (e) =>
                    '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
              )
              .join('&');
          final reply = await s.post(
            url,
            body: body,
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
          );
          return reply.body;
        } finally {
          await s.close();
        }
      },
      // 论坛签到的当日记录（本机落盘）：任务跑成功时写「今天已签 + 连续 N 天」。
      forumSigninRecord: forumSigninRecord,
    );
  }

  /// 用 auth 返回的 `user.records` 刷新账号的存档槽（保留清单/勾选）。
  Future<void> _refreshSlots(Account a, GameSession session) async {
    try {
      final payload = AuthPayload.parse(session.authBody);
      if (payload.slots.isEmpty) return;
      a.mergeSlots([
        for (final s in payload.slots)
          (
            index: s.index,
            status: s.status,
            roleName: s.roleName,
            roleLevel: s.roleLevel,
            roleName2: s.roleName2,
            roleLevel2: s.roleLevel2,
            createdAt: s.createdAt,
            blockTime: s.blockTime,
          ),
      ], at: clock.now());
      await repos.putAccount(a);
    } on Object catch (e) {
      log.debug('run', '${a.label} 存档槽解析失败（忽略）：$e');
    }
  }

  /// 给后台 probe 复用的请求闸门。
  ///
  /// probe 不直接拿 `session.request`：它必须和任务执行共享同一账号的
  /// [DailyCounters]（每日上限 / 最小间隔 / 危险路由保护），并且回包仍由
  /// [SaveState.applyResponse] 单点消费。调用方还需按 `TaskProbe.readRoutes`
  /// 校验路由白名单。
  RequestGate probeGate({
    required Account account,
    required GameSession session,
    required SaveState save,
  }) => _makeGate(session, account, save);

  /// 请求门 + 存档镜像增量（P4：回包是任务状态与资产的**唯一**增量通道，
  /// 一处消费）—— 全部交给 [SaveState]（官方 `RequestProxy.updateSaveData`
  /// + 各 proxy `initData` 等价）：`coin` 增减、背包增删、任务/每日/时间。
  /// 增量**不落盘、不投影**：镜像就是权威源，它自己变更后发通知
  /// （`SessionRegistry.mirrorChanges` → UI 单点订阅重算），零额外网络往返
  /// （官方同构：会话内无整档重读）。
  RequestGate _makeGate(GameSession session, Account a, SaveState save) {
    final admission = TicketSpendAdmission(
      save: save,
      settings: settings,
      ledger: _ticketLedgerOf(a.id),
      tables: gameInfo?.table,
      // 只读预检：不走 RequestGate，避免“准入里再准入”；
      // `canEnterCopy` 本身不扣点券，结果会写回免费次数耗尽状态。
      read: (route, body) => session.request(route, body),
      log: log,
      guardedRoutes: guard.spendTicket,
      // 产品当前阶段：底层预算能力完整，但用户入口未开放，默认连预算模式也不放行。
      allowPaid: false,
    );
    return RequestGate(
        // 发包前先按官方判据决定「这一包走不走二级密码通道」：
        // 战斗类道具（`isBattle == 1`）官方根本不塞 password（见 [_isBattleUseItem]）。
        send: (route, body) => session.request(
          route,
          body,
          skipSecondPassword: _isBattleUseItem(route, body),
        ),
        log: log,
        clock: clock,
        guard: guard,
        dailyLimit: settings.dailyLimit,
        minIntervalMs: settings.minIntervalMs,
        // 点券只有一份判断（2026-10-25 定稿）：策略=不使用点券 → 允许 0
        // （任何扣费都当场熔断）；策略=使用点券 → 允许设置的「可用上限」。
        // `< 0`（不限制）只留给探针 / 旧单测，生产恒 >= 0。
        ticketLimit: settings.spendMode == SpendMode.dailyBudget
            ? settings.dailyTicketLimit
            : 0,
        spendAdmission: admission,
        // 同一账号共用一份「今日」计数（跨存档 / 跨多次运行累计）。
        counters: _dailyCounters.putIfAbsent(a.id, DailyCounters.new),
      )
      // 回包增量一处消费；镜像内容真变了它自己发通知（`SaveState.onChanged`
      // → `registry.mirrorChanges` → `accountsProvider`），页面据此重算 ——
      // 不再「每步把镜像抄进 SlotInfo 再落盘」去凑一条通知（2026-10-17 收口）。
      ..onResponse = (route, body, resp) {
        save.applyResponse(route, resp, request: body);
      };
  }

  /// 官方 `UseItemCmd.as:115-118`：`propVo.isBattle == 1` 时 `hasPasswordCheck = false`
  /// → 战斗类道具（回元露等）**根本不经过二级密码通道**（`:141` 直连 `cmdRequestServer`）。
  /// 我们按同一判据决定这一包走不走密码通道：只有 `scene.itemHandler.useItem`
  /// 且 `Prop[id].isBattle == 1` 才跳过（不拦、不注入 password）。
  ///
  /// **配置表拿不到 → 不跳过**（照旧按受保护路由处理）—— 不猜。
  bool _isBattleUseItem(String route, Object? body) {
    if (route != 'scene.itemHandler.useItem') return false;
    final gi = gameInfo;
    if (gi == null || body is! Map) return false;
    final raw = body['id'];
    final id = '${raw ?? ''}';
    if (id.isEmpty) return false;
    final prop = gi.table('Prop');
    if (prop is! Map) return false;
    final row = prop[id] ?? (raw == null ? null : prop[raw]);
    if (row is! Map) return false;
    return asInt(row['isBattle'], orElse: 0) == 1;
  }

  /// P5-Q1A：执行遇未登录账号 → **隐式自动上线**（等价于替用户点登录）；
  /// 已在线直接复用 —— 同账号恒一条连接（顶号防护）。
  ///
  /// 上线**只做一次**：失败原样上抛，由 [_runOne] 记日志后跳到下一个目标
  /// （DEV.md §0 P1「不重试只日志」+ §0.1「现在不做重试类能力」）。
  Future<GameSession> _ensureOnline(Account a) async {
    final online = registry.online(a.id);
    if (online != null) {
      return online;
    }
    log.debug('run', '${a.label} 未在线，自动上线');
    return await registry.login(a);
  }
}

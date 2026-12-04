/// 自动执行总控：**一个调度模型**（一张条目表 + 一个「下次什么时候」）。
///
/// 所有条目都长在 [BackgroundEntry] 上（`phase / nextAt / last* / message`），
/// 区别只有「谁决定下一次」：
/// * [ScheduleEntryState]：**时间驱动** —— 下次 = 你配的 `HH:mm`（日常方案 / 一键方案）；
/// * [TaskQueueItem]：**任务驱动** —— 下次 = 任务自己说（`TaskInfo.isFinished` +
///   规则/触发声明的 `nextAt`），没做完就一直续，做完了就出队。
///
/// 到点唤醒只认 `nextAt`（[AutomationScheduler] 一个 Timer）；跑完去哪只认
/// [_nextRunAfter]（任务续跑）与 `nextScheduleFor`（定时）两处，别处不再各判一遍。
///
/// 所有执行仍走 [RunService.runMany]（P1：一次 run 内不重试）；不轮询服务器。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/clock.dart';
import '../core/logger.dart';
import '../data/repos.dart';
import '../domain/account.dart';
import '../domain/bag.dart';
import '../domain/job.dart';
import '../domain/multiplayer.dart';
import '../domain/plan.dart';
import '../domain/run.dart';
import '../domain/run_events.dart';
import '../domain/schedule.dart';
import '../engine/gate.dart';
import '../gameinfo/service.dart';
import '../tasks/service/dangerous_routes.dart';
import '../tasks/task.dart';
import '../tasks/trigger.dart';
import '../tasks/trigger_registry.dart';
import 'account_service.dart';
import 'automation_scheduler.dart';
import 'background_models.dart';
import 'background_schedule.dart';
import 'background_targets.dart';
import 'forum_signin_record.dart';
import 'function_open_catalog.dart';
import 'multiplayer/runner.dart';
import 'run_service.dart';
import 'session_registry.dart';

export 'background_models.dart';

// 同一个类的分块实现（见各文件头）：定时 / 任务续跑 / 对外视图与持久化。
part 'bg_queue.dart';
part 'bg_schedule.dart';
part 'bg_view.dart';

class _PendingRun {
  _PendingRun({
    required this.stateKey,
    required this.targets,
    this.occurrence,
    this.multiplayerJob,
  });

  final String stateKey;
  final List<RunTarget> targets;

  /// 定时点 `yyyy-MM-dd HH:mm`；手动“立即执行”为 null。
  final String? occurrence;

  /// 多人方案（非空时这一趟交给 `MultiplayerService`，不看 [targets]）。
  final Job? multiplayerJob;
}

class _PlanRef {
  _PlanRef(this.account, this.slot, this.plan);

  final Account account;
  final SlotInfo slot;
  final SlotPlan plan;
}

/// 后台条目「这一趟跑完/评估完，下次去哪」—— **任务级续跑的唯一判定结果**。
///
/// 三种可能正好对应 [TaskInfo.isFinished] 的三态：
/// * [Task] 说做完了 → [_Done]（出队）；
/// * 没做完 + 给得出时刻 → [_At]；
/// * 没做完 + 算不出时刻 → [_WaitSignal]（等存档/结算/登录信号）。
sealed class _NextRun {
  const _NextRun();
}

class _Done extends _NextRun {
  const _Done();
}

class _At extends _NextRun {
  const _At(this.at);

  /// 本机时间（已按服务器时间差值换算过）。
  final DateTime at;
}

class _WaitSignal extends _NextRun {
  const _WaitSignal();
}


/// 自动执行总控（唯一调度器 + 单队列）。
///
/// 时间到点由 [AutomationScheduler] 按最早到期时间唤醒；任务结算、存档变化、
/// 登录、活动配置刷新等信号也会立即补一次检查。`tickPeriod` 只是兜底上限，
/// 不是“每 N 秒全量轮询”的语义。
///
/// **与任务的分工**（`tasks/trigger.dart`）：任务只声明「什么时候再看一眼 / 哪些信号
/// 叫醒我 / 要不要先问服务器」，本类按 `taskType` 查 [triggerOf] / [probeOf]，
/// **不写任何具体任务的分支**；没登记触发声明的任务保持旧行为（引擎的聚合
/// `nextCheckAt` + 任何信号都叫醒）。
class BackgroundService extends ChangeNotifier {
  BackgroundService({
    required this.repos,
    required this.settings,
    required this.accounts,
    required this.registry,
    required this.runs,
    this.multiplayer,
    required this.log,
    required this.clock,
    required this.guard,
    required this.engine,
    required this.catalog,
    required this.gameInfo,
    this.forumSigninRecord,
    this.tickPeriod = const Duration(seconds: 30),
    this.timerFactory = oneShotTimerFactory,
  }) {
    _scheduler = AutomationScheduler(
      onFire: tick,
      clock: clock,
      fallback: tickPeriod,
      timerFactory: timerFactory,
    );
    _reposSub = repos.changes.listen((_) => _onReposChanged());
    _registrySub = registry.events.listen((e) {
      // 登录/断线会改变“能不能跑”；登录成功立即重查等待登录的条目。
      if (e.online) _wakeForSignal(TriggerSignal.loginChanged);
    });
    _runSub = runs.events.stream.listen((e) {
      if (e.phase == RunPhase.runFinish) {
        _wakeForSignal(TriggerSignal.taskSettled);
      }
    });
    gameInfo.snapshot.addListener(_onGameInfoChanged);
    _loadQueue();
    runs.onStepSettled = _onStepSettled;
    _reloadSchedules();
    _schedulesDirty = false;
    // 初始视图即“已经通知过”的状态：空闲 tick 不再白唤醒 UI。
    _lastViewSignature = _viewSignature();
  }

  final JsonRepos repos;
  final SettingsRepo settings;
  final AccountService accounts;
  final SessionRegistry registry;
  final RunService runs;

  /// 多人任务执行器（定时到点时按 `Job.kind` 分支交给它）。
  /// null = 未装配（单元测试便捷构造；生产由 `bootstrap` 注入）。
  final MultiplayerService? multiplayer;
  final Logger log;
  final Clock clock;
  final GuardRules guard;
  final ExecutabilityEngineBase engine;
  final FunctionOpenCatalogBase catalog;
  final GameInfoService gameInfo;
  final ForumSigninRecordBase? forumSigninRecord;
  final Duration tickPeriod;
  final Timer Function(Duration, void Function(Timer)) timerFactory;

  /// **后台调度的唯一一张表**：方案定时 + 任务续跑。
  ///
  /// 两种条目共用 [BackgroundEntry] 那套「下次什么时候」的骨架，区别只在
  /// 「谁决定下一次」：定时由你配的 `HH:mm` 算，续跑由任务自己说
  /// （`TaskInfo.isFinished` + `nextCheckAt`）。对外仍按两个视图暴露
  /// （`scheduleStates` / `queueItems`），页面与既有 API 不用改。
  final Map<String, BackgroundEntry> _entries = <String, BackgroundEntry>{};
  /// 定时视图（只读迭代）。
  Iterable<ScheduleEntryState> get _schedules =>
      _entries.values.whereType<ScheduleEntryState>();

  /// 任务续跑视图（只读迭代）。
  Iterable<TaskQueueItem> get _queue =>
      _entries.values.whereType<TaskQueueItem>();

  /// 按 key 取定时条目（不是定时 → null）。
  ScheduleEntryState? _sched(String key) {
    final e = _entries[key];
    return e is ScheduleEntryState ? e : null;
  }

  /// 按 key 取续跑条目（不是续跑 → null）。
  TaskQueueItem? _item(String key) {
    final e = _entries[key];
    return e is TaskQueueItem ? e : null;
  }

  final Map<String, String> _targetOccurrence = <String, String>{};
  final Set<String> _queueRunning = <String>{};
  final List<_PendingRun> _pending = <_PendingRun>[];

  late final AutomationScheduler _scheduler;
  StreamSubscription<void>? _reposSub;
  StreamSubscription<RegistryEvent>? _registrySub;
  StreamSubscription<EngineEvent>? _runSub;
  bool _busy = false;
  bool _paused = false;
  bool _disposed = false;
  bool _started = false;

  /// 定时配置（账号 / 方案 / 一键方案）是否变过：变过才在下一次 tick 重载。
  bool _schedulesDirty = false;

  /// 上一次 [notifyListeners] 时的「视图签名」；没变就不通知。
  String _lastViewSignature = '';

  /// 方案定时的展示状态（日常方案 / 一键方案）。
  List<ScheduleEntryState> get scheduleStates {
    final order = <String, int>{
      for (var i = 0; i < repos.jobs().length; i++)
        'job:${repos.jobs()[i].id}': i,
    };
    final out = _schedules.toList()
      ..sort((a, b) {
        final ai = a.source == ScheduleSource.job
            ? (order[a.key] ?? 999)
            : 1000;
        final bi = b.source == ScheduleSource.job
            ? (order[b.key] ?? 999)
            : 1000;
        final c = ai.compareTo(bi);
        return c != 0 ? c : a.title.compareTo(b.title);
      });
    return List<ScheduleEntryState>.unmodifiable(out);
  }

  /// 候领 / 循环队列。
  List<TaskQueueItem> get queueItems {
    final out = _queue.toList()
      ..sort((a, b) {
        final an = a.nextAt?.millisecondsSinceEpoch ?? 0;
        final bn = b.nextAt?.millisecondsSinceEpoch ?? 0;
        return an.compareTo(bn);
      });
    return List<TaskQueueItem>.unmodifiable(out);
  }

  /// 某个「账号 · 存档」当前有哪些**会在这个存档激活时自动跑**的后台任务，
  /// 按三类分组：定时 / 候领 / 循环。
  ///
  /// 用于「退出账号 / 切换存档」前提示：离开这个档后，这些任务会暂停（后台只在
  /// 对应存档激活时执行）。**按存档精确过滤**：方案定时看 `accountId + slot`；
  /// 一键方案定时则解析其 `targets` 是否命中该账号 + 档。
  ///
  /// 口径与后台真实执行一致：**不列** `done` / `disabled` / `invalid` 的条目。
  SlotBackgroundTasks backgroundTasksForSlot(String accountId, int slot) {
    final scheduled = <String>[];
    final waitClaim = <String>[];
    final cycle = <String>[];
    bool dead(BackgroundPhase p) =>
        p == BackgroundPhase.done ||
        p == BackgroundPhase.disabled ||
        p == BackgroundPhase.invalid;

    for (final q in _queue) {
      if (q.accountId != accountId || q.slot != slot) continue;
      if (dead(q.phase)) continue;
      final name = q.title.isNotEmpty ? q.title : q.taskType;
      if (q.mode == TaskBackgroundMode.cycle) {
        cycle.add(name);
      } else if (q.mode == TaskBackgroundMode.waitClaim) {
        waitClaim.add(name);
      }
    }
    for (final st in _schedules) {
      if (dead(st.phase)) continue;
      if (st.source == ScheduleSource.job) {
        final job = repos.job(st.jobId ?? '');
        if (job == null) continue;
        final hit = _targetsOfJob(
          job,
        ).any((t) => t.account.id == accountId && t.slot == slot);
        if (!hit) continue;
      } else {
        if (st.accountId != accountId || st.slot != slot) continue;
      }
      scheduled.add(st.title);
    }
    return SlotBackgroundTasks(
      scheduled: List<String>.unmodifiable(scheduled),
      waitClaim: List<String>.unmodifiable(waitClaim),
      cycle: List<String>.unmodifiable(cycle),
    );
  }

  String get issueSignature => <String>[
    ...scheduleStates.map((s) => s.issueKey),
    ...queueItems.map((s) => s.issueKey),
  ].where((s) => s.isNotEmpty).join('||');

  bool get paused => _paused;
  bool get busy => _busy;

  void start() {
    if (_disposed || _started) return;
    _started = true;
    _scheduler.start();
  }

  Future<void> disposeService() async {
    if (_disposed) return;
    _disposed = true;
    _scheduler.dispose();
    await _reposSub?.cancel();
    _reposSub = null;
    await _registrySub?.cancel();
    _registrySub = null;
    await _runSub?.cancel();
    _runSub = null;
    gameInfo.snapshot.removeListener(_onGameInfoChanged);
    runs.onStepSettled = null;
    // 退出前把队列落盘，避免“刚入队就关程序”丢任务。
    await settings.setTaskQueue(<Map<String, Object?>>[
      for (final item in _queue) item.toJson(),
    ]);
    dispose();
  }

  void pauseAll() {
    _paused = true;
    // 定时 / 续跑同一张表：一次遍历，两段不再各写一遍（避免以后加第三种来源又漏一处）。
    for (final e in _entries.values) {
      if (e.phase == BackgroundPhase.invalid) continue;
      e
        ..phase = BackgroundPhase.paused
        ..message = '已暂停全部自动触发';
    }
    _notify();
  }

  void resumeAll() {
    _paused = false;
    for (final e in _entries.values) {
      if (e.phase != BackgroundPhase.paused) continue;
      if (e.message != '已暂停全部自动触发') continue;
      e
        ..phase = BackgroundPhase.waiting
        ..message = '';
    }
    _notify();
    _scheduler.wake();
  }

  /// 取某个方案定时条目的当前配置（复制一份，弹窗内改不会直接落盘）。
  ScheduleConfig? scheduleFor(String stateKey) {
    final st = _sched(stateKey);
    return st == null ? null : _configOf(st)?.copy();
  }

  /// 保存某个方案定时条目的配置（时间 / 星期 / 危险开关 / 启停）。
  Future<void> updatePlanSchedule(String stateKey, ScheduleConfig cfg) async {
    final st = _sched(stateKey);
    if (st == null || st.source != ScheduleSource.plan) return;
    final ref = _planOf(st);
    if (ref == null) return;
    ref.plan.schedule = cfg;
    await accounts.put(ref.account);
  }

  /// 删除一条定时（只删定时，不删方案/一键方案）。
  Future<void> deleteSchedule(String stateKey) async {
    final st = _sched(stateKey);
    if (st == null) return;
    if (st.source == ScheduleSource.plan) {
      final ref = _planOf(st);
      if (ref == null) return;
      ref.plan.schedule = null;
      await accounts.put(ref.account);
    } else {
      final job = repos.job(st.jobId ?? '');
      if (job == null) return;
      job
        ..trigger = JobTrigger.manual
        ..triggerConfig = null
        ..triggerEnabled = true;
      await repos.putJob(job);
    }
    _entries.remove(stateKey);
    _notify();
  }

  /// 加入方案/打开开关时先把任务放进后台队列，后台页立刻能看到。
  /// 队列条目只是“等待”，真正是否可领仍由下一次 tick 评估。
  void ensureQueueForStep({
    required Account account,
    required int slot,
    required Plan plan,
    required PlanStep step,
  }) {
    if (plan.id.isEmpty || !step.autoContinue) return;
    final info = getDailyTaskInfo(step.taskType);
    if (info == null || info.background == TaskBackgroundMode.none) return;
    final key = _queueKey(account.id, slot, plan.id, step.taskType);
    final ref = _refOf(account, slot, plan);
    final title = ref == null
        ? info.title
        : _titleOf(info, _contextOf(ref, step));
    final item =
        _item(key) ??
        TaskQueueItem(
          key: key,
          accountId: account.id,
          accountLabel: account.label,
          slot: slot,
          planId: plan.id,
          planName: plan.name,
          taskType: step.taskType,
          title: title,
          mode: info.background,
          params: step.params,
        );
    item
      ..accountLabel = account.label
      ..planName = plan.name
      ..title = title
      ..params = step.params
      ..phase = BackgroundPhase.waiting
      ..nextAt = null
      ..message = '';
    _entries[key] = item;
    _saveQueue();
    _notify();
    _scheduler.wake();
  }

  /// 任务配置里的「没跑完时自动继续」开关。
  Future<void> setStepAutoContinue({
    required String accountId,
    required int slot,
    required String planId,
    required int stepIndex,
    required bool enabled,
  }) async {
    final a = repos.account(accountId);
    if (a == null) return;
    final s = a.slotOrNull(slot);
    if (s == null) return;
    SlotPlan? plan;
    for (final p in s.plans) {
      if (p.id == planId) plan = p;
    }
    if (plan == null || stepIndex < 0 || stepIndex >= plan.steps.length) {
      return;
    }
    final step = plan.steps[stepIndex];
    step.autoContinue = enabled;
    await accounts.put(a);
    final key = _queueKey(accountId, slot, planId, step.taskType);
    if (enabled) {
      ensureQueueForStep(account: a, slot: slot, plan: plan, step: step);
      return;
    }
    _entries.remove(key);
    _saveQueue();
    _notify();
    _scheduler.wake();
  }

  void removeQueueItem(String key) {
    _entries.remove(key);
    _saveQueue();
    _notify();
    _scheduler.wake();
  }

  /// 测试/调试：手动驱动一次检查。
  /// 「目标存档没激活」的等待文案 —— `_pump` 写它、`onSaveStateChanged` 认它，
  /// 两处共用一句话（改文案不会让复活信号失效）。
  static const String _kWaitingSlotMessage = '等待存档激活（后台不切档）';

  Future<void> tick() async {
    if (_disposed) return;
    if (_busy) {
      // 正在跑一轮检查：稍后再来，不要把这次信号丢了。
      _scheduler.scheduleAt(clock.now().add(const Duration(milliseconds: 100)));
      return;
    }
    _busy = true;
    try {
      if (_schedulesDirty) {
        // 先复位再重载：重载过程中又写 repos 时，变化不会丢，下轮再重载。
        _schedulesDirty = false;
        _reloadSchedules();
      }
      if (_paused) return;
      await _collectDue();
      await _pump();
      await _tickQueue();
    } finally {
      _busy = false;
      _notify();
      _scheduler.scheduleAt(_nextWakeAt());
    }
  }

  /// 下一次需要检查的最早时间；没有明确时间时交给 scheduler 的 fallback。
  ///
  /// **两种条目走同一个循环**：定时看「配置算出来的下一次」，续跑看「任务给的下次」；
  /// 谁早谁先醒（定时条目此刻正落在宽限期内 → 立刻醒）。
  DateTime? _nextWakeAt() {
    // 有任务正在跑时不要按“过期 nextAt”自唤醒；runFinish 会再补信号。
    if (_paused || runs.running || (multiplayer?.running ?? false)) return null;
    final now = clock.now();
    DateTime? earliest;
    void take(DateTime at) {
      final t = at.isBefore(now) ? now : at;
      if (earliest == null || t.isBefore(earliest!)) earliest = t;
    }

    for (final e in _entries.values) {
      if (e.phase == BackgroundPhase.invalid ||
          e.phase == BackgroundPhase.paused ||
          e.phase == BackgroundPhase.queued ||
          e.phase == BackgroundPhase.running ||
          e.phase == BackgroundPhase.done ||
          e.phase == BackgroundPhase.disabled) {
        continue;
      }
      final st = e is ScheduleEntryState ? e : null;
      if (st != null) {
        final cfg = _configOf(st);
        if (cfg == null) continue;
        final due = dueScheduleFor(
          cfg,
          now,
          lastFiredKey: settings.triggerLastFired[st.key],
        );
        if (due != null) return now;
        final next = nextScheduleFor(cfg, now);
        if (next != null) take(next);
        continue;
      }
      // 续跑：nextAt 为空 = 等信号 / 等兜底检查，不在当下反复自唤醒。
      final at = e.nextAt;
      if (at != null) take(at);
    }
    return earliest;
  }

  /// nextCheckAt 已经到/已过但任务仍不可执行时的下一次兜底检查，
  /// 避免单 Timer 在“nextAt == now”上原地打转。
  DateTime _recheckAfter(DateTime at, DateTime now) =>
      at.isAfter(now) ? at : now.add(tickPeriod);

  bool get _hasWaitingQueue => _queue.any(
    (q) =>
        q.phase == BackgroundPhase.waiting ||
        q.phase == BackgroundPhase.waitingLogin ||
        q.phase == BackgroundPhase.waitingCondition,
  );

  /// 组合根转发存档镜像变化（A19：mirrorChanges 只在 bootstrap 单点订阅）。
  ///
  /// 前置任务完成 / 活动进度同步后，等待条件的后台任务需要立即重算。
  void onSaveStateChanged() {
    // 进档 / 切档也是「上一轮因档未激活被跳过」的定时的复活信号：直接叫醒调度器，
    // 让 `_collectDue` 在宽限窗口（30 分钟）内把那次触发重新收上来 —— 不能指望
    // `_wakeForSignal`，它在没有候领队列时会直接返回。
    if (_schedules.any(
      (e) =>
          e.phase == BackgroundPhase.waiting && e.message == _kWaitingSlotMessage,
    )) {
      _scheduler.wake();
    }
    _wakeForSignal(TriggerSignal.saveChanged);
  }

  void _onGameInfoChanged() {
    // 活动开关 / 配置表刷新后，原本 blocked 的候领任务可能变得可领。
    if (_hasWaitingQueue) _wakeForSignal(TriggerSignal.activityChanged);
  }

  /// 程序回到前台（启动后第一帧 / 从后台恢复）：时间基准可能已经跳过。
  ///
  /// 除了按信号唤醒声明了 `appResumed` 的任务，还要**无条件重排一次**定时 ——
  /// 休眠期间到点的方案定时得在宽限期内补上（`AutomationScheduler` 的 30 秒兜底
  /// 依赖系统定时器，睡醒后不一定马上到）。
  void onAppResumed() {
    if (!_started || _disposed) return;
    _wakeForSignal(TriggerSignal.appResumed);
    _scheduler.wake();
  }

  /// 外部状态信号：任务结算 / 存档变化 / 登录 / 活动配置刷新 / 回到前台。
  ///
  /// 只唤醒**声明了这条信号的**任务（`TaskTrigger.wakeOn`）；没登记触发声明的旧任务
  /// 一律唤醒（其它任务行为保持不变）。唤醒只清掉「原来的下次时间」，由本轮 tick
  /// 重新评估 —— 不在这里执行任何任务动作。
  void _wakeForSignal(TriggerSignal signal) {
    // 正在执行时先不插队；RunService 的 runFinish 会再补一次唤醒。
    if (!_started || _disposed || runs.running || !_hasWaitingQueue) return;
    var woke = false;
    for (final q in _queue) {
      // 登录是执行前提，不属于任务自己的触发声明：登录/回前台后直接恢复等待，
      // 让本轮 tick 立即检查；否则会一直等到 30 秒兜底才动。
      if (q.phase == BackgroundPhase.waitingLogin) {
        if (signal != TriggerSignal.loginChanged &&
            signal != TriggerSignal.appResumed) {
          continue;
        }
        q
          ..phase = BackgroundPhase.waiting
          ..nextAt = null
          ..message = '';
        woke = true;
        continue;
      }
      if (q.phase != BackgroundPhase.waiting &&
          q.phase != BackgroundPhase.waitingCondition) {
        continue;
      }
      if (!_wakesOn(q, signal)) continue;
      // 条件可能刚满足：把原来的“下次时间”清掉，让本轮重新评估。
      q.nextAt = null;
      woke = true;
    }
    if (!woke) return;
    _notify();
    _scheduler.wake();
  }

  /// 这条队列条目认不认这个信号。
  ///
  /// 没登记触发声明、或拿不到上下文（方案/步骤已失效，下一次 tick 会清理）→ 认。
  bool _wakesOn(TaskQueueItem item, TriggerSignal signal) {
    final trigger = triggerOf(item.taskType);
    if (trigger == null) return true;
    final ref = _refOfQueue(item);
    final step = ref == null ? null : _stepOf(ref.plan, item.taskType);
    if (ref == null || step == null) return true;
    return trigger.wakeOn(_contextOf(ref, step)).contains(signal);
  }

  // ------------------------------------------------------------------
  // 对外视图（公开入口必须留在类体：扩展成员对库外不可见）
  // ------------------------------------------------------------------

  /// 后台行的「六面」：标题（解析过变体名）+ 问号提示 + ⓘ 详情判定。
  ///
  /// 页面只渲染，不自己拿引擎 —— 判定和标题都在这里收口，与日常页同源。
  QueueFace? queueFace(String key) {
    final item = _item(key);
    if (item == null) return null;
    final ref = _refOfQueue(item);
    final info = getDailyTaskInfo(item.taskType);
    final step = ref == null ? null : _stepOf(ref.plan, item.taskType);
    if (ref == null || info == null || step == null) return null;
    final ctx = _contextOf(ref, step);
    final eval = engine.evaluate(info, ctx);
    final override = eval.titleOverride;
    return QueueFace(
      title: (override == null || override.isEmpty) ? info.title : override,
      description: info.description,
      eval: eval,
    );
  }

  /// 读取队列条目的完整配置上下文；离线时也能打开配置框（用会话镜像）。
  QueueConfigView? queueConfig(String key) {
    final item = _item(key);
    if (item == null) return null;
    final ref = _refOfQueue(item);
    if (ref == null) return null;
    final info = getDailyTaskInfo(item.taskType);
    final step = _stepOf(ref.plan, item.taskType);
    if (info == null || step == null) return null;
    return QueueConfigView(
      account: ref.account,
      slot: ref.slot,
      plan: ref.plan,
      step: step,
      info: info.toTaskInfo(),
      ctx: _contextOf(ref, step),
    );
  }

  /// 保存队列条目的任务配置。方案条目写回步骤；直接运行条目只更新队列快照。
  Future<void> updateQueueConfig(
    String key, {
    required Map<String, Object?> params,
    required bool autoContinue,
  }) async {
    final item = _item(key);
    if (item == null) return;
    final ref = _refOfQueue(item);
    if (ref == null) return;
    final step = _stepOf(ref.plan, item.taskType);
    if (step == null) return;
    step
      ..params = params
      ..autoContinue = autoContinue;
    if (item.planId.isNotEmpty) {
      await accounts.put(ref.account);
    }
    item.params = params;
    if (!autoContinue) _entries.remove(key);
    _saveQueue();
    _notify();
    _scheduler.wake();
  }

  /// 视图签名没变就不通知（见 [bg_view] 的 `_viewSignature`）。
  ///
  /// `notifyListeners` 是受保护成员，只能在类体里调 —— 所以这个壳留在这里。
  void _notify() {
    if (_disposed) return;
    final sig = _viewSignature();
    if (sig == _lastViewSignature) return;
    _lastViewSignature = sig;
    notifyListeners();
  }
}

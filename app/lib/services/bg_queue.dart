part of 'background_service.dart';

/// 任务续跑（任务驱动）条目的实现：结算后续跑判定、探测、单条执行。
///
/// 「今天做完没有」只认任务自己报的 `TaskInfo.isFinished`（见 [_nextRunAfter]）；
/// 能不能跑仍由引擎四态决定，两者严格分开。
extension _BgQueue on BackgroundService {
  // ------------------------------------------------------------ 任务队列

  /// **任务级后台继续的唯一判定**：这一趟跑完（或到点评估完），条目还该不该留着、
  /// 什么时候再看。
  ///
  /// 与「能不能跑」严格分开：后者是引擎的四态（给用户看的状态芯片）。这里只认任务
  /// 自己报的 [TaskInfo.isFinished]：
  /// * `true` → [_Done]：今天做完了，出队；
  /// * `false` + 有下次时刻 → [_At]：到点再来；
  /// * `false` + 算不出时刻 → [_WaitSignal]：等存档/结算/登录信号；
  /// * `null`（任务不表态）→ **旧口径**：流水线给的 [completedHint]（跑完那一刻算出的
  ///   完成态）优先，其次是引擎现在的「已完成」—— 其它任务零改动。
  _NextRun _nextRunAfter(
    DailyTaskInfo info,
    DailyContext ctx,
    PlanStep step, {
    DateTime? extraNext,
    bool? completedHint,
  }) {
    final finished = info.isFinished?.call(ctx, step.params);
    final done =
        finished ?? (completedHint ?? engine.evaluate(info, ctx).completed);
    if (done) return const _Done();
    final at = _earlier(_nextCheckAt(info, ctx), extraNext);
    if (at == null) return const _WaitSignal();
    final now = clock.now();
    return _At(_recheckAfter(localFromServer(at, ctx.serverTime, now), now));
  }

  /// 任务自己说的「下次值得再看一眼」（**服务器时间**）：登记了触发声明就用它，
  /// 没登记退回引擎聚合的 `nextCheckAt`（没接入触发声明的任务行为不变）。
  DateTime? _nextCheckAt(DailyTaskInfo info, DailyContext ctx) {
    final trigger = triggerOf(info.type);
    return trigger == null
        ? engine.evaluate(info, ctx).nextCheckAt
        : trigger.nextAt(ctx);
  }

  /// 把判定结果写进条目（[_Done] = 出队）。落盘 / 通知由调用方负责。
  void _applyNext(
    TaskQueueItem item,
    _NextRun next, {
    required String message,
  }) {
    switch (next) {
      case _Done():
        _entries.remove(item.key);
      case _At(:final at):
        item
          ..phase = BackgroundPhase.waiting
          ..nextAt = at
          ..message = message;
      case _WaitSignal():
        item
          ..phase = BackgroundPhase.waitingCondition
          ..nextAt = null
          ..message = message;
    }
  }

  /// 账号 + 档位序号 + 方案 → [_PlanRef]（档位不存在 → null）。
  _PlanRef? _refOf(Account account, int slot, Plan plan) {
    final s = account.slotOrNull(slot);
    return s == null ? null : _PlanRef(account, s, plan);
  }

  /// 每步结算回调（签名由 `RunService` / `pipeline` 定）。
  ///
  /// 只有 `completed`（跑完那一刻算出的完成态）还会被用到 —— 作为任务**没表态**
  /// （`isFinished == null`）时的旧口径兜底；`pending / blocked / skipped / ok /
  /// hasNextCheck` 保留在契约里，但**判定不再读它们**：续不续只看任务自述，
  /// 领没领到由任务按**回包**判（`ClaimTally`），不看存档。
  void _onStepSettled({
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
    bool? direct,
  }) {
    // 右侧「运行一次」在 RunService 里会拿到一个临时的 `daily:...` 方案 id；
    // 后台队列必须存空 id，下一次 tick 才能按「直接运行」找回条目。
    final isDirect = direct ?? false;
    final planId = isDirect ? '' : plan.id;
    final key = _queueKey(account.id, slot, planId, step.taskType);
    if (_queueRunning.contains(key)) return;
    final info = getDailyTaskInfo(step.taskType);
    if (info == null ||
        info.background == TaskBackgroundMode.none ||
        !step.autoContinue) {
      if (_entries.remove(key) != null) _saveQueue();
      // 普通任务（如前置的邮件/活动任务）完成，也可能是别的候领任务的条件。
      _wakeForSignal(TriggerSignal.taskSettled);
      return;
    }
    // 跑完这一趟之后的去向：**和后台跑完用的是同一个判定**
    // （任务自己说今天做没做完，见 `TaskInfo.isFinished`）—— 不再按流水线传进来的
    // 三态各拼一套 `keep`，那正是「手动跑完留着、后台跑完却删掉」的由来。
    final ref = _refOf(account, slot, plan);
    final ctx = ref == null ? null : _contextOf(ref, step);
    final next = ctx != null
        ? _nextRunAfter(info, ctx, step, completedHint: completed)
        // 档 / 方案已经查不到（账号被删、存档槽没了）：至少别把刚跑完的条目误删，
        // 下一次 tick 的 `_refOfQueue` 会把它清掉。
        : (completed ? const _Done() : const _WaitSignal());
    if (next is _Done) {
      if (_entries.remove(key) != null) {
        _saveQueue();
        _notify();
      }
      _wakeForSignal(TriggerSignal.taskSettled);
      return;
    }
    final old = _item(key);
    final item =
        old ??
        TaskQueueItem(
          key: key,
          accountId: account.id,
          accountLabel: account.label,
          slot: slot,
          planId: planId,
          planName: isDirect ? '直接运行' : plan.name,
          taskType: step.taskType,
          title: info.title,
          mode: info.background,
          params: step.params,
        );
    item
      ..accountLabel = account.label
      ..planName = isDirect ? '直接运行' : plan.name
      // 标题统一走解析（变体名），后台页与日常页才不会两个名字。
      ..title = ctx == null ? info.title : _titleOf(info, ctx)
      ..params = step.params;
    // 待完成/阻塞（任务说还没做完）→ '等待任务条件'；有明确时刻 → '等待下一次领取'。
    _applyNext(
      item,
      next,
      message: next is _At ? '等待下一次领取' : '等待任务条件',
    );
    _entries[key] = item;
    _saveQueue();
    _notify();
    _wakeForSignal(TriggerSignal.taskSettled);
  }

  Future<void> _tickQueue() async {
    if (_paused || runs.running) return;
    final now = clock.now();
    for (final item in queueItems.toList()) {
      if (!_entries.containsKey(item.key)) continue;
      if (item.phase == BackgroundPhase.paused ||
          item.phase == BackgroundPhase.invalid) {
        continue;
      }
      if (item.nextAt != null && item.nextAt!.isAfter(now)) continue;
      final ref = _refOfQueue(item);
      if (ref == null) {
        _entries.remove(item.key);
        continue;
      }
      if (registry.online(item.accountId) == null) {
        item
          ..phase = BackgroundPhase.waitingLogin
          // 清掉过期 nextAt，避免单 Timer 立刻自唤醒空转；登录事件会再唤醒。
          ..nextAt = null
          ..message = '等待登录';
        continue;
      }
      final save = registry.saveState(item.accountId);
      // 后台**绝不主动切档**：只有当用户当前就在这个任务目标档（该存档已激活/
      // 在线）时才执行它；否则原地挂起等待，绝不让后台把用户从别的档拽过来。
      // 根治「后台任务在登录/使用中自动切到任务所属存档」的 bug —— 切到该档后
      // 会触发 saveChanged 信号，届时本项被唤醒、save.isIn 为真即正常执行。
      if (!save.isIn(item.slot)) {
        item
          ..phase = BackgroundPhase.waiting
          ..nextAt = now.add(tickPeriod)
          ..message = '等待该存档激活';
        continue;
      }
      final info = getDailyTaskInfo(item.taskType);
      if (info == null || info.background == TaskBackgroundMode.none) {
        _entries.remove(item.key);
        continue;
      }
      item
        ..accountLabel = ref.account.label
        ..planName = ref.plan.name;
      final step = _stepOf(ref.plan, item.taskType);
      if (step == null || !step.enabled || !step.autoContinue) {
        _entries.remove(item.key);
        continue;
      }
      // 后台只跑这一步；危险步骤不在后台替用户点。
      final danger = dangerousStepsOf(
        Plan(id: ref.plan.id, name: ref.plan.name, steps: <PlanStep>[step]),
        spendTicket: guard.spendTicket,
        irreversible: guard.irreversible,
      );
      if (danger.isNotEmpty) {
        item
          ..phase = BackgroundPhase.paused
          ..message = '需确认危险步骤';
        continue;
      }
      var ctx = _contextOf(ref, step);
      // 登记了 probe 的任务：先**只读**读一次最新状态，再用新状态重新评估
      // （回包由 `SaveState.applyResponse` 单点消费，见 `_readWithProbe`）。
      final probe = await _readWithProbe(item, ref, ctx);
      if (probe != null) ctx = _contextOf(ref, step);
      final eval = engine.evaluate(info, ctx);
      // 标题也在这里刷新（可能是职业变体名），存量条目的旧名字下一次 tick 自动纠正。
      final titleOverride = eval.titleOverride;
      item.title = (titleOverride == null || titleOverride.isEmpty)
          ? info.title
          : titleOverride;
      // 还不能跑（不可执行 / 待完成 / 已完成）：交给**同一个判定**决定
      // 「还留着吗 / 什么时候再看」。这里不按四态各写一套 —— 那三套口径
      // 曾经互相打架（已完成后仍挂着、阻塞后永远不重排）。
      if (eval.state != ExecState.executable) {
        final message = eval.suffix.isNotEmpty
            ? eval.suffix
            : switch (eval.state) {
                ExecState.completed => '等待下一次领取',
                ExecState.blocked => '等待开放',
                _ => '等待可领',
              };
        _applyNext(
          item,
          _nextRunAfter(info, ctx, step, extraNext: probe?.nextAt),
          message: message,
        );
        continue;
      }
      // executable: 只跑这一条任务。
      if (runs.running) return;
      await _runQueueItem(item, ref, step, info);
    }
    _saveQueue();
  }

  /// 两个「下次时间」里早的那个（都为空 → null）。
  static DateTime? _earlier(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return b.isBefore(a) ? b : a;
  }

  /// 登记了 probe 就**只读**读一次状态；没登记 / 离线 / 出错 → null。
  ///
  /// 红线②：只发官方客户端本来就会发的读取路由，不为后台方便多读服务端；
  /// 回包一律走 `SaveState.applyResponse` 这条既有收口（P4），本方法不另记存档。
  Future<ProbeResult?> _readWithProbe(
    TaskQueueItem item,
    _PlanRef ref,
    DailyContext ctx,
  ) async {
    final probe = probeOf(item.taskType);
    if (probe == null) return null;
    final session = registry.online(item.accountId);
    if (session == null) return null;
    final save = registry.saveState(item.accountId);
    final gate = runs.probeGate(
      account: ref.account,
      session: session,
      save: save,
    );
    final readRoutes = probe.readRoutes;
    try {
      return await probe.read(
        ProbeContext(
          daily: ctx,
          accountId: item.accountId,
          slot: item.slot,
          request: (route, [body]) async {
            if (!readRoutes.contains(route)) {
              throw StateError(
                'probe ${item.taskType} 未声明读取路由 $route',
              );
            }
            return gate.request(route, body ?? const <String, Object?>{});
          },
        ),
      );
    } on Object catch (e) {
      // 读不到就按「没读」处理：下一次 tick 再试，不在同一次里重试（P1）。
      log.debug('background', '读取 ${item.taskType} 状态失败：$e');
      return null;
    }
  }

  Future<void> _runQueueItem(
    TaskQueueItem item,
    _PlanRef ref,
    PlanStep step,
    DailyTaskInfo info,
  ) async {
    _queueRunning.add(item.key);
    item
      ..phase = BackgroundPhase.running
      ..lastRunAt = clock.now()
      ..message = item.mode == TaskBackgroundMode.cycle ? '正在循环' : '正在领取';
    _notify();
    try {
      final failed = <String>[];
      try {
        final results = await runs.runMany(
          targets: <RunTarget>[
            RunTarget(
              account: ref.account,
              slot: item.slot,
              planId: ref.plan.id,
              planName: ref.plan.name,
              steps: <PlanStep>[step],
            ),
          ],
          level: RunLevel.accountPlan,
          // 后台自动跑的：执行按钮只置灰、不给停止（要停请到「后台」页停用条目）。
          interactive: false,
        );
        for (final r in results) {
          for (final s in r.steps) {
            if (!s.ok) failed.add('${s.title}：${s.message}');
          }
        }
      } on Object catch (e) {
        failed.add('$e');
      }
      item
        ..lastRunAt = clock.now()
        ..lastOk = failed.isEmpty;
      if (failed.isNotEmpty) {
        item
          ..phase = BackgroundPhase.paused
          ..message = '执行失败：${failed.first}';
      } else {
        // 跑完这一趟：**由任务自己说今天做没做完**（`TaskInfo.isFinished`）。
        // 领完才出队 —— 不再是「候领跑一次就撤」；循环任务也走同一条路。
        _applyNext(
          item,
          _nextRunAfter(info, _contextOf(ref, step), step),
          message: '等待下一次领取',
        );
      }
    } finally {
      _queueRunning.remove(item.key);
      _saveQueue();
      _notify();
    }
  }

}

part of 'background_service.dart';

/// 定时（时间驱动）条目的实现：重载配置 → 收集到期 → 交给 [RunService] 执行。
///
/// **到点判据只在这里算**（`nextScheduleFor` / `_collectDue`）；任务续跑在
/// `bg_queue.dart`，两处互不调用对方的「该不该跑」判断。
extension _BgSchedule on BackgroundService {
  // ------------------------------------------------------------ 定时

  void _reloadSchedules() {
    final wanted = <String, ScheduleEntryState>{};
    for (final a in repos.accounts()) {
      for (final s in a.slots) {
        for (final p in s.plans) {
          final cfg = p.schedule;
          if (cfg == null || !cfg.enabled) continue;
          final key = 'plan:${a.id}:${s.index}:${p.id}';
          final st =
              _sched(key) ??
              ScheduleEntryState(
                key: key,
                source: ScheduleSource.plan,
                title: '${a.label} · 档${s.index} · ${p.name}',
                accountId: a.id,
                slot: s.index,
                planId: p.id,
              );
          final empty = p.steps.every((step) => !step.enabled);
          st
            ..title = '${a.label} · 档${s.index} · ${p.name}'
            ..targetCount = empty ? 0 : 1;
          if (empty) {
            st
              ..phase = BackgroundPhase.invalid
              ..message = '清单为空';
          } else if (st.phase == BackgroundPhase.invalid) {
            st
              ..phase = BackgroundPhase.waiting
              ..message = '';
          }
          wanted[key] = st;
        }
      }
    }
    for (final job in repos.jobs()) {
      if (job.trigger != JobTrigger.schedule || !job.triggerEnabled) continue;
      if (job.triggerConfig?.enabled != true) continue;
      final key = job.id;
      final st =
          _sched(key) ??
          ScheduleEntryState(
            key: key,
            source: ScheduleSource.job,
            title: job.name,
            jobId: job.id,
          );
      final targets = _targetsOfJob(job);
      st.title = job.name;
      if (job.kind == JobKind.multiplayer) {
        st.targetCount = job.runnableCount;
        if (!kMultiplayerEnabled) {
          st
            ..phase = BackgroundPhase.invalid
            ..message = '多人暂未开放';
        } else if (job.multiplayer?.validate() != null) {
          st
            ..phase = BackgroundPhase.invalid
            ..message = '多人配置不完整';
        } else if (st.phase == BackgroundPhase.invalid) {
          st
            ..phase = BackgroundPhase.waiting
            ..message = '';
        }
      } else {
        st.targetCount = targets.length;
        if (targets.isEmpty) {
          st
            ..phase = BackgroundPhase.invalid
            ..message = '目标或方案不存在';
        } else if (st.phase == BackgroundPhase.invalid) {
          st
            ..phase = BackgroundPhase.waiting
            ..message = '';
        }
      }
      wanted[key] = st;
    }
    _entries
      ..removeWhere((k, v) => v is ScheduleEntryState && !wanted.containsKey(k))
      ..addAll(wanted);
    final now = clock.now();
    for (final st in _schedules) {
      if (st.phase == BackgroundPhase.invalid) continue;
      final cfg = _configOf(st);
      if (cfg == null) continue;
      st.nextAt = nextScheduleFor(cfg, now);
    }
  }

  ScheduleConfig? _configOf(ScheduleEntryState st) {
    if (st.source == ScheduleSource.plan) {
      final a = repos.account(st.accountId ?? '');
      final p = a?.slotOrNull(st.slot ?? -1);
      if (p == null) return null;
      for (final plan in p.plans) {
        if (plan.id == st.planId) return plan.schedule;
      }
      return null;
    }
    return repos.job(st.jobId ?? '')?.triggerConfig;
  }

  _PlanRef? _planOf(ScheduleEntryState st) {
    final a = repos.account(st.accountId ?? '');
    if (a == null) return null;
    final s = a.slotOrNull(st.slot ?? -1);
    if (s == null) return null;
    for (final p in s.plans) {
      if (p.id == st.planId) return _PlanRef(a, s, p);
    }
    return null;
  }

  Future<void> _collectDue() async {
    final now = clock.now();
    final claimed = <String>{};
    for (final st in _schedules.toList()) {
      // 失败/危险步骤造成的暂停要用户看过并点「继续」；不要跨天偷偷重跑。
      if (st.phase == BackgroundPhase.invalid ||
          st.phase == BackgroundPhase.paused) {
        continue;
      }
      final cfg = _configOf(st);
      if (cfg == null) {
        st
          ..phase = BackgroundPhase.invalid
          ..message = '定时配置不存在';
        continue;
      }
      final dueAt = dueScheduleFor(
        cfg,
        now,
        lastFiredKey: settings.triggerLastFired[st.key],
      );
      if (dueAt == null) continue;
      final occurrence = scheduleKey(dueAt);
      final targets = <RunTarget>[];
      if (st.source == ScheduleSource.plan) {
        final ref = _planOf(st);
        if (ref == null) {
          st
            ..phase = BackgroundPhase.invalid
            ..message = '方案不存在';
          continue;
        }
        final key = RunService.targetKey(
          ref.account.id,
          ref.slot.index,
          ref.plan.id,
        );
        if (!_canClaimTarget(key, occurrence, claimed)) {
          // 同一分钟已有另一个定时/正在跑覆盖这个目标：记下这次定时，
          // 避免宽限期内每 30 秒重复判断。
          await settings.setTriggerLastFired(st.key, occurrence);
          // 即便这次被别的计划覆盖，展示的「下次」也要往后挪 —— 定时表不再
          // 每 30 秒全量重载（见 `_schedulesDirty`），这里得自己把过期时间换掉。
          st
            ..nextAt = nextScheduleFor(cfg, now)
            ..message = '同一时间已在其它计划执行';
          continue;
        }
        final target = RunTarget(
          account: ref.account,
          slot: ref.slot.index,
          planId: ref.plan.id,
          planName: ref.plan.name,
          steps: ref.plan.steps,
        );
        // 危险步骤不允许时**先别占目标**：让别的定时（若允许）还能跑。
        if (!_dangerAllowed(st, <RunTarget>[target])) continue;
        claimed.add(key);
        _targetOccurrence[key] = occurrence;
        targets.add(target);
      } else {
        final job = repos.job(st.jobId ?? '');
        if (job == null) continue;
        if (job.kind == JobKind.multiplayer) {
          // v1 未开放：到点也不触发（条目在 `_refreshSchedules` 已标“多人暂未开放”）。
          if (!kMultiplayerEnabled || multiplayer == null) continue;
          // 队列里已有这一次触发就不要再排：多人没有目标 key 可记（`_targetOccurrence`
          // 用不上），被日常占住的那段时间里 `_collectDue` 每个 tick 都会算到同一次到期，
          // 不判重会攒出一串同样的条目（放开后同一定时连跑多次）。
          final dup = _pending.any(
            (p) => p.stateKey == st.key && p.occurrence == occurrence,
          );
          if (dup) continue;
          _pending.add(
            _PendingRun(
              stateKey: st.key,
              targets: const <RunTarget>[],
              occurrence: occurrence,
              multiplayerJob: job,
            ),
          );
          st
            ..phase = BackgroundPhase.queued
            ..nextAt = nextScheduleFor(cfg, now)
            ..message = '等待执行';
          continue;
        }
        final candidates = <RunTarget>[];
        for (final t in _targetsOfJob(job)) {
          final key = RunService.targetKey(t.account.id, t.slot, t.planId);
          if (!_canClaimTarget(key, occurrence, claimed)) continue;
          candidates.add(t);
        }
        if (candidates.isEmpty) {
          await settings.setTriggerLastFired(st.key, occurrence);
          st
            ..phase = BackgroundPhase.waiting
            ..nextAt = nextScheduleFor(cfg, now)
            ..message = '同一时间已在其它计划执行';
          continue;
        }
        if (!_dangerAllowed(st, candidates)) continue;
        for (final t in candidates) {
          final key = RunService.targetKey(t.account.id, t.slot, t.planId);
          claimed.add(key);
          _targetOccurrence[key] = occurrence;
          targets.add(t);
        }
      }
      if (targets.isEmpty) continue;
      _pending.add(
        _PendingRun(stateKey: st.key, targets: targets, occurrence: occurrence),
      );
      st
        ..phase = BackgroundPhase.queued
        ..nextAt = nextScheduleFor(cfg, now)
        ..message = '等待执行';
    }
  }

  bool _canClaimTarget(String key, String occurrence, Set<String> claimed) {
    if (claimed.contains(key)) return false;
    if (runs.activeTargetKeys.contains(key)) return false;
    return _targetOccurrence[key] != occurrence;
  }

  bool _dangerAllowed(ScheduleEntryState st, List<RunTarget> targets) {
    final hits = <String>[];
    for (final t in targets) {
      hits.addAll(
        dangerousStepsOf(
          Plan(id: t.planId, name: t.planName, steps: t.steps),
          spendTicket: guard.spendTicket,
          irreversible: guard.irreversible,
        ),
      );
    }
    if (hits.isEmpty) return true;
    st
      ..phase = BackgroundPhase.paused
      ..message = '需确认危险步骤'
      // 暂停不是「不再定时」：展示的「下次」仍要指向下一个真实时间。
      // 定时表不再每 30 秒全量重载（见 `_schedulesDirty`），这里补一次。
      ..nextAt = nextScheduleFor(_configOf(st), clock.now());
    return false;
  }

  Future<void> _pump() async {
    final multi = multiplayer;
    if (runs.running || (multi?.running ?? false)) {
      for (final p in _pending) {
        final st = _sched(p.stateKey);
        if (st != null) st.phase = BackgroundPhase.queued;
      }
      return;
    }
    while (_pending.isNotEmpty &&
        !runs.running &&
        !(multi?.running ?? false)) {
      final req = _pending.removeAt(0);
      final st = _sched(req.stateKey);
      // 后台**绝不主动切档**：定时 / 一键方案只在目标存档已激活（用户正用这个档）
      // 时才执行；目标档未激活 → 本轮直接跳过，**不消耗这次触发、不改下次时间、
      // 不切档**，等用户进入该档（saveChanged 信号 / 宽限窗口内）由下一轮 tick
      // 重新收集并执行。根治「定时任务在登录 / 使用中自动切到任务所属存档」。
      if (st != null &&
          req.targets.any(
            (t) => !registry.saveState(t.account.id).isIn(t.slot),
          )) {
        st
          ..phase = BackgroundPhase.waiting
          ..message = BackgroundService._kWaitingSlotMessage;
        // 这次触发**不算消耗**：把「已占用这次 occurrence」放开。否则用户随后进档，
        // 下一轮 tick 会因同一 occurrence 被判成「已在其它计划执行」而**永久吞掉**这一次
        // （`_canClaimTarget` 看 `_targetOccurrence`），与「等进档后自动执行」的承诺不符。
        for (final t in req.targets) {
          final key = RunService.targetKey(t.account.id, t.slot, t.planId);
          if (req.occurrence == null || _targetOccurrence[key] == req.occurrence) {
            _targetOccurrence.remove(key);
          }
        }
        _notify();
        continue;
      }
      // 真正开始跑时才记账：排队期间关程序/崩溃，重启后还能补这一次。
      if (req.occurrence != null) {
        await settings.setTriggerLastFired(req.stateKey, req.occurrence!);
      }
      if (st != null) {
        st
          ..phase = BackgroundPhase.running
          ..lastRunAt = clock.now()
          ..message = '正在执行';
        _notify();
      }
      final failed = <String>[];
      try {
        if (req.multiplayerJob != null) {
          final m = multiplayer;
          if (m == null) {
            failed.add('多人暂未开放');
          } else {
            final result = await m.runJob(
              req.multiplayerJob!,
              interactive: false,
            );
            if (!result.ok) failed.add(result.message);
          }
        } else {
          final results = await runs.runMany(
            targets: req.targets,
            level: RunLevel.accountPlan,
            // 后台自动跑的：执行按钮只置灰、不给停止（要停请到「后台」页停用条目）。
            interactive: false,
          );
          for (final r in results) {
            for (final s in r.steps) {
              if (!s.ok) failed.add('${s.title}：${s.message}');
            }
          }
        }
      } on Object catch (e) {
        failed.add('$e');
      }
      if (st != null) {
        st
          ..lastRunAt = clock.now()
          ..lastOk = failed.isEmpty
          ..nextAt = nextScheduleFor(_configOf(st), clock.now());
        if (failed.isNotEmpty) {
          st
            ..phase = BackgroundPhase.paused
            ..message = '执行失败：${failed.first}';
        } else {
          st
            ..phase = BackgroundPhase.waiting
            ..message = '本次已执行';
        }
      }
      _notify();
    }
  }

}

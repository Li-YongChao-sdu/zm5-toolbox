part of 'background_service.dart';

/// 对外视图的**内部实现**：六面 / 配置上下文、队列落盘、视图签名。
///
/// 公开入口（`queueFace` / `queueConfig` / `updateQueueConfig`）必须留在类体里：
/// 扩展的成员对**库外**调用方不可见（扩展名是私有的），`notifyListeners` 也
/// 只许在子类实例方法里调。这里只放私有辅助。
extension _BgView on BackgroundService {
  /// 显示用标题：规则的 `titleOverride`（如「新手养成」按职业叫「斗战胜佛」）优先，
  /// 否则用任务的静态名。**后台页和日常页必须是同一个名字** —— 之前后台直接写
  /// `TaskInfo.title`，两处对不上。
  String _titleOf(DailyTaskInfo info, DailyContext ctx) {
    final override = engine.evaluate(info, ctx).titleOverride;
    return (override == null || override.isEmpty) ? info.title : override;
  }

  DailyContext _contextOf(_PlanRef ref, PlanStep step) {
    final save = registry.saveState(ref.account.id);
    final byType = <String, Map<String, Object?>>{
      for (final s in ref.plan.steps) s.taskType: s.params,
    };
    return save.buildContext(
      slotInfo: ref.slot,
      catalog: catalog,
      hasStudent: ref.slot.hasStudent,
      tables: gameInfo.table,
      bagCount: (id) => bagItemCount(save.info, id),
      accountId: ref.account.id,
      hasWebLogin: ref.account.webCookies.isNotEmpty,
      forumSigninRecord: forumSigninRecord,
      stepParams: step.params,
      stepParamsByType: byType,
    );
  }

  _PlanRef? _refOfQueue(TaskQueueItem item) {
    final a = repos.account(item.accountId);
    if (a == null) return null;
    final s = a.slotOrNull(item.slot);
    if (s == null) return null;
    if (item.planId.isEmpty) {
      // 右侧「直接运行」没有方案：用队列条目自带的参数造一个临时步骤。
      return _PlanRef(
        a,
        s,
        Plan(
          id: '',
          name: '直接运行',
          steps: <PlanStep>[
            PlanStep(taskType: item.taskType, params: item.params),
          ],
        ),
      );
    }
    for (final p in s.plans) {
      if (p.id == item.planId) return _PlanRef(a, s, p);
    }
    return null;
  }

  PlanStep? _stepOf(SlotPlan plan, String taskType) {
    for (final s in plan.steps) {
      if (s.taskType == taskType) return s;
    }
    return null;
  }

  List<RunTarget> _targetsOfJob(Job job) {
    final accountsList = repos.accounts();
    final out = <RunTarget>[];
    for (final t in resolveJobTargets(job, accountsList)) {
      if (t.plan.steps.every((step) => !step.enabled)) continue;
      out.add(
        RunTarget(
          account: t.account,
          slot: t.slot.index,
          planId: t.plan.id,
          planName: t.plan.name,
          steps: t.plan.steps,
        ),
      );
    }
    return out;
  }

  String _queueKey(
    String accountId,
    int slot,
    String planId,
    String taskType,
  ) => '$accountId|$slot|$planId|$taskType';

  void _loadQueue() {
    for (final j in settings.taskQueue) {
      final item = TaskQueueItem.fromJson(j);
      if (item.mode == TaskBackgroundMode.none) continue;
      final ref = _refOfQueue(item);
      final info = getDailyTaskInfo(item.taskType);
      final step = ref == null ? null : _stepOf(ref.plan, item.taskType);
      if (ref == null ||
          info == null ||
          step == null ||
          !step.enabled ||
          !step.autoContinue) {
        continue;
      }
      // 进程重启后不可能还在跑；回到等待态，由下一次 tick 重新判断。
      // 「暂停全部」只是内存开关，不跨进程；重启后恢复队列。
      if (item.phase == BackgroundPhase.running ||
          item.phase == BackgroundPhase.queued ||
          (item.phase == BackgroundPhase.paused &&
              item.message == '已暂停全部自动触发')) {
        item
          ..phase = BackgroundPhase.waiting
          ..message = '';
      }
      item
        ..accountLabel = ref.account.label
        ..planName = ref.plan.name
        ..title = info.title;
      _entries[item.key] = item;
    }
  }

  void _saveQueue() {
    unawaited(
      settings.setTaskQueue(<Map<String, Object?>>[
        for (final item in _queue) item.toJson(),
      ]),
    );
  }

  /// 存档 / 方案 / 一键方案被写盘（[JsonRepos.changes]）：只标脏并唤醒下一次检查。
  ///
  /// 定时配置的每一处改动（`updatePlanSchedule` / `deleteSchedule` /
  /// `setStepAutoContinue` 走 `accounts.put`，一键方案走 `repos.putJob`）都会落盘，
  /// 所以这里不用立刻全量重载——[tick] 里按 [_schedulesDirty] 合并成一次。
  void _onReposChanged() {
    _schedulesDirty = true;
    _scheduler.wake();
  }

  /// 「视图签名」：把后台页 / 状态栏能看到的字段拼成一个短字符串。
  ///
  /// 只做 O(条目数) 的字符串拼接（不碰 `params`、不建中间 Map），比一次 UI 重建
  /// 便宜得多；两次 [notifyListeners] 之间签名没变 = 界面看不出差别，直接跳过。
  String _viewSignature() {
    final b = StringBuffer(_paused ? 'p' : 'r');
    // 一张表遍历一次：先写两种条目共有的调度字段，再写各自的展示字段。
    for (final e in _entries.values) {
      b
        ..write(e is ScheduleEntryState ? '|S' : '|Q')
        ..write(e.key)
        ..write('\u0001')
        ..write(e.phase.name)
        ..write('\u0001')
        ..write(e.nextAt?.millisecondsSinceEpoch ?? 0)
        ..write('\u0001')
        ..write(e.lastRunAt?.millisecondsSinceEpoch ?? 0)
        ..write('\u0001')
        ..write(e.lastOk == null ? '-' : (e.lastOk! ? '1' : '0'))
        ..write('\u0001')
        ..write(e.message)
        ..write('\u0001');
      switch (e) {
        case ScheduleEntryState(:final title, :final targetCount):
          b
            ..write(title)
            ..write('\u0001')
            ..write(targetCount);
        case TaskQueueItem(
          :final title,
          :final accountLabel,
          :final planName,
          :final mode,
        ):
          b
            ..write(title)
            ..write('\u0001')
            ..write(accountLabel)
            ..write('\u0001')
            ..write(planName)
            ..write('\u0001')
            ..write(mode.name);
      }
    }
    return b.toString();
  }
}

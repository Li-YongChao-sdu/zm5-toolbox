import 'dart:async';

import '../core/clock.dart';
import '../core/log_events.dart';
import '../core/logger.dart';
import '../domain/account.dart';
import '../domain/bag.dart';
import '../domain/dungeon_bag.dart' show BagCells;
import '../domain/forum_signin.dart';
import '../domain/inventory_ops.dart';
import '../domain/plan.dart';
import '../domain/run.dart';
import '../domain/spend_decl.dart';
import '../domain/spend_plan.dart' show ItemNeed;

import '../tasks/task.dart';
import 'events.dart';
import 'gate.dart';

/// 一步结束后的回调（执行 / 跳过都算）。
typedef PlanStepSettledCallback = void Function(
  PlanStep step, {
  required bool completed,
  required bool pending,
  required bool blocked,
  required bool skipped,
  required bool ok,
  required bool hasNextCheck,
});

/// 一个账号的方案执行（DEV.md §4「依次执行，失败记日志继续」）。
///
/// **唯一的中断条件**（不是重试，是安全阀）：
///  1. `gate.tripped` —— 今日消息数到上限；
///  2. 用户点了「停止」。
/// 其余情况一律跑完所有步骤。
Future<Run> runPlan({
  required Account account,
  required Plan plan,
  required RequestGate gate,
  required Logger log,
  required EngineEvents events,
  required Clock clock,
  required String runId,
  bool Function()? shouldStop,

  /// 本次执行的存档槽（进 Run 记录，展示用）。
  int slot = 0,

  /// 任务查找函数；默认走 `tasks/registry.dart`。测试用它注入假任务。
  Task? Function(String type)? lookup,

  /// 可执行性判断引擎（新增：每步前重新判断）。
  ExecutabilityEngineBase? executabilityEngine,

  /// 每步前取当前任务上下文（P4：权威源是 run_service 的 `TaskStateStore`
  /// —— 推送/回包增量驱动；官方从不每步拉全量 entry，
  /// `ServerPushMessageCmd` / `TaskProxy` 双柱子保持新鲜）。
  /// 参数 = **正在跑的那一步的参数值**（`PlanStep.params`）：供「按参数才判得了」
  /// 的状态规则使用（目前只有刷图的「今日次数」要知道选的是哪个关）。
  required DailyContext Function(Map<String, Object?> stepParams) contextOf,

  /// 配置表查询（`runtime.gameInfo.table('X')`）：注入给 [TaskContext.tables]，
  /// 任务据此取「配置上限」，**不硬编码**。null = 无配置源。
  Object? Function(String table)? configOf,

  /// 道具 id → 中文名（`PropsCatalog`）：注入给 [TaskContext.itemName]。
  String? Function(String propId)? itemNameOf,

  /// 背包数量查询：注入给 [TaskContext.bagCount]。
  int? Function(String itemId)? bagCountOf,

  /// 背包放得下吗（官方 `getHasEmptyByItemIds` 同构）：**运行期**用它做「奖励放不下
  /// 就跳过这一步」的判定（见 `_bagSkipReason`）。挂在运行期存档镜像上（`RunService`
  /// 注入），不是进档快照 —— 前面的步骤把包装满也会被拦。
  BagRoom? Function(List<String> itemIds)? bagRoomOf,

  /// **实时**背包空格（按桶）：注入给 [TaskContext.bagFree]。
  /// 刷图每轮结束用它判「下一轮还放得下吗」（见 `tasks/bag_watch.dart`）。
  BagCells? Function()? bagFreeOf,

  /// **实时**存档镜像（只读）：速通能量 / 月卡 buff 这类「原始字段」判据用
  /// （见 `tasks/sweep_guard.dart`）。null = 没有镜像（单测）。
  Object? Function()? saveInfoOf,
  Future<Object?> Function()? refreshSaveInfo,

  /// 背包满 → 挂起等用户清理：注入给 [TaskContext.onBagFull]。
  /// null = 没有界面（单测 / 探针）→ 任务按「放弃」处理，不空等。
  Future<bool> Function(String title, String detail)? onBagFull,

  /// [TaskContext.dropClaimConcurrency]，由 `RunService` 从设置读（默认 256）。
  int dropClaimConcurrency = 256,

  /// [TaskContext.dungeonDefaults]：刷图设置的读取接缝（`TemplateService.defaultsFor`）。
  /// null = 没接（单测 / 探针）→ 任务按关卡默认值回退。
  Map<String, Object?> Function(String categoryKey, String levelKey)?
  dungeonDefaults,

  /// 任务运行中改了步骤参数 → 写回方案并落盘（目前羽毛洗练用）。
  Future<void> Function(int stepIndex, Map<String, Object?> params)?
  onStepParamsChanged,

  /// 每一步结束（执行 / 跳过）后的统一回调，供后台任务队列判断是否继续。
  PlanStepSettledCallback? onStepSettled,

  /// [TaskContext.webPost]：网页（4399 web）活动取数接缝，由 `RunService`
  /// 用账号 `webCookies` 播种的 `HttpSession` 实现；null = 无网页登录态。
  Future<String> Function(String url, Map<String, String> form)? webPost,

  /// [TaskContext.forumSigninRecord]：论坛签到的当日记录（本机落盘）。
  ForumSigninRecordBase? forumSigninRecord,

  /// [TaskContext.onLivenessPointGained]：领到活跃度任务奖励 → 本地把点数加进镜像
  /// （官方 `GrowthProxy.commitBack` 的本地累加；`RunService` 接
  /// `SaveState.addLivenessPoint`）。
  void Function(int points)? onLivenessPointGained,

  /// [TaskContext.onDailyQuestAccepted]：成功接取一条日常任务 → 本地把
  /// `everyDaySetting.dailyQuestCnt` +1（官方 `TaskProxy.updateDayNum` 的镜像版；
  /// `RunService` 接 `SaveState.addDailyQuestCnt`）。
  void Function()? onDailyQuestAccepted,

  /// **本次是哪一层触发的**（单任务 / 账号方案 / 总方案）—— 决定日志的层级前缀
  /// 与「层框」要不要出现（见 `core/log_events.dart` 与 `docs/STYLE.md` §9.1）。
  RunLevel level = RunLevel.accountPlan,
}) async {
  final find = lookup ?? buildDailyTask;
  final engine = executabilityEngine;

  // 层级前缀：单任务 → 空；账号方案级 → `[3/7] `；总方案级 → `账号[X] [3/7] `。
  // 层框（开始 / 结束）用 [framePrefix]（不带步骤号）；任务行用 [stepPrefix]。
  final framePrefix = level == RunLevel.totalPlan
      ? layerPrefix(account: account.label)
      : '';
  String stepPrefix(int i) => level == RunLevel.direct
      ? framePrefix
      : '$framePrefix${layerPrefix(step: i + 1, total: plan.steps.length)}';

  final run = Run(
    id: runId,
    planId: plan.id,
    planName: plan.name,
    accountId: account.id,
    accountLabel: account.label,
    startedAt: clock.now(),
    slot: slot,
  );

  events.emit(
    EngineEvent(
      RunPhase.planStart,
      accountId: account.id,
      slot: slot,
      planId: plan.id,
      planName: plan.name,
      stepCount: plan.steps.length,
    ),
  );

  /// 一步结束（跑完 / 跳过 / 失败）统一上报，UI 据此点亮任务框。
  void stepFinish(int index, StepResult sr, {bool skipped = false}) {
    events.emit(
      EngineEvent(
        RunPhase.stepFinish,
        accountId: account.id,
        slot: slot,
        planId: plan.id,
        planName: plan.name,
        stepIndex: index,
        stepCount: plan.steps.length,
        title: sr.title,
        ok: sr.ok,
        skipped: skipped,
        message: sr.message,
      ),
    );
  }

  // 层框·开始（**单任务不显示** —— 直接执行看到的就是"任务内"的信息，见 §9.1）。
  // 账号方案里只有 1 个任务时也不打框：开始/结束两行只会和任务结果重复。
  final showFrame =
      level != RunLevel.direct && plan.steps.where((s) => s.enabled).length > 1;
  if (showFrame) {
    log.info(
      'engine',
      planStartLine(framePrefix, plan.name, plan.steps.length),
    );
  }

  try {
    for (final i in seasonalExecutionOrder(plan.steps)) {
      final step = plan.steps[i];
      if (!step.enabled) continue;

      if (gate.tripped) {
        if (gate.announceTrip()) {
          log.error('engine', alertLine('今日消息数已达上限，停止该账号剩余步骤'));
        }
        break;
      }

      if (shouldStop?.call() == true) {
        run.stopped = true;
        final left = plan.steps.skip(i).where((s) => s.enabled).length;
        log.warn('engine', alertLine('已停止，剩下的 $left 步不再开始'));
        break;
      }

      // 旧刷图步骤（`dungeon_run`，2026-11-03 重构移除）：不做迁移 —— 载入时
      // 静默跳过并记一行日志（用户拍板：这次改动不考虑兼容性）。
      if (step.taskType == 'dungeon_run') {
        log.info('engine', '跳过旧刷图步骤（已随 2026-11-03 重构移除，请改用新的刷图项）');
        continue;
      }
      final task = find(step.taskType);
      if (task == null) {
        final sr = StepResult(
          taskType: step.taskType,
          title: step.taskType,
          ok: false,
          message: '未知任务类型，已在清单里标为失败',
          at: clock.now(),
          tookMs: 0,
        );
        run.steps.add(sr);
        log.error('engine', alertLine('未知任务类型 ${step.taskType}，跳过'));
        stepFinish(i, sr);
        continue;
      }

      final taskInfo =
          getDailyTaskInfo(step.taskType) ??
          DailyTaskInfo.fromTaskInfo(task.info);

      // 每步前取当前上下文（增量驱动：上一步的回包/推送已进权威源）。
      // 把**这一步的参数值**一起喂进去（只有刷图的「今日次数」规则会读它）。
      final dctx = contextOf(step.params);
      final eval = engine!.evaluate(taskInfo, dctx);
      // **运行期**环境检查（用最新数据，不是清单里的静态判定）：
      // 奖励道具放不下背包 → **一键入库腾位**（用户 2026-11-06 拍板的算法），
      // 腾够了照常跑；仓库都存满了还放不下才跳过这一步。
      // 放在这里而不是"可执行性规则"，是因为规则是给清单预先标状态的，
      // 而背包会**在同一次运行里变**（前面的刷图步骤掉落入包）。
      final warehouseOn =
          account.slots
              .where((s) => s.index == slot)
              .map((s) => s.slotSettings.bagWarehouse)
              .firstOrNull ??
          false;
      final gemAlgoOn =
          account.slots
              .where((s) => s.index == slot)
              .map((s) => s.slotSettings.gemAlgo)
              .firstOrNull ??
          false;
      final taskCtx = TaskContext(
        onRequest: gate.request,
        log: log,
        // **停止信号**：任务只在轮边界问它（`stopBeforeNextRound`），
        // 普通关还会把它交给 `BattleSim` 按秒检查（立刻退地图）。
        shouldStop: shouldStop,
        // 层级前缀（只拼在定稿行上，瞬时进度行不加 —— 见 `tasks/task.dart`）。
        stepTag: stepPrefix(i),
        params: taskStepParamsWithDefaults(
          step.params,
          taskInfo.type,
          configOf,
          dungeonDefaults,
        ),
        daily: dctx,
        tables: configOf,
        itemName: itemNameOf,
        bagCount: bagCountOf,
        bagFree: bagFreeOf,
        saveInfo: saveInfoOf,
        refreshSaveInfo: refreshSaveInfo,
        onBagFull: onBagFull,
        // 背包-仓库算法开关：判定与执行读同一份（下面那次腾位也用它）。
        bagWarehouseEnabled: warehouseOn,
        // 装备-宝石算法开关：宝石合成/镶嵌的统计范围与精确卸下用它。
        gemAlgoEnabled: gemAlgoOn,
        // 消耗从哪扣：**同一个字段**判定侧也在读（`DailyTaskInfo.spendScope`），
        // 这样「四态说可执行、跑起来说不足」在数据上就不可能（2026-11-07）。
        spendScope: taskInfo.spendScope,
        // 掉落领取并发（设置页可调）：注入给刷图这类逐件领取的任务。
        dropClaimConcurrency: dropClaimConcurrency,
        // 刷图设置（默认值模板）现取：方案里不再存每张图的执行细节。
        dungeonDefaults: dungeonDefaults,
        onParamsChanged: onStepParamsChanged == null
            ? null
            : (params) => onStepParamsChanged(i, params),
        // 网页活动取数（论坛/页游礼包）：凭账号 webCookies 鉴权。
        webPost: webPost,
        forumSigninRecord: forumSigninRecord,
        onLivenessPointGained: onLivenessPointGained,
        onDailyQuestAccepted: onDailyQuestAccepted,
      );

      // **① 取料**（声明驱动）：这一步要花什么由 `TaskInfo.spends` 声明，
      // 引擎在跑之前统一从仓库搬进背包 —— 「材料在仓库里却用不到」在这里断根。
      // 声明求值失败 → 判「数据未就绪」并跳过，**绝不裸发包赌服务端**。
      final spend = await _takeForStep(taskInfo, taskCtx);

      // **② 腾位**（奖励放不下）：一键入库（合并同种）+ 全量存，直到仓库存满。
      // 顺序必须是「先腾位、后取料」的反面 —— 取料在上一段已做完，这里存的时候
      // 白名单（本步要用的 + 本次已取过的）会把它们排除，不会被搬回仓库。
      var bagReason = _bagSkipReason(
        taskInfo,
        bagRoomOf,
        dctx,
        bagFreeOf: bagFreeOf,
      );
      if (bagReason != null && warehouseOn) {
        final out = await _storeForStep(taskCtx, spend.needs);
        final stillFull = _bagSkipReason(
          taskInfo,
          bagRoomOf,
          dctx,
          bagFreeOf: bagFreeOf,
        );
        if (stillFull != null) {
          bagReason = '$stillFull（${out.reason ?? '腾不出格子'}）';
        } else {
          bagReason = null;
        }
      }
      // **跳过判据 = 「不可执行 / 已完成 / 待完成」都跳过**（对齐 UI 与
      // `docs/TASK-FACES.md`：待完成=置灰、「运行」点不动）。
      // 三态的文案只在 `ExecutabilityResult.skipReason` 一处定义，这里不重拼。
      //
      // 例外：右侧「运行一次」（`direct`）对已完成的动作类 / 可兑换副本放行
      // （`manualRunOnCompleted`，用户 2026-11-11）。方案 / 后台的 level 不是
      // `direct`，照旧按「已完成」跳过。
      final bypassDone = level == RunLevel.direct && eval.manualRunOnCompleted;
      final skipReasons = <String>[
        if (!bypassDone) ?eval.skipReason,
        ?spend.reason,
        ?bagReason,
      ];
      if (skipReasons.isNotEmpty) {
        final why = skipReasons.join('; ');
        final sr = StepResult(
          taskType: taskInfo.type,
          title: taskInfo.title,
          ok: true,
          message: '跳过：$why',
          at: clock.now(),
          tookMs: 0,
        );
        run.steps.add(sr);
        log.info('engine', taskSkipLine(stepPrefix(i), taskInfo.title, why));
        onStepSettled?.call(
          step,
          completed: eval.completed,
          pending: eval.pending,
          blocked: eval.reasons.isNotEmpty,
          skipped: true,
          ok: true,
          hasNextCheck: eval.nextCheckAt != null,
        );
        stepFinish(i, sr, skipped: true);
        continue;
      }

      events.emit(
        EngineEvent(
          RunPhase.stepStart,
          accountId: account.id,
          slot: slot,
          planId: plan.id,
          planName: plan.name,
          stepIndex: i,
          stepCount: plan.steps.length,
          title: taskInfo.title,
        ),
      );

      // 任务开始行**已删除**（用户 2026-10-20）：快任务它和结果行同一瞬间出现，
      // 慢任务的进度行已经写着"正在跑谁" —— 没有增量信息，只多一行。
      // 执行细节（时长 / 抖动 / 战绩 / 间隔）不在方案步骤里存第二份：弹窗精简后
      // 这些键由「刷图设置」启用模板在运行时补全（见 tasks/task.dart）。
      final sw = Stopwatch()..start();
      TaskResult res;
      try {
        res = await task.run(taskCtx);
      } on Object catch (e) {
        res = TaskResult.fail('任务内部异常：$e');
        log.error('engine', alertLine('${taskInfo.title} 未捕获异常：$e'));
      }
      // **兜底收尾**：任务异常 / 提前 return 时，那两条瞬时行（进度 + 结算）也必须删掉，
      // 否则界面上会永远停着「进行中」。任务自己收尾过就直接返回。
      taskCtx.finishProgressFallback();
      sw.stop();

      // **被用户停止**：这一步照常记结果（跑完的那几轮是真跑完了），但
      // ① `Run.stopped` 要置位（方案头 / 收尾都得说「已停止」）；
      // ② 结果句补一句「（已停止）」，标记换成 ⏹（不是失败，也不是纯 ✅）。
      // 只在这里改一处，6 个多轮任务不用各写一套文案。
      if (taskCtx.stopped) run.stopped = true;
      final extra = <String>[
        ?taskCtx.usedSummary,
        ?taskCtx.unusedSummary,
      ].join(' · ');
      final base = taskCtx.stopped && !res.message.contains('已停止')
          ? '${res.message}（已停止）'
          : res.message;
      // 消耗品 / 未用消耗品**只在这一条结果行报一次**（不逐轮刷屏）。
      final message = extra.isEmpty ? base : '$base · $extra';

      final sr = StepResult(
        taskType: taskInfo.type,
        title: taskInfo.title,
        ok: res.ok,
        message: message,
        at: clock.now(),
        tookMs: sw.elapsedMilliseconds,
      );
      run.steps.add(sr);

      // 统一句式（`core/log_events.dart`）：`{前缀}{名称} · {结果}（用时） {✅/❌/⏹}`
      // —— 结果里**不重复名称**（`stripTitle` 负责），**标记在行尾**（用户 2026-10-20）。
      //
      // 耗时与「已停止」**合成一组括号**：以前是「…（已停止）（13835ms）」两个括号连着，
      // 再加毫秒数，一行末尾全是噪音（用户 2026-10-31「日志要精简」）。
      final took = tookText(sw.elapsedMilliseconds);
      final tail = taskCtx.stopped ? '已停止 · $took' : took;
      log.write(
        res.ok ? LogLevel.info : LogLevel.warn,
        'engine',
        taskDoneLine(
          stepPrefix(i),
          taskInfo.title,
          '${withoutStopTag(message)}（$tail）',
          ok: res.ok,
          stopped: taskCtx.stopped,
        ),
      );
      // **任务结算必须用任务后的状态再评估一次**：`eval` 是任务开始前的快照，
      // 任务成功写回 `SaveState` / 本地记录后，完成态可能已经变了。后台队列
      // 如果继续拿旧 `eval`，会把已经完成的任务留在队列里（重复执行 / 重复扣费）。
      final settled = onStepSettled == null
          ? eval
          : engine.evaluate(taskInfo, contextOf(step.params));
      onStepSettled?.call(
        step,
        completed: settled.completed,
        pending: settled.pending,
        blocked: settled.reasons.isNotEmpty,
        skipped: false,
        ok: res.ok,
        hasNextCheck: settled.nextCheckAt != null,
      );

      stepFinish(i, sr);
    }
  } finally {
    run.finishedAt = clock.now();
  }

  // 层框·结束（**单任务不显示**）；**账号收尾也并进这一行** —— 「账号收尾」与
  // 「方案收尾」本来就是同一件事，别再两行说一遍（用户 2026-10-20）。
  if (showFrame) {
    log.info('engine', planDoneLine(framePrefix, plan.name, run.summary));
  }
  events.emit(
    EngineEvent(
      RunPhase.accountFinish,
      accountId: account.id,
      slot: slot,
      planId: plan.id,
      planName: plan.name,
      stepCount: plan.steps.length,
      // 停止过 → UI 把方案头写成「已停止 · 完成 2/3」而不是「已完成」。
      stopped: run.stopped,
    ),
  );
  return run;
}

/// **腾位**：一键入库（合并同种）→ 仍放不下就全量存，直到仓库存满。
///
/// 白名单 = 本步要用的材料 + 本次已经取过的（[keepSetOf]）——所以"刚取出来的
/// 材料又被搬回去"这条老 bug 在这里断掉。
Future<StoreOutcome> _storeForStep(TaskContext ctx, List<ItemNeed> needs) {
  final prop = ctx.tables?.call('Prop');
  return storeAllToWarehouse(
    request: ctx.onRequest,
    info: ctx.saveInfo?.call(),
    classOf: (itemId) => bagClassOf(prop, itemId),
    keep: keepSetOf(needs, ctx.ledger),
    altOf: altIdResolver(prop),
    enabled: ctx.bagWarehouseEnabled,
    onStored: ctx.ledger.recordStore,
    log: (m) => ctx.log.info('engine', m),
  );
}

/// **取料**：按 `TaskInfo.spends` 的声明，把这一步要花的材料从仓库搬进背包。
///
/// 返回 `needs`（本步需求，腾位时要用它做白名单）与 `reason`（非空 = 这一步
/// 该跳过：声明求值不出来，或材料确实不够）。
///
/// 三条设计约束：
/// 1. **声明驱动**：任务只说"花什么"，取料由引擎统一做 —— 老实现靠每个任务
///    自己记得调 `ensureItemNeeds`，漏一个就是"材料在仓库却用不到"；
/// 2. **判不了不拦**：库存读不到 → 交给服务端裁决，绝不把"判不了"说成"不足"；
/// 3. **失败不裸发**：确实不够 → 跳过并写明缺口，一个业务包都不发。
Future<({List<ItemNeed> needs, String? reason})> _takeForStep(
  DailyTaskInfo taskInfo,
  TaskContext ctx,
) async {
  const empty = (needs: <ItemNeed>[], reason: null);
  final spec = taskInfo.spends;
  if (spec == null ||
      spec.kind != SpendKind.table ||
      !ctx.bagWarehouseEnabled) {
    return empty;
  }
  final catalog = activeSpendCatalog;
  if (catalog.isEmpty) return empty;

  final info = ctx.saveInfo?.call();
  final props = ctx.tables?.call('Prop');
  final vars =
      taskInfo.spendVars?.call(ctx.params, info, (t) => ctx.tables?.call(t)) ??
      const <String, Object?>{};
  final needs = <ItemNeed>[];
  for (final route in taskInfo.routes) {
    final rule = catalog.ruleOf(route);
    if (rule == null) continue;
    final res = resolveSpendRule(
      rule: rule,
      tables: (t) => ctx.tables?.call(t),
      args: ctx.params,
      itemVars: vars,
      info: info,
    );
    if (res.reason != null) {
      return (needs: const <ItemNeed>[], reason: res.reason);
    }
    needs.addAll(res.needs);
  }
  if (needs.isEmpty) return empty;

  final out = await takeNeeds(
    request: ctx.request,
    stock: ctx.stock,
    needs: needs,
    scope: taskInfo.spendScope,
    nameOf: ctx.itemName,
    onMoved: ctx.ledger.recordMove,
    archiveId: (id) => resolveArchiveId(props, id) ?? id,
    log: (m) => ctx.log.info('engine', m),
  );
  if (!out.ok) {
    return (needs: needs, reason: out.reason ?? '材料不足');
  }
  return (needs: needs, reason: null);
}

/// **运行期**的背包检查：这一步的奖励放不下（或没留够空格）→ 返回跳过原因；
/// 能放 / 判不了 → null。
///
/// 两条判据合在一处：① 奖励道具放得下（[BagRewards]）；② 配置要求的留空位
/// （[BagReserve]，登云梯「材料 / 消耗品各留 1 格」）。第二条独立于第一条 ——
/// 奖励算什么不知道，留空位这条硬门槛照样要满足。
///
/// 官方就是在**开局前**于客户端本地判的（`GameHighJumpMediator.as:31`，见
/// `docs/GAME-REF.md §6`「背包容量」）。判定挂在**运行期的存档镜像**上
/// （[runPlan] 的 `bagRoomOf`，由 `RunService` 注入 `save.info`）——
/// 不是进档快照，所以同一次运行里**前面的步骤（刷图掉落）把包装满**也会被拦下。
///
/// 放不下时**先腾位再判**（见 [runPlan] 里对 [freeBagRoom] 的调用）：这个函数
/// 只回答"现在还放得下吗"，腾位由调用方做。
String? _bagSkipReason(
  DailyTaskInfo taskInfo,
  BagRoom? Function(List<String> itemIds)? bagRoomOf,
  DailyContext dctx, {
  BagCells? Function()? bagFreeOf,
}) {
  final reasons = <String>[];
  final room = _bagRoomOf(taskInfo, bagRoomOf, dctx);
  if (room != null && !room.ok) reasons.add('背包已满：${room.reason}');

  // 配置里写死的「留空位」门槛（登云梯：材料 / 消耗品各留 1 格）。
  // 与奖励判定分开算：即使算不出会发什么，这条也必须满足。
  final reserve = taskInfo.bagReserve;
  if (reserve != null && !reserve.isEmpty) {
    final cells = bagFreeOf?.call();
    // 读不出空格数 → 判不了，不拦（P0）。
    if (cells != null) {
      final parts = <String>[];
      final m = cells.material;
      if (reserve.material > 0 && m != null && m < reserve.material) {
        parts.add('材料背包剩 $m 格，需留 ${reserve.material} 格');
      }
      final c = cells.consume;
      if (reserve.consume > 0 && c != null && c < reserve.consume) {
        parts.add('消耗品背包剩 $c 格，需留 ${reserve.consume} 格');
      }
      if (parts.isNotEmpty) reasons.add('背包已满：${parts.join('，')}');
    }
  }
  return reasons.isEmpty ? null : reasons.join('；');
}

/// 这一步的奖励占用判定（`null` = 没有道具奖励 / 判不了 / 没接镜像）。
///
/// 单独抽出来是因为**腾位要读两次**（腾之前一次、腾之后一次），
/// 两次必须用同一份判据，否则"腾够了"会按两个口径各说一套。
///
/// [BagRewardsKind.itemsOf] 在这里用**当前上下文**现算 id —— 白龙一次性奖励
/// 这类「发什么取决于存档里哪几行可领」的奖励，以前声明成 `deferred` 等于
/// 放弃判定，背包满了也照发，撞服务端「道具背包空间不足」整任务中止
/// （2026-11-09 修）：现在它和固定奖励走同一套「先腾位、腾不出才跳过」。
BagRoom? _bagRoomOf(
  DailyTaskInfo taskInfo,
  BagRoom? Function(List<String> itemIds)? bagRoomOf,
  DailyContext dctx,
) {
  final rewards = taskInfo.bagRewards;
  if (rewards == null) return null;
  if (rewards.kind != BagRewardsKind.items &&
      rewards.kind != BagRewardsKind.itemsOf) {
    return null;
  }
  final ids = rewards.idsFor(dctx);
  if (ids.isEmpty || bagRoomOf == null) return null;
  return bagRoomOf(ids);
}

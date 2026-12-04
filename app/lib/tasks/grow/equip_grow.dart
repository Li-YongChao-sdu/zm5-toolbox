/// 装备养成任务族 —— **一步一条**（用户 2026-11-07 二次拍板：任务就是任务，
/// 不再合并）：
///
/// * `equip_wear` 装备穿戴 —— 把背包里同部位战力更高的换到身上；
/// * `equip_strengthen` 装备强化 —— 在穿装备逐件强化到满；
/// * `equip_advance` 装备进阶 —— 在穿装备逐件进阶（可选高换低补材料）；
/// * `equip_wash` 装备洗练 —— 逐件洗练指定次数（只有新属性战力更高才替换）。
///
/// **只有「穿戴」会看背包**（用户 2026-11-09 第二次拍板）：强化 / 进阶 / 洗练
/// 只处理**身上真正在穿**的装备 —— 一件没穿就说没得做，不再拿背包里战力最高的
/// 那件"假装穿上"去算，也不再在槽空时自动先穿。想把背包里最好的换上身，先跑穿戴。
///
/// 执行体是**同一套**步骤函数（原合并任务拆回来）：`runEquipGrow` 仍是唯一入口，
/// 每条任务传一份**只开自己那一步**的 `GrowConfig`。四态规则（`rules/grow.dart`）
/// **不读任何任务参数**，只按存档事实表态。
///
/// 官方依据（不变）：
/// * 穿戴 `PutonItemCmd.as:71`：`scene.characterHandler.putOnEquip`；
/// * 强化 / 进阶 / 洗练 `RefineProxy`：`scene.equipHandler.refine|advance|reset|confirmReset`；
/// * 高换低 `PropExchProxy.as:15-17`：`scene.itemHandler.propExchange`。
///
/// 每一步都重新读 `SaveState.info`：进阶会换掉 `entityId`、穿戴会挪动在穿列表，
/// 拿旧快照继续发下一包必然错位。
library;

import '../../core/util.dart' show asInt;
import '../../domain/advance_batch.dart'
    show
        AdvanceBatchPlan,
        AdvanceCandidate,
        BatchCandidate,
        planAdvanceBatch,
        planBatch,
        sameNeeds;
import '../../domain/equ_reset.dart';
import '../../domain/equipment.dart';
import '../../domain/exchange_index.dart' show PropExchangeIndex;
import '../../domain/spend_plan.dart' show ItemNeed;
import '../../domain/stock.dart' show StockScope;
import '../bag_warehouse_helper.dart';
import '../equip_ops.dart';
import '../exchange_exec.dart';
import '../junk_sell.dart' show sellJunk;
import '../task.dart';
import 'grow_config.dart';

/// 穿戴路由 —— 官方 `PutonItemCmd.as:71`：
/// `scene.characterHandler.putOnEquip {entityId, type, index}`。
const String kEquipGrowWearRoute = 'scene.characterHandler.putOnEquip';

/// 强化路由 —— 官方 `RefineProxy.strong`：`scene.equipHandler.refine {entityId, index}`。
const String kEquipGrowRefineRoute = 'scene.equipHandler.refine';

/// 进阶路由 —— 官方 `RefineProxy.advance`：`scene.equipHandler.advance {entityId, index}`。
const String kEquipGrowAdvanceRoute = 'scene.equipHandler.advance';

/// 材料兑换（高换低）—— 官方 `PropExchProxy.as:15-17`。
const String kEquipGrowExchangeRoute = 'scene.itemHandler.propExchange';

/// 普通洗练 / 确认替换 —— 官方 `RefineProxy.wash`。
const String kEquipGrowResetRoute = 'scene.equipHandler.reset';
const String kEquipGrowConfirmResetRoute = 'scene.equipHandler.confirmReset';

/// 出售（清理强化石）—— 官方 `SellItemCmd.as:28-54`。
const String kEquipGrowSellRoute = 'scene.itemHandler.sellObject';

const List<String> kEquipGrowRoutes = <String>[
  kEquipGrowWearRoute,
  kEquipGrowRefineRoute,
  kEquipGrowAdvanceRoute,
  kEquipGrowExchangeRoute,
  kEquipGrowResetRoute,
  kEquipGrowConfirmResetRoute,
  kEquipGrowSellRoute,
];

/// 普通洗练标记（官方 `RefineProxy.wash`：默认 type=0）。
const int kEquipGrowWashType = 0;

/// 角色 1 穿戴槽 index（官方 `tempPos`：角色1=1）。
const int kEquipGrowRoleIndex = 1;

/// 洗练默认次数。
const int kEquipGrowWashTimes = 10;

const String kEquipScopeAll = 'all';
const String kEquipScopeNoOrnament = 'noOrnament';

/// 养成步骤声明（拆分后只剩 runner 内部用：键稳定，改了会丢老配置）。
const GrowStep kEquipStepWear = GrowStep(key: 'wear', label: '穿戴', def: false);
const GrowStep kEquipStepStrengthen = GrowStep(
  key: 'strengthen',
  label: '强化',
  def: true,
);
const GrowStep kEquipStepAdvance = GrowStep(
  key: 'advance',
  label: '进阶',
  def: true,
);
const GrowStep kEquipStepWash = GrowStep(key: 'wash', label: '洗练', def: false);

// ---------------------------------------------------------------------------
// 四条任务
// ---------------------------------------------------------------------------

/// 装备穿戴：把背包里同部位战力更高的换到身上。
class EquipWearTask implements Task {
  const EquipWearTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'equip_wear',
    title: '装备穿戴',
    description: '没穿的部位先穿上；已穿的只在背包里有更高战力时才换',
    group: '操作',
    sub: '装备养成',
    hideInAll: true,
    routes: <String>[kEquipGrowWearRoute],
    bagRewards: BagRewards.none(),
    statusCopy: TaskStatusCopy(
      ready: '可穿戴',
      done: '已是最好',
      // 槽空但有可穿的 → 可执行「N 件可穿」（run 会先穿）；
      // 这句只在「身上空 + 背包也没得穿」时兜底，别再写「没有在穿装备」误导。
      blocked: '背包里没有可穿装备',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runEquipGrow(
    ctx,
    cfg: const GrowConfig(
      steps: <String, bool>{'wear': true, 'strengthen': false, 'advance': false, 'wash': false},
    ),
  );
}

/// 装备强化：在穿装备逐件连续强化到满级 / 材料不足；可选跳过饰品。
class EquipStrengthenTask implements Task {
  const EquipStrengthenTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'equip_strengthen',
    title: '装备强化',
    description: '在穿装备逐件强化到满级，强化石不够自动停',
    group: '操作',
    sub: '装备养成',
    hideInAll: true,
    routes: <String>[kEquipGrowRefineRoute, kEquipGrowSellRoute],
    bagRewards: BagRewards.none(),
    params: <TaskParam>[
      TaskParam(
        key: 'noOrnament',
        label: '不强化饰品',
        kind: TaskParamKind.bool,
        // 只留开关（文案在框里），不占一列标签（用户 2026-11-12）。
        toggleOnly: true,
        def: false,
        hint: '勾上后跳过饰品，只强化其它部位的装备',
      ),
    ],
    statusCopy: TaskStatusCopy(ready: '可强化', done: '已满级', blocked: '没有在穿装备'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runEquipGrow(
    ctx,
    cfg: GrowConfig(
      scope: ctx.params['noOrnament'] == true
          ? kEquipScopeNoOrnament
          : kEquipScopeAll,
      steps: <String, bool>{'wear': false, 'strengthen': true, 'advance': false, 'wash': false},
    ),
  );
}

/// 装备进阶：在穿装备逐件连续进阶；材料不够时可按开关高换低补齐。
class EquipAdvanceTask implements Task {
  const EquipAdvanceTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'equip_advance',
    title: '装备进阶',
    description: '在穿装备逐件进阶；先算清整批材料够不够再动手，材料不够可开启高换低补齐',
    group: '操作',
    sub: '装备养成',
    hideInAll: true,
    routes: <String>[
      kEquipGrowAdvanceRoute,
      kEquipGrowExchangeRoute,
      kEquipGrowSellRoute,
    ],
    bagRewards: BagRewards.none(),
    params: <TaskParam>[
      TaskParam(
        key: 'exchange',
        label: '高换低',
        kind: TaskParamKind.bool,
        toggleOnly: true,
        def: false,
        hint: '进阶材料不够时，用同类更高阶材料 1:1 兑换补齐；只会兑换确定能进阶成功的情况',
      ),
    ],
    statusCopy: TaskStatusCopy(ready: '可进阶', done: '已满阶', blocked: '没有在穿装备'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runEquipGrow(
    ctx,
    cfg: GrowConfig(
      steps: const <String, bool>{'wear': false, 'strengthen': false, 'advance': true, 'wash': false},
      options: <String, Object?>{
        'exchangeDown': ctx.params['exchange'] == true,
      },
    ),
  );
}

/// 装备洗练：逐件洗，只有新属性战力严格更高才替换，否则保留原属性。
class EquipWashTask implements Task {
  const EquipWashTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'equip_wash',
    title: '装备洗练',
    description: '在穿装备逐件洗练，新属性战力更高才替换，否则保留原属性；材料不够可开启高换低自动补齐',
    group: '操作',
    sub: '装备养成',
    hideInAll: true,
    routes: <String>[
      kEquipGrowResetRoute,
      kEquipGrowConfirmResetRoute,
      kEquipGrowExchangeRoute,
    ],
    bagRewards: BagRewards.none(),
    params: <TaskParam>[
      TaskParam(
        key: 'times',
        label: '洗练次数',
        kind: TaskParamKind.int,
        def: kEquipGrowWashTimes,
        min: 1,
        max: 200,
      ),
      // 2026-11-08：洗练也接高换低（与进阶同一个开关语义、同一条兑换实现）。
      TaskParam(
        key: 'exchange',
        label: '高换低',
        kind: TaskParamKind.bool,
        toggleOnly: true,
        def: true,
        hint: '洗练材料不够时，用同类更高阶材料 1:1 兑换补齐（会消耗高阶材料）',
      ),
    ],
    statusCopy: TaskStatusCopy(ready: '可洗练', done: '没有可洗的', blocked: '没有在穿装备'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runEquipGrow(
    ctx,
    cfg: GrowConfig(
      steps: const <String, bool>{'wear': false, 'strengthen': false, 'advance': false, 'wash': true},
      options: <String, Object?>{
        'washTimes': asInt(ctx.params['times'], orElse: kEquipGrowWashTimes),
        'washExchange': ctx.params['exchange'] != false,
      },
    ),
  );
}

// ---------------------------------------------------------------------------
// 共享执行体
// ---------------------------------------------------------------------------

/// 执行入口（导出给单测）。[cfg] 缺省 = 读 `ctx.params['cfg']`
/// （合并任务时代的入口，方案/测试仍按这个形状给参）。
Future<TaskResult> runEquipGrow(TaskContext ctx, {GrowConfig? cfg}) async {
  final tables = ctx.tables;
  if (tables == null) return const TaskResult.fail('缺少配置表');
  if (liveEquipInfo(ctx) == null) return const TaskResult.fail('没有读到存档');

  final config = cfg ?? GrowConfig.fromJson(ctx.params['cfg']);
  final scope = config.scope.isEmpty ? kEquipScopeAll : config.scope;
  final log = GrowLog(ctx);

  // **只有「穿戴」这一步会先穿**（用户 2026-11-09 第二次拍板）：强化 / 进阶 /
  // 洗练只认身上真正在穿的装备。以前这里写成「槽空也先穿一次」，于是背包里
  // 战力最高的那件会被自动换上身 —— 那是穿戴任务该干的事，不是强化。
  if (config.does(kEquipStepWear)) {
    await _wear(ctx, tables, log, scope);
  }
  if (_wornOf(ctx, tables, scope).isEmpty) {
    return const TaskResult.ok('没有在穿装备');
  }

  if (config.does(kEquipStepStrengthen)) {
    await _strengthen(ctx, tables, log, scope);
    // 强化完成后清低阶强化石（用户 2026-11-18：各清各的）。
    await _cleanStones(ctx, tables, log);
  }
  if (config.does(kEquipStepAdvance)) {
    await _advance(
      ctx,
      tables,
      log,
      scope,
      exchangeDown: config.option('exchangeDown'),
    );
    // 进阶完成后清低阶进阶材料。
    await _cleanMaterials(ctx, tables, log);
  }
  if (config.does(kEquipStepWash)) {
    final times = config.intOption('washTimes', def: kEquipGrowWashTimes);
    await _wash(
      ctx,
      tables,
      log,
      scope,
      times: times,
      exchangeDown: config.option('washExchange'),
    );
  }

  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('${log.build(fallback: '已是最强')}；${ctx.summarize()}');
  }
  return TaskResult.ok(log.build(fallback: '已是最强'));
}

/// 强化后清理：卖掉阶段低于在穿装备下一级需求的强化石（背包 + 仓库）。
///
/// 判定复用「清理无用强化石」任务（[stoneCleanupOf]）；锁定 / 有提炼经验的
/// 条目由 [sellJunk] 在出售前逐条重判。
Future<void> _cleanStones(
  TaskContext ctx,
  Object? Function(String table) tables,
  GrowLog log,
) async {
  final stock = ctx.runStock;
  if (stock == null) return;
  final cleanup = stoneCleanupOf(
    ctx.saveInfo?.call(),
    tables,
    stock: stock,
    scope: ctx.spendScope,
  );
  if (cleanup.minRank == null || !cleanup.bagKnown || cleanup.stones.isEmpty) {
    return;
  }
  await sellJunk(
    ctx,
    log,
    label: '清石',
    items: <({String id, int count})>[
      for (final s in cleanup.stones) (id: s.id, count: s.count),
    ],
  );
}

/// 进阶后清理：卖掉阶段低于在穿装备下一阶需求的进阶材料（背包 + 仓库）。
///
/// 判定复用「清理无用进阶材料」任务（[advanceMaterialCleanupOf]）。
Future<void> _cleanMaterials(
  TaskContext ctx,
  Object? Function(String table) tables,
  GrowLog log,
) async {
  final stock = ctx.runStock;
  if (stock == null) return;
  final cleanup = advanceMaterialCleanupOf(
    ctx.saveInfo?.call(),
    tables,
    stock,
    scope: ctx.spendScope,
  );
  if (cleanup.minStage == null || cleanup.materials.isEmpty) return;
  await sellJunk(
    ctx,
    log,
    label: '清材料',
    items: <({String id, int count})>[
      for (final m in cleanup.materials) (id: m.id, count: m.count),
    ],
  );
}

/// 当前在穿、且在范围内的装备（每次都重新读存档）。
List<WornEquipment> _wornOf(
  TaskContext ctx,
  Object? Function(String table) tables,
  String scope,
) {
  final info = liveEquipInfo(ctx);
  if (info == null) return const <WornEquipment>[];
  final worn = wornEquipmentsOf(info, tables, role: 1);
  if (scope != kEquipScopeNoOrnament) return worn;
  return worn
      .where((e) => e.part != 'ornament')
      .toList(growable: false);
}

bool _inScope(String part, String scope) =>
    scope != kEquipScopeNoOrnament || part != 'ornament';

/// 穿戴：背包里同部位战力更高的，一件件换上去。
Future<void> _wear(
  TaskContext ctx,
  Object? Function(String table) tables,
  GrowLog log,
  String scope,
) async {
  final skipped = <String>{};
  for (var guard = 0; guard < 24; guard++) {
    if (ctx.shouldStop?.call() ?? false) break;
    final live = liveEquipInfo(ctx);
    if (live == null) break;
    final better = betterBagEquipmentsOf(live, tables, role: 1);
    EquipUpgradePick? pick;
    for (final e in better) {
      if (!_inScope(e.candidate.part, scope)) continue;
      if (skipped.contains(e.candidate.entityId)) continue;
      pick = e;
      break;
    }
    if (pick == null) break;

    final resp = await safeRequest(ctx, kEquipGrowWearRoute, <String, Object?>{
      'entityId': pick.candidate.entityId,
      'type': 'equipment',
      'index': 0,
    });
    if (!requestOk(resp)) {
      skipped.add(pick.candidate.entityId);
      ctx.log.info('task', '「${pick.candidate.name}」换不上，已跳过');
      continue;
    }
    log.done('穿戴', 1, '件');
  }
}

/// 强化：在穿装备逐件连续强化到满级 / 材料不足。
///
/// 低阶强化石的清理不在这里做 —— 由 `runEquipGrow` 在**强化完成后**调
/// `_cleanStones`，用的是强化后的实时存档。
Future<void> _strengthen(
  TaskContext ctx,
  Object? Function(String table) tables,
  GrowLog log,
  String scope,
) async {
  var short = false;
  for (final start in _wornOf(ctx, tables, scope)) {
    final entityId = start.entityId;
    if (entityId.isEmpty) continue;
    for (var guard = 0; guard < kGrowMaxOpsPerStep; guard++) {
      if (ctx.shouldStop?.call() ?? false) break;
      final live = liveEquipInfo(ctx);
      if (live == null) break;
      final current = wornByEntityOf(live, tables, entityId);
      if (current == null) break;
      final recipe = refineRecipeOf(tables, current);
      if (recipe == null) break;
      // **一次求值**：强化石（仓库 + 背包）+ 灵魂够不够，全交给同一个 planSpend。
      final plan = ctx.planFor(
        <ItemNeed>[
          (alternatives: recipe.stoneAlternatives, count: recipe.stoneCount),
        ],
        coins: <String, int>{'spirit': recipe.spiritCost},
      );
      // 判不了 → 不拦，交给服务端裁决。
      if (plan.isUnknown) break;
      if (!plan.canStart || !await ctx.applyPlan(plan)) {
        short = true;
        break;
      }
      final resp = await safeRequest(ctx, kEquipGrowRefineRoute, <String, Object?>{
        'entityId': entityId,
        'index': 0,
      });
      if (!requestOk(resp)) {
        ctx.log.info('task', '「${current.name}」强化失败，已跳过');
        break;
      }
      log.done('强化', 1, '级');
    }
  }
  if (short) log.stop('强化材料不足');
}

/// 进阶：**整单先算后换**（2026-11-08 用户拍板：能进阶再换）。
///
/// 每一轮先把在穿装备一次性预演完（`planAdvanceBatch`：共享一份虚拟库存，
/// 连续模拟「兑换进账 → 复核材料 → 进阶扣料」），只执行**确定能成**的清单；
/// 清单外的件一笔兑换都不发。任一件在取料 / 兑换 / 复核 / 进阶上失败，
/// 立刻整单停，不再换下一件。一轮成功后重读存档再预演下一轮（进阶会改配方）。
Future<void> _advance(
  TaskContext ctx,
  Object? Function(String table) tables,
  GrowLog log,
  String scope, {
  required bool exchangeDown,
}) async {
  final index = PropExchangeIndex.fromTables(tables);
  // 第一次整单预演的「能成几件 / 剩几件没动」—— 收尾日志只报这一组数，
  // 免得每跑一轮就重复写一句、也免得把"材料用完后 0 件"当成新的缺口。
  var firstReady = 0;
  var firstSkipped = 0;

  for (var round = 0; round < kGrowMaxOpsPerStep; round++) {
    if (ctx.shouldStop?.call() ?? false) break;
    final live = liveEquipInfo(ctx);
    if (live == null) break;
    final candidates = <AdvanceCandidate>[];
    for (final equip in _wornOf(ctx, tables, scope)) {
      final recipe = advanceRecipeOf(tables, equip.id);
      if (recipe == null) continue; // 满阶 / 缺表
      candidates.add((key: equip.entityId, label: equip.name, needs: recipe.needs));
    }
    if (candidates.isEmpty) break; // 全部满阶 / 没配方

    // 开关关着时也算一遍"开了能补几件"，才能把「芯片说能干、日志说干不了」
    // 的原因讲清楚（四态不读配置，用户 2026-11-08 报过这句）。
    final withExchange = planAdvanceBatch(
      candidates: candidates,
      stock: ctx.stock,
      index: index,
      scope: ctx.spendScope,
      exchangeDown: true,
    );
    final batch = exchangeDown
        ? withExchange
        : planAdvanceBatch(
            candidates: candidates,
            stock: ctx.stock,
            index: index,
            scope: ctx.spendScope,
            exchangeDown: false,
          );

    if (batch.isEmpty) {
      _reportAdvanceStop(
        ctx,
        log,
        candidates,
        batch,
        withExchange,
        exchangeDown,
        firstReady,
        firstSkipped,
      );
      break;
    }
    if (round == 0) {
      firstReady = batch.ready;
      firstSkipped = batch.skipped;
    }

    var done = 0;
    for (final entry in batch.entries) {
      if (ctx.shouldStop?.call() ?? false) return;
      // 每一步都重读存档：进阶会换掉装备 id，拿旧快照发下一包必然错位。
      final cur = liveEquipInfo(ctx);
      if (cur == null) {
        log.stop('存档读不到，整单已停');
        return;
      }
      final equip = wornByEntityOf(cur, tables, entry.key);
      if (equip == null) {
        log.stop('装备状态变了，整单已停（未动的件没有消耗材料）');
        return;
      }
      final recipe = advanceRecipeOf(tables, equip.id);
      if (recipe == null || !sameNeeds(recipe.needs, entry.needs)) {
        log.stop('进阶配方变了，整单已停（未动的件没有消耗材料）');
        return;
      }
      if (entry.needsExchange) {
        final out = await runExchangePlan(
          ctx,
          entry.exchange,
          route: kEquipGrowExchangeRoute,
        );
        if (!out.ok) {
          log.stop(out.reason ?? '换材料失败，整单已停');
          return;
        }
        if (out.count > 0) log.done('换材料', out.count, '个');
      }
      final plan = ctx.planFor(recipe.needs);
      if (plan.isUnknown || !plan.canStart) {
        log.stop('进阶材料不足，整单已停（未动的件没有消耗材料）');
        return;
      }
      if (!await ctx.applyPlan(plan)) {
        log.stop('取料失败，整单已停（未动的件没有消耗材料）');
        return;
      }
      final resp = await safeRequest(
        ctx,
        kEquipGrowAdvanceRoute,
        <String, Object?>{'entityId': entry.key, 'index': 0},
      );
      if (!requestOk(resp)) {
        ctx.log.info('task', '「${entry.label}」进阶失败，整单已停');
        log.stop('进阶失败，整单已停（未动的件没有消耗材料）');
        return;
      }
      log.done('进阶', 1, '次');
      done++;
    }
    if (done == 0) break;
  }
}

/// 整单没件可动时，把「为什么停」说成人话（不再只丢一句服务端黑话）。
void _reportAdvanceStop(
  TaskContext ctx,
  GrowLog log,
  List<AdvanceCandidate> candidates,
  AdvanceBatchPlan batch,
  AdvanceBatchPlan withExchange,
  bool exchangeDown,
  int firstReady,
  int firstSkipped,
) {
  // 把第一件的材料账摊开，方便对账（用户 2026-11-08 报「进阶一动不动」）。
  if (candidates.isNotEmpty) {
    final first = candidates.first;
    ctx.log.debug(
      'task',
      '装备进阶 · ${first.label}：${_needBrief(ctx, first.needs)}',
    );
  }
  if (batch.unknown || withExchange.unknown) {
    log.stop('进阶材料读不到');
    return;
  }
  if (!exchangeDown && withExchange.ready > batch.ready) {
    ctx.log.info(
      'task',
      '直接材料不够，开启「高换低」还能补 ${withExchange.ready - batch.ready} 件',
    );
    log.stop('进阶材料不足（高换低没开）');
    return;
  }
  if (exchangeDown && (batch.skipped > 0 || firstSkipped > 0)) {
    // 已经做成过若干轮 = 材料正常用完，不算「不足」；一件都没做成才是不足。
    // 数字取**第一次整单预演**的清单：只够几件、剩几件没动，一次说清
    // （用户 2026-11-08：不要再漏服务端「道具数量不足」那种黑话）。
    final left = firstSkipped > 0 ? firstSkipped : batch.skipped;
    final prefix = firstReady > 0 ? '' : '进阶材料不足：';
    log.stop('$prefix高阶材料只够 $firstReady 件，剩余 $left 件未动');
    return;
  }
  log.stop('进阶材料不足');
}

/// 洗练：逐件洗，**只有新属性战力严格更高才替换**（否则保留原属性）；洗够设定次数即停。
///
/// **替换规则**（官方 `WashMediator.as`）：`btn_th` → `washConfirm(vo,1)`（采用新属性）、
/// `btn_bl` → `washConfirm(vo,0)`（保留原属性）。回包新属性在 `resetResp['attr']`，
/// 这里按唯一口径 `equipmentPowerOf` 比「当前节点」与「节点 + attr」的战力：
/// 严格更高 → `sure=1` 并写回会话镜像；否则 `sure=0`，镜像不动。
/// 回包没有 `attr`（判不了）→ 照旧按替换处理。
///
/// **四态与 run 共用同一份整单预演**（2026-11-08）：每轮把在穿可洗装备一次性
/// 预演完（`planBatch` 共享一份虚拟库存、连续模拟「兑换 → 复核 → 扣料」），
/// 只执行**确定能成**的清单；清单外的件一笔兑换都不发。同一批高阶材料因此
/// 不会被两件重复计入（与 `EquipWashRule` 同源，TASK-FACES §12）。
Future<void> _wash(
  TaskContext ctx,
  Object? Function(String table) tables,
  GrowLog log,
  String scope, {
  required int times,
  bool exchangeDown = false,
}) async {
  if (times <= 0) return;
  final target = times > kGrowMaxOpsPerStep ? kGrowMaxOpsPerStep : times;
  final resetTable = tables('EquReset');
  final index = PropExchangeIndex.fromTables(tables);
  var rounds = 0;
  var short = false;

  for (var guard = 0; guard < kGrowMaxOpsPerStep; guard++) {
    if (ctx.shouldStop?.call() ?? false) break;
    if (rounds >= target) break;
    final live = ctx.saveInfo?.call();
    if (live is! Map) break;

    final candidates = <BatchCandidate>[];
    for (final equip in _wornOf(ctx, tables, scope)) {
      if (!equResetWashable(resetTable, equip.id)) continue;
      if (_wornNodeOf(live, equip.entityId) == null) continue;
      candidates.add(
        (
          key: equip.entityId,
          label: equip.name,
          needs: <ItemNeed>[
            for (final n in equResetNeedsOf(resetTable, equip.id))
              (alternatives: <String>[n.id], count: n.count),
          ],
        ),
      );
    }
    if (candidates.isEmpty) break;

    // 开关关着时也预演一次"开了能补几件"，把「芯片说能干、日志说干不了」
    // 的原因讲清楚（四态不读配置，用户 2026-11-08 报过这句）。
    final withExchange = planBatch(
      candidates: candidates,
      stock: ctx.stock,
      index: index,
      scope: ctx.spendScope,
      exchangeDown: true,
    );
    final batch = exchangeDown
        ? withExchange
        : planBatch(
            candidates: candidates,
            stock: ctx.stock,
            index: index,
            scope: ctx.spendScope,
            exchangeDown: false,
          );

    if (batch.isEmpty) {
      if (!exchangeDown && withExchange.ready > 0) {
        ctx.log.info(
          'task',
          '洗练材料不够，开启「高换低」可用高阶材料 1:1 兑换补齐',
        );
      }
      short = true;
      break;
    }

    var doneThisRound = 0;
    for (final entry in batch.entries) {
      if (ctx.shouldStop?.call() ?? false) return;
      if (rounds >= target) break;
      final cur = ctx.saveInfo?.call();
      if (cur is! Map) {
        log.stop('存档读不到，整单已停');
        return;
      }
      if (_wornNodeOf(cur, entry.key) == null) {
        log.stop('装备状态变了，整单已停（未动的件没有消耗材料）');
        return;
      }
      if (entry.needsExchange) {
        final out = await runExchangePlan(
          ctx,
          entry.exchange,
          route: kEquipGrowExchangeRoute,
        );
        if (!out.ok) {
          log.stop(out.reason ?? '换材料失败，整单已停');
          return;
        }
        if (out.count > 0) log.done('换材料', out.count, '个');
      }
      final plan = ctx.planFor(entry.needs);
      if (plan.isUnknown || !plan.canStart) {
        log.stop('洗练材料不足，整单已停（未动的件没有消耗材料）');
        return;
      }
      if (!await ctx.applyPlan(plan)) {
        log.stop('取料失败，整单已停（未动的件没有消耗材料）');
        return;
      }

      final resetResp = await safeRequest(
        ctx,
        kEquipGrowResetRoute,
        <String, Object?>{
          'entityId': entry.key,
          'index': kEquipGrowRoleIndex,
          'type': kEquipGrowWashType,
        },
      );
      if (!requestOk(resetResp)) {
        short = true;
        break;
      }
      // 新属性战力**严格更高**才替换（官方 `btn_th` → sure=1 / `btn_bl` → sure=0）。
      final attr = resetResp is Map ? resetResp['attr'] : null;
      final node = _wornNodeOf(cur, entry.key);
      var sure = 1;
      Map<String, Object?>? newNode;
      if (node != null && attr is Map) {
        final candidate = <String, Object?>{
          ...node,
          ...attr.cast<String, Object?>(),
        };
        final powerTable = tables('PowerAttribute');
        if (equipmentPowerOf(candidate, powerTable) >
            equipmentPowerOf(node, powerTable)) {
          newNode = candidate;
        } else {
          sure = 0;
        }
      } else if (node != null) {
        ctx.log.debug('task', '洗练回包没有 attr，按替换处理');
      }
      final confirmResp = await safeRequest(
        ctx,
        kEquipGrowConfirmResetRoute,
        <String, Object?>{
          'entityId': entry.key,
          'index': kEquipGrowRoleIndex,
          'sure': sure,
        },
      );
      if (!requestOk(confirmResp)) {
        log.stop('洗练确认失败');
        return;
      }
      if (newNode != null) {
        applyEquipUpdate(cur.cast<String, Object?>(), newNode);
      }
      rounds++;
      doneThisRound++;
      log.done('洗练', 1, '次');
    }
    if (doneThisRound == 0) break;
  }

  if (short) {
    log.stop(rounds == 0 ? '洗练材料不足' : '洗练材料用完');
  } else if (rounds == 0) {
    log.stop('没有可洗的装备');
  }
}

/// 按 entityId 在角色 1 穿戴槽里找装备节点；找不到 → null。
Map<String, Object?>? _wornNodeOf(Object? info, String entityId) {
  if (info is! Map) return null;
  final p1 = info['p1'];
  final equipments = p1 is Map ? p1['equipments'] : null;
  if (equipments is! Map) return null;
  for (final v in equipments.values) {
    if (v is Map && '${v['entityId'] ?? ''}' == entityId) {
      return v.cast<String, Object?>();
    }
  }
  return null;
}

/// 进阶材料的账：`天魂草 需 214（背包 0 / 合计 0）`。
///
/// `合计` 走 `ctx.spendScope`（开关打开时 = 背包 + 仓库），与四态同一份口径 ——
/// 所以「背包 0 合计 500」一眼能看出"材料在仓库里没取出来"，
/// 而「背包 0 合计 0」才是真的没有。
String _needBrief(TaskContext ctx, List<ItemNeed> needs) {
  final bagOf = ctx.counterOf(StockScope.bag);
  final totalOf = ctx.counterOf(ctx.spendScope);
  String n(int? v) => v == null ? '读不出' : '$v';
  return <String>[
    for (final need in needs)
      if (need.alternatives.isNotEmpty)
        '${ctx.itemName?.call(need.alternatives.first) ?? need.alternatives.first}'
            ' 需 ${need.count}（背包 ${n(bagOf(need.alternatives.first))}'
            ' / 合计 ${n(totalOf(need.alternatives.first))}）',
  ].join('；');
}

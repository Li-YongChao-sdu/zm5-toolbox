/// 「炼丹炉 · 合成」—— 四类配方一个面板（用户 2026-11-07 拍板全面改版）。
///
/// 合并自两条旧任务：
/// * `pill_compose`（自动合成丹药，含自动嗑药 / 过剩出售）；
/// * `stove_level_three`（升三级炼丹炉）。
///
/// 面板形态（与游戏里的炼丹炉一致）：
/// * 四个分类 tab —— **消耗品 / 宝石 / 丹药 / 魂魄**，顺序固定；
///   `Compose.json` 里 `labelType` 只有 1/3/4/5 四类，正好对上
///   （消耗品 50 条、丹药 60 条、宝石 71 条、魂魄 4 条，没有第五类）；
/// * 每行一个配方：产物名 + 问号（材料明细）+ 可合次数标签 + 数量输入 +
///   高换低开关（**只有存在高换低路径的配方才显示这个开关**）；
/// * 配方清单**只列现在真能合成的**（直接够或高换低能补齐），
///   一行的标签写明「可合 N 个」或「高换低 N 个」；什么都没有就显示
///   「无可合成的材料」；
/// * 另有一个模式：**冲到三级炉** —— 按炉等级自动合二品 / 三品回元露，
///   材料不够就高换低，直接冲满（原 `stove_level_three` 的逻辑原样复用）。
library;

import '../../core/util.dart';
import '../../domain/exchange_index.dart' show PropExchangeIndex;
import '../../domain/exchange_plan.dart';
import '../../domain/gem.dart';
import '../../domain/inventory_ops.dart' show takeFromWarehouse;
import '../../domain/mechanics/medical_catalog.dart';
import '../../domain/mechanics/power.dart';
import '../../domain/mechanics/stove_catalog.dart';
import '../../domain/pill_plan.dart';
import '../../domain/server_code.dart' show kCodeSecondPassword;
import '../../domain/spend_decl.dart' show SpendSpec;
import '../../domain/spend_plan.dart' show ItemNeed, SpendRequest, planSpend;
import '../../domain/stock.dart'
    show Stock, StockScope, kBagWarehouseScope;
import '../bag_warehouse_helper.dart';
import '../consumable_use.dart' show kConsumableUseRoute;
import '../equip_ops.dart' show requestOk;
import '../exchange_exec.dart';
import '../stove_level_three.dart';
import '../task.dart';
import 'grow_config.dart';

const String kStoveComposeRoute = 'scene.itemHandler.compose';
const String kStoveComposeAllRoute = 'scene.itemHandler.composeAll';
const String kStoveExchangeRoute = 'scene.itemHandler.propExchange';

/// 自定义（按配方次数）—— 键仍是 `count`，老方案不用迁移。
const String kStoveModeCount = 'count';
const String kStoveModePill = 'pill';
const String kStoveModeGem = 'gem';
const String kStoveModeStove3 = 'stove3';

/// 面板第一段（合成任务是「模式」，不是「范围」）。
const String kStoveModeLabel = '模式';

const List<GrowScopeOption> kStoveModes = <GrowScopeOption>[
  GrowScopeOption(key: kStoveModeCount, label: '自定义', isDefault: true),
  GrowScopeOption(
    key: kStoveModePill,
    label: '丹药合成',
    hint: '按品阶从低到高：没吃满就合丹药，吃满就合回元露冲炉经验',
  ),
  GrowScopeOption(
    key: kStoveModeGem,
    label: '宝石合成',
    hint: '每类保留指定颗数，只有合成后战力最高的那几颗之和不变低才合',
  ),
  GrowScopeOption(
    key: kStoveModeStove3,
    label: '冲到三级炉',
    hint: '按炉等级自动合回元露，材料不够就先高换低',
  ),
];

/// 四个分类 tab（顺序 = 界面顺序，用户 2026-11-07 指定）。
const List<({ComposeKind kind, String label})> kStoveTabs =
    <({ComposeKind kind, String label})>[
      (kind: ComposeKind.item, label: '消耗品'),
      (kind: ComposeKind.gem, label: '宝石'),
      (kind: ComposeKind.pill, label: '丹药'),
      (kind: ComposeKind.soul, label: '魂魄'),
    ];

class StoveComposeTask implements Task {
  const StoveComposeTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'stove_compose',
    title: '炼丹炉合成',
    // 用户 2026-11-11：不要提示、不要副标题。
    description: '',
    group: '操作',
    sub: '背包',
    hideInAll: true,
    routes: const <String>[
      kStoveComposeRoute,
      kStoveComposeAllRoute,
      kStoveExchangeRoute,
      // 丹药合成：开对应品阶的药材箱（批量使用）。
      kConsumableUseRoute,
      // 宝石合成：散装不够时可从装备上精确卸下指定宝石。
      'scene.equipHandler.uninlay',
    ],
    bagRewards: const BagRewards.deferred(),
    // 开药材箱花的是背包里的消耗品，数量取决于「背包 + 仓库现在有多少」，
    // 只能在 run 里算（与「消耗品使用」同一口径）。
    spends: const SpendSpec.runtime(),
    paramsFor: stoveComposeParams,
    summarize: _summarize,
    // 炼丹炉合成**不进四态**（用户 2026-11-11）：永远显示「可执行」，
    // 没有后缀；材料够不够由编辑器每行标签回答。
    statusCopy: TaskStatusCopy.plain,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runStoveCompose(ctx);
}

List<TaskParam> stoveComposeParams(DailyContext ctx) => <TaskParam>[
  growParam(label: '合成', shortLabel: '合成', editor: 'growStove'),
];

String _summarize(Map<String, Object?> params) {
  final cfg = GrowConfig.fromJson(params['cfg']);
  final mode = cfg.scope.isEmpty ? kStoveModeCount : cfg.scope;
  if (mode == kStoveModeStove3) return '冲到三级炉';
  if (mode == kStoveModePill) return '丹药合成';
  if (mode == kStoveModeGem) return '宝石合成';
  final kinds = cfg.recipes.values.where((n) => n > 0).length;
  return kinds == 0 ? '未选择配方' : '$kinds 种配方';
}

/// 执行入口（导出给单测）。
Future<TaskResult> runStoveCompose(TaskContext ctx) async {
  final cfg = GrowConfig.fromJson(ctx.params['cfg']);
  final mode = cfg.scope.isEmpty ? kStoveModeCount : cfg.scope;

  // 冲三级：复用 `stove_level_three`（它自己算预算 + 高换低 + 批量合）。
  // 「材料不够时高换低」开关真正生效：缺省开、显式关掉时不兑换。
  if (mode == kStoveModeStove3) {
    final exchange = cfg.option('exchangeDown') != false;
    return StoveLevelThreeTask(exchangeOverride: exchange).run(ctx);
  }
  if (mode == kStoveModePill) return _runPillMode(ctx, cfg);
  if (mode == kStoveModeGem) return _runGemMode(ctx, cfg);

  final tables = ctx.tables;
  if (tables == null) return const TaskResult.fail('缺少配置表');
  final stove = StoveCatalog.fromTable(tables('Compose'));
  if (stove.all.isEmpty) return const TaskResult.fail('Compose 表未加载');

  final index = PropExchangeIndex.fromTables(tables);
  final log = GrowLog(ctx);
  var selected = 0;

  for (final tab in kStoveTabs) {
    for (final recipe in stove.ofKind(tab.kind)) {
      final times = cfg.recipe('${recipe.id}');
      if (times <= 0) continue;
      selected++;
      for (var i = 0; i < times; i++) {
        if (ctx.shouldStop?.call() ?? false) break;
        final raw = ctx.saveInfo?.call();
        if (raw is! Map) break;
        final snap = raw.cast<String, Object?>();

        if (!stove.openRecipes(snap).contains(recipe)) {
          log.stop('${recipe.name}未解锁');
          break;
        }

        var plan = ctx.planFor(composeNeedsOf(recipe));
        if (!plan.isUnknown && !plan.canStart) {
          if (!cfg.option('exchange_${recipe.id}')) {
            log.stop('${recipe.name}材料不足');
            break;
          }
          final moved = await _exchangeForRecipe(ctx, index, recipe);
          if (moved > 0) log.done('换材料', moved, '个');
          plan = ctx.planFor(composeNeedsOf(recipe));
          if (!plan.isUnknown && !plan.canStart) {
            log.stop('${recipe.name}材料不足');
            break;
          }
        }
        if (!await ctx.applyPlan(plan)) {
          log.stop('${recipe.name}材料不足');
          break;
        }

        final resp = await safeRequest(ctx, kStoveComposeRoute, <String, Object?>{
          'composeId': recipe.id,
        });
        if (!requestOk(resp)) {
          log.stop('${recipe.name}合成失败');
          break;
        }
        log.done(recipe.name);
      }
    }
  }

  if (selected == 0) return const TaskResult.ok('还没有选择配方');
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail(
      '${log.build(fallback: '没有可合成的')}；${ctx.summarize()}',
    );
  }
  return TaskResult.ok(log.build(fallback: '没有可合成的'));
}

// ---------------------------------------------------------------------------
// 丹药合成 / 宝石合成（2026-11-10）
// ---------------------------------------------------------------------------

/// 实时存档快照（每次发包后重新取，不用循环外那份过期快照）。
Map<String, Object?>? _liveSnap(TaskContext ctx) {
  final raw = ctx.saveInfo?.call();
  return raw is Map ? raw.cast<String, Object?>() : null;
}

/// 一条配方现在是否开放（炉等级 + 关卡 + 秘方）。
bool _recipeOpen(
  ComposeRecipe recipe,
  Map<String, Object?> snap,
) => recipe.isOpen(
  stoveLevel: StoveCatalog.stoveLevel(snap),
  cleared: (id) => StoveCatalog.isDungeonCleared(snap, id),
);

/// 丹药合成：按品阶从低到高。
///
/// 每一品：
/// * 还有心法没吃满 → 合对应丹药，数量 = `numMax - 已吃 - 背包已有`
///   （背包读不到就按 `numMax - 已吃`）；
/// * 6 种心法全吃满 → 改合该品对应的回元露冲炉经验（开放且材料够才合）。
///
/// 每合一次都重新读存档：`give/consume` 与 `compose` 回包会改背包和炉经验，
/// 拿旧快照继续算就会重复合。
Future<TaskResult> _runPillMode(TaskContext ctx, GrowConfig cfg) async {
  final tables = ctx.tables;
  if (tables == null) return const TaskResult.fail('缺少配置表');
  final stove = StoveCatalog.fromTable(tables('Compose'));
  final medical = MedicalCatalog.fromTable(tables('Medical'));
  if (stove.all.isEmpty) return const TaskResult.fail('Compose 表未加载');
  if (medical.all.isEmpty) return const TaskResult.fail('Medical 表未加载');

  final grades = pillGradePlans(stove, medical);
  if (grades.isEmpty) return const TaskResult.ok('没有丹药配方');
  final potionOf = returnPotionByGrade(stove, grades, tables('Prop'));
  final herbBoxOf = herbBoxByGrade(tables('Prop'), grades);
  final openHerbBox = cfg.option('openHerbBox', def: true);
  final index = PropExchangeIndex.fromTables(tables);
  final exchange = cfg.option('exchangeDown', def: true);
  final log = GrowLog(ctx);
  var composed = 0;
  var stopped = false;

  outer:
  for (final grade in grades) {
    var snap = _liveSnap(ctx);
    if (snap == null) {
      log.stop('读不到存档');
      break;
    }
    final role = (snap['p1'] as Map?)?.cast<String, Object?>();
    if (role == null) {
      log.stop('读不到角色 1');
      break;
    }

    final needing = grade.recipesNeeding(role, medical);
    if (needing.isNotEmpty) {
      // 这一品还有丹药没吃满 → 先把对应品阶的药材箱**一次全部开完**
      // （用户 2026-11-11：药材箱留着不打开等于材料没到手，合成会白停）。
      if (openHerbBox) {
        await _openHerbBoxesForGrade(ctx, herbBoxOf[grade.grade], log);
      }
      for (final recipe in needing) {
        final med = medical.byTargetId(recipe.targetId);
        if (med == null) continue;
        snap = _liveSnap(ctx);
        if (snap == null) break outer;
        final curRole = (snap['p1'] as Map?)?.cast<String, Object?>();
        if (curRole == null) break outer;
        final used = medical.usedCount(curRole, med);
        final owned = _pillOwnedCount(ctx, med);
        if (owned == null) {
          // 宁可少合，不能多合：数量读不全时按「已有」判不了，跳过这一品。
          log.stop('${med.name}背包/仓库数量读不到，跳过合成');
          break;
        }
        // 背包 + 仓库都算上（合出来的丹药可能被背包-仓库算法放进仓库）；
        // 本次循环再用本地 `remaining` 递减兜住回包延迟，不会重复合。
        var remaining = med.numMax - used - owned;
        for (var guard = 0; guard < kGrowMaxOpsPerStep && remaining > 0; guard++) {
          if (ctx.shouldStop?.call() ?? false) {
            stopped = true;
            break outer;
          }
          snap = _liveSnap(ctx);
          if (snap == null) break outer;
          final out = await _composeOne(
            ctx,
            recipe,
            index: index,
            exchange: exchange,
            log: log,
            snap: snap,
          );
          if (!out.ok) {
            log.stop(out.reason ?? '${recipe.name}合成失败');
            break outer;
          }
          composed++;
          remaining--;
        }
      }
      continue;
    }

    // 这一品的 6 种心法都吃满了 → 合回元露冲炉经验。
    final potion = potionOf[grade.grade];
    if (potion == null) continue;
    for (var guard = 0; guard < kGrowMaxOpsPerStep; guard++) {
      if (ctx.shouldStop?.call() ?? false) {
        stopped = true;
        break outer;
      }
      snap = _liveSnap(ctx);
      if (snap == null) break outer;
      final out = await _composeOne(
        ctx,
        potion,
        index: index,
        exchange: exchange,
        log: log,
        snap: snap,
      );
      if (!out.ok) {
        log.stop(out.reason ?? '${potion.name}合成失败');
        break outer;
      }
      composed++;
    }
  }

  if (stopped) return TaskResult.ok(log.build(fallback: '已停止'));
  if (composed == 0) {
    return TaskResult.ok(log.build(fallback: '没有需要合成的丹药'));
  }
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('${log.build(fallback: '没有需要合成的丹药')}；${ctx.summarize()}');
  }
  return TaskResult.ok(log.build(fallback: '没有需要合成的丹药'));
}

/// 把某一品对应的药材箱**一次全部开完**（`batchUseItem`）；返回开了几个。
///
/// 仓库里的先取到背包再开（与「消耗品使用」同一套搬运口）；数量读不到 → 不开，
/// 不猜。返回 0 = 没开（没有这个箱子 / 一个都没有 / 失败），调用方照常往下合。
Future<int> _openHerbBoxesForGrade(
  TaskContext ctx,
  String? boxId,
  GrowLog log,
) async {
  if (boxId == null) return 0;
  final total = ctx.stock.count(boxId, ctx.spendScope).known;
  if (total == null) return 0;
  if (total > 0) await ctx.ensureInBag(boxId, total);
  // 取到背包后再按背包口径数一次（`ensureInBag` 已经把仓库数量搬过来了）。
  final count = ctx.stock.count(boxId, StockScope.bag).known ?? 0;
  if (count <= 0) return 0;
  final resp = await ctx.request(
    kConsumableUseRoute,
    <String, Object?>{'id': boxId, 'count': count},
  );
  if (codeOf(resp, orElse: -1) == kCodeSecondPassword) {
    log.stop('开药材箱需要二级密码');
    return 0;
  }
  final err = serverError(resp);
  if (err != null) {
    log.stop('开药材箱失败：$err');
    return 0;
  }
  log.done('开药材箱', count, '个');
  return count;
}

/// 背包 + 仓库里某种丹药的已有数量；**任一处读不到就返回 null**。
///
/// 只数背包会漏掉被「背包-仓库算法」放进仓库的丹药，下一轮又按 0 颗合一遍
/// （用户 2026-11-11 反馈的历史浪费）。仓库参与计数**不受算法开关影响**：
/// 读的是本地镜像，只读、不额外发包。
int? _pillOwnedCount(TaskContext ctx, MedicalInfo med) {
  for (final id in <String>[med.key, med.id]) {
    final bag = ctx.stock.bagCount(id);
    if (bag == null) continue;
    final wh = ctx.stock.warehouseCount(id);
    if (wh == null) continue;
    return bag + wh;
  }
  return null;
}

/// 宝石合成：每合一次都重读存档；只有「该属性战力最高的 N 颗之和」不下降才合。
Future<TaskResult> _runGemMode(TaskContext ctx, GrowConfig cfg) async {
  final tables = ctx.tables;
  if (tables == null) return const TaskResult.fail('缺少配置表');
  final stove = StoveCatalog.fromTable(tables('Compose'));
  final recipes = stove.ofKind(ComposeKind.gem);
  if (recipes.isEmpty) return const TaskResult.ok('没有宝石配方');

  final keep = <String, int>{...kGemKeepDefaults, ...cfg.gemKeep};
  final calc = PowerCalculator(powerAttrTable: tables('PowerAttribute'));
  final index = PropExchangeIndex.fromTables(tables);
  final exchange = cfg.option('exchangeDown', def: true);
  final log = GrowLog(ctx);
  var composed = 0;
  var stopped = false;

  for (var guard = 0; guard < kGrowMaxOpsPerStep; guard++) {
    if (ctx.shouldStop?.call() ?? false) {
      stopped = true;
      break;
    }
    final snap = _liveSnap(ctx);
    if (snap == null) {
      log.stop('读不到存档');
      break;
    }
    final equipments = gemEquipmentsOf(snap, tables, includeAll: true);
    final inventory = gemInventoryOf(
      info: snap,
      tables: tables,
      includeAll: ctx.gemAlgoEnabled,
      equipments: equipments,
    );
    final step = gemComposePlan(
      inventory: inventory,
      recipes: recipes,
      keep: keep,
      propTable: tables('Prop'),
      calc: calc,
      // 宝石算法开启时才允许从装备上精确卸材料（用户 2026-11-10）。
      equipments: equipments,
      allowEquipped: ctx.gemAlgoEnabled,
    );
    if (step == null) break;
    // 散装不够的，先按计划精确卸下那几颗，再重新读存档合成。
    for (final u in step.uninlay) {
      final r = await safeRequest(
        ctx,
        'scene.equipHandler.uninlay',
        <String, Object?>{'entityId': u.entityId, 'i': u.hole},
      );
      if (!requestOk(r)) {
        log.stop('卸下宝石失败：${serverError(r) ?? '服务端拒绝'}');
        break;
      }
      log.done('卸宝石', 1, '颗');
    }
    if (ctx.failures.isNotEmpty) break;
    // 宝石算法统计了仓库，但「背包-仓库算法」没开时，这里对宝石材料强制取一次。
    if (!await _ensureGemMaterialsInBag(ctx, step.recipe)) {
      log.stop('${step.recipe.name}材料取不到背包');
      break;
    }
    final out = await _composeOne(
      ctx,
      step.recipe,
      index: index,
      exchange: exchange,
      log: log,
      snap: snap,
    );
    if (!out.ok) {
      log.stop(out.reason ?? '${step.recipe.name}合成失败');
      break;
    }
    composed++;
  }

  if (stopped) return TaskResult.ok(log.build(fallback: '已停止'));
  if (composed == 0) {
    return TaskResult.ok(log.build(fallback: '没有值得合成的宝石'));
  }
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('${log.build(fallback: '没有值得合成的宝石')}；${ctx.summarize()}');
  }
  return TaskResult.ok(log.build(fallback: '没有值得合成的宝石'));
}

/// 宝石合成材料确保在背包：开了背包-仓库算法走统一取料；只开宝石算法时
/// 对宝石材料强制从仓库取一次（只走 `domain/inventory_ops` 的搬运口）。
Future<bool> _ensureGemMaterialsInBag(
  TaskContext ctx,
  ComposeRecipe recipe,
) async {
  if (!ctx.gemAlgoEnabled) return true;
  final needs = composeNeedsOf(recipe);
  if (needs.isEmpty) return true;
  if (ctx.bagWarehouseEnabled) return ctx.ensureItemNeeds(needs);
  final stock = Stock.of(
    ctx.saveInfo?.call(),
    warehouseEnabled: true,
    propTable: ctx.tables?.call('Prop'),
  );
  final plan = planSpend(
    stock,
    SpendRequest(items: needs, scope: kBagWarehouseScope),
    nameOf: ctx.itemName,
  );
  if (plan.isUnknown || plan.canStart) return true;
  if (plan.moves.isEmpty) return false;
  final out = await takeFromWarehouse(
    request: ctx.request,
    plan: plan,
    onMoved: (_, _) {},
    nameOf: ctx.itemName,
    log: (m) => ctx.log.debug('task', m),
  );
  return out.ok;
}

/// 合一次配方：检查开放 → 材料不够按开关高换低 → 取料 → 发包。
Future<({bool ok, String? reason})> _composeOne(
  TaskContext ctx,
  ComposeRecipe recipe, {
  required PropExchangeIndex index,
  required bool exchange,
  required GrowLog log,
  required Map<String, Object?> snap,
}) async {
  if (!_recipeOpen(recipe, snap)) {
    return (ok: false, reason: '${recipe.name}未解锁');
  }
  var plan = ctx.planFor(composeNeedsOf(recipe));
  if (!plan.isUnknown && !plan.canStart) {
    if (!exchange) {
      return (ok: false, reason: '${recipe.name}材料不足');
    }
    final moved = await _exchangeForRecipe(ctx, index, recipe);
    if (moved > 0) log.done('换材料', moved, '个');
    plan = ctx.planFor(composeNeedsOf(recipe));
    if (!plan.isUnknown && !plan.canStart) {
      return (ok: false, reason: '${recipe.name}材料不足');
    }
  }
  if (!await ctx.applyPlan(plan)) {
    return (ok: false, reason: '${recipe.name}取料失败');
  }
  final resp = await safeRequest(ctx, kStoveComposeRoute, <String, Object?>{
    'composeId': recipe.id,
  });
  if (!requestOk(resp)) {
    return (ok: false, reason: '${recipe.name}合成失败');
  }
  log.done('合成', 1, '次');
  return (ok: true, reason: null);
}

/// 把一条配方缺的材料按「同类型更高阶 1:1」补齐；返回实际换到的数量。
///
/// 判定与执行一起走 `domain/exchange_plan.dart::planExchange` +
/// `tasks/exchange_exec.dart::runExchangePlan`（唯一实现）：只换缺口量、从低阶
/// 往高阶用、源不重复计数、**源在仓库的自动取到背包**再兑。
Future<int> _exchangeForRecipe(
  TaskContext ctx,
  PropExchangeIndex index,
  ComposeRecipe recipe,
) async {
  final plan = planExchange(
    needs: exchangeNeedsOf(recipe),
    stock: ctx.stock,
    index: index,
    scope: ctx.spendScope,
  );
  if (plan.isEmpty) return 0;
  if (plan.unknown && !plan.enough) {
    ctx.log.warn('task', '${recipe.name}高换低：材料数量读不到，跳过兑换');
    return 0;
  }
  final out = await runExchangePlan(
    ctx,
    plan,
    route: kStoveExchangeRoute,
  );
  if (!out.ok) {
    ctx.log.warn('task', '${recipe.name}高换低失败：${out.reason ?? '服务端拒绝'}');
  }
  return out.count;
}

/// 一条配方的高换低需求（只取 `item` 类材料，货币/灵魂不参与兑换）。
List<ItemNeed> exchangeNeedsOf(ComposeRecipe recipe) => <ItemNeed>[
  for (final m in recipe.materials)
    if (m.type == 'item') (alternatives: <String>[m.id], count: m.count),
];

/// 一条配方是否**存在高换低路径**（决定面板上显不显示那个开关）。
///
/// 判据：配方里任一材料在 `PropExchange` 里有更高阶段的同类型材料。
/// 读不到表 → false（不显示，避免给一个点了没用的开关）。
bool recipeCanExchange(ComposeRecipe recipe, PropExchangeIndex index) {
  if (index.isEmpty) return false;
  for (final need in recipe.materials) {
    final target = index.entryOf(asInt(need.id));
    if (target == null) continue;
    for (var stage = 1; stage <= index.stageCount(target.type); stage++) {
      final s = index.targetAt(target.type, stage);
      if (s != null && s.level > target.level) return true;
    }
  }
  return false;
}

/// 只读预演：一条配方「**高换低能不能把缺口补齐**」（不发包，导出给四态与面板）。
///
/// 实现只有一份：[planExchange]（run 用的是同一份），数量口径 = [Stock]
/// （背包 + 仓库）。2026-11-08 之前这里自己遍历背包，于是材料一进仓库就判不足。
bool recipeExchangeCovers(
  ComposeRecipe recipe,
  PropExchangeIndex index,
  Stock stock,
) => planExchange(
  needs: exchangeNeedsOf(recipe),
  stock: stock,
  index: index,
).enough;

/// 一条配方**直接 + 高换低**最多能做几次（编辑器每行的「可合 N 个」标签用）。
///
/// 直接次数 = [StoveCatalog.affordableTimes]；缺口交给 [planExchange] 预演
/// （与 run 的 `_exchangeForRecipe` 同一份实现），再二分出最大次数。
/// 兑换表为空 / 没有可换材料 / 判不了 → 退回直接次数，**不猜**。
int recipeTimesWithExchange(
  ComposeRecipe recipe,
  StoveCatalog stove,
  Stock stock,
  PropExchangeIndex index, {
  int cap = 999,
}) {
  final direct = stove.affordableTimes(stock, recipe);
  final needs = exchangeNeedsOf(recipe);
  if (index.isEmpty || needs.isEmpty || recipe.materials.isEmpty) return direct;

  // 上界：每种材料「现有 + 同 type 更高阶来源」都不够时，换也换不出来。
  var upper = cap;
  for (final m in recipe.materials) {
    var have = stock.count(m.id, kBagWarehouseScope).floor;
    final target = int.tryParse(m.id);
    final entry = target == null ? null : index.entryOf(target);
    if (entry != null) {
      for (var stage = 1; stage <= index.stageCount(entry.type); stage++) {
        final src = index.targetAt(entry.type, stage);
        if (src == null || src.level <= entry.level) continue;
        have += stock.count('${src.sub}', kBagWarehouseScope).floor;
      }
    }
    final can = have ~/ m.count;
    if (can < upper) upper = can;
  }
  if (upper <= direct) return direct;

  bool covers(int times) => planExchange(
        needs: <ItemNeed>[
          for (final n in needs)
            (alternatives: n.alternatives, count: n.count * times),
        ],
        stock: stock,
        index: index,
      ).enough;

  var lo = direct;
  var hi = upper;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (covers(mid)) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return lo;
}

/// 一条配方**现在能不能合**（已解锁 + 材料够）。
///
/// [openRecipes] = build 预计算好的「已解锁配方集合」，传了就不再
/// `stove.openRecipes(snap)` 重扫全表（面板里每条配方都判一次，重扫会卡）。
/// 集合按**同一 [StoveCatalog] 实例的引用相等**装（`ComposeRecipe` 未重写 `==`，
/// 而 `ofKind` / `openRecipes` 的元素都出自同一份 `_recipes`）。
bool recipeReadyNow(
  ComposeRecipe recipe,
  StoveCatalog stove,
  Map<String, Object?> snap,
  Stock stock, {
  Set<ComposeRecipe>? openRecipes,
}) {
  final open = openRecipes ?? stove.openRecipes(snap).toSet();
  if (!open.contains(recipe)) return false;
  for (final need in recipe.materials) {
    if (stove.materialCount(stock, need.id) < need.count) return false;
  }
  return true;
}

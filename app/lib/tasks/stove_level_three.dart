import '../core/util.dart';
import '../domain/exchange_index.dart' show PropExchangeIndex;
import '../domain/exchange_plan.dart';
import '../domain/mechanics/stove_catalog.dart';
import '../domain/spend_plan.dart' show ItemNeed;
import '../domain/stock.dart' show Stock, kBagWarehouseScope;
import 'bag_warehouse_helper.dart';
import 'equip_ops.dart' show requestOk;
import 'exchange_exec.dart';
import 'task.dart';

/// 升三级炼丹炉（任务⑩）。
///
/// 一句话：进入任务先**一次性预算**——按当前炉等级和经验，算出升到 3 级要合成
/// 几次、各材料总共要多少；再对缺口**批量高换低**（同类更高阶、1:1、从低到高
/// 省着用）；最后**批量合成**。1 级炉用二品回元露、2 级起用三品回元露。
///
/// 官方依据：
/// * 批量合成 `scene.itemHandler.composeAll {composeId, count}`（官方一键合成；
///   `count` = 当前材料能做的最大次数，`AllUseView.as:65-71`）；
/// * 高换低 `scene.itemHandler.propExchange {tId, sId, num}` —— 同 type、
///   源 level 更高，1:1（`docs/mech/bag.md`）；
/// * 升级累计经验阈值在 `ComposeLevel` 表（2 重 400、3 重 1800）。
class StoveLevelThreeTask implements Task {
  const StoveLevelThreeTask({this.exchangeOverride});

  /// 覆盖「高换低」开关；`null` = 用方案参数（给「合成 → 冲到三级炉」模式用）。
  final bool? exchangeOverride;

  @override
  TaskInfo get info => const TaskInfo(
    type: 'stove_level_three',
    title: '升三级炼丹炉',
    description: '合成回元露攒经验直到炉到三级，材料不够可自动高换低补齐',
    group: '操作',
    sub: '炼丹炉',
    hideInAll: true,
    routes: <String>[_composeAllRoute, _exchangeRoute],
    bagRewards: BagRewards.deferred(),
    statusCopy: TaskStatusCopy(
      ready: '可冲级',
      done: '炼丹炉已三级',
      blocked: '材料不足',
    ),
    params: <TaskParam>[
      TaskParam(
        key: 'exchange',
        label: '高换低',
        kind: TaskParamKind.bool,
        def: true,
        hint: '材料不够时，用同类更高阶材料1:1批量兑换补齐',
      ),
    ],
  );

  static const String _composeAllRoute = 'scene.itemHandler.composeAll';
  static const String _exchangeRoute = 'scene.itemHandler.propExchange';

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final tables = ctx.tables;
    if (tables == null) return const TaskResult.fail('缺少配置表');
    final allowExchange = exchangeOverride ?? (ctx.params['exchange'] != false);

    final raw = ctx.saveInfo?.call();
    if (raw is! Map) return const TaskResult.fail('没有读到存档');
    final snap = raw.cast<String, Object?>();

    final stove = StoveCatalog.fromTable(tables('Compose'));
    final level = StoveCatalog.stoveLevel(snap);

    // 一次性预算：要合成几段、各几次、材料总需求。
    final plan = buildPlan(
      level: level,
      curExp: asInt(snap['compose'] is Map ? (snap['compose']! as Map)['exp'] : 0),
      levelTable: tables('ComposeLevel'),
      stove: stove,
    );
    if (plan.segments.isEmpty) return const TaskResult.ok('炼丹炉已三级');

    var exchanged = 0;
    // 缺口精确高换低：只换「总需求 - 现有」的数量，不多换；换不够也不报错，
    // 后面按实际凑到的材料能合多少合多少（避免「换了没炼制」）。
    //
    // 判定与执行都走唯一实现（`domain/exchange_plan.dart` + `tasks/exchange_exec.dart`）：
    // 数量口径 = 背包 + 仓库，源在仓库的会先取到背包再兑（2026-11-08 收口）。
    if (allowExchange) {
      final index = PropExchangeIndex.fromTables(tables);
      final exPlan = planExchange(
        needs: _needsOf(plan),
        stock: ctx.stock,
        index: index,
        scope: ctx.spendScope,
      );
      if (!exPlan.isEmpty) {
        final out = await runExchangePlan(ctx, exPlan, route: _exchangeRoute);
        exchanged = out.count;
        if (!out.ok) {
          ctx.log.warn('task', '高换低失败：${out.reason ?? '服务端拒绝'}');
        }
      }
    }

    // 批量合成：每段只发**一次** `composeAll`，`count` = 当前材料能做的次数
    // （官方一键合成同口径，取瓶颈材料的最小商）；材料不够就停在当前段。
    var composed = 0;
    outerLoop:
    for (final seg in plan.segments) {
      final recipe = stove.byId(seg.recipeId);
      if (recipe == null) continue;
      if (ctx.shouldStop?.call() ?? false) break;
      // 炉还没到这条配方的等级（上一段没冲上去）→ 这一包发了也白搭。
      final live = ctx.saveInfo?.call();
      if (live is! Map) break;
      if (recipe.composeLevel >
          StoveCatalog.stoveLevel(live.cast<String, Object?>())) {
        break;
      }

      final needs = composeNeedsOf(recipe);
      // 一次求值：整段要多少、实际够几次（仓库 + 背包同一口径）。
      final all = ctx.planFor(needs, times: seg.times);
      var batch = all.isUnknown
          ? stove.affordableTimes(ctx.stock, recipe)
          : (all.executableTimes ?? 0);
      if (batch > seg.times) batch = seg.times;
      if (batch <= 0) break;

      // 取料只按**本次真正要炼的次数**搬，不把整段材料都搬进背包。
      final step = ctx.planFor(needs, times: batch);
      if (!step.isUnknown && !step.canStart) break;
      if (!await ctx.applyPlan(step)) break;

      final resp = await safeRequest(
        ctx,
        _composeAllRoute,
        <String, Object?>{'composeId': seg.recipeId, 'count': batch},
      );
      if (!requestOk(resp)) break outerLoop;
      composed += batch;
      // 这一段材料只够做一部分 → 升不到下一段要求，后面不用再试。
      if (batch < seg.times) break;
    }

    // 以实际炉等级/经验收口：到三级就报完成；没到就说还差多少经验，不算失败。
    final after = ctx.saveInfo?.call();
    final afterMap = after is Map ? after.cast<String, Object?>() : snap;
    if (StoveCatalog.stoveLevel(afterMap) >= 3) {
      return TaskResult.ok(_summary(composed, exchanged, '炼丹炉已三级'));
    }
    final curExp = asInt(afterMap['compose'] is Map
        ? (afterMap['compose']! as Map)['exp']
        : 0);
    final exp3 = _thresholdOf(tables('ComposeLevel'), 3);
    final remainExp = (exp3 - curExp).clamp(0, exp3);
    return TaskResult.ok(
      _summary(composed, exchanged, '还差 $remainExp 经验到三级'),
    );
  }

  /// 读 `ComposeLevel` 表某等级的经验阈值；缺表兜底。
  static int _thresholdOf(Object? levelTable, int lv) {
    if (levelTable is Map) {
      final row = levelTable['$lv'];
      if (row is Map) return asInt(row['exp']);
    }
    return const <int, int>{2: 800, 3: 1800}[lv] ?? 1800;
  }

  /// 纯预算：返回要合成的段（配方 + 次数）与合并后的材料总需求。
  ///
  /// 阈值取 `ComposeLevel` 表（2 重 400、3 重 1800）；每段每次经验取配方
  /// `composeExp`，次数 = 该段经验缺口向上取整。
  static StovePlan buildPlan({
    required int level,
    required int curExp,
    required Object? levelTable,
    required StoveCatalog stove,
  }) {
    int threshold(int lv) {
      if (levelTable is! Map) return 0;
      final row = levelTable['$lv'];
      return row is Map ? asInt(row['exp']) : 0;
    }

    final exp2 = threshold(2);
    final exp3 = threshold(3);
    final segments = <StovePlanSegment>[];
    final needs = <String, int>{};

    void addSeg(int recipeId, int fromExp, int toExp) {
      final recipe = stove.byId(recipeId);
      if (recipe == null || recipe.composeExp <= 0) return;
      final gap = toExp - fromExp;
      if (gap <= 0) return;
      final times = (gap + recipe.composeExp - 1) ~/ recipe.composeExp;
      segments.add(StovePlanSegment(recipeId, times));
      for (final m in recipe.materials) {
        needs[m.id] = (needs[m.id] ?? 0) + m.count * times;
      }
    }

    if (level <= 1) {
      addSeg(2, curExp, exp2); // 1 级炉：二品回元露冲到 2 级。
      addSeg(3, exp2, exp3); // 2 级起：三品回元露冲到 3 级。
    } else {
      addSeg(3, curExp, exp3); // 已在 2 级：三品直接冲到 3 级。
    }
    return StovePlan(segments, needs);
  }

  /// 门槛用：当前材料（含可高换低的高阶材料）能否补齐整份预算。
  ///
  /// 返回非空 = 补不齐、不可执行（简洁文案）；null = 可达成。
  /// 预演与 run 用**同一个** [planExchange]（数量口径 = [Stock]，背包 + 仓库），
  /// 所以不会出现「芯片说能冲、点了说材料不足」。
  static String? planBlocker({
    required StovePlan plan,
    required PropExchangeIndex index,
    required Stock stock,
    required bool allowExchange,
  }) {
    final needs = _needsOf(plan);
    if (!allowExchange) {
      for (final need in needs) {
        final have = stock
            .count(need.alternatives.first, kBagWarehouseScope)
            .floor;
        if (have < need.count) return '材料不足';
      }
      return null;
    }
    final ex = planExchange(needs: needs, stock: stock, index: index);
    // 判不了就不拦（不把「读不到」说成「不足」）。
    if (ex.unknown) return null;
    return ex.enough ? null : '材料不足';
  }

  /// 预算里的材料总需求 → 兑换需求（每种材料一条，单 id）。
  static List<ItemNeed> _needsOf(StovePlan plan) => <ItemNeed>[
    for (final e in plan.needs.entries)
      (alternatives: <String>[e.key], count: e.value),
  ];

  static String _summary(int composed, int exchanged, String tail) {
    final parts = <String>['合成 $composed 次'];
    if (exchanged > 0) parts.add('兑换 $exchanged 个');
    parts.add(tail);
    return parts.join('，');
  }
}

/// 一段连续合成：同一个配方做 [times] 次。
class StovePlanSegment {
  const StovePlanSegment(this.recipeId, this.times);

  final int recipeId;
  final int times;
}

/// 一次预算结果：合成段 + 材料总需求（按材料 id 合并）。
class StovePlan {
  const StovePlan(this.segments, this.needs);

  final List<StovePlanSegment> segments;
  final Map<String, int> needs;

  /// 计划合成的总次数。
  int get totalComposes => segments.fold(0, (sum, s) => sum + s.times);
}

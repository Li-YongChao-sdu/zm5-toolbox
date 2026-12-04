import '../domain/spend_decl.dart' show SpendSpec;
import 'bag_warehouse_helper.dart';
import 'equip_ops.dart' show stoneCleanupOf, advanceMaterialCleanupOf;
import 'grow/grow_config.dart' show GrowLog;
import 'junk_sell.dart' show kJunkSellRoute, sellJunk;
import 'task.dart';

/// 清理无用强化石：按角色 1 在穿装备的下一级需求，卖掉更低阶段的强化石。
///
/// 2026-11-10 从「装备强化」的勾选参数抽成独立任务（仓库里的也算）。
class CleanStonesTask implements Task {
  const CleanStonesTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'clean_stones',
    title: '清理无用强化石',
    description: '按在穿装备的下一级需求，卖掉更低阶段的强化石（仓库里的也算）',
    group: '操作',
    sub: '背包',
    hideInAll: true,
    routes: <String>[kJunkSellRoute],
    bagRewards: BagRewards.none(),
    spends: SpendSpec.runtime(),
    statusCopy: TaskStatusCopy(ready: '可清理', done: '没有可清理的', blocked: '读不到背包'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final tables = ctx.tables;
    final stock = ctx.runStock;
    if (tables == null || stock == null) {
      return const TaskResult.fail('缺少配置或库存数据');
    }
    final log = GrowLog(ctx);
    final cleanup = stoneCleanupOf(
      ctx.saveInfo?.call(),
      tables,
      stock: stock,
      scope: ctx.spendScope,
    );
    if (cleanup.minRank == null || !cleanup.bagKnown) {
      return const TaskResult.ok('没有可清理的强化石');
    }
    if (cleanup.stones.isEmpty) {
      return const TaskResult.ok('没有可清理的强化石');
    }
    await sellJunk(
      ctx,
      log,
      label: '清石',
      items: <({String id, int count})>[
        for (final s in cleanup.stones) (id: s.id, count: s.count),
      ],
    );
    if (ctx.failures.isNotEmpty) {
      return TaskResult.fail('${log.build(fallback: '没有可清理的强化石')}；${ctx.summarize()}');
    }
    return TaskResult.ok(log.build(fallback: '没有可清理的强化石'));
  }
}

/// 清理无用进阶材料：按角色 1 在穿装备的下一阶需求，卖掉更低阶段的进阶材料。
///
/// 2026-11-10 从「装备进阶」的勾选参数抽成独立任务（仓库里的也算）。
class CleanMaterialsTask implements Task {
  const CleanMaterialsTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'clean_materials',
    title: '清理无用进阶材料',
    description: '按在穿装备的下一阶需求，卖掉更低阶段的进阶材料（仓库里的也算）',
    group: '操作',
    sub: '背包',
    hideInAll:
        true,
    routes: <String>[kJunkSellRoute],
    bagRewards: BagRewards.none(),
    spends: SpendSpec.runtime(),
    statusCopy: TaskStatusCopy(ready: '可清理', done: '没有可清理的', blocked: '读不到背包'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final tables = ctx.tables;
    final stock = ctx.runStock;
    if (tables == null || stock == null) {
      return const TaskResult.fail('缺少配置或库存数据');
    }
    final log = GrowLog(ctx);
    final cleanup = advanceMaterialCleanupOf(
      ctx.saveInfo?.call(),
      tables,
      stock,
      scope: ctx.spendScope,
    );
    if (cleanup.minStage == null || cleanup.materials.isEmpty) {
      return const TaskResult.ok('没有可清理的进阶材料');
    }
    await sellJunk(
      ctx,
      log,
      label: '清材料',
      items: <({String id, int count})>[
        for (final m in cleanup.materials) (id: m.id, count: m.count),
      ],
    );
    if (ctx.failures.isNotEmpty) {
      return TaskResult.fail('${log.build(fallback: '没有可清理的进阶材料')}；${ctx.summarize()}');
    }
    return TaskResult.ok(log.build(fallback: '没有可清理的进阶材料'));
  }
}

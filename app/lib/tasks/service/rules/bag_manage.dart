import '../../../domain/bag_manage.dart';
import '../../bag_expand.dart' show bagExpandPlanOfLive;
import '../../bag_sell_items.dart' show bagSellIdsOf;
import '../../daily_task.dart';
import '../../equip_ops.dart' show stoneCleanupOf, advanceMaterialCleanupOf;
import '../gate.dart';

/// 背包管理（扩容 / 出售）的可执行性规则（按领域归位，本目录 `lib/tasks/service/rules/`）。

/// 背包扩容（`bag_expand`）：
///
/// * 🔵 **已完成** —— 材料背包和材料仓库都到了配置上限（`OpenPack` 也没下一格了）；
/// * 🔴 **不可执行** —— 最便宜的一格也要比现有仙织革多（`材料不足：仙织革 需 N，现有 M`）；
/// * 🔴 **不可执行（数据未就绪）** —— 读不到库存（没进档 / 桶认不出），不说成"不足"；
/// * 🟢 **可执行** —— 至少有一边还能开、且仙织革够最便宜的一格；后缀「背包第 N 格」
///   或「仓库第 N 格」。
///
/// 「够不够」由 `planSpend` 判（唯一实现），范围 = 背包 + 仓库（开格在主界面做，
/// 可以先从仓库取材料）；老实现自己比 `owned < cost` 且读不到按 0 → 会把"判不了"
/// 显示成"仙织革不足"。
class BagExpandRule extends ExecutabilityRule {
  BagExpandRule();

  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final plan = _planOf(ctx, task);
    if (plan == null) return GateOutcome.unknown('未进档，读不到背包');
    if (plan.reason == '两边都开满了') {
      return GateOutcome.done(suffix: '两边都开满了')
          .withOptionalDetail(_detailOf(plan));
    }
    final choice = plan.choice;
    if (choice != null) {
      final side = choice.type == 2 ? '背包' : '仓库';
      return GateOutcome.pass(suffix: '$side第 ${choice.nextSlot} 格')
          .withOptionalDetail(_detailOf(plan));
    }
    if (plan.isUnknown) {
      return GateOutcome.unknown('仙织革数量读不到');
    }
    // 芯片只放一句短话；「需 N / 现有 M」在 ⓘ 详情里（用户 2026-11-09：不要长文案）。
    return GateOutcome.block('仙织革不足')
        .withOptionalDetail(_detailOf(plan));
  }

  /// 只给详情、不表态（详情 = 两边的下一格成本对比）。
  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) =>
      _detailOf(_planOf(ctx, task));

  /// 有 ⓘ 详情 = 两边的下一格成本都读得到（与 [fullDetail] 的 null 条件等价）。
  TaskDetail? _detailOf(BagExpandPlan? plan) {
    if (plan == null || plan.bag == null || plan.warehouse == null) return null;
    final bag = plan.bag!;
    final wh = plan.warehouse!;
    return TaskDetail(
      <DetailGroup>[
        DetailGroup('下一格', <DetailRow>[
          DetailRow(
            bag.label,
            _sideText(bag),
            bag.full ? DetailTone.done : DetailTone.plain,
          ),
          DetailRow(
            wh.label,
            _sideText(wh),
            wh.full ? DetailTone.done : DetailTone.plain,
          ),
        ]),
      ],
      summary: '仙织革 ${plan.owned} 个',
    );
  }

  String _sideText(BagExpandSide side) => side.full
      ? '已满（${side.cap} 格）'
      : '第 ${side.nextSlot} 格 · 仙织革 ×${side.cost}';

  /// 算不出来 = 缺表 / 没进档 → null（这是"判不了"，由调用方报「数据未就绪」）。
  BagExpandPlan? _planOf(DailyContext ctx, DailyTaskInfo task) {
    final tables = ctx.tables;
    if (tables == null) return null;
    final info = ctx.rawInfo;
    if (info is! Map) return null;
    if (info['bag'] is! Map) return null;
    // 真实 `OpenPack` 没有「上限 + 1」行；`bagExpandPlanOfLive` 会在一边开满时
    // 补出另一边（否则规则会把「可执行」误判成「缺配置」）。
    return bagExpandPlanOfLive(info, tables, ctx.stock, scope: task.spendScope);
  }
}

/// 道具出售（`bag_sell_items`）：
///
/// * 🔵 **已完成** —— 选中的道具**一件都不在背包里**（`没有要出售的`）；
///   **清单为空（还没配置）不表态** —— 四态不读配置（用户 2026-11-07 拍板），
///   「还没选」是配置动作，芯片不表达它；
/// * 🔴 **不可执行** —— 选中的道具**在背包里、但全都不能卖**（已锁定 /
///   配置 `isSell == 0` / 有提炼经验）；
/// * 🟢 **可执行** —— 至少有一种在背包里、且可卖；后缀「N 种待出售」；
/// * 详情（ⓘ）列出清单里每种道具的当前数量与不可卖原因。
class BagSellRule extends ExecutabilityRule {
  BagSellRule();

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final rows = _rowsOf(ctx, task);
    if (rows == null || rows.isEmpty) return null;
    final owned = rows.where((r) => r.count > 0).toList(growable: false);
    if (owned.isEmpty) return null;
    if (owned.any((r) => r.sellable)) return null;
    return '选中的道具不能出售';
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final rows = _rowsOf(ctx, task);
    // 清单里的东西都不在背包 = 当前没得卖（存档事实）。
    // **清单为空 ≠ 已完成**（用户 2026-11-07 拍板：四态不读配置）——
    // 没配置时这条规则不表态（芯片走任务兜底文案），配置是配置、状态是状态。
    if (rows == null || rows.isEmpty) return false;
    return rows.every((r) => r.count <= 0);
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final rows = _rowsOf(ctx, task);
    if (rows == null) return null;
    final n = rows.where((r) => r.count > 0 && r.sellable).length;
    return n > 0 ? '$n 种待出售' : null;
  }

  /// 有 ⓘ 详情 = 清单非空且背包读得到（与 [fullDetail] 的 null 条件等价）。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) {
    final rows = _rowsOf(ctx, task);
    return rows != null && rows.isNotEmpty;
  }

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final rows = _rowsOf(ctx, task);
    if (rows == null || rows.isEmpty) return null;
    final sellable = rows.where((r) => r.count > 0 && r.sellable).length;
    return TaskDetail(
      <DetailGroup>[
        DetailGroup(
          '出售清单',
          <DetailRow>[
            for (final row in rows)
              DetailRow(
                row.name,
                _rowText(row),
                row.count > 0 && !row.sellable
                    ? DetailTone.gap
                    : DetailTone.plain,
              ),
          ],
        ),
      ],
      summary: '可卖 $sellable 种',
    );
  }

  String _rowText(BagSellRow row) {
    if (row.count <= 0) {
      return row.warehouseChecked ? '不在背包和仓库' : '不在背包';
    }
    final count = row.warehouseCount > 0
        ? '背包 ${row.bagCount} / 仓库 ${row.warehouseCount}'
        : '背包 ${row.count} 个';
    return row.sellable ? count : '$count · ${row.skipReason ?? '不可出售'}';
  }

  /// 清单为空或背包读不到：空表 = 明确没选；null = 判不了（规则不拦）。
  ///
  /// 开了「背包-仓库算法」时把仓库数量也算进 [BagSellRow.count]：仓库里的道具
  /// 执行时会被先取到背包再卖，芯片不能再说「没有要出售的」。
  List<BagSellRow>? _rowsOf(DailyContext ctx, DailyTaskInfo task) {
    final info = ctx.rawInfo;
    if (info is! Map || info['bag'] is! Map) return null;
    final params = ctx.stepParamsByType[task.type] ?? ctx.stepParams;
    final ids = bagSellIdsOf(params['ids']);
    if (ids.isEmpty) return const <BagSellRow>[];
    return bagSellRowsOf(
      info,
      ctx.tables?.call('Prop'),
      ids,
      includeWarehouse: ctx.bagWarehouseEnabled,
    );
  }
}

/// 清理无用强化石（`clean_stones`）：有低阶可卖 → 可执行；没有 → 已完成。
class CleanStonesRule extends ExecutabilityRule {
  CleanStonesRule();

  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final tables = ctx.tables;
    if (tables == null) return GateOutcome.unknown('配置未就绪');
    final cleanup = stoneCleanupOf(
      ctx.rawInfo,
      tables,
      stock: ctx.stock,
      scope: task.spendScope,
    );
    if (!cleanup.bagKnown) return GateOutcome.unknown('未进档，读不到背包');
    if (cleanup.minRank == null || cleanup.stones.isEmpty) {
      return GateOutcome.done(suffix: '没有可清理的');
    }
    return GateOutcome.pass(suffix: '${cleanup.stones.length} 种可清理');
  }
}

/// 清理无用进阶材料（`clean_materials`）：有低阶可卖 → 可执行；没有 → 已完成。
class CleanMaterialsRule extends ExecutabilityRule {
  CleanMaterialsRule();

  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final tables = ctx.tables;
    if (tables == null) return GateOutcome.unknown('配置未就绪');
    final cleanup = advanceMaterialCleanupOf(
      ctx.rawInfo,
      tables,
      ctx.stock,
      scope: task.spendScope,
    );
    if (cleanup.minStage == null || cleanup.materials.isEmpty) {
      return GateOutcome.done(suffix: '没有可清理的');
    }
    return GateOutcome.pass(suffix: '${cleanup.materials.length} 种可清理');
  }
}

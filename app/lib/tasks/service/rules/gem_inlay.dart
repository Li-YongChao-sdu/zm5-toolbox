/// **宝石镶嵌**的四态规则（只读存档 + 配置表，不读步骤参数）。
///
/// 与 run 共用 `domain/gem.dart::planP1GemInlay`：芯片说「N 颗可镶」就是
/// 真跑能镶的颗数，不会出现「芯片绿灯、日志 0 颗」。
library;

import '../../../domain/gem.dart';
import '../../daily_task.dart';
import '../gate.dart';

class GemInlayRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final info = ctx.rawInfo;
    if (info is! Map) return GateOutcome.unknown('未进档，读不到装备');
    final tables = ctx.tables;
    if (tables == null) return GateOutcome.unknown('配置表未加载');
    if (tables('Equipment') == null || tables('Prop') == null) {
      return GateOutcome.unknown('宝石配置表未加载');
    }

    final equipments = gemEquipmentsOf(info, tables, includeAll: true);
    final p1 = equipments.where((e) => e.place == GemPlace.p1).toList();
    if (p1.isEmpty) return GateOutcome.block('没有可镶嵌的装备');
    if (!p1.any((e) => e.hasHole)) {
      return GateOutcome.block('没有对应宝石孔');
    }

    final inventory = gemInventoryOf(
      info: info,
      tables: tables,
      includeAll: true,
      equipments: equipments,
    );
    final plan = planP1GemInlay(
      inventory: inventory,
      equipments: equipments,
      // 与 run 同一口径：宝石镶嵌永远统计全身宝石（含 p2）。
      includeAll: true,
    );
    if (plan.isEmpty) {
      final p1HasGem = p1.any(
        (e) => e.inlays.any((id) => id != null),
      );
      if (!p1HasGem && !_hasAnyCandidate(inventory, equipments, true)) {
        return GateOutcome.block('没有可镶嵌的宝石');
      }
      return GateOutcome.done(suffix: '已是最优');
    }

    final gain = _gainOf(plan, inventory);
    final detail = TaskDetail(
      <DetailGroup>[
        DetailGroup('宝石镶嵌', <DetailRow>[
          DetailRow(
            '计划',
            '镶 ${plan.count} 颗 · 卸 ${plan.replaceCount + plan.moveCount} 颗',
          ),
          DetailRow('战力', '${gain >= 0 ? '+' : ''}$gain'),
        ]),
      ],
      summary: '${plan.count} 颗可镶',
    );
    return GateOutcome.pass(suffix: '${plan.count} 颗可镶')
        .withDetail(() => detail);
  }

  int _gainOf(GemInlayPlan plan, GemInventory inventory) {
    final infoById = inventory.infoById;
    var gain = 0;
    for (final step in plan.steps) {
      final old = step.replaceGemId == null
          ? 0
          : (infoById[step.replaceGemId]?.power ?? 0);
      gain += step.power - old;
    }
    return gain;
  }

  bool _hasAnyCandidate(
    GemInventory inventory,
    List<GemEquipment> equipments,
    bool includeAll,
  ) {
    for (final s in inventory.loose) {
      if (s.count > 0) return true;
    }
    if (!includeAll) return false;
    final infoById = inventory.infoById;
    for (final e in equipments) {
      if (e.place == GemPlace.p1) continue;
      for (final id in e.inlays) {
        if (id != null && infoById.containsKey(id)) return true;
      }
    }
    return false;
  }
}

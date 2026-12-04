/// 刷图项配置界面（`ui/widgets/dungeon_item/`）专用的**只读门面**。
///
/// 为什么要有这个文件：架构断言 A7 —— `ui/` 不得 import 具体任务实现
/// （`tasks/` 只放行 `task.dart` / `registry.dart`）。刷图项的选关 / 校验 /
/// 材料阶段逻辑都在 `tasks/` 下，这里把它们**按名转出**给 UI；UI 只认这份门面，
/// 不直接碰任务文件。本文件不加任何逻辑（服务层只做门面，见
/// `services/second_password.dart` 同款规矩）。
library;

import '../domain/exchange_index.dart' show PropExchangeIndex;
import '../tasks/time_energy_buy.dart' show timeEnergyRowForMids;

export '../battle/material_deal.dart' show StageCatalog;
export '../domain/exchange_index.dart' show PropExchangeIndex;
export '../tasks/dungeon_item_config.dart'
    show
        DungeonItemCfg,
        DungeonLevelCfg,
        DungeonTarget,
        DungeonTargetPlan,
        kDungeonItemCfgKey,
        dungeonItemModeOf,
        validateDungeonItemCfg,
        dungeonItemTargets,
        dungeonItemLevelInputMax,
        migrateNineTowerCfg;
export '../tasks/dungeon_items.dart'
    show
        DungeonItem,
        DungeonItemFlavor,
        DungeonItemLevel,
        DungeonItemMode,
        kDungeonItems,
        dungeonItemOf,
        dungeonItemModeHint,
        dungeonItemLevels,
        dungeonItemSharedRemain,
        dungeonItemSharedCap,
        dungeonItemLevelMaxTimes,
        dungeonItemLevelCap,
        dungeonItemDefaultTimes,
        dungeonItemModeLabel,
        dungeonItemModeAllowsExchange,
        dungeonItemModesFor;
export '../tasks/dungeon_material_plan.dart'
    show
        MaterialAct,
        MaterialPlan,
        MaterialRule,
        StageNamer,
        materialActKey,
        materialActOf;
export '../tasks/dungeon_refine.dart'
    show RefineIndex, maxStoneRank, stoneNameOf;
export '../tasks/dungeon_run_params.dart' show kDungeonConsumables;
export '../tasks/task.dart' show ConsumptionTarget, TaskParam, TaskParamKind;

/// 这一项有没有「时光能量换次数」入口（`TimeEnergy` 表里有对应行）。
bool dungeonItemHasEnergyExchange(
  Object? Function(String)? tables,
  Iterable<int> mids,
) =>
    timeEnergyRowForMids(tables, mids) != null;

/// 「高换低」换到 [stage] 阶后，**实际换到的材料名**（每个材料类型一个）。///
/// 阶段 → 各类型的材料（`PropExchange.targetAt`），名字走 `Prop` 表；
/// 表缺 / 阶段越界 → 空表（调用方显示「未知材料」）。
List<String> exchangeTargetNames(
  Object? Function(String)? tables,
  int stage,
) {
  if (tables == null || stage <= 0) return const <String>[];
  final idx = PropExchangeIndex.fromTables(tables);
  if (idx.isEmpty) return const <String>[];
  final names = <String>[];
  final seen = <String>{};
  final props = tables('Prop');
  for (var type = 1; type <= 32; type++) {
    final t = idx.targetAt(type, stage);
    if (t == null) continue;
    final name = _propName(props, '${t.sub}');
    if (name == null || !seen.add(name)) continue;
    names.add(name);
  }
  return names;
}

String? _propName(Object? props, String id) {
  if (props is! Map) return null;
  final row = props[id] ?? props[int.tryParse(id)];
  if (row is! Map) return null;
  final n = '${row['name'] ?? ''}'.trim();
  return n.isEmpty ? null : n;
}

/// 装备模块（穿戴 / 强化 / 进阶）共用的小工具。
///
/// 只做**纯读表 / 读镜像**：不发包、不写会话镜像（写回一律走回包增量，P4）。
/// 三个任务与三条可执行性规则共用它，避免各算一遍口径（P3：一个功能只有一个实现）。
library;

import '../core/util.dart';
import '../domain/bag.dart';
import '../domain/equipment.dart';
import '../domain/exchange_index.dart' show PropExchangeIndex;
import '../domain/spend_decl.dart' show resolveArchiveId;
import '../domain/stock.dart' show Stock, StockScope, kBagWarehouseScope;
import 'dungeon_refine.dart';
import 'task.dart';

/// 把任意「整档 info」收成 [Map]；认不出 → null。
Map<String, Object?>? equipInfoOf(Object? raw) {
  if (raw is! Map) return null;
  return raw.cast<String, Object?>();
}

/// **实时**存档 info：优先 `SaveState.info`（`ctx.saveInfo`），退回进档那一刻的
/// `ctx.daily.rawInfo`。任务每发完一包都重新调它，才能看到服务端刚更新的装备。
Map<String, Object?>? liveEquipInfo(TaskContext ctx) {
  final live = equipInfoOf(ctx.saveInfo?.call());
  if (live != null) return live;
  return equipInfoOf(ctx.daily?.rawInfo);
}

/// 回包是否成功：`null`（异常 / 没回包）与 `code != 200` 都算失败。
bool requestOk(Object? resp) {
  if (resp is! Map) return false;
  if (!resp.containsKey('code')) return true;
  return asInt(resp['code'], orElse: 200) == 200;
}

/// 当前灵魂：优先实时 info 的 `spirit`，读不到才退回进档快照。
/// 返回 null = 判不出（调用方按「不拦」处理，**不猜**）。
int? equipSpiritOf(
  Map<String, Object?> info, {
  int? snapshot,
  bool snapshotKnown = true,
}) {
  final raw = info['spirit'];
  if (raw != null) return asInt(raw, orElse: 0);
  return snapshotKnown ? snapshot : null;
}

/// 装备战力 —— 官方 `FightPowerManager.getFightPowerByItemVo`（`:189-195`）。
///
/// 统一走 `domain/equipment.dart::equipmentPowerOf`（唯一实现，避免两处口径漂移）。
int equipPowerOf(Object? node, Object? powerTable) =>
    equipmentPowerOf(node, powerTable);

/// 按 `entityId` 找最新在穿装备（强化 / 进阶每包后重新取一次用）。
WornEquipment? wornByEntityOf(
  Object? info,
  Object? Function(String table) tables,
  String entityId, {
  int role = 1,
}) {
  if (entityId.isEmpty) return null;
  for (final e in wornEquipmentsOf(info, tables, role: role)) {
    if (e.entityId == entityId) return e;
  }
  return null;
}

/// 背包里的一件候选装备（已按 `Equipment` 行认出部位 / 战力）。
class BagEquipCandidate {
  const BagEquipCandidate({
    required this.node,
    required this.entityId,
    required this.name,
    required this.part,
    required this.power,
  });

  final Map<String, Object?> node;
  final String entityId;
  final String name;
  final String part;
  final int power;
}

/// 一件「比当前在穿更强」的候选：`current == null` 表示该部位还没穿。
class EquipUpgradePick {
  const EquipUpgradePick({
    required this.candidate,
    required this.current,
    required this.currentPower,
  });

  final BagEquipCandidate candidate;
  final WornEquipment? current;
  final int currentPower;

  /// 换上后的战力变化展示用。
  int get fromPower => currentPower;
  int get toPower => candidate.power;
}

/// 背包装备里**每个部位战力最高、且高于当前在穿**的候选。
///
/// 口径：
/// * 只认 `Equipment` 行 `type == equipment`（法宝 / 幻兽 / 翅膀另走别的槽）；
/// * 同部位多个候选时取战力最高（`equipmentPowerOf`，官方
///   `FightPowerManager.getFightPowerByItemVo`，`:189-195`）；
/// * `row.roleConditions` 与当前职业不符（`Unify.checkRole`，`Unify.as:823-838`）
///   的候选**不参与**；
/// * 认不出配置行 / 没有 `entityId` 的候选跳过（不猜）。
///
/// **只有「装备穿戴」用这份候选**（2026-11-09）：强化 / 进阶 / 洗练只认在穿，
/// 不拿背包里最强的"假装穿上"。
///
/// 返回顺序 = 背包桶顺序（每个部位最多一条）。
List<EquipUpgradePick> betterBagEquipmentsOf(
  Object? info,
  Object? Function(String table) tables, {
  int role = 1,
}) {
  final infoMap = equipInfoOf(info);
  if (infoMap == null) return const <EquipUpgradePick>[];
  final best = bestBagEquipmentsOf(info, tables, role: role);
  if (best.isEmpty) return const <EquipUpgradePick>[];
  final powerTable = tables('PowerAttribute');

  final worn = wornEquipmentsOf(infoMap, tables, role: role);
  final wornByPart = <String, WornEquipment>{
    for (final w in worn) w.part: w,
  };
  final out = <EquipUpgradePick>[];
  for (final e in best.entries) {
    final current = wornByPart[e.key];
    final currentPower = current == null
        ? 0
        : equipPowerOf(current.node, powerTable);
    // **空槽无条件选中**（用户 2026-11-09）：穿戴的本意是「没穿就穿上，
    // 穿了才比战力」。原来空槽也走 `power > 0`，战力算不出来（比如缺
    // `PowerAttribute` 行）的装备就永远穿不上。
    if (current == null || e.value.power > currentPower) {
      out.add(
        EquipUpgradePick(
          candidate: e.value,
          current: current,
          currentPower: currentPower,
        ),
      );
    }
  }
  return out;
}

/// 背包里**每个部位战力最高**的那件（`part -> 候选`）。
///
/// 穿戴候选用它排序（P3：一处口径，别再各扫一遍背包）。
Map<String, BagEquipCandidate> bestBagEquipmentsOf(
  Object? info,
  Object? Function(String table) tables, {
  int role = 1,
}) {
  final infoMap = equipInfoOf(info);
  if (infoMap == null) return const <String, BagEquipCandidate>{};
  final equipmentTable = tables('Equipment');
  if (equipmentTable == null) return const <String, BagEquipCandidate>{};
  final powerTable = tables('PowerAttribute');
  final rolePart = roleConditionOf(infoMap, role: role);

  final best = <String, BagEquipCandidate>{};
  for (final node in bagEquipmentsOf(infoMap)) {
    final id = '${node['id'] ?? ''}';
    final entityId = '${node['entityId'] ?? ''}';
    if (id.isEmpty || entityId.isEmpty) continue;
    final row = equipmentRowOf(equipmentTable, id);
    if (row == null || '${row['type'] ?? ''}' != 'equipment') continue;
    if (!equipmentAllowedForRole(row, rolePart)) continue;
    final part = '${row['part'] ?? node['part'] ?? ''}';
    if (part.isEmpty) continue;
    final power = equipPowerOf(node, powerTable);
    final existing = best[part];
    if (existing == null || power > existing.power) {
      best[part] = BagEquipCandidate(
        node: node,
        entityId: entityId,
        name: '${row['name'] ?? node['name'] ?? '装备'}',
        part: part,
        power: power,
      );
    }
  }
  return best;
}

/// 一件在穿装备是否已到强化上限（`Equipment.refineMax`）。
/// 缺 `refineMax` → false（判不出，**不当作满级**）。
bool refineMaxedOf(WornEquipment equip) {
  final max = asInt(equip.row['refineMax'], orElse: -1);
  return max >= 0 && equip.level >= max;
}

/// 要清理的强化石：[id] / 数量 / 阶段。
class SellableStone {
  const SellableStone({
    required this.id,
    required this.count,
    required this.rank,
  });

  final String id;
  final int count;
  final int rank;
}

/// 「清理强化石」的扫描结果。
///
/// * [minRank] = 当前每件在穿装备**下一级配方**里出现的非万能强化石的最低阶段；
///   null = 判不出（没穿装备 / 全满级 / 缺表）→ 调用方不卖；
/// * [stones] = 背包里**阶段低于 [minRank]**、可出售且未锁定的强化石；
/// * [bagKnown] = 是否读到了背包（false → 调用方写日志、不卖）。
class StoneCleanup {
  const StoneCleanup({
    this.minRank,
    this.stones = const <SellableStone>[],
    this.bagKnown = true,
  });

  final int? minRank;
  final List<SellableStone> stones;
  final bool bagKnown;
}

/// 扫描背包里「阶段低于当前最低需求」的强化石（用户口径：只卖更低阶段的）。
///
/// 强化石 id = `Prop.propType == 1005`（`101005NNN`）；阶段口径同
/// `tasks/dungeon_refine.dart`（`101005002` = 第 1 阶，`101005001` = 万能石 → 不算阶段）。
/// **万能强化石永远不卖**；`Prop.isSell == 0` / 已锁定 / 数量 ≤ 0 的也不卖。
StoneCleanup stoneCleanupOf(
  Object? info,
  Object? Function(String table) tables, {
  Stock? stock,
  StockScope scope = kBagWarehouseScope,
}) {
  final infoMap = equipInfoOf(info);
  if (infoMap == null) return const StoneCleanup(bagKnown: false);
  final equipmentTable = tables('Equipment');
  if (equipmentTable == null) return const StoneCleanup(bagKnown: false);
  final propTable = tables('Prop');
  if (propTable is! Map) return const StoneCleanup(bagKnown: false);

  final worn = wornEquipmentsOf(infoMap, tables);
  int? minRank;
  for (final e in worn) {
    final recipe = refineRecipeOf(tables, e);
    if (recipe == null) continue;
    for (final alt in recipe.stoneAlternatives) {
      final rank = stoneRankOfId(alt);
      if (rank == null) continue;
      if (minRank == null || rank < minRank) minRank = rank;
    }
  }
  if (minRank == null) return const StoneCleanup(bagKnown: true);

  // **背包-仓库算法**（2026-11-09）：传了 [stock] 就按全库存扫 —— 仓库里的低阶
  // 强化石也要清。锁定 / 提炼经验是**条目态**，留到真正出售前逐条判。
  if (stock != null) {
    final stones = <SellableStone>[];
    for (final e in propTable.entries) {
      final id = '${e.key}';
      final row = e.value;
      if (row is! Map) continue;
      if (asInt(row['propType'], orElse: 0) != 1005) continue;
      if (asInt(row['isSell'], orElse: 0) == 0) continue;
      final rank = stoneRankOfId(id);
      if (rank == null || rank >= minRank) continue;
      final count = stock.count(id, scope);
      if (!count.readable || count.floor <= 0) continue;
      stones.add(SellableStone(id: id, count: count.floor, rank: rank));
    }
    stones.sort((a, b) {
      final c = a.rank.compareTo(b.rank);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return StoneCleanup(minRank: minRank, stones: stones);
  }

  // 老入口（单测 / 没有库存来源）：只看背包桶。
  final bag = infoMap['bag'];
  final entries = bag is Map ? bagEntriesOfBucket(bag['item']) : null;
  if (entries == null) {
    return StoneCleanup(minRank: minRank, bagKnown: false);
  }

  final stones = <SellableStone>[];
  for (final entry in entries) {
    final id = '${entry['id'] ?? ''}';
    final rank = stoneRankOfId(id);
    if (rank == null || rank >= minRank) continue;
    final prop = propRowOf(propTable, id);
    if (prop == null || asInt(prop['propType'], orElse: 0) != 1005) continue;
    if (asInt(prop['isSell'], orElse: 0) == 0) continue;
    if (isLocked(entry)) continue;
    final count = asInt(entry['count'], orElse: 0);
    if (count <= 0) continue;
    stones.add(SellableStone(id: id, count: count, rank: rank));
  }
  return StoneCleanup(minRank: minRank, stones: stones);
}

/// 一件「已经用不到的进阶材料」：[id] / 名称 / 数量（全库存，含仓库）/ 阶段。
class SellableAdvanceMaterial {
  const SellableAdvanceMaterial({
    required this.id,
    required this.name,
    required this.count,
    required this.stage,
  });

  final String id;
  final String name;
  final int count;
  final int stage;
}

/// 装备进阶后的「清理无用材料」扫描结果。
///
/// * [minStage] = 角色 1 **在穿**装备下一阶配方里用到的最低材料阶段；
///   null = 判不出（没穿装备 / 全部满阶 / 缺表）→ 调用方不卖；
/// * [materials] = 阶段低于 [minStage] 的进阶材料（只收配方真正用到的材料链，
///   空槽部位不据此清材料）；
/// * 数量口径 = [stock]（背包 + 仓库，开关关着时 Stock 自己退化成背包）。
class AdvanceMaterialCleanup {
  const AdvanceMaterialCleanup({
    this.minStage,
    this.materials = const <SellableAdvanceMaterial>[],
  });

  final int? minStage;
  final List<SellableAdvanceMaterial> materials;
}

/// 扫描「阶段低于当前最低需求」的进阶材料（用户 2026-11-09 口径）。
///
/// 阶段号只来自 `PropExchange`（`type/level` 按 level 升序的第 N 个），不按 id 猜；
/// 只认角色 1 在穿装备的下一阶进阶配方（`EquAdvance` → `advanceRecipeOf`）。
AdvanceMaterialCleanup advanceMaterialCleanupOf(
  Object? info,
  Object? Function(String table) tables,
  Stock stock, {
  StockScope scope = kBagWarehouseScope,
}) {
  final infoMap = equipInfoOf(info);
  if (infoMap == null) return const AdvanceMaterialCleanup();
  final propTable = tables('Prop');
  final exchangeTable = tables('PropExchange');
  if (propTable is! Map || exchangeTable is! Map) {
    return const AdvanceMaterialCleanup();
  }
  final index = PropExchangeIndex.fromTables(tables);
  if (index.isEmpty) return const AdvanceMaterialCleanup();

  /// 配置里的材料编号 → `PropExchange` 表键（9 位）；认不出 → null。
  int? subOf(String rawId) {
    final direct = int.tryParse(rawId);
    if (direct != null && index.entryOf(direct) != null) return direct;
    final resolved = resolveArchiveId(propTable, rawId);
    final r = int.tryParse(resolved ?? '');
    return r != null && index.entryOf(r) != null ? r : null;
  }

  final neededTypes = <int>{};
  int? minStage;
  for (final equip in wornEquipmentsOf(infoMap, tables)) {
    final recipe = advanceRecipeOf(tables, equip.id);
    if (recipe == null) continue;
    for (final need in recipe.needs) {
      for (final alt in need.alternatives) {
        final sub = subOf(alt);
        if (sub == null) continue;
        final entry = index.entryOf(sub);
        final stage = index.stageOfSub(sub);
        if (entry == null || stage == null) continue;
        neededTypes.add(entry.type);
        if (minStage == null || stage < minStage) minStage = stage;
      }
    }
  }
  if (minStage == null || neededTypes.isEmpty) {
    return const AdvanceMaterialCleanup();
  }

  final materials = <SellableAdvanceMaterial>[];
  for (final e in exchangeTable.entries) {
    final id = '${e.key}';
    final sub = int.tryParse(id);
    final entry = sub == null ? null : index.entryOf(sub);
    if (entry == null || !neededTypes.contains(entry.type)) continue;
    final stage = index.stageOfSub(sub!);
    if (stage == null || stage >= minStage) continue;
    final prop = propRowOf(propTable, id);
    if (prop == null || asInt(prop['isSell'], orElse: 0) == 0) continue;
    final count = stock.count(id, scope);
    if (!count.readable || count.floor <= 0) continue;
    final name = '${prop['name'] ?? ''}'.trim();
    materials.add(
      SellableAdvanceMaterial(
        id: id,
        name: name.isEmpty ? id : name,
        count: count.floor,
        stage: stage,
      ),
    );
  }
  materials.sort((a, b) {
    final c = a.stage.compareTo(b.stage);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
  return AdvanceMaterialCleanup(minStage: minStage, materials: materials);
}


// 高换低（`PropExchange`）**不在这里实现** —— 2026-11-08 收口到
// `domain/exchange_plan.dart::planExchange`（数量口径 = `Stock`，背包 + 仓库），
// 执行在 `tasks/exchange_exec.dart::runExchangePlan`。
//
// 收口前本文件有 `advanceShortagesOf` / `advanceExchangeCovers` /
// `advanceExchangePlanOf` / `advanceExchangeSourcesOf` 四份实现，数量来源各写一遍，
// 于是「材料进了仓库就判不足」在进阶 / 洗练 / 炼丹炉上反复出现（用户 2026-11-08 报）。

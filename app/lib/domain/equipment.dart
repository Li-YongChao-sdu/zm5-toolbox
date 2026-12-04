/// 装备（`Equipment` / `EquRefine` / `EquAdvance`）的纯读表 + 镜像增量逻辑。
///
/// 只做三件事：
/// * **算战力**：官方 `FightPowerManager.getFightPowerByItemVo` 的同一套权重
///   （`PowerAttribute[1]`）；
/// * **算下一级配方**：强化用 `series + "00" + (level + 1)` 查 `EquRefine`
///   （`StrongView.as:188-190`）；进阶用 `EquAdvance`；
/// * **回包写回**：穿上装备 / 强化 / 进阶后的 `equip` 节点，按 `entityId` 合并回
///   会话存档镜像（P4，不重读整档）。
///
/// 本文件**不 import Flutter、不发包**。
library;

import '../core/util.dart';
import 'bag.dart';
import 'consume_recipe.dart';
import 'wash.dart';

/// 装备配置行：先按表键、再按行内 `id` 查（`washRowOf` 同一口径）。
Map<String, Object?>? equipmentRowOf(Object? table, Object? id) {
  final key = '${id ?? ''}';
  if (table is! Map || key.isEmpty) return null;
  final row = washRowOf(table, key);
  return row?.cast<String, Object?>();
}

/// 一件在穿装备。
class WornEquipment {
  const WornEquipment({
    required this.role,
    required this.entityId,
    required this.id,
    required this.name,
    required this.part,
    required this.level,
    required this.node,
    required this.row,
  });

  /// 1 = 角色1，2 = 角色2（官方 `p1` / `p2`）。
  final int role;

  final String entityId;
  final String id;
  final String name;
  final String part;

  /// 当前**强化等级**（不是装备等级；`StrongView.as:188` 用它查下一级配方）。
  final int level;

  /// 原始节点（可读不可写；写回走 `applyEquipUpdate`）。
  final Map<String, Object?> node;
  final Map<String, Object?> row;
}

/// 把 `info.p1/p2.equipments` 里的装备节点摊平。
///
/// 跳过 `amulet`（法宝）/ `fairy`（幻兽）/ `wing`（翅膀）等非装备槽；
/// 配置行不在 `Equipment` 表里也跳过（认不出不猜）。
List<WornEquipment> wornEquipmentsOf(
  Object? info,
  Object? Function(String table) tables, {
  int role = 1,
}) {
  if (info is! Map) return const <WornEquipment>[];
  final roleMap = info['p$role'];
  final equipments = roleMap is Map ? roleMap['equipments'] : null;
  if (equipments is! Map) return const <WornEquipment>[];
  final out = <WornEquipment>[];
  for (final e in equipments.entries) {
    final node = e.value;
    if (node is! Map) continue;
    final key = '${e.key}';
    if (key == 'amulet' || key == 'fairy' || key == 'wing') continue;
    final m = node.cast<String, Object?>();
    final id = '${m['id'] ?? ''}';
    if (id.isEmpty) continue;
    final row = equipmentRowOf(tables('Equipment'), id);
    if (row == null || '${row['type'] ?? ''}' != 'equipment') continue;
    out.add(
      WornEquipment(
        role: role,
        entityId: '${m['entityId'] ?? ''}',
        id: id,
        name: '${row['name'] ?? m['name'] ?? '装备'}',
        part: '${row['part'] ?? m['part'] ?? ''}',
        level: asInt(m['level']),
        node: m,
        row: row,
      ),
    );
  }
  return out;
}

/// 背包里的装备（`info.bag.equip` 桶）。
List<Map<String, Object?>> bagEquipmentsOf(Object? info) {
  if (info is! Map) return const <Map<String, Object?>>[];
  final bag = info['bag'];
  if (bag is! Map) return const <Map<String, Object?>>[];
  return bagEntriesOfBucket(bag['equip']) ?? const <Map<String, Object?>>[];
}

/// 装备战力 —— 官方 `FightPowerManager.getFightPowerByItemVo`（`:189-195`）。
///
/// 权重取 `PowerAttribute` 第 1 行；表缺 / 权重缺 → 0（**不猜**）。
int equipmentPowerOf(Object? node, Object? powerTable) {
  if (node is! Map) return 0;
  final p = powerTable is Map ? powerTable['1'] ?? powerTable[1] : null;
  if (p is! Map) return 0;
  int v(String key) => asInt(node[key], orElse: 0) * asInt(p[key], orElse: 0);
  final total = v('hpMax') +
      v('mpMax') +
      v('atk') +
      v('phyDef') +
      v('hit') +
      v('dodge') +
      v('critical') +
      v('toughness') +
      v('lucky') +
      v('guardian') +
      v('reHP') +
      v('reMP');
  return total.round();
}

/// 当前角色的「职业序号」：官方 `Unify.checkRole` 取 `charId` 第 4 位
/// （`String(charId).substr(3,1)`，`Unify.as:823-838`）。读不到 → null。
int? roleConditionOf(Object? info, {int role = 1}) {
  if (info is! Map) return null;
  final roleMap = info['p$role'];
  if (roleMap is! Map) return null;
  final s = '${roleMap['charId'] ?? ''}';
  if (s.length < 4) return null;
  return int.tryParse(s[3]);
}

/// 装备行的 `roleConditions` 是否允许当前职业：0 = 通用；读不到当前职业 → 不拦。
bool equipmentAllowedForRole(Map<String, Object?> row, int? rolePart) {
  final need = asInt(row['roleConditions']);
  if (need == 0 || rolePart == null) return true;
  return need == rolePart;
}

/// 强化下一级配方。
class RefineRecipe {
  const RefineRecipe({
    required this.key,
    required this.nextLevel,
    required this.spiritCost,
    required this.stoneAlternatives,
    required this.stoneCount,
  });

  final String key;
  final int nextLevel;
  final int spiritCost;

  /// 可用的强化石 id（例如 `101005005+101005001` → 绿魂石或万能强化石）。
  final List<String> stoneAlternatives;
  final int stoneCount;
}

/// 某件在穿装备的下一级强化配方；已满级 / 缺表 → null。
RefineRecipe? refineRecipeOf(
  Object? Function(String table) tables,
  WornEquipment equip,
) {
  final max = asInt(equip.row['refineMax'], orElse: -1);
  if (max < 0) return null;
  if (equip.level >= max) return null;
  final series = asInt(equip.row['series']);
  if (series <= 0) return null;
  final key = '$series' '00${equip.level + 1}';
  final recipe = _rowOf(tables('EquRefine'), key);
  if (recipe == null) return null;
  final groups = consumeGroupsOf(recipe);
  var spirit = 0;
  var stoneCount = 0;
  final stones = <String>[];
  for (final g in groups) {
    final s = g.coinCountOf('spirit');
    if (s > 0) spirit = s;
    for (final need in g.itemNeeds) {
      if (stones.isEmpty) {
        stones.addAll(need.alternatives);
        stoneCount = need.count;
      }
    }
  }
  if (stones.isEmpty) return null;
  return RefineRecipe(
    key: key,
    nextLevel: equip.level + 1,
    spiritCost: spirit,
    stoneAlternatives: stones,
    stoneCount: stoneCount,
  );
}

/// 进阶配方（`EquAdvance`）。
class AdvanceRecipe {
  const AdvanceRecipe({
    required this.targetId,
    required this.needs,
  });

  final int targetId;
  final List<ItemNeed> needs;
}

/// 某件装备的进阶配方；`Equipment.isAdvance != 1` / 缺配方 → null。
AdvanceRecipe? advanceRecipeOf(
  Object? Function(String table) tables,
  Object? id,
) {
  final row = equipmentRowOf(tables('Equipment'), id);
  if (row == null) return null;
  if (asInt(row['isAdvance']) != 1) return null;
  final recipe = _rowOf(tables('EquAdvance'), '${id ?? ''}');
  if (recipe == null) return null;
  final needs = <ItemNeed>[];
  for (final g in consumeGroupsOf(recipe)) {
    // **保留 `+` 备选**（2026-11-06）：以前这里写成 `need.alternatives.first`，
    // 把「绿魂石 或 万能强化石」截成只剩第一个 —— 第一个没有、第二个够的时候
    // 一律判「材料不足」，这是"材料消耗算不准"的一个具体来源。
    needs.addAll(g.itemNeeds);
  }
  final target = asInt(recipe['targetId']);
  return AdvanceRecipe(targetId: target, needs: needs);
}

/// 把回包里的 `equip` 节点按 `entityId` 合并回在穿装备 / 背包。
///
/// 官方 `RefineProxy.updateData`：`new ItemVo().buildFromObject(param1.equip)` 后
/// 替换各面板里的同一件（`:283-297`）。这里按 `entityId` 找原节点，逐字段覆盖；
/// 进阶会换 `id`，所以**必须整份覆盖，不能只改 level**。
bool applyEquipUpdate(Map<String, Object?> info, Object? node) {
  if (node is! Map) return false;
  final eid = '${node['entityId'] ?? ''}';
  if (eid.isEmpty) return false;
  final patch = Map<String, Object?>.from(node);
  var changed = false;
  for (final n in _equipNodesOf(info)) {
    if ('${n['entityId'] ?? ''}' != eid) continue;
    for (final e in patch.entries) {
      n[e.key] = e.value;
    }
    changed = true;
  }
  return changed;
}

/// 穿上装备的回包：新装备从背包移到 `p1/p2.equipments[part]`，旧装备回背包。
///
/// 官方 `PutonItemCmd.backFunction`（`:107-166`）：
/// `removeItemByEntityId(equipEntityId)` → 背包；`removeItemByEntityId(oldEntityId)`
/// → 背包；再把新装备加进对应角色。
bool applyPutOnEquip(
  Map<String, Object?> info,
  Object? request,
  Object? response,
) {
  if (request is! Map || response is! Map) return false;
  final index = asInt(request['index'], orElse: 0);
  final role = index == 0 ? 1 : 2;
  final newEid = '${response['equipEntityId'] ?? request['entityId'] ?? ''}';
  if (newEid.isEmpty) return false;
  final bag = info['bag'];
  if (bag is! Map) return false;
  final bagMap = bag.cast<String, Object?>();
  final newFromResp = response['equip'];
  Map<String, Object?>? newNode;
  if (newFromResp is Map) {
    newNode = newFromResp.cast<String, Object?>();
  } else {
    for (final n in bagEntriesOfBucket(bagMap['equip']) ??
        const <Map<String, Object?>>[]) {
      if ('${n['entityId'] ?? ''}' == newEid) {
        newNode = n;
        break;
      }
    }
  }
  if (newNode == null) return false;
  final part = '${newNode['part'] ?? ''}';
  if (part.isEmpty) return false;

  final roleMap = info['p$role'];
  final equipments = roleMap is Map ? roleMap['equipments'] : null;
  if (equipments is! Map) return false;
  final oldEid = '${response['oldEntityId'] ?? ''}';
  Map<String, Object?>? oldNode;
  if (oldEid.isNotEmpty) {
    for (final e in equipments.entries) {
      final v = e.value;
      if (v is Map && '${v['entityId'] ?? ''}' == oldEid) {
        oldNode = v.cast<String, Object?>();
        break;
      }
    }
  }

  removeBagNodeByEntityId(bagMap['equip'], newEid);
  if (oldNode != null) {
    bagMap['equip'] ??= <String, Object?>{};
    addBagNode(bagMap['equip'], oldNode);
    equipments.removeWhere((_, v) => v is Map && '${v['entityId'] ?? ''}' == oldEid);
  }
  equipments[part] = newNode;
  return true;
}

/// 遍历整档里所有装备节点（p1/p2 在穿 + 背包 + **宠物装备**）。
///
/// 宠物装备挂在宠物节点的 `equipments` 下（`armet/glove/armour/caliga`）；
/// 不扫这一层，`inlay / uninlay` 的回包就找不到对应节点，宠物宝石永远不落地。
Iterable<Map<String, Object?>> _equipNodesOf(Map<String, Object?> info) sync* {
  for (final role in const <int>[1, 2]) {
    final roleMap = info['p$role'];
    final equipments = roleMap is Map ? roleMap['equipments'] : null;
    if (equipments is! Map) continue;
    for (final v in equipments.values) {
      if (v is Map) yield v.cast<String, Object?>();
    }
  }
  final bag = info['bag'];
  if (bag is Map) {
    final nodes = bagNodesOfBucket(bag['equip']);
    if (nodes != null) {
      for (final n in nodes) {
        yield n;
      }
    }
  }
  for (final pet in _petNodesOfInfo(info)) {
    final equipments = pet['equipments'];
    if (equipments is! Map) continue;
    for (final v in equipments.values) {
      if (v is Map) yield v.cast<String, Object?>();
    }
  }
}

/// 身上的宠物节点（`bag.pet` Map / List + `p1/p2.equipments.pet`）。
Iterable<Map<String, Object?>> _petNodesOfInfo(Map<String, Object?> info) sync* {
  final bag = info['bag'];
  final pet = bag is Map ? bag['pet'] : null;
  if (pet is Map) {
    for (final v in pet.values) {
      if (v is Map) yield v.cast<String, Object?>();
    }
  } else if (pet is List) {
    for (final v in pet) {
      if (v is Map) yield v.cast<String, Object?>();
    }
  }
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    final equipments = role is Map ? role['equipments'] : null;
    final node = equipments is Map ? equipments['pet'] : null;
    if (node is Map) yield node.cast<String, Object?>();
  }
}

Map<String, Object?>? _rowOf(Object? table, String key) {
  if (table is! Map || key.isEmpty) return null;
  final v = table[key] ?? table[int.tryParse(key)];
  if (v is Map) return v.cast<String, Object?>();
  for (final e in table.values) {
    if (e is Map && '${e['id'] ?? ''}' == key) {
      return e.cast<String, Object?>();
    }
  }
  return null;
}

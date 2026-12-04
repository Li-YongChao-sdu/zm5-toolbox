/// 「灵宠采集」的纯数据模型与算法（无 IO、无 Flutter）。
///
/// 官方依据（反编译源码 + cg1 配置表，2026-10-23）：
/// * 3 个采集位：`CollectModule.as:17`（`total:int = 3`），VIP `collectSeat` 恒为 3。
/// * 时间档 3/6/12 小时：`CollectSelectPetView.as:73-95` 的三档 tab，
///   可见档数由 `VipModelManager.vipVo.collectGear` 决定（0 → 只 3h，1~2 → 3h+6h，3+ → 全开）。
/// * 材料表 `Collect`：只显示 `ItemVoManager.isPassLevel(dungeonId)`（= `passNum > 0`）的行
///   （`CollectSelectPropView.as:42-58`），按 `order` 排序。
/// * 产量（`CollectSelectPetView.as:188-198`）：
///   `(1 + levelBonus + 同系加成) × basisCollect[档]`，同系 = 宠物 `Pet.collectGood`
///   与材料 `propType` 相同则 +1。
/// * 采集位存档 `CollectServerVo`：`{collectId, createTime, finishTime, gear, outputCount,
///   petEntityId, reward}`；`reward == 0` = 正在采集、`!= 0` = 已领取（`CollectManager.checkPet`）。
///
/// ⚠️ 服务端认 `Collect` 表的**键**（如 `101003008`），不认行内 `id`（如 `50501504`）——
/// 探针实测：传行内 id 回 `code=500 采集id…不存在`，传表键 `code=200`。
library;

import '../core/util.dart';

/// 固定 3 个采集位（`CollectModule.as:17`；VIP `collectSeat` 恒为 3）。
const int kPetCollectSlots = 3;

/// 三档时长（小时）：`basisCollect = "3;6;12"` 的显示口径。
const List<int> kPetCollectHours = <int>[3, 6, 12];

/// 三档时长的下拉文案。
const List<String> kPetCollectGearLabels = <String>['3 小时', '6 小时', '12 小时'];

/// 材料类型（`Collect.propType`）→ 中文（缺 `propTypeName` 时兜底）。
const Map<int, String> kPetCollectTypeNames = <int, String>{
  1002: '木',
  1003: '矿',
  1004: '布',
};

/// 材料下拉的列顺序：与官方 `Collect` 表**同一张图内**的 `order` 一致
/// （布 → 矿 → 木；`CollectSelectPropView.as:46-57` 按 `order` 升序展示）。
const List<int> kPetCollectTypeColumns = <int>[1004, 1003, 1002];

/// 官方路由（`modules/collect/model/CollectProxy.as`）。
const String kPetCollectRoute = 'scene.petHandler.collect';
const String kPetCollectClaimRoute = 'scene.petHandler.getCollectReward';
const String kPetCollectRecallRoute = 'scene.petHandler.resetCollect';

/// 一档等级加成（`levelBonus = "1_48,0;49_54,1;55_999,2"` 的一段）。
class PetCollectLevelTier {
  const PetCollectLevelTier({
    required this.min,
    required this.max,
    required this.tier,
  });

  final int min;
  final int max;

  /// 加成档位（0 弱 / 1 中 / 2 强）；`levelBonusName` 同下标取名字。
  final int tier;
}

/// `Collect` 表的一行（**只保留已解锁地图**的材料）。
class PetCollectMaterial {
  const PetCollectMaterial({
    required this.key,
    required this.rowId,
    required this.name,
    required this.propType,
    required this.typeName,
    required this.dungeonId,
    required this.mapName,
    required this.order,
    required this.hours,
    required this.levelTiers,
    required this.levelTierNames,
  });

  /// `Collect` 表键 —— **服务端认这个**（探针实测）。
  final int key;

  /// 行内 `id`（官方 UI 发的是它，但服务端回「采集id…不存在」；仅留作对照）。
  final int rowId;

  final String name;

  /// 1002 木 / 1003 矿 / 1004 布。
  final int propType;
  final String typeName;

  final int dungeonId;

  /// 地图名（`Dungeon[dungeonId].name`）。
  final String mapName;

  final int order;

  /// 三档小时数（`basisCollect`）。
  final List<int> hours;

  final List<PetCollectLevelTier> levelTiers;

  /// 加成档名字（`levelBonusName = "弱;中;强"`）。
  final List<String> levelTierNames;

  /// 宠物等级落在哪一档（没配 → 0）。
  int tierOf(int level) {
    for (final t in levelTiers) {
      if (level >= t.min && level <= t.max) return t.tier;
    }
    return 0;
  }

  /// 该档的加成档名（没配 → 空串）。
  String tierNameOf(int level) {
    final tier = tierOf(level);
    return tier >= 0 && tier < levelTierNames.length
        ? levelTierNames[tier]
        : '';
  }

  /// 第 [gear] 档的小时数（越界 → 按 3 小时兜底，不猜更长的档）。
  int hoursAt(int gear) =>
      gear >= 0 && gear < hours.length ? hours[gear] : kPetCollectHours.first;
}

/// 背包里的一只宠物（`info.bag.pet`）。
class PetCollectPet {
  const PetCollectPet({
    required this.entityId,
    required this.configId,
    required this.name,
    required this.level,
    required this.collecting,
  });

  /// 实例 id（`bag.pet` 的 Map 键）。
  final String entityId;

  /// 配置 id（`bag.pet[entityId].id`，对应 `Pet` 表键 / `Pet.id`）。
  final String configId;
  final String name;
  final int level;

  /// 正在某个采集位采集（`collectData[pos].petEntityId == entityId && reward == 0`）。
  final bool collecting;
}

/// 一个采集位（`info.collectData[pos]`）。
class PetCollectSlot {
  const PetCollectSlot({
    required this.pos,
    required this.collectId,
    required this.petEntityId,
    required this.gear,
    required this.finishTime,
    required this.reward,
    required this.outputCount,
  });

  /// 空位（没占）。
  const PetCollectSlot.empty(this.pos)
      : collectId = 0,
        petEntityId = '',
        gear = 0,
        finishTime = 0,
        reward = 0,
        outputCount = 0;

  final int pos;
  final int collectId;
  final String petEntityId;
  final int gear;

  /// 采集结束时间（毫秒时间戳；`CollectServerVo.remainTime = finishTime - serverTime`）。
  final int finishTime;

  /// 0 = 正在采集（未领）；非 0 = 已领取。
  final int reward;

  /// 预计产量（服务端开采集时算好写进存档）。
  final int outputCount;

  /// 正在采集（没领）。
  bool get active => collectId > 0 && reward == 0;

  /// 现在能领（采集已结束且还没领）。
  bool claimable(int nowMs) =>
      active && finishTime > 0 && finishTime <= nowMs;
}

/// 一个采集位的配置（`{'pos': 位号, 'pet': entityId, 'gear': 0, 'collectId': 表键}`）。
class PetCollectRow {
  const PetCollectRow({
    this.pos = 0,
    required this.pet,
    required this.gear,
    required this.collectId,
  });

  /// 采集位号（0~2）—— 与官方客户端三个位一一对应，编辑器按位显示，
  /// 任务也优先把这一行开到对应位。
  final int pos;
  final String pet;
  final int gear;
  final int collectId;

  /// 三个字段都选好了（能直接发采集）。
  bool get isComplete =>
      pet.isNotEmpty && collectId > 0 && gear >= 0 && gear < kPetCollectHours.length;

  /// 用户动过这一行（选了一项以上）—— 半填行据此报「第 N 行没选完」。
  bool get isTouched => pet.isNotEmpty || collectId > 0;

  Map<String, Object?> toJson() => <String, Object?>{
        'pos': pos,
        'pet': pet,
        'gear': gear,
        'collectId': collectId,
      };
}

/// `params.petCollect`（`{'rows': [...]}`）→ 行列表。
///
/// 旧配置没有 `pos` 时按数组下标补齐（等价于第 0/1/2 位），不用专门迁移。
List<PetCollectRow> petCollectRowsOf(Object? config) {
  final rows = config is Map ? config['rows'] : null;
  if (rows is! List) return const <PetCollectRow>[];
  final out = <PetCollectRow>[];
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    if (r is! Map) continue;
    out.add(
      PetCollectRow(
        pos: asInt(r['pos'], orElse: i),
        pet: '${r['pet'] ?? ''}',
        gear: asInt(r['gear']),
        collectId: asInt(r['collectId']),
      ),
    );
  }
  return out;
}

/// 只保留动过的行，并编码回方案参数（编辑器保存用）。
Map<String, Object?> petCollectConfigJson(List<PetCollectRow> rows) =>
    <String, Object?>{
      'rows': <Object?>[
        for (final r in rows)
          if (r.isTouched) r.toJson(),
      ],
    };

/// 地图名（`Dungeon[id].name`；查不到 →「未知地图」，**不把内部 id 露给用户**）。
String petCollectMapName(Object? dungeonTable, int dungeonId) {
  if (dungeonTable is! Map) return '未知地图';
  final row = dungeonTable['$dungeonId'];
  final name = row is Map ? '${row['name'] ?? ''}' : '';
  return name.isEmpty ? '未知地图' : name;
}

/// 已解锁材料：`Dungeon[dungeonId].passNum > 0` 的行，按 `order` 升序。
///
/// [passedLevels] 为 null / 空 = 还没进档（没有解锁数据）→ 空列表（界面上没得选）。
List<PetCollectMaterial> petCollectMaterials({
  required Object? collectTable,
  required Object? dungeonTable,
  required Map<int, int>? passedLevels,
}) {
  if (collectTable is! Map || passedLevels == null) {
    return const <PetCollectMaterial>[];
  }
  final out = <PetCollectMaterial>[];
  for (final e in collectTable.entries) {
    final row = e.value;
    if (row is! Map) continue;
    final key = int.tryParse('${e.key}');
    if (key == null) continue;
    final dungeonId = asInt(row['dungeonId']);
    if (dungeonId <= 0 || (passedLevels[dungeonId] ?? 0) <= 0) continue;
    final propType = asInt(row['propType']);
    out.add(
      PetCollectMaterial(
        key: key,
        rowId: asInt(row['id']),
        name: '${row['name'] ?? ''}',
        propType: propType,
        typeName: '${row['propTypeName'] ?? kPetCollectTypeNames[propType] ?? ''}',
        dungeonId: dungeonId,
        mapName: petCollectMapName(dungeonTable, dungeonId),
        order: asInt(row['order']),
        hours: _hoursOf(row['basisCollect']),
        levelTiers: _levelTiersOf(row['levelBonus']),
        levelTierNames: _splitSemicolon(row['levelBonusName']),
      ),
    );
  }
  out.sort((a, b) => a.order.compareTo(b.order));
  return out;
}

/// 背包宠物（`info.bag.pet` 的 Map / List 两种形状都兼容）。
///
/// **装备在 1p / 2p 身上的宠物也算持有**（官方 `PetHorseManager.initData`
/// → `initEquipmentPet` 会把 `p1/p2.equipments.pet` 补进宠物列表，
/// `PetHorseManager.as:191-198`）；漏了它们会把正在出战的宠物误判成
/// 「不在背包里」，导致「再次采集」用不了。
///
/// [collectData] 给定时用它判「谁正在采集」（任务领取后本地状态比 [info] 新）。
List<PetCollectPet> petCollectPets(Object? info, {Object? collectData}) {
  if (info is! Map) return const <PetCollectPet>[];
  final bag = info['bag'];
  final pet = bag is Map ? bag['pet'] : null;
  final active = <String>{
    for (final s in _slotsOf(collectData ?? info['collectData']))
      if (s.active && s.petEntityId.isNotEmpty) s.petEntityId,
  };
  final out = <PetCollectPet>[];
  final seen = <String>{};
  void addOne(Object? v, [String entityId = '']) {
    if (v is! Map) return;
    final eid = '${v['entityId'] ?? entityId}';
    if (eid.isEmpty || !seen.add(eid)) return;
    out.add(
      PetCollectPet(
        entityId: eid,
        configId: '${v['id'] ?? ''}',
        name: '${v['name'] ?? ''}',
        level: asInt(v['level']),
        collecting: active.contains(eid),
      ),
    );
  }

  if (pet is Map) {
    for (final e in pet.entries) {
      addOne(e.value, '${e.key}');
    }
  } else if (pet is List) {
    for (final v in pet) {
      addOne(v);
    }
  }
  // 1p / 2p 装备中的宠物（不在背包桶里）。
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    final equipments = role is Map ? role['equipments'] : null;
    addOne(equipments is Map ? equipments['pet'] : null);
  }
  return out;
}

/// `info.collectData` / 回包 `collectData` → 固定 3 个采集位。
List<PetCollectSlot> petCollectSlots(Object? info) {
  final data = info is Map ? info['collectData'] : null;
  return _slotsOf(data);
}

List<PetCollectSlot> _slotsOf(Object? collectData) {
  final out = <PetCollectSlot>[];
  for (var pos = 0; pos < kPetCollectSlots; pos++) {
    final v = collectData is Map ? collectData['$pos'] : null;
    if (v is! Map) {
      out.add(PetCollectSlot.empty(pos));
      continue;
    }
    out.add(
      PetCollectSlot(
        pos: pos,
        collectId: asInt(v['collectId']),
        petEntityId: '${v['petEntityId'] ?? ''}',
        gear: asInt(v['gear']),
        finishTime: asInt(v['finishTime']),
        reward: asInt(v['reward']),
        outputCount: asInt(v['outputCount']),
      ),
    );
  }
  return out;
}

/// 服务端回包里的 `collectData` 并进本地（**按位覆盖，null 视为清空**）。
///
/// 服务端只下发**有内容的位**（探针实测：空档 `{}`、开采集 `{"0": {...}}`、
/// 取消后 `{"0": null}`），所以这里按位合并 —— 比整块替换更稳，且不编造空位。
Map<String, Object?> petCollectApplyCollectData(
  Object? current,
  Object? incoming,
) {
  final out = <String, Object?>{
    if (current is Map)
      for (final e in current.entries) '${e.key}': e.value,
  };
  if (incoming is Map) {
    for (final e in incoming.entries) {
      final k = '${e.key}';
      if (e.value == null) {
        out.remove(k);
      } else {
        out[k] = e.value;
      }
    }
  }
  return out;
}

/// VIP 可用到第几档（0 → 只 3h，1 → 3h+6h，2 → 三档全开）。
///
/// 官方 `VipModelManager.vipVo.collectGear` —— **从 VIP 表运行时读**，不写死档位：
/// 优先按表键 `'$vipLevel'` 取 `collectGear`，取不到再按行内 `id == vipLevel` 反查。
/// 表缺失 / 查不到 → 0（只允许 3 小时，保守，不猜更高的档）。
int petCollectVipGear(Object? vipTable, int vipLevel) {
  if (vipTable is! Map) return 0;
  Object? row = vipTable['$vipLevel'];
  if (row is! Map) {
    for (final v in vipTable.values) {
      if (v is Map && asInt(v['id'], orElse: -1) == vipLevel) {
        row = v;
        break;
      }
    }
  }
  if (row is! Map) return 0;
  final gear = asInt(row['collectGear'], orElse: 0);
  if (gear <= 0) return 0;
  final top = kPetCollectHours.length - 1;
  return gear > top ? top : gear;
}

/// 采集产量：`(1 + 等级加成 + 同系加成) × 小时数`。
///
/// [collectGood] = 宠物配置 `Pet.collectGood`（1002/1003/1004）；
/// 与材料 `propType` 相同则 +1（`CollectSelectPetView.as:191-196`）。
int petCollectOutput({
  required PetCollectMaterial material,
  required int petLevel,
  required int collectGood,
  required int gear,
}) {
  final good = collectGood == material.propType ? 1 : 0;
  return (1 + material.tierOf(petLevel) + good) * material.hoursAt(gear);
}

/// 采集位剩余分钟数（不足 1 分钟按 1 分钟；已结束 / 空位 = 0）。
int petCollectRemainMinutes(PetCollectSlot slot, int nowMs) {
  if (!slot.active || slot.finishTime <= nowMs) return 0;
  // **四舍五入到最近分钟**（不是向上取整）：`finishTime` 是服务端时间、`nowMs` 是
  // 会话推出来的服务器时间，差几秒很正常。3 小时的位刚开时 `finish-now = 3h+40s`
  // （180.67 分），向上取整会显示「还剩 181 分钟」，像配了 3 小时零 1 分。
  var m = ((slot.finishTime - nowMs) / 60000).round();
  if (m <= 0) return 1; // 不足 1 分钟按 1 分钟说，不显示「还剩 0 分钟」
  // 只抹掉**这 1 分钟的取整毛刺**：等于该档标称时长 +1 分时按标称算
  // （3 小时 → 180）。真的比标称长（服务端另有加成）就照实显示，不改数字。
  final cap = slot.gear >= 0 && slot.gear < kPetCollectHours.length
      ? kPetCollectHours[slot.gear] * 60
      : null;
  if (cap != null && m == cap + 1) m = cap;
  return m;
}

/// 现在能领的采集位数。
int petCollectClaimableCount(Object? info, int nowMs) {
  var n = 0;
  for (final s in petCollectSlots(info)) {
    if (s.claimable(nowMs)) n++;
  }
  return n;
}

/// 按实例 id 找宠物。
PetCollectPet? petCollectPetOf(List<PetCollectPet> pets, String entityId) {
  for (final p in pets) {
    if (p.entityId == entityId) return p;
  }
  return null;
}

/// 按表键找材料。
PetCollectMaterial? petCollectMaterialOf(
  List<PetCollectMaterial> materials,
  int key,
) {
  for (final m in materials) {
    if (m.key == key) return m;
  }
  return null;
}

/// 一行配置的预计产量（找不到材料 / 宠物 → null，界面上不编数字）。
int? petCollectOutputOf({
  required List<PetCollectMaterial> materials,
  required List<PetCollectPet> pets,
  required PetCollectRow row,
  required Object? petTable,
}) {
  if (!row.isComplete) return null;
  final pet = petCollectPetOf(pets, row.pet);
  final material = petCollectMaterialOf(materials, row.collectId);
  if (pet == null || material == null) return null;
  return petCollectOutput(
    material: material,
    petLevel: pet.level,
    collectGood: petCollectGoodOf(petTable, pet.configId),
    gear: row.gear,
  );
}

/// 宠物配置的 `Pet.collectGood`（查不到 → 0 = 没有同系加成）。
int petCollectGoodOf(Object? petTable, String configId) {
  if (petTable is! Map) return 0;
  final row = petTable[configId];
  if (row is Map) return asInt(row['collectGood']);
  // 兼容 `Pet` 表键不是配置 id 的情况：按行内 `id` 反查。
  for (final v in petTable.values) {
    if (v is Map && '${v['id']}' == configId) return asInt(v['collectGood']);
  }
  return 0;
}

/// 配置校验（任务参数「点确定」时用；返回 null = 通过）。
///
/// 只报**人能看懂**的话：半填行 / 重复宠物 / 未拥有 / 采集中 / 材料未解锁 / 超 VIP 时长。
///
/// [slots] 给定时，「这一行就是该位正在采集的宠物」视为合法 —— 编辑器会把当前
/// 采集记录预填进来，不能因此拦着不让点确定 / 运行。
String? petCollectConfigError({
  required List<PetCollectRow> rows,
  required List<PetCollectPet> pets,
  required List<PetCollectMaterial> materials,
  required int maxGear,
  List<PetCollectSlot> slots = const <PetCollectSlot>[],
}) {
  final touched = rows.where((r) => r.isTouched).toList(growable: false);
  if (touched.isEmpty) return '未配置采集方案';
  for (var i = 0; i < touched.length; i++) {
    if (!touched[i].isComplete) return '第 ${i + 1} 行没选完';
  }
  final seen = <String>{};
  for (final r in touched) {
    if (!seen.add(r.pet)) return '宠物不能重复';
  }
  for (var i = 0; i < touched.length; i++) {
    final row = touched[i];
    PetCollectPet? pet;
    for (final p in pets) {
      if (p.entityId == row.pet) {
        pet = p;
        break;
      }
    }
    if (pet == null) return '第 ${i + 1} 行的宠物不在背包里';
    final slot = row.pos >= 0 && row.pos < slots.length ? slots[row.pos] : null;
    final collectingHere =
        slot != null && slot.active && slot.petEntityId == pet.entityId;
    if (pet.collecting && !collectingHere) {
      return '宠物「${pet.name}」正在采集';
    }
    final unlocked = materials.any((m) => m.key == row.collectId);
    if (!unlocked) return '第 ${i + 1} 行的材料还没解锁';
    if (row.gear > maxGear) return '第 ${i + 1} 行的时长超出 VIP 上限';
  }
  return null;
}

// ---------------------------------------------------------------------------
// 配置表字段解析
// ---------------------------------------------------------------------------

List<int> _hoursOf(Object? raw) {
  final parts = _splitSemicolon(raw);
  final out = <int>[];
  for (final p in parts) {
    final v = int.tryParse(p.trim());
    if (v != null && v > 0) out.add(v);
  }
  return out.isEmpty ? List<int>.of(kPetCollectHours) : out;
}

List<PetCollectLevelTier> _levelTiersOf(Object? raw) {
  final out = <PetCollectLevelTier>[];
  for (final seg in _splitSemicolon(raw)) {
    final both = seg.split(',');
    if (both.length < 2) continue;
    final range = both[0].split('_');
    if (range.length < 2) continue;
    final min = int.tryParse(range[0].trim());
    final max = int.tryParse(range[1].trim());
    final tier = int.tryParse(both[1].trim());
    if (min == null || max == null || tier == null) continue;
    out.add(PetCollectLevelTier(min: min, max: max, tier: tier));
  }
  return out;
}

List<String> _splitSemicolon(Object? raw) {
  final s = '${raw ?? ''}';
  if (s.isEmpty) return const <String>[];
  return s.split(';');
}

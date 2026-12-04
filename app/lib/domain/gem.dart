/// 装备宝石（`scene.equipHandler.inlay / uninlay`）的纯读档模型。
///
/// 一句话：把全身（1p/2p 在穿、背包装备、宠物装备、背包/仓库散装）的宝石
/// 摊平成同一份清单，再据此回答两件事：
/// * **合成**哪一颗不亏（`gemComposePlan`：保护每类战力最高的 N 颗，合成后前 N 颗战力之和不能降）；
/// * **镶**哪些散装宝石（`planInlayAll`：只填空孔，不替换更弱的已有宝石）。
///
/// `planUninlayForGem` 不是独立能力：它只在 `gemComposePlan` 散装材料不够时，
/// 为合成精确卸下所需的几颗，避免把宝石全拆再全装。
///
/// 官方依据（`swf` 反编译）：
/// * 镶嵌/摘除请求体 `{entityId, i, itemId}` / `{entityId, i}`
///   （`modules/refine/view/InlayView.as:401-407` / `:340-344`）；
/// * 孔品质 = `Equipment.hole`（分号串）与存档 `ItemVo.gemHole` 逐孔取大
///   （同文件 `:150-177`）；
/// * 同一件装备不能镶同 `propType` 的宝石（`:391-400`）；
/// * 宝石配置在 `Prop` 表：`nameType == '宝石'`、`propType` 1201~1212、
///   `quality`、`attributeV1`（属性名）、`attributeV2`（数值）。
library;

import '../core/util.dart';
import 'bag.dart';
import 'equipment.dart';
import 'mechanics/power.dart';
import 'mechanics/stove_catalog.dart';

/// 一种宝石（属性）在 `Prop` 表里的固定口径。
class GemType {
  const GemType(this.propType, this.attr, this.label);

  /// `Prop.propType`（1201~1212）。
  final int propType;

  /// 存档/战力表里的属性字段名。
  final String attr;

  /// 界面显示名（生命/魔法/攻击/防御/回血/回魔/命中/闪避/暴击/韧性/幸运/守护）。
  final String label;
}

/// 12 种宝石，顺序 = 界面表格顺序 = `propType` 1201..1212。
const List<GemType> kGemTypes = <GemType>[
  GemType(1201, 'hpMax', '生命'),
  GemType(1202, 'mpMax', '魔法'),
  GemType(1203, 'atk', '攻击'),
  GemType(1204, 'phyDef', '防御'),
  GemType(1205, 'reHP', '回血'),
  GemType(1206, 'reMP', '回魔'),
  GemType(1207, 'hit', '命中'),
  GemType(1208, 'dodge', '闪避'),
  GemType(1209, 'critical', '暴击'),
  GemType(1210, 'toughness', '韧性'),
  GemType(1211, 'lucky', '幸运'),
  GemType(1212, 'guardian', '守护'),
];

/// 勾选 / 保护设置的两列排布顺序（炼丹炉宝石合成与宝石镶嵌共用）：
/// 攻爆 / 幸闪 / 生命魔法 / 回血回魔 / 命中防御 / 韧性守护。
///
/// 只影响界面排版，[kGemTypes] 本身仍按 `propType` 升序。
const List<String> kGemDisplayOrder = <String>[
  'atk', 'critical', //
  'lucky', 'dodge', //
  'hpMax', 'mpMax', //
  'reHP', 'reMP', //
  'hit', 'phyDef', //
  'toughness', 'guardian',
];

/// 宝石合成默认「保护战力最高的 N 颗」：主力六类 N=4，其余 N=1。
const Map<String, int> kGemKeepDefaults = <String, int>{
  'hpMax': 4,
  'mpMax': 4,
  'atk': 4,
  'critical': 4,
  'lucky': 4,
  'dodge': 4,
  'phyDef': 1,
  'reHP': 1,
  'reMP': 1,
  'hit': 1,
  'toughness': 1,
  'guardian': 1,
};

GemType? gemTypeOfPropType(int propType) {
  for (final t in kGemTypes) {
    if (t.propType == propType) return t;
  }
  return null;
}

GemType? gemTypeOfAttr(String attr) {
  for (final t in kGemTypes) {
    if (t.attr == attr) return t;
  }
  return null;
}

/// 一颗宝石的配置事实（同 id 的宝石完全一致）。
class GemInfo {
  const GemInfo({
    required this.id,
    required this.name,
    required this.type,
    required this.quality,
    required this.value,
    required this.power,
  });

  /// 9 位配置 id（`Prop` 表键，也是背包条目 id / 镶嵌 `itemId`）。
  final String id;
  final String name;
  final GemType type;
  final int quality;

  /// `attributeV2`：这颗宝石加多少属性。
  final int value;

  /// 战力 = [value] × `PowerAttribute[1]` 对应系数。
  final int power;
}

/// 宝石所在的**位置类别**（同时决定镶嵌优先级）。
enum GemPlace {
  p1,
  p2,
  bagEquip,
  petEquip,
  bag,
  warehouse,
}

/// 一份散装 / 已镶嵌的宝石实例。
class GemSlot {
  const GemSlot({
    required this.info,
    required this.place,
    this.entityId = '',
    this.hole = -1,
    this.count = 1,
    this.ownerName = '',
  });

  final GemInfo info;
  final GemPlace place;

  /// 所属装备的 `entityId`；散装 = `''`。
  final String entityId;

  /// 孔位下标（0 起）；散装 = -1。
  final int hole;

  /// 这一条代表几颗（散装条目可堆叠；已镶嵌恒 1）。
  final int count;

  final String ownerName;
}

/// 全身宝石库存（已镶嵌 + 散装）。
class GemInventory {
  const GemInventory(this.slots, {this.looseKnown = true});

  static const GemInventory empty = GemInventory(<GemSlot>[]);

  final List<GemSlot> slots;

  /// 背包装备桶是否读得出（`false` = 判不了，不许当 0）。
  final bool looseKnown;

  List<GemSlot> get loose => <GemSlot>[
    for (final s in slots)
      if (s.place == GemPlace.bag || s.place == GemPlace.warehouse) s,
  ];

  /// 某个宝石 id 的散装总数（背包 + 仓库）。
  int looseCountOf(String gemId) {
    var n = 0;
    for (final s in slots) {
      if (s.info.id != gemId) continue;
      if (s.place == GemPlace.bag || s.place == GemPlace.warehouse) {
        n += s.count;
      }
    }
    return n;
  }

  /// 某个宝石 id **已经镶在装备上**的总数（1p/2p/背包装备/宠物装备）。
  int equippedCountOf(String gemId) {
    var n = 0;
    for (final s in slots) {
      if (s.info.id != gemId) continue;
      if (s.place != GemPlace.bag && s.place != GemPlace.warehouse) n++;
    }
    return n;
  }

  /// 某个属性「战力最高的 [keep] 颗」之和（每颗分开算，散装按数量展开）。
  int topPowerSum(String attr, int keep) {
    if (keep <= 0) return 0;
    final powers = <int>[];
    for (final s in slots) {
      if (s.info.type.attr != attr) continue;
      for (var i = 0; i < s.count; i++) {
        powers.add(s.info.power);
      }
    }
    if (powers.isEmpty) return 0;
    powers.sort((a, b) => b.compareTo(a));
    var sum = 0;
    for (var i = 0; i < keep && i < powers.length; i++) {
      sum += powers[i];
    }
    return sum;
  }

  /// id → 配置（用于判断已镶嵌宝石的类型/品质）。
  Map<String, GemInfo> get infoById => <String, GemInfo>{
    for (final s in slots) s.info.id: s.info,
  };
}

/// 一件能镶宝石的装备（1p/2p 在穿、背包装备、宠物装备）。
class GemEquipment {
  const GemEquipment({
    required this.entityId,
    required this.name,
    required this.place,
    required this.node,
    required this.holes,
    required this.inlays,
  });

  final String entityId;
  final String name;
  final GemPlace place;

  /// 存档里的原始节点（只读）。
  final Map<String, Object?> node;

  /// 每个孔的**有效品质**（`Equipment.hole` 与 `gemHole` 取大）；0 = 不可用。
  final List<int> holes;

  /// 与 [holes] 对齐：该孔上的宝石 id（空 = 空孔）。
  final List<String?> inlays;

  int get holeCount => holes.length;

  bool get hasHole => holes.any((q) => q > 0);
}

/// 镶一颗宝石的动作（执行层发 `scene.equipHandler.inlay`）。
class GemInlayStep {
  const GemInlayStep({
    required this.entityId,
    required this.hole,
    required this.gemId,
    required this.power,
    required this.holeQuality,
    this.replaceGemId,
    this.sourceEntityId = '',
    this.sourceHole = -1,
  });

  /// 目标装备（1p 装备 / 宠物装备等）。
  final String entityId;
  final int hole;
  final String gemId;
  final int power;
  final int holeQuality;

  /// 这一孔原来那颗（非空 = 先 `uninlay` 再镶）。
  final String? replaceGemId;

  /// 宝石原本镶在别处时（p2/宠物），先从这里精确卸下。
  final String sourceEntityId;
  final int sourceHole;

  bool get hasSource => sourceEntityId.isNotEmpty && sourceHole >= 0;
}

/// 一份镶嵌计划。
class GemInlayPlan {
  const GemInlayPlan(this.steps);

  static const GemInlayPlan empty = GemInlayPlan(<GemInlayStep>[]);

  final List<GemInlayStep> steps;

  bool get isEmpty => steps.isEmpty;

  int get count => steps.length;

  /// 计划里替换 / 搬运的次数（日志用）。
  int get moveCount => steps.where((s) => s.hasSource).length;

  int get replaceCount => steps.where((s) => s.replaceGemId != null).length;
}

/// 卸一颗宝石的动作（执行层发 `scene.equipHandler.uninlay {entityId, i}`）。
class GemUninlayStep {
  const GemUninlayStep({
    required this.entityId,
    required this.hole,
    required this.gemId,
    required this.quality,
    required this.power,
    required this.place,
  });

  final String entityId;
  final int hole;
  final String gemId;
  final int quality;
  final int power;
  final GemPlace place;
}

class GemUninlayPlan {
  const GemUninlayPlan(this.steps, {this.available = 0});

  static const GemUninlayPlan empty = GemUninlayPlan(<GemUninlayStep>[]);

  final List<GemUninlayStep> steps;

  /// 全身同 id 已镶嵌的总数（不够时调用方自己决定要不要报）。
  final int available;

  bool get isEmpty => steps.isEmpty;
}

/// 一条宝石合成推荐。
class GemComposeStep {
  const GemComposeStep({
    required this.recipe,
    required this.target,
    required this.materialId,
    required this.materialCount,
    required this.keep,
    required this.topBefore,
    required this.topAfter,
    this.uninlay = const <GemUninlayStep>[],
  });

  final ComposeRecipe recipe;
  final GemInfo target;
  final String materialId;
  final int materialCount;
  final int keep;
  final int topBefore;
  final int topAfter;

  /// 这份配方需要先从装备上**精确卸下**的宝石（散装不够时才有）。
  /// 任务执行顺序：先卸这些 → 重新读存档 → 再合成。
  final List<GemUninlayStep> uninlay;
}

// ---------------------------------------------------------------------------
// 读档：宝石配置 / 装备孔位 / 全身库存
// ---------------------------------------------------------------------------

/// 从 `Prop` 表读一颗宝石；不是宝石 / 认不出 → null（不猜）。
///
/// [rawId] 可以是 9 位表键，也可以是行内 8 位 `id`。
GemInfo? gemInfoOf(
  Object? propTable,
  Object? rawId, {
  PowerCalculator? calc,
}) {
  if (propTable is! Map) return null;
  final key = '${rawId ?? ''}'.trim();
  if (key.isEmpty) return null;
  Map? row;
  var foundKey = key;
  final direct = propTable[key] ?? propTable[int.tryParse(key)];
  if (direct is Map) {
    row = direct;
  } else {
    for (final e in propTable.entries) {
      final v = e.value;
      if (v is Map && '${v['id'] ?? ''}' == key) {
        row = v;
        foundKey = '${e.key}';
        break;
      }
    }
  }
  if (row == null) return null;

  final nameType = '${row['nameType'] ?? ''}'.trim();
  final propType = asInt(row['propType']);
  final type = gemTypeOfPropType(propType);
  if (nameType != '宝石' && type == null) return null;
  if (type == null) return null;

  final attrRaw = '${row['attributeV1'] ?? ''}'.trim();
  final attr = kPowerAttrs.contains(attrRaw) ? attrRaw : type.attr;
  final value = asInt(row['attributeV2']);
  final quality = asInt(row['quality']);
  final coefficient =
      calc?.coefficientOf(attr) ?? kDefaultPowerIndex[attr] ?? 0;
  return GemInfo(
    id: foundKey,
    name: '${row['name'] ?? ''}'.trim(),
    type: type,
    quality: quality,
    value: value,
    power: value * coefficient,
  );
}

/// 一件装备每个孔的**有效品质**。
///
/// 官方 `InlayView.as:169-177`：`Equipment.hole`（分号串）与存档
/// `gemHole[i]`（升过孔的品质）逐孔取大。`hole == "-1"` / 空 = 没有孔。
List<int> gemHoleQualities(Object? equipRow, Object? node) {
  if (equipRow is! Map) return const <int>[];
  final raw = '${equipRow['hole'] ?? ''}'.trim();
  if (raw.isEmpty || raw == '-1') return const <int>[];
  final parts = raw.split(';');
  final gemHole = node is Map ? node['gemHole'] : null;
  final out = <int>[];
  for (var i = 0; i < parts.length; i++) {
    final base = int.tryParse(parts[i].trim()) ?? 0;
    final upgraded = gemHole is Map
        ? asInt(gemHole['$i'] ?? gemHole[i])
        : 0;
    out.add(upgraded > base ? upgraded : base);
  }
  return out;
}

/// 存档里某件装备的已镶宝石 id（与孔位对齐）。
List<String?> gemInlayIdsOf(Object? node, int holeCount) {
  final inlay = node is Map ? node['inlay'] : null;
  final out = List<String?>.filled(holeCount, null);
  if (inlay is! Map) return out;
  for (var i = 0; i < holeCount; i++) {
    final v = inlay['$i'] ?? inlay[i];
    if (v is num) {
      final n = v.toInt();
      if (n > 0) out[i] = '$n';
    } else if (v is Map) {
      final id = '${v['id'] ?? ''}'.trim();
      if (id.isNotEmpty) out[i] = id;
    } else if (v is String && v.trim().isNotEmpty) {
      out[i] = v.trim();
    }
  }
  return out;
}

/// 全身能镶宝石的装备。
///
/// [includeAll] = false 时只统计 1p 在穿（「装备-宝石算法」关闭时的口径）。
List<GemEquipment> gemEquipmentsOf(
  Object? info,
  Object? Function(String table) tables, {
  bool includeAll = true,
}) {
  if (info is! Map) return const <GemEquipment>[];
  final out = <GemEquipment>[];
  final seen = <String>{};

  void addNode(Object? raw, GemPlace place, String fallbackName) {
    if (raw is! Map) return;
    final node = raw.cast<String, Object?>();
    final id = '${node['id'] ?? ''}';
    final entityId = '${node['entityId'] ?? ''}';
    if (id.isEmpty || entityId.isEmpty || !seen.add(entityId)) return;
    final row = equipmentRowOf(tables('Equipment'), id);
    if (row == null) return;
    if ('${row['type'] ?? ''}'.trim() != 'equipment') return;
    final holes = gemHoleQualities(row, node);
    out.add(
      GemEquipment(
        entityId: entityId,
        name: '${row['name'] ?? node['name'] ?? fallbackName}',
        place: place,
        node: node,
        holes: holes,
        inlays: gemInlayIdsOf(node, holes.length),
      ),
    );
  }

  for (final role in const <int>[1, 2]) {
    if (!includeAll && role != 1) continue;
    final worn = wornEquipmentsOf(info, tables, role: role);
    for (final e in worn) {
      addNode(
        e.node,
        role == 1 ? GemPlace.p1 : GemPlace.p2,
        e.name,
      );
    }
  }

  if (includeAll) {
    for (final node in bagEquipmentsOf(info)) {
      addNode(node, GemPlace.bagEquip, '背包装备');
    }
    for (final petNode in _petNodesOf(info, includeAll: true)) {
      final equipment = petNode['equipments'];
      if (equipment is! Map) continue;
      for (final key in const <String>['armet', 'glove', 'armour', 'caliga']) {
        addNode(equipment[key], GemPlace.petEquip, '宠物装备');
      }
    }
  }
  return out;
}

/// 身上的宠物节点（`bag.pet` 与 `p1/p2.equipments.pet`）。
Iterable<Map<String, Object?>> _petNodesOf(
  Map info, {
  required bool includeAll,
}) sync* {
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
    if (!includeAll && roleKey != 'p1') continue;
    final role = info[roleKey];
    final equipments = role is Map ? role['equipments'] : null;
    final node = equipments is Map ? equipments['pet'] : null;
    if (node is Map) yield node.cast<String, Object?>();
  }
}

/// 全身宝石库存（[equipments] 可复用调用方已经算好的装备清单）。
GemInventory gemInventoryOf({
  required Object? info,
  required Object? Function(String table) tables,
  bool includeAll = true,
  List<GemEquipment>? equipments,
}) {
  if (info is! Map) return const GemInventory(<GemSlot>[], looseKnown: false);
  final calc = PowerCalculator(powerAttrTable: tables('PowerAttribute'));
  final propTable = tables('Prop');
  final equips = equipments ?? gemEquipmentsOf(info, tables, includeAll: includeAll);
  final slots = <GemSlot>[];

  for (final equip in equips) {
    for (var i = 0; i < equip.inlays.length; i++) {
      final gemId = equip.inlays[i];
      if (gemId == null) continue;
      final gem = gemInfoOf(propTable, gemId, calc: calc);
      if (gem == null) continue;
      slots.add(
        GemSlot(
          info: gem,
          place: equip.place,
          entityId: equip.entityId,
          hole: i,
          ownerName: equip.name,
        ),
      );
    }
  }

  final bag = info['bag'];
  final bagMap = bag is Map ? bag.cast<String, Object?>() : null;
  var known = true;
  void addLoose(Object? bucket, GemPlace place) {
    final entries = bagEntriesOfBucket(bucket);
    if (entries == null) {
      known = false;
      return;
    }
    for (final entry in entries) {
      final gem = gemInfoOf(propTable, entry['id'], calc: calc);
      if (gem == null) continue;
      final count = asInt(entry['count'], orElse: 1);
      if (count <= 0) continue;
      slots.add(GemSlot(info: gem, place: place, count: count));
    }
  }

  if (bagMap == null) {
    known = false;
  } else {
    addLoose(bagMap['item'], GemPlace.bag);
    if (includeAll) {
      addLoose(bagMap[kBucketWarehouse], GemPlace.warehouse);
    }
  }
  return GemInventory(slots, looseKnown: known);
}

// ---------------------------------------------------------------------------
// 镶嵌：把散装宝石尽量镶满空孔（不替换已有宝石）
// ---------------------------------------------------------------------------

/// 镶满空孔（**只填空孔**，绝不替换已有宝石）。
///
/// 排序按用户 2026-11-10 拍板：品质高的先镶；同品质下「只剩 1 个」的先镶
/// （腾出的背包格子最多，即 stack count 升序）。装备优先级：
/// 1p 在穿 → 2p 在穿 → 背包装备 → 宠物装备。
GemInlayPlan planInlayAll({
  required GemInventory inventory,
  required List<GemEquipment> equipments,
}) {
  final loose = <GemSlot>[
    for (final s in inventory.loose)
      if (s.count > 0) s,
  ];
  if (loose.isEmpty || equipments.isEmpty) return GemInlayPlan.empty;

  // 同 id 的散装合并成一条，便于按「剩几个」排序。
  final byId = <String, ({GemInfo info, int count})>{};
  for (final s in loose) {
    final cur = byId[s.info.id];
    byId[s.info.id] = (info: s.info, count: (cur?.count ?? 0) + s.count);
  }
  final candidates = byId.values.toList()
    ..sort((a, b) {
      final q = b.info.quality.compareTo(a.info.quality);
      if (q != 0) return q;
      final c = a.count.compareTo(b.count);
      if (c != 0) return c;
      final p = b.info.power.compareTo(a.info.power);
      if (p != 0) return p;
      return a.info.id.compareTo(b.info.id);
    });

  final ordered = <GemEquipment>[...equipments]..sort((a, b) {
    final pa = _placeOrder(a.place);
    final pb = _placeOrder(b.place);
    if (pa != pb) return pa.compareTo(pb);
    return 0;
  });

  final usedTypes = <String, Set<String>>{
    for (final e in ordered) e.entityId: _typesOf(e, inventory.infoById),
  };
  final filled = <String, Set<int>>{
    for (final e in ordered) e.entityId: <int>{},
  };

  final steps = <GemInlayStep>[];
  for (final c in candidates) {
    var remaining = c.count;
    while (remaining > 0) {
      final pick = _firstEmptyHole(
        ordered,
        usedTypes,
        filled,
        c.info,
      );
      if (pick == null) break;
      steps.add(
        GemInlayStep(
          entityId: pick.$1.entityId,
          hole: pick.$2,
          gemId: c.info.id,
          power: c.info.power,
          holeQuality: pick.$1.holes[pick.$2],
        ),
      );
      filled[pick.$1.entityId]!.add(pick.$2);
      usedTypes[pick.$1.entityId]!.add(c.info.type.propType.toString());
      remaining--;
    }
  }
  return GemInlayPlan(steps);
}

int _placeOrder(GemPlace p) => switch (p) {
  GemPlace.p1 => 0,
  GemPlace.p2 => 1,
  GemPlace.bagEquip => 2,
  GemPlace.petEquip => 3,
  GemPlace.bag || GemPlace.warehouse => 4,
};

Set<String> _typesOf(GemEquipment equip, Map<String, GemInfo> infoById) {
  final out = <String>{};
  for (final gemId in equip.inlays) {
    if (gemId == null) continue;
    final info = infoById[gemId];
    if (info != null) out.add(info.type.propType.toString());
  }
  return out;
}

(GemEquipment, int)? _firstEmptyHole(
  List<GemEquipment> equipments,
  Map<String, Set<String>> usedTypes,
  Map<String, Set<int>> filled,
  GemInfo gem,
) {
  for (final e in equipments) {
    if (usedTypes[e.entityId]!.contains(gem.type.propType.toString())) {
      continue;
    }
    for (var i = 0; i < e.holes.length; i++) {
      if (e.inlays[i] != null) continue;
      if (filled[e.entityId]!.contains(i)) continue;
      if (e.holes[i] < gem.quality) continue;
      return (e, i);
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// 1p 宝石镶嵌任务：把最高战力的宝石分配给 1p 在穿装备
// ---------------------------------------------------------------------------

/// 为 1p 在穿装备挑宝石（可替换更弱的、可从别处精确搬）。
///
/// [allowedAttrs] 为空 = 不限类型（高战力模式）；非空 = 自定义模式只镶这些属性。
/// [includeAll] = 是否把 2p / 宠物 / 仓库的宝石也当候选（= gemAlgo 开关）。
GemInlayPlan planP1GemInlay({
  required GemInventory inventory,
  required List<GemEquipment> equipments,
  Set<String> allowedAttrs = const <String>{},
  bool includeAll = false,
}) {
  final p1 = equipments
      .where((e) => e.place == GemPlace.p1 && e.hasHole)
      .toList(growable: false);
  if (p1.isEmpty) return GemInlayPlan.empty;

  final infoById = inventory.infoById;
  final candidates = <_GemCandidate>[];

  // ① 散装宝石（背包永远算；仓库/别处只在 gemAlgo 打开时算）。
  for (final s in inventory.slots) {
    if (!_isCandidatePlace(s.place, includeAll)) continue;
    if (allowedAttrs.isNotEmpty && !allowedAttrs.contains(s.info.type.attr)) {
      continue;
    }
    candidates.add(_GemCandidate(info: s.info, count: s.count));
  }
  // ② 别的装备上已镶的宝石（gemAlgo 打开时才允许搬）。
  if (includeAll) {
    for (final e in equipments) {
      if (e.place == GemPlace.p1) continue;
      for (var i = 0; i < e.inlays.length; i++) {
        final gemId = e.inlays[i];
        if (gemId == null) continue;
        final info = infoById[gemId];
        if (info == null) continue;
        if (allowedAttrs.isNotEmpty &&
            !allowedAttrs.contains(info.type.attr)) {
          continue;
        }
        candidates.add(
          _GemCandidate(
            info: info,
            count: 1,
            sourceEntityId: e.entityId,
            sourceHole: i,
          ),
        );
      }
    }
  }
  if (candidates.isEmpty) return GemInlayPlan.empty;

  candidates.sort((a, b) {
    final p = b.info.power.compareTo(a.info.power);
    if (p != 0) return p;
    final q = b.info.quality.compareTo(a.info.quality);
    if (q != 0) return q;
    return a.info.id.compareTo(b.info.id);
  });

  final steps = <GemInlayStep>[];
  for (final equip in p1) {
    // 现有宝石先算「已占用类型」——不替换、不重复镶同类型。
    final usedTypes = <String>{};
    for (final gemId in equip.inlays) {
      if (gemId == null) continue;
      final info = infoById[gemId];
      if (info != null) usedTypes.add(info.type.propType.toString());
    }

    // 孔按品质从高到低处理：好宝石先占好孔，避免高孔被低品质占掉。
    final holes = <int>[for (var i = 0; i < equip.holes.length; i++) i]
      ..sort((a, b) {
        final q = equip.holes[b].compareTo(equip.holes[a]);
        return q != 0 ? q : a.compareTo(b);
      });

    for (final i in holes) {
      final currentId = equip.inlays[i];
      final current = currentId == null ? null : infoById[currentId];
      if (current != null) usedTypes.add(current.type.propType.toString());

      final c = _takeBestCandidate(
        candidates,
        equip.holes[i],
        usedTypes,
        current,
        allowedAttrs,
      );
      if (c == null) continue;
      final gain = c.info.power - (current?.power ?? 0);
      if (gain <= 0) continue;

      if (current != null) {
        usedTypes.remove(current.type.propType.toString());
      }
      usedTypes.add(c.info.type.propType.toString());
      steps.add(
        GemInlayStep(
          entityId: equip.entityId,
          hole: i,
          gemId: c.info.id,
          power: c.info.power,
          holeQuality: equip.holes[i],
          replaceGemId: currentId,
          sourceEntityId: c.sourceEntityId,
          sourceHole: c.sourceHole,
        ),
      );
    }
  }
  return GemInlayPlan(steps);
}

bool _isCandidatePlace(GemPlace place, bool includeAll) =>
    place == GemPlace.bag || (includeAll && place == GemPlace.warehouse);

/// 在候选池里找一颗「该孔装得下、类型不冲突、比现有强」的宝石。
_GemCandidate? _takeBestCandidate(
  List<_GemCandidate> candidates,
  int holeQuality,
  Set<String> usedTypes,
  GemInfo? current,
  Set<String> allowedAttrs,
) {
  for (var i = 0; i < candidates.length; i++) {
    final c = candidates[i];
    if (c.count <= 0) continue;
    if (allowedAttrs.isNotEmpty && !allowedAttrs.contains(c.info.type.attr)) {
      continue;
    }
    if (c.info.quality > holeQuality) continue;
    if (c.info.power <= (current?.power ?? 0)) continue;
    final typeKey = c.info.type.propType.toString();
    if (usedTypes.contains(typeKey) &&
        (current == null || current.type.propType.toString() != typeKey)) {
      continue;
    }
    c.count--;
    return c;
  }
  return null;
}

class _GemCandidate {
  _GemCandidate({
    required this.info,
    required this.count,
    this.sourceEntityId = '',
    this.sourceHole = -1,
  });

  final GemInfo info;
  int count;
  final String sourceEntityId;
  final int sourceHole;
}

// ---------------------------------------------------------------------------
// 内部取料：为合成精确卸下所需的几颗（不对外作为独立能力）
// ---------------------------------------------------------------------------

/// 为 [gemId] 精确卸下最多 [n] 颗：优先等级低、战力低的，不一键全摘。
/// **仅供 [gemComposePlan] 散装材料不够时内部调用**，没有独立任务 / UI 入口。
GemUninlayPlan planUninlayForGem({
  required String gemId,
  required int n,
  required GemInventory inventory,
  required List<GemEquipment> equipments,
}) {
  if (n <= 0) return GemUninlayPlan.empty;
  final infoById = inventory.infoById;
  final all = <GemUninlayStep>[];
  for (final e in equipments) {
    for (var i = 0; i < e.inlays.length; i++) {
      final id = e.inlays[i];
      if (id == null || id != gemId) continue;
      final info = infoById[id];
      if (info == null) continue;
      all.add(
        GemUninlayStep(
          entityId: e.entityId,
          hole: i,
          gemId: id,
          quality: info.quality,
          power: info.power,
          place: e.place,
        ),
      );
    }
  }
  all.sort((a, b) {
    final q = a.quality.compareTo(b.quality);
    if (q != 0) return q;
    final p = a.power.compareTo(b.power);
    if (p != 0) return p;
    return a.entityId.compareTo(b.entityId);
  });
  final take = n < all.length ? n : all.length;
  return GemUninlayPlan(
    List<GemUninlayStep>.unmodifiable(all.take(take)),
    available: all.length,
  );
}

// ---------------------------------------------------------------------------
// 合成：保护战力最高 N 颗，合成后前 N 颗战力之和不能降
// ---------------------------------------------------------------------------

/// 下一颗值得合的宝石（null = 没有值得合的）。
///
/// 口径（用户 2026-11-10）：
/// * 只动**散装**宝石（已镶嵌的不能直接当材料）；
/// * 从低阶往高阶推进（按目标宝石品质升序）；
/// * 模拟「扣掉 [materialCount] 颗材料、加 1 颗产物」后，该属性
///   **战力最高的 keep 颗之和**不能下降，否则不合（会亏战力）。
GemComposeStep? gemComposePlan({
  required GemInventory inventory,
  required List<ComposeRecipe> recipes,
  required Map<String, int> keep,
  required Object? propTable,
  PowerCalculator? calc,
  List<GemEquipment> equipments = const <GemEquipment>[],
  bool allowEquipped = false,
}) {
  if (recipes.isEmpty) return null;
  final calculator = calc ?? PowerCalculator(powerAttrTable: null);
  final evaluated = <GemComposeStep>[];
  for (final recipe in recipes) {
    final target = gemInfoOf(propTable, recipe.targetId, calc: calculator);
    if (target == null) continue;
    final materials = <ItemNeedLite>[];
    var ok = true;
    for (final m in recipe.materials) {
      if (m.type != 'item') continue;
      if (m.count <= 0) continue;
      materials.add(ItemNeedLite(m.id, m.count));
      final have = inventory.looseCountOf(m.id) +
          (allowEquipped ? inventory.equippedCountOf(m.id) : 0);
      if (have < m.count) {
        ok = false;
        break;
      }
    }
    if (!ok || materials.isEmpty) continue;

    final keepN =
        keep[target.type.attr] ?? kGemKeepDefaults[target.type.attr] ?? 1;
    // 每颗宝石（含散装复制份）带 id，才能准确扣掉「材料那几颗」。
    final powers = <({String id, int power})>[];
    for (final s in inventory.slots) {
      if (s.info.type.attr != target.type.attr) continue;
      for (var i = 0; i < s.count; i++) {
        powers.add((id: s.info.id, power: s.info.power));
      }
    }
    final before = _topSum(<int>[for (final p in powers) p.power], keepN);

    final after = <({String id, int power})>[...powers];
    for (final need in materials) {
      var left = need.count;
      // 同 id 的宝石战力相同；优先扣掉最弱的那几颗（保留最强的）。
      while (left > 0) {
        var pick = -1;
        for (var i = 0; i < after.length; i++) {
          if (after[i].id != need.id) continue;
          if (pick < 0 || after[i].power < after[pick].power) pick = i;
        }
        if (pick < 0) {
          ok = false;
          break;
        }
        after.removeAt(pick);
        left--;
      }
      if (!ok) break;
    }
    if (!ok) continue;
    after.add((id: target.id, power: target.power));
    final topAfter = _topSum(<int>[for (final p in after) p.power], keepN);
    if (topAfter < before) continue;

    // 散装不够的部分，从装备上精确卸下（只卸缺的颗数，不整件全摘）。
    final uninlay = <GemUninlayStep>[];
    if (allowEquipped) {
      for (final m in materials) {
        final short = m.count - inventory.looseCountOf(m.id);
        if (short <= 0) continue;
        final plan = planUninlayForGem(
          gemId: m.id,
          n: short,
          inventory: inventory,
          equipments: equipments,
        );
        uninlay.addAll(plan.steps);
      }
    }
    evaluated.add(
      GemComposeStep(
        recipe: recipe,
        target: target,
        materialId: materials.first.id,
        materialCount: materials.first.count,
        keep: keepN,
        topBefore: before,
        topAfter: topAfter,
        uninlay: List<GemUninlayStep>.unmodifiable(uninlay),
      ),
    );
  }
  if (evaluated.isEmpty) return null;
  evaluated.sort((a, b) {
    final q = a.target.quality.compareTo(b.target.quality);
    if (q != 0) return q;
    return a.recipe.id.compareTo(b.recipe.id);
  });
  return evaluated.first;
}

int _topSum(List<int> powers, int keep) {
  if (keep <= 0 || powers.isEmpty) return 0;
  final sorted = <int>[...powers]..sort((a, b) => b.compareTo(a));
  var sum = 0;
  for (var i = 0; i < keep && i < sorted.length; i++) {
    sum += sorted[i];
  }
  return sum;
}

/// 仅本文件用的「材料 id + 数量」小结构（避免把 `ItemNeed` 的备选语义带进来）。
class ItemNeedLite {
  const ItemNeedLite(this.id, this.count);
  final String id;
  final int count;
}

/// 法宝（`Magicweapon`）的客户端模型 + 洗练目标。
///
/// 官方依据（2026-10-21 核对）：
/// * 法宝存在三处：`info.p1/p2.equipments.amulet` 与 `info.bag.magicWeapon`
///   （Map 或 List）。
/// * 免费洗练走 `scene.magicWeaponHandler.tryResetAttrFreeVIP`，
///   请求体 `{entityId, attr: 3}`；`attr=3` = 同时重洗成长率与五行。
/// * 回包 `newMagicWeapon` 是**已经生效**的新法宝，没有「保留 / 替换」确认。
/// * 免费次数 = `VIP.amuletResetNum − everyDaySetting.amuletResetCnt`
///   （VIP4 起；用户 2026-10-21 核对）。
///
/// 这里只放**纯 Dart**：任务、可执行性规则、配置界面共用。
library;

import '../core/util.dart';
import 'bag.dart';
import 'wash.dart';

/// 法宝五行：1 白虎 / 2 青龙 / 3 玄武 / 4 朱雀 / 5 黄麟。
const List<String> kFiveElementNames = <String>[
  '',
  '白虎',
  '青龙',
  '玄武',
  '朱雀',
  '黄麟',
];

/// 五行编号 → 中文名；认不出 → 空串。
String fiveElementLabel(int value) =>
    value >= 1 && value <= 5 ? kFiveElementNames[value] : '';

/// 一件法宝（角色装备或背包里的一件）。
class OwnedMagicWeapon {
  const OwnedMagicWeapon({
    required this.entityId,
    required this.id,
    required this.name,
    required this.level,
    required this.growthRate,
    required this.fiveElements,
    required this.quality,
    required this.containerKey,
    required this.containerLabel,
  });

  /// 服务器分配的实例 id（洗练请求体的 `entityId`）。
  final String entityId;

  /// `Magicweapon` 配置 id（表键）。
  final String id;

  final String name;
  final int level;
  final int growthRate;

  /// 五行（1 白虎 … 5 黄麟），去重升序。
  final List<int> fiveElements;
  final int quality;

  /// `p1` / `p2` / `bag`。
  final String containerKey;

  /// 「角色1 / 角色2 / 背包」。
  final String containerLabel;

  /// `五行：青龙/朱雀`；没有五行 → `五行：无`。
  String get fiveText {
    if (fiveElements.isEmpty) return '无';
    return fiveElements
        .map(fiveElementLabel)
        .where((s) => s.isNotEmpty)
        .join('/');
  }
}

/// 五行原文 → 编号列表：List / 逗号字符串 / 单数字；只收 1..5，去重升序。
List<int> fiveElementsOf(Object? raw) {
  final out = <int>{};
  void take(Object? v) {
    final n = asInt(v, orElse: -1);
    if (n >= 1 && n <= 5) out.add(n);
  }

  if (raw is List) {
    for (final v in raw) {
      take(v);
    }
  } else if (raw is num) {
    take(raw);
  } else if (raw is String) {
    for (final part in raw.split(RegExp(r'[,;，、\s]+'))) {
      if (part.trim().isEmpty) continue;
      take(part.trim());
    }
  }
  final list = out.toList()..sort();
  return list;
}

/// `Magicweapon` 表查行（同 [washRowOf]）。
Map<Object?, Object?>? magicWeaponRowOf(Object? table, String id) =>
    washRowOf(table, id);

/// 这件法宝**按品质**最多能洗出几个五行（`MagicweaponEments[quality].num`）。
///
/// 官方口径（2026-10-22 核对配置表）：不同品质的法宝可洗出的五行数量不同 ——
/// `MagicweaponEments` 按品质（1..7）给出 `num`（当前表：品质 1-4 → 2、
/// 品质 5 → 3、品质 6-7 → 4），同行的 `elements1..5` 是各数量出现的概率。
/// 查不到（没表 / 没这一行 / `num` 为 0）→ null，调用方按「无上限」处理，
/// **不猜**。
int? fiveElementCapOf(Object? weaponRow, Object? ementsTable) {
  if (weaponRow is! Map || ementsTable is! Map) return null;
  final quality = asInt(weaponRow['quality'], orElse: 0);
  if (quality <= 0) return null;
  final row = ementsTable['$quality'] ?? ementsTable[quality];
  if (row is! Map) return null;
  final n = asInt(row['num'], orElse: 0);
  return n > 0 ? n : null;
}

/// `growthRate` 的 `"32;65"` / 单数字 → 区间；`-1` / 空 / 认不出 → null。
({int min, int max})? growthRangeOf(Object? row) {
  if (row is! Map) return null;
  final raw = row['growthRate'];
  if (raw is num) {
    final n = raw.toInt();
    return n < 0 ? null : (min: n, max: n);
  }
  if (raw is! String) return null;
  final s = raw.trim();
  if (s.isEmpty || s == '-1') return null;
  final parts = s.split(';');
  final a = int.tryParse(parts[0].trim());
  if (a == null || a < 0) return null;
  final b = parts.length > 1 ? int.tryParse(parts[1].trim()) : a;
  if (b == null || b < 0) return null;
  return (min: a, max: b);
}

/// 目标条件是否满足（用户 2026-10-21 拍板）。
///
/// * `checkGrowth` 勾选才判断：成长率 **严格大于** `growthMin`；
/// * `checkFive` 勾选才判断：五行**包含**所选全部元素；
/// * 两个都没勾 → false（不能当成「无条件达标」）。
bool magicTargetsMet(OwnedMagicWeapon weapon, WashRule rule) {
  if (!rule.checkGrowth && !rule.checkFive) return false;
  if (rule.checkGrowth && weapon.growthRate <= rule.growthMin) return false;
  if (rule.checkFive) {
    if (rule.fiveElements.isEmpty) return false;
    for (final e in rule.fiveElements) {
      if (!weapon.fiveElements.contains(e)) return false;
    }
  }
  return true;
}

/// 一个存档节点 / 洗练回包 → [OwnedMagicWeapon]。
///
/// [fallback] 只用来补**回包没带的身份 / 容器字段**（回包可能只带变化字段）。
/// 节点本身不是 Map 或拿不到 `entityId` → null。
OwnedMagicWeapon? magicWeaponFromNode(
  Object? node, {
  OwnedMagicWeapon? fallback,
}) {
  if (node is! Map) return null;
  final raw = node.cast<Object?, Object?>();
  String str(Object? v) => '${v ?? ''}'.trim();

  final entityId = str(raw['entityId']).isNotEmpty
      ? str(raw['entityId'])
      : (fallback?.entityId ?? '');
  if (entityId.isEmpty) return null;
  final id = str(raw['id']).isNotEmpty ? str(raw['id']) : (fallback?.id ?? '');
  final name = str(raw['name']).isNotEmpty
      ? str(raw['name'])
      : (fallback?.name ?? '');
  final level = raw.containsKey('level')
      ? asInt(raw['level'], orElse: 0)
      : (fallback?.level ?? 0);
  final growthRate = raw.containsKey('growthRate')
      ? asInt(raw['growthRate'], orElse: 0)
      : (fallback?.growthRate ?? 0);
  final fiveElements = raw.containsKey('fiveElements')
      ? fiveElementsOf(raw['fiveElements'])
      : (fallback?.fiveElements ?? const <int>[]);
  final quality = raw.containsKey('quality')
      ? asInt(raw['quality'], orElse: 0)
      : (fallback?.quality ?? 0);
  return OwnedMagicWeapon(
    entityId: entityId,
    id: id,
    name: name,
    level: level,
    growthRate: growthRate,
    fiveElements: fiveElements,
    quality: quality,
    containerKey: fallback?.containerKey ?? '',
    containerLabel: fallback?.containerLabel ?? '',
  );
}

/// 从整档 `info` 解析全部法宝（p1/p2 装备 + 背包），按 `entityId` 去重。
///
/// [known] = false 表示存档里没有可识别的法宝数据（**不要据此报「没有法宝」**）。
({List<OwnedMagicWeapon> weapons, bool known}) magicWeaponsOf(Object? info) {
  if (info is! Map) {
    return (weapons: const <OwnedMagicWeapon>[], known: false);
  }
  final out = <String, OwnedMagicWeapon>{};
  var saw = false;
  var badShape = false;

  void collect(Object? node, {required String key, required String label}) {
    final w = magicWeaponFromNode(
      node,
      fallback: OwnedMagicWeapon(
        entityId: '',
        id: '',
        name: '',
        level: 0,
        growthRate: 0,
        fiveElements: const <int>[],
        quality: 0,
        containerKey: key,
        containerLabel: label,
      ),
    );
    if (w == null) {
      badShape = true;
      return;
    }
    out.putIfAbsent(w.entityId, () => w);
  }

  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    if (role is! Map) continue;
    final equipments = role['equipments'];
    if (equipments is! Map) continue;
    saw = true;
    final amulet = equipments['amulet'];
    if (amulet == null) continue;
    if (amulet is! Map) {
      badShape = true;
      continue;
    }
    collect(amulet, key: roleKey, label: roleKey == 'p1' ? '角色1' : '角色2');
  }

  final bag = info['bag'];
  if (bag is Map && bag.containsKey('magicWeapon')) {
    saw = true;
    final nodes = _bagNodesOf(bag['magicWeapon']);
    if (nodes == null) {
      badShape = true;
    } else {
      for (final node in nodes) {
        collect(node, key: 'bag', label: '背包');
      }
    }
  }

  return (weapons: out.values.toList(growable: false), known: saw && !badShape);
}

/// 背包桶的原始条目（Map 或 List，条目必须是 Map）；认不出 → null。
///
/// 与 `bagEntriesOfBucket` 的区别：这里**不复制**条目，回写时才能落到原对象上。
List<Map<Object?, Object?>>? _bagNodesOf(Object? bucket) {
  if (bucket == null) return const <Map<Object?, Object?>>[];
  final out = <Map<Object?, Object?>>[];
  if (bucket is List) {
    for (final v in bucket) {
      if (v is! Map) return null;
      out.add(v.cast<Object?, Object?>());
    }
    return out;
  }
  if (bucket is Map) {
    for (final v in bucket.values) {
      if (v is! Map) return null;
      out.add(v.cast<Object?, Object?>());
    }
    return out;
  }
  return null;
}

/// 当前存档里某个 `entityId` 的法宝节点；没有 → null。
Map<Object?, Object?>? magicWeaponNodeOf(Object? info, String entityId) {
  if (info is! Map || entityId.isEmpty) return null;
  for (final node in _weaponNodesOf(info)) {
    if ('${node['entityId'] ?? ''}' == entityId) return node;
  }
  return null;
}

/// 把**新合成**的法宝加进背包桶（官方 `MagicWeaponProxy.composeBack`：
/// `CMD_GIVE_ITEM` 之后 `updateData(param1.give[0].data)`，`MagicWeaponProxy.as:155-163`）。
bool applyMagicWeaponAdd(Map<String, Object?> info, Object? node) {
  if (node is! Map) return false;
  final m = node.cast<String, Object?>();
  final entityId = '${m['entityId'] ?? ''}';
  if (entityId.isEmpty) return false;
  final bag = info['bag'];
  if (bag is! Map) return false;
  final bagMap = bag.cast<String, Object?>();
  bagMap['magicWeapon'] ??= <String, Object?>{};
  return addBagNode(bagMap['magicWeapon'], m);
}

/// 把洗出的新法宝写回整档镜像：p1/p2 装备 + 背包桶（Map/List）。
///
/// 与官方「回包就是已生效的新法宝」同语义：按 `entityId` 找到原件，
/// 把回包带来的字段覆盖上去；**回包没带的字段（`index` 等）保留**。
/// 返回是否有改动。
bool applyMagicWeaponUpdate(Map<String, Object?> info, Object? node) {
  if (node is! Map) return false;
  final entityId = '${node['entityId'] ?? ''}';
  if (entityId.isEmpty) return false;
  final patch = Map<String, Object?>.from(node);
  if (patch.isEmpty) return false;
  var changed = false;
  for (final cur in _weaponNodesOf(info)) {
    if ('${cur['entityId'] ?? ''}' != entityId) continue;
    for (final e in patch.entries) {
      cur[e.key] = e.value;
    }
    changed = true;
  }
  return changed;
}

/// 穿上**法宝**的回包（`scene.characterHandler.putOnEquip`，`type == "amulet"`）。
///
/// 官方 `PutonItemCmd.backFunction`（`assetName == "backpack"`）：回包只给
/// `equipEntityId` / `oldEntityId`；`BagModelManager.type = param1.type` 把「当前袋」
/// 切成 `amulet`（= 存档桶 `bag.magicWeapon`），于是新法宝从那里 `removeItemByEntityId`、
/// 换下的旧法宝 `addItem` 回同一只袋；`equipments.addItem` 按 `part` 落到
/// `equipments.amulet`。
///
/// **为什么不复用 `applyPutOnEquip`**：那一支写死 `bag.equip` 桶且要求条目自带 `part`
/// —— 法宝在 `bag.magicWeapon`、槽位固定 `equipments.amulet`，会直接 `return false`，
/// 镜像停在「没穿」：合成任务报「穿戴结果未变化」，紧接着的穿戴任务被服务端回
/// 「该法宝已装备」，符魂任务又说「法宝还没穿戴」（2026-11-18 用户日志）。
///
/// 认不出来（没有 entityId / 桶里找不到节点）→ `false`（不猜）。
bool applyAmuletPutOn(
  Map<String, Object?> info,
  Object? request,
  Object? response,
) {
  final req = request is Map ? request.cast<String, Object?>() : const <String, Object?>{};
  final resp = response is Map
      ? response.cast<String, Object?>()
      : const <String, Object?>{};
  if ('${req['type'] ?? resp['type'] ?? ''}' != 'amulet') return false;

  final newEid = '${resp['equipEntityId'] ?? req['entityId'] ?? ''}';
  if (newEid.isEmpty) return false;

  final index = asInt(req['index'], orElse: 0);
  final role = info['p${index == 0 ? 1 : 2}'];
  if (role is! Map) return false;
  final equipments = role['equipments'];
  if (equipments is! Map) return false;
  final bag = info['bag'];
  if (bag is! Map) return false;

  final bucket = bag['magicWeapon'];
  Map<String, Object?>? node;
  final fromResp = resp['equip'];
  if (fromResp is Map) {
    node = Map<String, Object?>.from(fromResp.cast<Object?, Object?>());
  } else {
    for (final e in bagNodesOfBucket(bucket) ?? const <Map<String, Object?>>[]) {
      if ('${e['entityId'] ?? ''}' == newEid) {
        node = e;
        break;
      }
    }
  }
  if (node == null) return false;

  // ① 从背包拿掉这条（穿上的离开背包）。
  removeBagNodeByEntityId(bucket, newEid);

  // ② 换下来的旧法宝回背包 —— 官方 `BagModelManager.addItem` 用的是**当前袋**
  //    （回包 `type` 已把 `currentBag` 设成 amulet 那只）。
  final oldEid = '${resp['oldEntityId'] ?? ''}';
  if (oldEid.isNotEmpty) {
    final cur = equipments['amulet'];
    if (cur is Map && '${cur['entityId'] ?? ''}' == oldEid) {
      final back = Map<String, Object?>.from(cur.cast<Object?, Object?>());
      equipments.remove('amulet');
      bag['magicWeapon'] ??= <String, Object?>{};
      addBagNode(bag['magicWeapon'], back);
    }
  }

  // ③ 穿上（槽位名就是 `amulet`，官方 `Equipment.addItem` 按 `part` 归档）。
  equipments['amulet'] = node;
  return true;
}

/// 遍历整档里所有法宝节点（p1/p2 装备 + 背包）。
Iterable<Map<Object?, Object?>> _weaponNodesOf(Map info) sync* {
  for (final roleKey in const <String>['p1', 'p2']) {
    final role = info[roleKey];
    if (role is! Map) continue;
    final equipments = role['equipments'];
    if (equipments is! Map) continue;
    final amulet = equipments['amulet'];
    if (amulet is Map) yield amulet.cast<Object?, Object?>();
  }
  final bag = info['bag'];
  if (bag is Map) {
    final nodes = _bagNodesOf(bag['magicWeapon']);
    if (nodes != null) {
      for (final node in nodes) {
        yield node;
      }
    }
  }
}

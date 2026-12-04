import '../core/util.dart';

/// 把一个背包桶（`info.bag` 里的任意一桶）摊平成条目列表。
///
/// 官方存档里同一桶可能是三种形态（真服 + 单测都见过）：
/// * `List`：每项是 `{id, count, ...}` 的 Map；
/// * `Map<id, Map>`：条目缺 `id` 时用键补；
/// * `Map<id, 数字>`：只有数量，生成 `{id, count}`。
///
/// **认不出 → null**（不要返回空表/0 冒充「确实没有」）。空桶 / 字段缺失才返回空表。
List<Map<String, Object?>>? bagEntriesOfBucket(Object? bucket) {
  if (bucket == null) return const <Map<String, Object?>>[];
  if (bucket is List) {
    final out = <Map<String, Object?>>[];
    for (final it in bucket) {
      if (it is! Map) return null;
      final m = Map<String, Object?>.from(it);
      if (m['id'] == null) return null; // 认不出这是哪件道具
      out.add(m);
    }
    return out;
  }
  if (bucket is Map) {
    final out = <Map<String, Object?>>[];
    for (final e in bucket.entries) {
      final v = e.value;
      if (v is Map) {
        final m = Map<String, Object?>.from(v);
        m.putIfAbsent('id', () => e.key);
        out.add(m);
      } else if (v is num) {
        out.add(<String, Object?>{'id': e.key, 'count': v});
      } else {
        return null;
      }
    }
    return out;
  }
  return null;
}

/// 背包桶的**原始节点**（Map / List 里的对象本身，不是复制品）—— 供回包增量
/// 就地增删改（装备穿上/脱下、法宝合成等）。认不出桶形态 → null。
///
/// 与 [bagEntriesOfBucket] 的区别：那个返回复制品，只读；这个拿原对象，写回才生效。
List<Map<String, Object?>>? bagNodesOfBucket(Object? bucket) {
  if (bucket == null) return const <Map<String, Object?>>[];
  if (bucket is List) {
    final out = <Map<String, Object?>>[];
    for (final it in bucket) {
      if (it is! Map) return null;
      out.add(it.cast<String, Object?>());
    }
    return out;
  }
  if (bucket is Map) {
    final out = <Map<String, Object?>>[];
    for (final e in bucket.entries) {
      final v = e.value;
      if (v is! Map) return null;
      final m = v.cast<String, Object?>();
      m.putIfAbsent('id', () => e.key);
      out.add(m);
    }
    return out;
  }
  return null;
}

/// 在背包桶里按 `entityId` 删一条；桶是 Map 时同时删键。返回是否删到。
bool removeBagNodeByEntityId(Object? bucket, String entityId) {
  if (entityId.isEmpty) return false;
  if (bucket is List) {
    var removed = false;
    for (var i = bucket.length - 1; i >= 0; i--) {
      final v = bucket[i];
      if (v is Map && '${v['entityId'] ?? ''}' == entityId) {
        bucket.removeAt(i);
        removed = true;
      }
    }
    return removed;
  }
  if (bucket is Map) {
    var removed = false;
    bucket.removeWhere((_, v) {
      if (v is Map && '${v['entityId'] ?? ''}' == entityId) {
        removed = true;
        return true;
      }
      return false;
    });
    return removed;
  }
  return false;
}

/// 给背包桶加一条；Map 用 `entityId` 做键，List 直接追加。返回是否加上。
bool addBagNode(Object? bucket, Map<String, Object?> node) {
  if (bucket is List) {
    bucket.add(node);
    return true;
  }
  if (bucket is Map) {
    final key = '${node['entityId'] ?? node['id'] ?? ''}';
    if (key.isEmpty) return false;
    bucket[key] = node;
    return true;
  }
  return false;
}

/// 把 `info.bag.item`（背包合并桶）摊平成条目列表；见 [bagEntriesOfBucket]。
///
/// 返回 `null` = 拿不到 `info` / `bag`，或桶形态认不出（调用方别据此判「没有」）。
List<Map<String, Object?>>? bagEntries(Object? info) {
  if (info is! Map) return null;
  final bag = info['bag'];
  if (bag is! Map) return null;
  return bagEntriesOfBucket(bag['item']);
}

/// 把 `info.bag.warehouseItem`（仓库合并桶）摊平成条目列表。
///
/// 返回 `null` = 拿不到 `info` / `bag`，或桶形态认不出（别据此判「仓库没有」）。
List<Map<String, Object?>>? warehouseEntries(Object? info) {
  if (info is! Map) return null;
  final bag = info['bag'];
  if (bag is! Map) return null;
  return bagEntriesOfBucket(bag[kBucketWarehouse]);
}

/// 查某道具在**仓库**里的数量。
///
/// 返回 `null` = 仓库桶认不出（判不了）；`0` = 确实没有。
int? warehouseItemCount(Object? info, String itemId) {
  final entries = warehouseEntries(info);
  if (entries == null) return null;
  for (final e in entries) {
    if ('${e['id']}' == itemId) return asInt(e['count'], orElse: 1);
  }
  return 0;
}

/// 背包里某道具的数量：`info.bag.item` 摊平后按条目 `id` 匹配。
///
/// 返回 `null` = 拿不到 bag 或桶形态认不出（调用方别据此判"没有"）；
/// `0` = 确实没有（含 `item` 桶缺失）；桶缺失按空桶处理。
int? bagItemCount(Object? info, String itemId) {
  final entries = bagEntries(info);
  if (entries == null) return null;
  for (final e in entries) {
    if ('${e['id']}' == itemId) return asInt(e['count'], orElse: 1);
  }
  return 0;
}

/// 同一件道具的**另一种编号**：8 位真道具 id ↔ 9 位配置 id（`Prop` 表键）。
///
/// 背包条目里存的是 **9 位配置 id**（如仙织革 `101018001`），而部分配置表
/// （`OpenPack.consume_subType`）写的是 **8 位真道具 id**（`50508945`）；不换算
/// 就永远查不到（2026-11-04 用户报「领了仙织革但开格仍提示不足」）。
/// **可能有多个**：8 位真道具 id 会被多行复用 —— `50515057` 既是「燕之翼」
/// `101030001` 的行内 id，也是「青雀凝华」`101030129` 的行内 id。这时两种编号
/// 都可能出现在背包里，调用方要**全查**，不能随便挑一行（挑错就恒为 0，
/// 表现为「明明有却提示不足」，2026-11-07 燕之翼解锁失败即此类）。
///
/// 查不到 / 本来就没有对应关系 → 空表（不猜）。
List<String> bagItemIdAlternates(Object? propTable, String itemId) {
  if (propTable is! Map || itemId.isEmpty) return const <String>[];
  return _propAlternates(propTable)[itemId] ?? const <String>[];
}

/// `Prop` 表对象 → 双向编号反查表（按对象身份缓存，表换了自然重建）。
///
/// 原实现每次调用都扫整张 `Prop`（几千行），而 `Stock.effectiveCount` 在每次
/// 可执行性判定里会按道具查很多次 —— 刷图时左栏每 500ms 重算一轮，扫表就成了
/// CPU 热点（用户 2026-11-11 报刷图 CPU 10%+）。用 [Expando] 挂在表对象上，
/// 不阻止旧表被 GC（配置热更新换新 Map 时旧缓存自动消失）。
final Expando<Map<String, List<String>>> _propAlternatesCache =
    Expando<Map<String, List<String>>>('bagItemIdAlternates');

Map<String, List<String>> _propAlternates(Map propTable) {
  final hit = _propAlternatesCache[propTable];
  if (hit != null) return hit;

  final idToKeys = <String, List<String>>{};
  final keyToInner = <String, String>{};
  for (final e in propTable.entries) {
    final v = e.value;
    if (v is! Map) continue;
    final key = '${e.key}';
    final inner = '${v['id']}';
    if (inner.isEmpty || inner == 'null' || inner == key) continue;
    (idToKeys[inner] ??= <String>[]).add(key);
    keyToInner[key] = inner;
  }

  final index = <String, List<String>>{
    for (final e in keyToInner.entries) e.key: <String>[e.value],
  };
  for (final e in idToKeys.entries) {
    final list = index.putIfAbsent(e.key, () => <String>[]);
    for (final k in e.value) {
      if (k != e.key && !list.contains(k)) list.add(k);
    }
  }
  _propAlternatesCache[propTable] = index;
  return index;
}

/// [bagItemIdAlternates] 的「只有一个」版本：多行共用同一个 8 位 id 时返回
/// `null`（有歧义，不瞎猜；要逐个试的场合用上面那个）。
String? bagItemIdAlternate(Object? propTable, String itemId) {
  final all = bagItemIdAlternates(propTable, itemId);
  return all.length == 1 ? all.first : null;
}

/// 按「两种编号」查背包数量：先按 [itemId] 原样查；为 0 时把**所有**另一种
/// 编号都查一遍并求和（8 位 id 可能被多行复用，见 [bagItemIdAlternates]）。
///
/// 返回 `null` = 背包桶认不出（判不了，别据此报「不足」）；`0` = 两种编号都确实没有。
int? bagItemCountAny(
  Object? info,
  Object? propTable,
  String itemId,
  int? Function(String itemId) bagCount,
) {
  final direct = bagCount(itemId);
  if (direct != null && direct > 0) return direct;
  var sum = 0;
  var sawAny = false;
  for (final alt in bagItemIdAlternates(propTable, itemId)) {
    final n = bagCount(alt);
    if (n == null) continue;
    sawAny = true;
    sum += n;
  }
  if (sawAny && sum > 0) return sum;
  return direct;
}

/// 一个道具属于哪个背包 —— 官方 `PropVo.isConsume`（`BagModelManager.as:202-210`）。
///
/// 存档里 `info.bag.item` 是**合并桶**（两类混装），官方客户端靠这个字段把它拆成
/// 『材料袋』（`commonItemsBag`，容量 `itemBagMax`）与『消耗品袋』（`useItemsBag`，
/// 容量 `consumablesBagMax`）。
enum BagClass {
  /// `isConsume == 0` —— 官方提示里的「材料背包」。
  material,

  /// `isConsume == 1` —— 「消耗品背包」。
  consume,

  /// `isConsume == 2` —— **卡牌道具**，官方 `BagModelManager.addItemByObj` 把它单独
  /// 丢进 `cardItemBag`（`:416-419`，`type == "ITEM_CARD"`）。
  ///
  /// 关键差别：它**不占**材料 / 消耗品袋的格子（`initItemBag` 只给那两袋设容量，
  /// `:155-171`），也**不在**仓库可存清单里（`WarehouseModule.as:144` 只有
  /// `item common` / `item use`）—— 当成材料处理会凭空少一格、还会发一条官方
  /// 客户端永远不会发的 `bagToWarehouse`（2026-11-09）。
  card,
}

/// 一件道具的归属：**先看存档条目自带的 `isConsume`**（官方 `initItemBag` 就是读
/// `ItemVo.isConsume`，而 `ItemVo` 是从进档回包的对象建出来的 —— `BagVO.as:23-33`
/// + `VoBasic.buildFromObject` 逐键拷贝），**没有才回落到 `Prop` 表**
/// （官方对「不在包里的奖励」走 `getConfigVoById(id) as PropVo`）。
///
/// 两者不一致时**以存档为准**（官方就这么做的）。真服实测某账号 67 件全部一致。
BagClass? bagClassOfEntry(
  Object? entry,
  String itemId, {
  required BagClass? Function(String itemId) fallback,
}) {
  if (entry is Map) {
    final c = entry['isConsume'];
    if (c is num) return _classOfIsConsume(c.toInt());
  }
  return fallback(itemId);
}

/// `isConsume` → 袋子（官方三分：0 材料 / 1 消耗品 / **2 卡牌道具**；
/// 其它值按材料 —— 官方 `else` 分支只认这三种，多出来的当材料最接近）。
BagClass _classOfIsConsume(int c) => switch (c) {
  1 => BagClass.consume,
  2 => BagClass.card,
  _ => BagClass.material,
};

/// 从 `Prop` 表读一件道具的归属；**查不到 → null**（调用方别猜它是哪类）。
///
/// 表 key = **9 位 subType**（`101022013`），与存档 `info.bag.item` 的 key 同一套
/// （真服实测：某账号背包 67 个 id **全部**命中）。官方对`Fairy/Wing` 这类
/// 带等级后缀的写成 `<id>_<step>`（`Prop.as`），这里先剥后缀再查（同 `PropsCatalog`）。
BagClass? bagClassOf(Object? propTable, String itemId) {
  if (propTable is! Map) return null;
  final key = itemId.contains('_') ? itemId.split('_').first : itemId;
  final row = propTable[key];
  if (row is! Map) return null;
  final c = row['isConsume'];
  if (c is! num) return null;
  return _classOfIsConsume(c.toInt());
}

/// 一个背包的占用 / 上限（官方 `BagVO.hasEmptyNum = _itemMax - _itemVos.length`，
/// `BagVO.as:402`）。`max` 取自存档 `info.bag.itemBagMax` / `consumablesBagMax`
/// （官方 `BagModelManager.as:137-138`）。
class BagUsage {
  const BagUsage(this.used, this.max);

  final int used;
  final int max;

  int get free => max - used;
}

/// 两个背包的占用明细；**判断不了 → null**（没有 `bag` / 缺容量字段 /
/// 桶里有认不出归类的 id —— 一律不猜）。
///
/// 归类口径见 [bagClassOfEntry]：条目自带 `isConsume` 优先，其次问 [classOf]。
({BagUsage material, BagUsage consume})? bagUsage(
  Object? info, {
  required BagClass? Function(String itemId) classOf,
}) {
  if (info is! Map) return null;
  final bag = info['bag'];
  if (bag is! Map) return null;
  final commonMax = asInt(bag['itemBagMax'], orElse: 0);
  final useMax = asInt(bag['consumablesBagMax'], orElse: 0);
  if (commonMax <= 0 || useMax <= 0) return null;

  final item = bag['item'];
  if (item == null) {
    return (material: BagUsage(0, commonMax), consume: BagUsage(0, useMax));
  }
  final entries = bagEntriesOfBucket(item);
  if (entries == null) return null; // 桶形态认不出 → 整组不判
  var common = 0;
  var use = 0;
  for (final e in entries) {
    final id = '${e['id'] ?? ''}';
    final cls = bagClassOfEntry(e, id, fallback: classOf);
    if (cls == null) return null; // 有认不出的东西 → 整组不判
    if (cls == BagClass.card) {
      // **卡牌道具不占材料 / 消耗品袋的格子**（官方 `cardItemBag` 是独立袋、
      // 没有容量字段；`initItemBag` 只给那两袋设 `*BagMax`）。旧数据里它可能
      // 还留在 `bag.item` 里，这里跳过 —— 否则会虚报「材料背包少一格」。
      continue;
    }
    if (cls == BagClass.consume) {
      use++;
    } else {
      common++;
    }
  }
  return (
    material: BagUsage(common, commonMax),
    consume: BagUsage(use, useMax),
  );
}

/// 「这些道具放得下吗」—— 官方 `BagModelManager.getHasEmptyByItemIds`
/// （`:827`）的同构实现：按类统计**还需要几个新格子**
/// （已在包里的会堆叠，`getUseItemNumById(id) != 0` 就不算），
/// 逐类与剩余空格比较；[BagRoom.reason] 用**官方提示原文**
/// （`Tips` 表 419/420：`消耗品背包需要预留num个空格子` /
/// `材料背包需要预留num个空格子`，`num` = 该类需要的总数）。
///
/// **返回 null = 判断不了**（拿不到背包 / 缺容量 / 有 id 查不到 `isConsume`）——
/// 调用方应当**照常执行**，不要据此拦（`P0`：不猜）。
BagRoom? bagRoomFor(
  Object? info,
  Iterable<String> itemIds, {
  required BagClass? Function(String itemId) classOf,
}) {
  final usage = bagUsage(info, classOf: classOf);
  if (usage == null) return null;

  var needCommon = 0;
  var needUse = 0;
  for (final id in itemIds) {
    final cls = classOf(id);
    if (cls == null) return null;
    // 卡牌道具落在独立袋里，**不占**材料 / 消耗品格子 → 不需要新格。
    if (cls == BagClass.card) continue;
    // 已在包里 = 堆叠，不需要新格子（官方 `getUseItemNumById(id) == 0` 才计数）。
    final owned = (bagItemCount(info, id) ?? 0) > 0;
    if (owned) continue;
    if (cls == BagClass.consume) {
      needUse++;
    } else {
      needCommon++;
    }
  }

  final shortCommon = needCommon - usage.material.free;
  final shortUse = needUse - usage.consume.free;
  final parts = <String>[];
  if (shortUse > 0) parts.add('消耗品背包需要预留$needUse个空格子');
  if (shortCommon > 0) parts.add('材料背包需要预留$needCommon个空格子');
  return BagRoom(
    ok: parts.isEmpty,
    reason: parts.join(' '),
    material: usage.material,
    consume: usage.consume,
    // 差几格 = 要新开几格 − 现有空格；负数（够用）归零 —— 上层只读这个数决定
    // 「要不要腾位 / 腾完够没够」，不用再自己比 `needXxx` 和 `free`。
    shortMaterial: shortCommon > 0 ? shortCommon : 0,
    shortConsume: shortUse > 0 ? shortUse : 0,
  );
}

// ---------------------------------------------------------------------------
// 背包 / 仓库**操作**的纯逻辑（发路由 body 用；官方 `swf/decompiled/scripts`）
// ---------------------------------------------------------------------------

/// 仓库桶名 —— 官方 `EnterRecordCmd.as:120` → `BagModelManager.initData`
/// 的 `param1.warehouseItem`（`BagModelManager.as:119`）。
const String kBucketWarehouse = 'warehouseItem';

/// 卡牌道具袋 —— 官方 `initData` 的 `param1.cardItem`（`BagModelManager.as:115`），
/// 进档后成为 `cardItemBag`。回包里 `type:"item"` + `isConsume == 2` 的道具进这里
/// （`addItemByObj` 的 `ITEM_CARD` 分支，`:416-419`）。
///
/// 它**没有容量上限**、**不进仓库**、也不占材料 / 消耗品袋的格子 ——
/// 当成 `item` 处理就会「少一格 + 能存入仓库」（2026-11-09 修）。
const String kBucketCardItem = 'cardItem';

/// 背包 ⇄ 仓库的三条官方路由 —— **唯一定义**（`WarehouseProxy.as:57-224`）。
///
/// 以前 `services/bag_ops.dart`、`tasks/bag_warehouse_helper.dart`、
/// `tasks/bag_to_warehouse.dart` 各写一份字符串字面量，改一处忘两处。
/// 现在都引这里：
/// * [kRouteBagToWarehouse] —— 单条存入（body `{itemId, count}`）；
/// * [kRouteWarehouseToBag] —— 单条取出（同 body）；
/// * [kRouteSyncBagWarehouse] —— 一键同步（body `{operateType}`，1 = 入仓 / 2 = 入包）。
const String kRouteBagToWarehouse = 'scene.recordHandler.bagToWarehouse';
const String kRouteWarehouseToBag = 'scene.recordHandler.warehouseToBag';
const String kRouteSyncBagWarehouse = 'scene.recordHandler.syncBagAndWarehouse';

/// 超级仓库桶名（`BagModelManager.as:120` 的 `param1.superWareHouseItem`）。
///
/// **官方有这个机制，我们不提供这个功能**（用户 2026-10-14 要求删掉
/// 超级仓库的 UI 与操作）。保留常量只为**不把它混进「其他道具」分类里**
/// 显示一堆我们既不能取也不能卖的东西 —— 后人别以为官方没这功能。
const String kBucketSuperWarehouse = 'superWareHouseItem';

/// 存档 `info.bag` 桶名 → 官方 `ItemVo.type`（发路由 body 用）。
///
/// 只有两处不同名（`mirror.dart` 的 `bucketOf` 是它的逆向）：
/// `equip`→`equipment`、`magicWeapon`→`amulet`；其余同名。
String itemTypeOfBucket(String bucket) => switch (bucket) {
      'equip' => 'equipment',
      'magicWeapon' => 'amulet',
      // `cardItem` 袋里装的是**道具**（回包 `type:"item"` + `isConsume:2`，
      // 官方 `ItemVo.buildFromObject` 逐键拷贝）—— 归到 `item` 才能复用
      // 使用 / 出售的判据（`Prop` 行、`isUse`/`isSell`）。
      'cardItem' => 'item',
      _ => bucket,
    };

/// 出售 / 批量出售 body 的 `id` —— 官方 `SellItemCmd.as:28-36`：
/// `type=='item'` 取 9 位 subType（= 条目 `id`），其余取 `entityId`。
/// 拿不到（缺字段）→ null（调用方不该据此发请求）。
Object? sellTargetId(String type, Map<String, Object?> entry) {
  final v = type == 'item' ? entry['id'] : entry['entityId'];
  return v == null ? null : '$v';
}

/// 出售 body —— 官方 `SellItemCmd.as:49-53`：`{count, type, id}`。
Map<String, Object?> sellBody(
  String type,
  Map<String, Object?> entry,
  int count,
) =>
    <String, Object?>{
      'count': count,
      'type': type,
      'id': sellTargetId(type, entry),
    };

/// 锁定 / 解锁 body —— 官方 `BagMediator.as:88-91`：`{entityId, type}`。
Map<String, Object?> lockBody(String type, Map<String, Object?> entry) =>
    <String, Object?>{'entityId': entry['entityId'], 'type': type};

/// 取 `Prop` 表一行 —— 官方 `ItemVoManager.getConfigVoById(id)`
/// （`Prop.as:291`）。`Fairy` 的配置键是 `id_阶`（`Prop.as:170`），
/// `Wing` 是 `id_level`（`Prop.as:353`）—— 传入 [step] 先试带后缀的键。
/// 查不到 → null（调用方别猜，见各 `canXxx` 的兜底）。
Map<String, Object?>? propRowOf(Object? propTable, Object? id, {int? step}) {
  if (propTable is! Map || id == null) return null;
  final key = '$id';
  for (final k in <String>[if (step != null && step > 0) '${key}_$step', key]) {
    final row = propTable[k];
    if (row is Map) return Map<String, Object?>.from(row);
  }
  return null;
}

/// 条目自带的阶（`Fairy` 用 `step`、`Wing` 用 `level`，同 `PropsCatalog.nameOf`）。
int? stepOfEntry(Map<String, Object?> entry) {
  final raw = entry['step'] ?? entry['level'];
  if (raw is int) return raw;
  return int.tryParse('$raw');
}

/// 「使用/打开」是否可用 —— 官方 `MenuManager.as:433`：`item` 类 `Prop.isUse == 0`
/// 时按钮置灰。查不到 Prop 行 → true（不拦，交给服务端判；P0 不猜）。
bool canUseBagItem(Object? propTable, String type, Map<String, Object?> entry) {
  if (type != 'item') return true;
  final row = propRowOf(propTable, entry['id'], step: stepOfEntry(entry));
  final v = row?['isUse'];
  return v is num ? v.toInt() != 0 : true;
}

/// 「出售」是否可用 —— 官方 `MenuManager.as:441`：`item` 类 `Prop.isSell == 0`
/// 置灰；`:449`：装备 `level >= CommonConfig.equLevelSell` 置灰。
/// 查不到 Prop 行 → true（不拦，同上）。
bool canSellBagItem(
  Object? propTable,
  String type,
  Map<String, Object?> entry, {
  int equLevelSell = 100,
}) {
  if (type == 'item') {
    final row = propRowOf(propTable, entry['id'], step: stepOfEntry(entry));
    final v = row?['isSell'];
    return v is num ? v.toInt() != 0 : true;
  }
  if (type == 'equipment') {
    return asInt(entry['level'], orElse: 0) < equLevelSell;
  }
  return true;
}

/// 是否有批量入口 —— 官方 `MenuManager.as:368`：`item` 类 `Prop.isBatch == 1`。
bool canBatchBagItem(
  Object? propTable,
  String type,
  Map<String, Object?> entry,
) {
  if (type != 'item') return false;
  final row = propRowOf(propTable, entry['id'], step: stepOfEntry(entry));
  return asInt(row?['isBatch'], orElse: 0) == 1;
}

/// 「锁定/解锁」入口 —— 官方 `MenuManager.as:345/382/391`：只有装备 / 灵符 /
/// 精魄三种菜单会 push 锁定项。
bool supportsLock(String type) =>
    type == 'equipment' || type == 'rune' || type == 'formationFlag';

/// 是否已锁定 —— 官方 `Prop.checkLock`（`Prop.as:637-649`）：`ItemVo.lock` 非 0。
bool isLocked(Map<String, Object?> entry) =>
    asInt(entry['lock'], orElse: 0) != 0;

// ---------------------------------------------------------------------------
// 「物品」页二级分类（2026-10-14 用户要求：仓库不再单列 tab，改成物品下的二级 tab）
// ---------------------------------------------------------------------------

/// 「物品」页的二级分类。**口径全部来自官方客户端的袋子**：
/// * 装备 = `info.bag.equip` 桶（官方 `ItemVo.type == "equipment"`）；
/// * 材料 / 消耗品 = `info.bag.item` 合并桶按 `isConsume` 拆
///   （官方 `BagModelManager.as:128/155-171` 的 `commonItemsBag`/`useItemsBag`）；
/// * 仓库-材料 / 仓库-消耗品 = `info.bag.warehouseItem` 同样按 `isConsume` 拆
///   （官方内部就是 `warehouseCommons`/`warehouseUses` 两个袋子，
///   `WarehouseProxy.as:66-72`）；
/// * 时装 / 卡牌 / 法宝 / 灵符 / 精魄 / 称号 / 翅膀 / 真灵 / 宠物 / 器灵 / 表情 /
///   灵宠乱斗·符箓 = 各自一个 `info.bag.xxx` 桶（官方 `BagModelManager.as:109-127`
///   进档时逐个读 `bag.xxx`；官方名：宠物 = `ObjectType.json` #20，器灵 = `Tips.json`
///   #1225，表情 = `Emoji.json` 每条 `nameType: "表情"`，符箓 = `ObjectType.json` #76）；
/// * 其他道具 = 剩下**判不出来**的桶（迷宫 / 未知桶）与判不出归类的
///   item/warehouseItem 条目。
///
/// 一条道具只属于一个分类（[bagGroupOf] 返回单值，UI 用 `==` 过滤）——
/// 所以这里只能做「互斥 + 兜底」，不能做成叠加视图。
enum BagGroup {
  /// 「全部」= 不分类（用户习惯，保留）。
  all,

  /// 装备（`equip` 桶）。
  equipment,

  /// 材料（`item` 桶、`isConsume == 0`）。
  material,

  /// 消耗品（`item` 桶、`isConsume == 1`）。
  consume,

  /// 仓库-材料（`warehouseItem` 桶、`isConsume == 0`）。
  warehouseMaterial,

  /// 仓库-消耗品（`warehouseItem` 桶、`isConsume == 1`）。
  warehouseConsume,

  /// 幻兽（`info.bag.fairy` 桶；背包页的「幻兽」二级 tab）。
  ///
  /// 官方 `BagModelManager.fairys` 是一个独立袋子，不参与材料/消耗品拆分；
  /// 已装备的幻兽不在背包桶里，由 UI 从 `info.p1/p2.equipments.fairy` 补进来
  /// （官方 `FairyManager.getAllActiveFairy` 同源）。
  fairy,

  /// 时装（`fashion` 桶）。
  fashion,

  /// 卡牌（`card` 桶 + `cardItem` 桶 —— 卡牌道具一并归这里，用户 2026-10-22）。
  card,

  /// 法宝（`magicWeapon` 桶；官方 `ItemVo.type` 叫 `amulet`）。
  magicWeapon,

  /// 灵符（`rune` 桶）。
  rune,

  /// 精魄（`formationFlag` 桶；官方 `ItemVo.type` 同名，本仓沿用存档桶名）。
  formationFlag,

  /// 称号（`title` 桶）。
  title,

  /// 翅膀（`wing` + `feather` 两个桶合成一档）。羽毛极少见，不值得单开一档，
  /// 所以合并保留；显示名只叫「翅膀」（用户 2026-10-22）。
  wingFeather,

  /// 真灵（`petElf` 桶；官方菜单里叫「真灵」，见 `MenuManager.as:482`）。
  petElf,

  /// 宠物本体（`pet` 桶；官方 `ObjectType.json` #20 `pet → 宠物`）。
  pet,

  /// 器灵（`weaponSpirit` 桶；官方名「器灵」见 `Tips.json` #1225）。
  weaponSpirit,

  /// 表情（`emoji` 桶；官方 `Emoji.json` 每条 `nameType: "表情"`）。
  emoji,

  /// 灵宠乱斗符箓（`petBtlFuLu` 桶；官方 `ObjectType.json` #76
  /// `petBtlFuLu → 灵宠乱斗符箓` —— 附魔 / 背水一战 / 四圣之力… 全在这张
  /// `PetBattleFuLu.json` 里，共 18 种）。
  petBtl,

  /// 其他道具（其余所有桶 + **判不出来的** item/warehouseItem 条目）。
  misc,
}

/// 二级分类的显示顺序（UI 按这个顺序铺 tab）。
///
/// 用户 2026-10-22 拍板：幻兽挪到仓库两档之后；宠物 / 器灵 / 表情从
/// 「其他道具」拆出来单开一档，排在真灵之后；[BagGroup.misc] **固定最后**
/// 兜底 —— 以后冒出没归类的桶都往这里落。
const List<BagGroup> kBagGroups = <BagGroup>[
  BagGroup.all,
  BagGroup.equipment,
  BagGroup.material,
  BagGroup.consume,
  BagGroup.warehouseMaterial,
  BagGroup.warehouseConsume,
  BagGroup.fairy,
  BagGroup.fashion,
  BagGroup.card,
  BagGroup.magicWeapon,
  BagGroup.rune,
  BagGroup.formationFlag,
  BagGroup.title,
  BagGroup.wingFeather,
  BagGroup.petElf,
  BagGroup.pet,
  BagGroup.weaponSpirit,
  BagGroup.emoji,
  BagGroup.petBtl,
  BagGroup.misc,
];

/// 二级分类的中文名：背包 / 仓库两档统一写成「背包·x」/「仓库·x」——
/// 同名的「材料」「消耗品」在两边各有一份，只写分类名会分不清是哪一边的袋子。
/// tab 行是通用箭头翻页条（`ui/widgets/compact_tab_bar.dart`），名字变长
/// 只是多占一点宽度，放不下翻页就是了。
String bagGroupLabel(BagGroup g) => switch (g) {
      BagGroup.all => '全部',
      BagGroup.equipment => '装备',
      BagGroup.material => '背包·材料',
      BagGroup.consume => '背包·消耗品',
      BagGroup.warehouseMaterial => '仓库·材料',
      BagGroup.warehouseConsume => '仓库·消耗品',
      BagGroup.fairy => '幻兽',
      BagGroup.fashion => '时装',
      BagGroup.card => '卡牌',
      BagGroup.magicWeapon => '法宝',
      BagGroup.rune => '灵符',
      BagGroup.formationFlag => '精魄',
      BagGroup.title => '称号',
      // 枚举名保留 `wingFeather`（改名会波及一堆文件）；羽毛极少见，
      // 桶合并不变，显示名只叫「翅膀」（用户 2026-10-22）。
      BagGroup.wingFeather => '翅膀',
      BagGroup.petElf => '真灵',
      BagGroup.pet => '宠物',
      BagGroup.weaponSpirit => '器灵',
      BagGroup.emoji => '表情',
      // 不叫「灵宠乱斗·灵符」——「灵符」是 `rune` 桶那一档（ObjectType #53），
      // 两个都叫灵符会混淆；这里按官方 #76 的「灵宠乱斗符箓」拆中点（用户 2026-10-22）。
      BagGroup.petBtl => '灵宠乱斗·符箓',
      BagGroup.misc => '其他道具',
    };

/// 这条是否在仓库里（仓库道具**只能取出**，官方菜单也没有出售/使用/锁定）。
bool isWarehouseBucket(String bucket) => bucket == kBucketWarehouse;

/// 一条背包条目归到哪个二级分类。
///
/// 判据分两段：**`item` / `warehouseItem` 两个合并桶按 `isConsume` 拆**（老口径，
/// 一个字不动），**其余桶只看桶名**——桶名来自官方 `BagModelManager.as:109-127`
/// 进档时逐个读 `bag.xxx`，一件道具只可能落在一个桶里，所以每条只归一个分类。
///
/// **判不出来就归 [BagGroup.misc]**（缺 `isConsume` 且 `Prop` 表查不到行）——
/// 沿用 `bagClassOfEntry` / `bagClassOf` 的老口径：**不猜**。误分到
/// 「材料」会让用户在一个分类里找另一类东西，比混进「其他道具」更难排查。
BagGroup bagGroupOf(
  String bucket,
  Map<String, Object?> entry, {
  required BagClass? Function(String itemId) classOf,
}) {
  if (isWarehouseBucket(bucket)) {
    final c = bagClassOfEntry(entry, '${entry['id'] ?? ''}', fallback: classOf);
    return switch (c) {
      BagClass.consume => BagGroup.warehouseConsume,
      // 仓库只有材料 / 消耗品两袋（官方内部 `warehouseCommons` / `warehouseUses`），
      // 而且 `initItemBag` 是「非 1 就进 commons」→ 卡牌道具落到这里就按材料显示
      // （它本不该在仓库里；误存的那几条用户自己清，2026-11-09 拍板不动手）。
      BagClass.material || BagClass.card => BagGroup.warehouseMaterial,
      null => BagGroup.misc,
    };
  }
  if (bucket == 'item') {
    final c = bagClassOfEntry(entry, '${entry['id'] ?? ''}', fallback: classOf);
    return switch (c) {
      BagClass.consume => BagGroup.consume,
      BagClass.material => BagGroup.material,
      // 卡牌道具（`isConsume == 2`）归「卡牌」那一档，**不显示成材料**：
      // 用户看到的分类要和它实际待的袋子一致（官方 `cardItemBag`）。
      BagClass.card => BagGroup.card,
      null => BagGroup.misc,
    };
  }
  if (bucket == 'equip') return BagGroup.equipment;
  if (bucket == 'fairy') return BagGroup.fairy;
  return switch (bucket) {
    'fashion' => BagGroup.fashion,
    // 卡牌道具（`cardItem`）只有卡牌用得上，和卡牌同一个 tab。
    'card' || 'cardItem' => BagGroup.card,
    'magicWeapon' => BagGroup.magicWeapon,
    'rune' => BagGroup.rune,
    'formationFlag' => BagGroup.formationFlag,
    'title' => BagGroup.title,
    'wing' || 'feather' => BagGroup.wingFeather,
    'petElf' => BagGroup.petElf,
    'pet' => BagGroup.pet,
    'weaponSpirit' => BagGroup.weaponSpirit,
    'emoji' => BagGroup.emoji,
    // 灵宠乱斗符箓（#76）；天赋桶（#77）若以后出现在背包也归这里。
    'petBtlFuLu' || 'petBtlTianFu' => BagGroup.petBtl,
    // 其余（maze 迷宫 / 以后新增的未知桶）→ 兜底，**不猜**。
    _ => BagGroup.misc,
  };
}

// ---------------------------------------------------------------------------
// 右键菜单：**官方菜单项 ∩ 我们确实有路由的操作**
// ---------------------------------------------------------------------------

/// 我们能发的道具操作（都对应一条已验证的官方路由，见 `services/bag_ops.dart`）。
enum BagAction {
  /// 使用 / 打开 —— `scene.itemHandler.useItem`。
  use,

  /// 批量使用（选数量）—— `scene.itemHandler.batchUseItem`。
  batchUse,

  /// 全部使用（用完）—— `scene.itemHandler.batchUseItem`。
  allUse,

  /// 出售单件 —— `scene.itemHandler.sellObject`。
  sell,

  /// 锁定 / 解锁 —— `scene.equipHandler.lock`。
  lock,

  /// 存入仓库 —— `scene.recordHandler.bagToWarehouse`。
  toWarehouse,

  /// 从仓库取出 —— `scene.recordHandler.warehouseToBag`。
  fromWarehouse,
}

/// 菜单里的一项（`enabled == false` = 照官方规则置灰，仍显示）。
class BagMenuItem {
  const BagMenuItem({
    required this.action,
    required this.label,
    this.enabled = true,
  });

  final BagAction action;
  final String label;
  final bool enabled;
}

/// 按官方右键菜单（`MenuManager.as:328-476`，`local == "backpack"`）列项，
/// **再剔掉我们没接路由的**（穿戴 `1` / 分解 `6` / 续费 `5` —— 官方路由存在，
/// 但我们没验证过，P0：不发没验证过的包）。
///
/// 官方原始列表（`MenuManager.as:339-392`）：
/// * `equipment` → 穿戴(1)·出售(2)·锁定(22|23)
/// * `fashion` → 续费(5) 或 穿戴(1)+续费(5) → **我们一项都没有**
/// * `item` → `propSubType==1` ? 使用(3)+分解(6) : 使用(3)+出售(2)
///   （`isBatch==1` 时在前面 `unshift` 全部使用(25)+批量使用(19)）
/// * `amulet`（法宝）→ 穿戴(1)+分解(6) → **我们一项都没有**
/// * `rune`（灵符）→ 穿戴(1)+出售(2)+锁定(22|23)
/// * `petElf`（真灵）→ 穿戴(1) → **我们一项都没有**
/// * `formationFlag`（精魄）→ 穿戴(1)+分解(6)+锁定(22|23)
/// * 其余类型 → 官方菜单**一个项都没有**
///
/// 置灰规则同官方：`item` 的 `Prop.isUse==0` 禁使用、`Prop.isSell==0` 禁出售
/// （`:433/441`），`equipment` 的 `level >= Common.equLevelSell` 禁出售（`:449`）。
/// 仓库里的道具**只有取出**（官方对仓库道具也没有其它菜单）。
List<BagMenuItem> bagMenuActions(
  String bucket,
  Map<String, Object?> entry, {
  required Object? propTable,
  int equLevelSell = 100,
}) {
  if (isWarehouseBucket(bucket)) {
    return const <BagMenuItem>[
      BagMenuItem(action: BagAction.fromWarehouse, label: '取出'),
    ];
  }

  final type = itemTypeOfBucket(bucket);
  final itemId = '${entry['id'] ?? ''}';
  // 卡牌道具（`isConsume == 2`）：官方把它放在独立袋 `cardItem`，而**仓库不收**
  // 这一类（`WarehouseModule.as:144` 背包侧可存类型只有 `item common` / `item use`）
  // —— 官方客户端根本点不到「存入仓库」，这条包它从来不发（2026-11-09）。
  // 使用 / 出售不受影响（用户拍板：允许出售）。
  final isCard =
      type == 'item' &&
      bagClassOfEntry(
            entry,
            itemId,
            fallback: (id) => bagClassOf(propTable, id),
          ) ==
          BagClass.card;
  final row = type == 'item'
      ? propRowOf(propTable, entry['id'], step: stepOfEntry(entry))
      : null;
  final canUse = canUseBagItem(propTable, type, entry);
  final canSell = canSellBagItem(
    propTable,
    type,
    entry,
    equLevelSell: equLevelSell,
  );
  final out = <BagMenuItem>[];

  switch (type) {
    case 'equipment':
      out.add(
        BagMenuItem(action: BagAction.sell, label: '出售', enabled: canSell),
      );
      if (supportsLock(type)) {
        out.add(_lockItem(entry));
      }
    case 'item':
      // 分解类（propSubType == 1）：官方只给 使用+分解，分解我们没接。
      if (asInt(row?['propSubType'], orElse: 0) == 1) {
        out.add(
          BagMenuItem(action: BagAction.use, label: '使用/打开', enabled: canUse),
        );
      } else {
        if (canBatchBagItem(propTable, type, entry)) {
          out.add(const BagMenuItem(action: BagAction.batchUse, label: '批量使用'));
          out.add(const BagMenuItem(action: BagAction.allUse, label: '全部使用'));
        }
        out.add(
          BagMenuItem(action: BagAction.use, label: '使用/打开', enabled: canUse),
        );
        out.add(
          BagMenuItem(action: BagAction.sell, label: '出售', enabled: canSell),
        );
      }
    case 'rune':
      out.add(
        BagMenuItem(action: BagAction.sell, label: '出售', enabled: canSell),
      );
      out.add(_lockItem(entry));
    case 'formationFlag':
      out.add(_lockItem(entry));
    default:
      // fashion / amulet / petElf / 其余：官方菜单项我们全都没有路由 → 一项不画。
      return const <BagMenuItem>[];
  }

  // 存入仓库：官方仓库只收 `item` 类（`BagModelManager` 的 `warehouseCommons` /
  // `warehouseUses` 都从 `item` 袋取），所以只给背包里的道具这一项。
  // 卡牌道具不给（见上面 [isCard]：官方客户端不会发这条包）。
  if (type == 'item' && !isCard) {
    out.add(const BagMenuItem(action: BagAction.toWarehouse, label: '存入仓库'));
  }
  return out;
}

BagMenuItem _lockItem(Map<String, Object?> entry) {
  final locked = isLocked(entry);
  return BagMenuItem(action: BagAction.lock, label: locked ? '解锁' : '锁定');
}

/// 背包容量查询结果（[ok] = 放得下；[reason] 官方文案；两个背包的占用供上层展示）。
class BagRoom {
  const BagRoom({
    required this.ok,
    required this.reason,
    required this.material,
    required this.consume,
    this.shortMaterial = 0,
    this.shortConsume = 0,
  });

  final bool ok;

  /// 放不下时的官方提示；放得下 = 空串。
  final String reason;

  final BagUsage material;
  final BagUsage consume;

  /// **材料背包**还差几格（`0` = 够；只在 [ok] 为 false 时可能非 0）。
  ///
  /// 上层拿这个值判断「要不要腾位」；怎么腾见 `domain/inventory_ops.dart`：
  /// 先一键入库（只合并仓库里已有的同类），仍不够就逐条全量存。
  final int shortMaterial;

  /// **消耗品背包**还差几格。消耗品**同样能入库**（Tips #1282：「包含材料和
  /// 消耗品」，存档里 `warehouseUses` 也带消耗品），所以它和 [shortMaterial]
  /// 走同一套腾位逻辑，不再有「消耗品腾不出来只能跳过」这回事。
  final int shortConsume;
}

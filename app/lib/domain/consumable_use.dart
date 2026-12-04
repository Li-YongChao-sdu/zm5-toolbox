import '../core/util.dart';
import 'bag.dart' show bagItemIdAlternate, propRowOf;

/// 「消耗品使用」的**唯一判定口径**：哪些道具能选、每种该怎么用。
///
/// 官方依据（`docs/mech/bag.md:108-115`，`MenuManager.as:339-473`）：
/// * `isConsume == 1` 才归进消耗品袋（材料不列）；
/// * `isUse == 0` 时背包里「使用」按钮置灰 —— 回元露（`propType=1009`）就是
///   这种，它只能在关卡的道具栏里用，背包里点不了；
/// * `isBatch == 1` 才有「全部使用 / 批量使用」入口，对应 `batchUseItem`；
///   其余能用的道具只有「使用」入口，对应 `useItem`（一次用一个）。
///
/// 编辑器（列什么）和任务（发哪条路由）都调本文件，不许各判一套。

/// 这个道具该怎么用。
enum ConsumableUseMode {
  /// 官方给了批量入口：一条 `scene.itemHandler.batchUseItem {id, count}` 用完。
  batch,

  /// 官方只给「使用」：串行发 `scene.itemHandler.useItem {index:0, count:1, id}`，
  /// 一次用一个，与「点 N 次使用」同构（同 `BagOps.batchSell` 循环逐件）。
  single,
}

/// **自定义使用方式的登记表**（目前为空）。
///
/// 将来某个道具虽然 `isUse == 0`（背包里点不了「使用」），但有我们另外接的
/// 用法，往这里登记一行 `9 位配置 id → 使用方式`，它就会重新出现在候选清单里。
/// 登记时必须同时在执行侧补上对应分支 —— 只登记不实现会发出错的包。
const Map<String, ConsumableUseMode> kCustomConsumableUseModes =
    <String, ConsumableUseMode>{};

/// 一行 `Prop` 能不能进「消耗品使用」清单、以及该怎么用。
///
/// 返回 `null` = 不显示（执行侧同样跳过）。配置字段缺失时按「不拦」处理，
/// 与 `canUseBagItem` 一致（P0：读不到不猜成「不能用」）。
ConsumableUseMode? consumableUseModeOf(String id, Object? row) {
  final custom = kCustomConsumableUseModes[id];
  if (custom != null) return custom;
  if (row is! Map) return null;
  if (asInt(row['isConsume'], orElse: 0) != 1) return null;
  final isUse = row['isUse'];
  if (isUse is num && isUse.toInt() == 0) return null;
  return asInt(row['isBatch'], orElse: 0) == 1
      ? ConsumableUseMode.batch
      : ConsumableUseMode.single;
}

/// 按 9 位配置 id 查使用方式；查不到配置行 / 不可用 → `null`。
ConsumableUseMode? consumableUseModeForId(Object? propTable, String id) =>
    consumableUseModeOf(id, propRowOf(propTable, id));

/// 候选清单：`Prop` 表里所有「能直接使用」的消耗品，按 9 位配置 id 升序。
///
/// id 一律用配置表的 **9 位 key**（背包条目、`propRowOf`、出售清单都是这套）；
/// 老版编辑器用的是行内 8 位 `id`，会撞号（同一 8 位被多行复用），见
/// `bag.dart:158`，已由 [normalizeConsumableId] 兼容。
List<({String id, String name})> usableConsumablePropsOf(Object? propTable) {
  if (propTable is! Map) return const <({String id, String name})>[];
  final out = <({String id, String name})>[];
  for (final e in propTable.entries) {
    final id = '${e.key}';
    final row = e.value;
    if (row is! Map) continue;
    if (id.length != 9 && id.length != 11) continue;
    if (!RegExp(r'^\d+(_\d+)?$').hasMatch(id)) continue;
    final name = '${row['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    if (consumableUseModeOf(id, row) == null) continue;
    out.add((id: id, name: name));
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

/// 旧配置兼容：清单里老版存的是 8 位真道具 id，现统一成 9 位配置 id。
///
/// 已经是配置 key、或表读不到 → 原样返回；8 位被多行复用（映射不唯一）→
/// 也原样返回，由调用方标「现在不能用」让用户重新选，不瞎挑一行。
String normalizeConsumableId(Object? propTable, String id) {
  if (propTable is Map && propTable.containsKey(id)) return id;
  if (id.length == 9 || id.length == 11) return id;
  return bagItemIdAlternate(propTable, id) ?? id;
}

/// 读 `params['ids']`（配置形态 `{ids: [...]}`）并归一化编号；认不出 → 空表。
List<String> normalizeConsumableIds(Object? config, Object? propTable) {
  final raw = config is Map ? config['ids'] : config;
  if (raw is! List) return const <String>[];
  final out = <String>[];
  for (final v in raw) {
    final id = normalizeConsumableId(propTable, '$v'.trim());
    if (id.isNotEmpty && !out.contains(id)) out.add(id);
  }
  return out;
}

/// 奖励配置行 → **会占材料 / 消耗品背包格的道具 id**（9 位 `subType`）。
///
/// 给 `BagRewards.itemsOf` 用：引擎跑这一步之前拿这些 id 判「放得下吗」
/// （官方 `BagModelManager.getHasEmptyByItemIds` 同构）。
///
/// 形状与 `domain/reward_text.dart` 相同（分号分组、逗号并列），但**只取
/// `type == "item"` 的组**：`coin` / `buff` / `feather` 等不占这两个袋子。
library;

/// 一条奖励行 `{type, subType, count}` → 道具 id 列表（去重、保序）。
///
/// 认不出（缺 `subType` / 全不是 item）→ 空列表（调用方当「没有道具奖励」）。
List<String> rewardItemIdsOfRow(Object? row) {
  if (row is! Map) return const <String>[];
  final subs = '${row['subType'] ?? ''}';
  if (subs.trim().isEmpty || subs == 'null') return const <String>[];
  final types = '${row['type'] ?? ''}'.split(';');
  final groups = subs.split(';');
  final out = <String>[];
  for (var i = 0; i < groups.length; i++) {
    // 越界按最后一组（与 `reward_text.dart` 的 `_at` 同口径）。
    final t = types.isEmpty
        ? ''
        : types[i < types.length ? i : types.length - 1].trim();
    if (t != 'item') continue;
    for (final part in groups[i].split(',')) {
      final id = part.trim();
      if (id.isEmpty || id == '-1' || id == 'null') continue;
      if (!out.contains(id)) out.add(id);
    }
  }
  return out;
}

/// `Reward[rewardId]` → 道具 id 列表。
///
/// 缺表 / 缺该行 → null = **判不了**（调用方别当成「没有道具奖励」，
/// 按 P0「判不了不猜」返回空清单，让引擎照常放行）。
List<String>? rewardItemIdsByRewardId(Object? rewardTable, Object? rewardId) {
  if (rewardTable is! Map || rewardId == null) return null;
  final row = rewardTable['$rewardId'];
  if (row is! Map) return null;
  return rewardItemIdsOfRow(row);
}

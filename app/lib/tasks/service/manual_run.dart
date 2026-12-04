import '../daily_task.dart';
import '../dungeon_items.dart';
import '../time_energy_buy.dart';

/// 「做完也允许手动再跑一次」的任务类型（用户 2026-11-11）。
///
/// 这些任务都是**随时点一次就有意义**的动作：卖背包、用消耗品、送狗卡。
/// 四态仍是「已完成」（没东西可做就是没东西可做），只是右侧的 ▶ 不再置灰。
///
/// 炼丹炉合成不在这里：它**没有四态**（永远可执行，2026-11-11）。
const Set<String> kManualRerunWhenCompletedTypes = <String>{
  'double11_dog',
  'bag_sell_items',
  'consumable_use',
};

/// 已完成态下，右侧「运行一次」是否仍然可点。
///
/// **只影响按钮能不能点**：四态、方案跳过（[ExecutabilityResult.skipReason]）、
/// 后台排队一律不变。
/// * 动作类任务（[kManualRerunWhenCompletedTypes]）：一直可点；
/// * 能兑换次数的副本（刷图项 / 藏宝洞 / 镇妖塔）：免费次数用完也可点 ——
///   点开弹窗可自己开「时光能量换次数」，所以这里**不看**开关、也不看当前能量。
///   主线 / 精英没有兑换入口，不算在内。
bool manualRunAllowedOnCompleted(DailyTaskInfo task, DailyContext ctx) {
  if (kManualRerunWhenCompletedTypes.contains(task.type)) return true;
  final item = dungeonItemOf(task.type);
  if (item != null) {
    // 主线 / 精英本来就不烧次数、也没有兑换入口（`dungeonItemModeAllowsExchange`）；
    // 只有「某个模式能换次数」的刷图项，做完才值得再点一次。
    if (!item.modes.any((m) => dungeonItemModeAllowsExchange(item, m))) {
      return false;
    }
    return timeEnergyRowForMids(ctx.tables, dungeonItemLevelIds(ctx, item)) !=
        null;
  }
  return switch (task.type) {
    'card_house' => timeEnergyRowForType(ctx.tables, 1) != null,
    'demon_tower' => timeEnergyRowForType(ctx.tables, 2) != null,
    _ => false,
  };
}

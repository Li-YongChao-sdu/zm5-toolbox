import '../../../battle/consumption.dart'
    show consumptionsOf;
import '../../../battle/item_use.dart' show kReviveItemId;
import '../../../domain/spend_plan.dart';
import '../../../domain/stock.dart' show kBagOnlyScope;
import '../../daily_task.dart';
import '../../dungeon_item_config.dart';
import '../../dungeon_items.dart';
import '../../revive.dart' show freeResurrectRemaining;
import '../../time_energy_buy.dart';
import '../gate.dart';

/// 刷图项（主线 / 精英 / 噩梦 / 十殿 / …）的状态规则 —— 2026-11-03 重构后
/// 「副本」组一张表里每一条 item 的四态与详情。
///
/// 文案口径（用户 2026-11-03，需求 1）：
/// * **主线 / 精英**：逐关计次、每关一个数，整条 item 没有一个能代表全部的
///   「剩余次数」→ **不写次数后缀**（普通关本来就不烧次数；精英剩几次去配置
///   弹窗里看每一关的「今日剩余」列）；
/// * **共享次数的项**（噩梦 / 十殿 / 神兽森林 / 九宫玄塔 / 四象宝塔 / 七宝玲珑塔 /
///   天树王 / 万象古树）→「**{项名}剩 N 次**」；剩 0 → **已完成**·「今日次数已用完」。
///
/// 判不了（未进档 / 池没读到）→ 不表态，与旧 `DungeonDailyRule` 同一口径。
class DungeonItemDailyRule extends ExecutabilityRule {
  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final item = dungeonItemOf(task.type);
    if (item == null) return false;
    // 配置里有**进不去的关**时不能判「已完成」：真跑到这一步要明说「没解锁」，
    // 否则日志只写「跳过：已完成」，用户以为已经跑过了（2026-11-04 用户报）。
    if (dungeonItemBlockedNote(ctx, item) != null) return false;
    final left = dungeonItemSharedRemain(ctx, item);
    if (left == null || left > 0) return false;
    // 免费次数用完，但开着「时光能量换次数」且还换得动 → 今天还没做完。
    return !_canBuyMore(ctx, item);
  }

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final item = dungeonItemOf(task.type);
    if (item == null) return null;
    return dungeonItemBlockedNote(ctx, item);
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final item = dungeonItemOf(task.type);
    if (item == null) return null;
    // 主线 / 精英：不提示剩余次数（用户 2026-11-03）。
    if (item.flavor == DungeonItemFlavor.main ||
        item.flavor == DungeonItemFlavor.elite) {
      return null;
    }
    final left = dungeonItemSharedRemain(ctx, item);
    if (left == null) return null;
    if (left > 0) return '${item.title}剩 $left 次';
    return _canBuyMore(ctx, item) ? '免费次数已用完 · 时光能量可兑换次数' : '今日次数已用完';
  }

  /// 配了兑换、且当前模式支持兑换、且要跑的关卡里有一行还能换 → 还能继续跑。
  bool _canBuyMore(DailyContext ctx, DungeonItem item) {
    final cfg = DungeonItemCfg.fromParams(ctx.stepParams);
    if (!cfg.exchangeActive) return false;
    if (!dungeonItemModeAllowsExchange(item, cfg.mode)) return false;
    final picked = <int>[
      if (cfg.exchangeMid != null) cfg.exchangeMid!,
      for (final e in cfg.levels.entries)
        if (e.value.selected) e.key,
    ];
    return timeEnergyExchangeRow(
          ctx,
          picked.isEmpty ? dungeonItemLevelIds(ctx, item) : picked,
        ) !=
        null;
  }
}

/// 方案里**现在一关都跑不了**时，返回「哪一关 + 为什么」；还有能跑的关 → null。
///
/// 配方案时允许加未解锁的关（前面的步骤可能先把地图打通，用户 2026-11-04）。
/// 真跑到这一步时：
/// * 还有别的关能跑 → 不拦（`dungeonItemTargets(forRun: true)` 会跳过进不去的关，
///   任务日志写明「跳过 N 关未解锁」）；
/// * 一关都跑不了 → 报这句原因（状态「不可执行」而不是误导性的「已完成」）。
String? dungeonItemBlockedNote(DailyContext ctx, DungeonItem item) {
  final cfg = DungeonItemCfg.fromParams(ctx.stepParams);
  // 自定义模式没配任何关（任务库 / 空方案）→ 判不了，不表态。
  if (cfg.mode == DungeonItemMode.custom &&
      !cfg.levels.values.any((c) => c.selected)) {
    return null;
  }
  final plan = dungeonItemTargets(ctx, item, cfg, forRun: true);
  if (!plan.isEmpty) return null;
  final note = plan.note;
  if (note == null || note.isEmpty) return null;
  // 只报「进不去」类原因；「已经全部通关」这类正常收口交给完成态，
  // 别把它说成「不可执行」。
  if (!note.contains('未解锁') && !note.contains('没有能跑的关卡')) {
    return null;
  }
  return note;
}

/// 刷图项的**道具消耗够不够**（迁到 `gate`，一次求值）。
///
/// 最坏用量 = **整条 item 的总轮数** × 每条消耗；总轮数：
/// * 自定义 = Σ 各关次数；
/// * 一键通关 / 补强化石 = 要跑的关数（每关 1 次）。
///
/// **范围恒为背包**（[kBagOnlyScope]）：副本里打不开背包，仓库里的回元露取不出来
/// （用户 2026-11-06 拍板）。所以这里**不看** `task.spendScope` —— 它描述的是
/// "任务自己的材料从哪扣"，而喝药这条是物理上只能用身上带的。
///
/// 判不了（没进档 / 背包桶认不出）→ `unknown`（红色「数据未就绪」），
/// 不再像老代码那样"当够"放行。
class DungeonItemConsumableRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    final item = dungeonItemOf(task.type);
    if (item == null) return null;
    final cfg = DungeonItemCfg.fromParams(ctx.stepParams);
    var rounds = 0;
    if (cfg.mode == DungeonItemMode.custom) {
      for (final c in cfg.levels.values) {
        if (c.selected) rounds += c.times;
      }
    } else {
      rounds = dungeonItemTargets(ctx, item, cfg, forRun: true)
          .targets
          .length; // 一键通关 / 补强化石每关 1 次
    }
    // 没选关 / 没配消耗 → 这条门槛不成立（不是"通过"，但也不该拦）。
    if (rounds <= 0) return null;
    final consumptions = consumptionsOf(cfg.consumptions);
    if (consumptions.isEmpty) return null;

    // 还魂丹的可用量 = 背包丹 + 免费复活剩余（用户 2026-10-19 拍板）。
    final free = freeResurrectRemaining(ctx) ?? 0;
    final needs = <ItemNeed>[
      for (final c in consumptions)
        if (c.count > 0)
          (alternatives: <String>[c.itemId], count: c.count * rounds),
    ];
    final plan = planSpend(
      ctx.stock,
      SpendRequest(
        items: needs,
        scope: kBagOnlyScope,
        extra: (id) => id == kReviveItemId ? free : 0,
      ),
      nameOf: ctx.materialLabel,
    );
    if (plan.affordable) return null;

    final detail = shortageDetailOf(plan, nameOf: ctx.materialLabel);
    if (plan.isUnknown) {
      return GateOutcome.unknown('道具数量读不到').withOptionalDetail(detail);
    }
    return GateOutcome.block('道具不足').withOptionalDetail(detail);
  }
}

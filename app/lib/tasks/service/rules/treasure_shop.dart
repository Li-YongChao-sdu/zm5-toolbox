import '../../../domain/stock.dart' show kBagWarehouseScope;
import '../../../domain/treasure_shop.dart';
import '../../daily_task.dart';
import '../../service/gate.dart';
import '../../treasure_shop.dart';

/// 藏宝洞商店（`ShopMore[15]`，`Shop` 表 `type==8`）的四态。
///
/// **只读存档 + 配置表，不读步骤参数**（`docs/TASK-FACES.md` §0）：
/// * 🔴 **不可执行**「没有可换的」—— 当前没有一件可见 / 在上架期 / 等级与副本进度
///   都满足的商品；
/// * 🔵 **已完成**「今日已换完」—— 有可见商品，但全部到限购；
/// * 🟢 **可执行**「N 项可换」—— 至少一件还有限购且余额够；
/// * 🟡 **待完成**「乾金玉不足（需 N）」—— 还有限购，但一件都买不起
///   （按最便宜那件报需求；币种按配置说成人话：乾金玉 / 灵魂 / 仙魄）。
/// * 余额读不到 → 红色「数据未就绪」，**不猜成「不足」**。
class TreasureShopRule extends ExecutabilityRule {
  @override
  bool get usesGate => true;

  @override
  GateOutcome? gate(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.tables?.call(kTreasureShopTable) is! Map) {
      return GateOutcome.unknown('缺 Shop 配置表');
    }
    if (ctx.rawInfo is! Map) return GateOutcome.unknown('读不到存档');
    final offers = treasureShopOffers(
      tables: (t) => ctx.tables?.call(t),
      info: ctx.rawInfo,
      now: ctx.serverTime,
      passedLevels: ctx.passedLevels,
      roleLevel: ctx.effectiveRoleLevel,
      // 乾金玉按背包 + 仓库算（开了背包-仓库算法时仓库也参与）。
      bagCount: (id) => ctx.stock.count(id, kBagWarehouseScope).known,
    );
    if (offers.isEmpty) return GateOutcome.block('没有可换的');
    final open = offers.where((o) => !o.exhausted).toList(growable: false);
    if (open.isEmpty) return GateOutcome.done(suffix: '今日已换完');

    final affordable = open.where((o) => o.affordable == true).length;
    if (affordable > 0) return GateOutcome.pass(suffix: '$affordable 项可换');

    if (open.every((o) => o.affordable == null)) {
      return GateOutcome.unknown('余额读不到');
    }
    final cheapest =
        open.map((o) => o.consumeCount).reduce((a, b) => a < b ? a : b);
    final offer = open.firstWhere((o) => o.consumeCount == cheapest);
    return GateOutcome.pending(
      '${treasureShopCurrencyName(offer)}不足（需 $cheapest）',
    );
  }
}

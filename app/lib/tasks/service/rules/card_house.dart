import '../../card_house.dart';
import '../../daily_task.dart';
import '../../time_energy_buy.dart';

/// 「藏宝洞」的可执行性：只做本地判得了的一件事 —— **每日免费次数**
/// （`Common.cardChallengeMaxNum` − `info.everyDaySetting.landformChallengeCnt`，
/// 官方 `CardFightView.as:29` 同一算法）。
///
/// * 免费次数用尽 → 已完成（芯片「已完成」，后缀「今日免费已用尽」）。
/// * 配置缺行 / 存档没有该计数 → **不表态**（不拦、不给数字）。
///
/// 解锁要求（等级 / 前置任务）由通用规则 `functionUnlock` 给（`functionOpenName = cardHouse`）。
class CardHouseRule extends ExecutabilityRule {
  CardHouseRule();

  int? _remain(DailyContext ctx) => cardHouseFreeRemain(ctx, ctx.tables);

  /// 开了兑换开关、且藏宝洞那一行还换得动 → 还能继续打。
  bool _canBuyMore(DailyContext ctx) =>
      ctx.buyAttemptsWithEnergy &&
      timeEnergyCanBuyAttempts(ctx, timeEnergyRowForType(ctx.tables, 1));

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final r = _remain(ctx);
    return r != null && r <= 0 && !_canBuyMore(ctx);
  }

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final r = _remain(ctx);
    if (r == null) return null; // 判不了 → 不表态
    return r <= 0 && !_canBuyMore(ctx) ? '今日次数已用尽' : null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final r = _remain(ctx);
    if (r == null) return null;
    if (r <= 0 && _canBuyMore(ctx)) return '免费次数已用完 · 时光能量可兑换次数';
    return '剩余 $r 次';
  }
}

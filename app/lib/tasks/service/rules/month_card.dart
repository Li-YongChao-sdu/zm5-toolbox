import '../../../core/util.dart';
import '../../daily_task.dart';
import '../../month_card.dart';

/// 月卡的可执行性规则（按领域归位，本目录 `lib/tasks/service/rules/`）。

/// 月卡（每日领奖）。
/// * 有卡未过期且今日未领 → 可执行；今日已领 → **已完成**（后缀「今日已领」）；
/// * 没买过 → **不可执行：未购买月卡**；卡都过期 → **不可执行：月卡已过期**。
class MonthCardGateRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final data = ctx.monthCardData;
    if (data == null || data.isEmpty) return '未购买月卡';
    if (!_hasActiveCard(data, ctx.serverTime)) return '月卡已过期';
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final data = ctx.monthCardData;
    if (data == null || data.isEmpty) return false;
    return _hasActiveCard(data, ctx.serverTime) &&
        !monthCardHasClaimable(data, ctx.serverTime);
  }
}

/// 月卡后缀：离到期还有几天（取**最晚**那张卡的 `expiredTime`）。
/// **只在该领未领时给**（已领 → 交给 `statusCopy.done`「今日已领」）；
/// 全过期 / 没卡 / 换算不出正数 → 不说。
///
/// `expiredTime` 是**毫秒**时间戳（官方 `Game.as` / `DateModelManager.getRemainDay`）。
class MonthCardDetailRule extends ExecutabilityRule {
  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final data = ctx.monthCardData;
    if (data == null || data.isEmpty) return null;
    if (!monthCardHasClaimable(data, ctx.serverTime)) return null;
    final nowMs = ctx.serverTime.millisecondsSinceEpoch;
    var latest = 0;
    for (final v in data.values) {
      if (v is! Map) continue;
      final e = asInt(v['expiredTime']);
      if (e > latest) latest = e;
    }
    if (latest <= nowMs) return null;
    return '距到期 ${((latest - nowMs) / 86400000).ceil()} 天';
  }
}

/// 是否有**未过期**的月卡（值里 `expiredTime` > 现在）。
///
/// 取值收窄成 `Object?`：调用方传的都是 [DailyContext.monthCardData] 的
/// 「卡 id → 卡行」形状，值只需 `is Map` 判后读 `expiredTime`，不需要 `dynamic`
/// 的任意成员访问（`dynamic` 会静默放过拼错的成员名，`Object?` 会编译期拦住）。
bool _hasActiveCard(Map<String, Object?> data, DateTime now) {
  final ms = now.millisecondsSinceEpoch;
  for (final v in data.values) {
    if (v is Map && asInt(v['expiredTime']) > ms) return true;
  }
  return false;
}

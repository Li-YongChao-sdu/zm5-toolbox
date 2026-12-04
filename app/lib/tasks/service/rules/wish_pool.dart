import '../../daily_task.dart';
import '../../wish_pool.dart';

/// 「许愿池」的完成态 / 剩余次数：**只读服务端快照**（`ctx.wishPool` + 存档
/// `everyWeekSetting.wish`），不落任何本机状态。
///
/// * 有可许次数 → 后缀 `可许愿 N 次`（有优先级清单就只算清单命中的池；
///   没有清单就按今日开放的全部池算）；
/// * 昨日奖励可领 → 后缀 `可领昨日奖励`；
/// * 两者都没有 → 已完成；
/// * 还没读到快照 → 后缀「许愿状态未读取」（不误报已完成）。
///
/// **不做不可执行门槛**（用户 2026-10-20）。
class WishPoolRule extends ExecutabilityRule {
  WishPoolRule();

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final s = wishPoolStatus(ctx);
    return s.known && s.completed;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = wishPoolStatus(ctx);
    // 没读到服务端快照时不装作「已完成」；给一句原因，跑一次 / 重新进档后会刷新。
    if (!s.known) return '许愿状态未读取';
    if (s.completed) return '今日已许满';
    if (s.remaining > 0) return '可许愿 ${s.remaining} 次';
    if (s.claimable) return '可领昨日奖励';
    return null;
  }
}

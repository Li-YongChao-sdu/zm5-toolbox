/// 自动任务使用点券的策略。
///
/// UI 当前只开放 [freeOnly]（置灰）；[dailyBudget] 是底层已支持的预算模式，
/// 等点券消耗提示统一完善后再开放设置。
enum SpendMode {
  /// 免费次数用完即停，不自动消耗点券。
  freeOnly,

  /// 允许自动消耗点券，但由每日预算限制。
  dailyBudget,
}

/// 请求发出前已经占住的一次预算额度。
///
/// 回包后必须调用账本的 `settle` 或 `release` 释放；不释放会让后续请求
/// 误以为额度还在占用。
class SpendReservation {
  const SpendReservation({
    required this.route,
    required this.cost,
    this.mid = 0,
  });

  final String route;
  final int cost;

  /// 刷图相关的 mid；非刷图路由为 0。
  final int mid;
}

/// 请求前的准入结果。
class SpendDecision {
  const SpendDecision.allow({this.reservation})
      : allowed = true,
        reason = '';

  const SpendDecision.block(this.reason)
      : allowed = false,
        reservation = null;

  final bool allowed;
  final String reason;
  final SpendReservation? reservation;
}

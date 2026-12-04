import '../../../domain/fairy_trial.dart';
import '../../daily_task.dart';

/// 「幻兽试炼」的可执行性（用户口径 2026-10-27）：
///
/// * **可执行**：有到点可领的槽，**或**还有派遣次数且棋盘上有「幻兽凑得齐 + 今天领得到」的任务，
///   **或**还有免费刷新可以换一批看看。
/// * **待完成**：有槽正在跑（这一趟就是在等它到点领奖 —— 领完会换一条新任务，再决定第二单），
///   后缀给剩余分钟。
/// * **不可执行**：次数用尽；或还有次数但一条都派不了且刷新也用完了（幻兽凑不齐 / 来不及跑完）。
/// * **已完成**：次数用尽 + 没有在跑的 + 没有可领的（今天真做完了）。
class FairyTrialRule extends ExecutabilityRule {
  FairyTrialRule();

  /// 规则读参数的口径：日常页看清单时手上是一整个方案，引擎跑某一步时就是那一步。
  Map<String, Object?> _paramsOf(DailyContext ctx) =>
      ctx.stepParamsByType['fairy_trial'] ?? ctx.stepParams;

  /// 现在就能派的任务条数（幻兽凑得齐、分数 > 0、结算前领得到）。
  int readyCount(DailyContext ctx, int nowMs) {
    final table = ctx.tables?.call('FairySend');
    if (table is! Map || table.isEmpty) return 0;
    final order = fairyTrialOrderOf(_paramsOf(ctx)['rewardPref']);
    final pool = fairyTrialPool(ctx.rawInfo);
    var n = 0;
    for (final slot in fairyTrialSlots(ctx.rawInfo)) {
      if (slot.dispatched || !slot.hasTask) continue;
      final task = fairyTrialTaskOf(table, slot.taskId);
      if (task == null) continue;
      if (fairyTrialScoreOf(slot.items, order) <= 0) continue;
      // 幻兽凑不齐 → 这条当没有（S 也一样）。
      if (fairyTrialPair(task, pool) == null) continue;
      if (!fairyTrialEnoughTime(ctx.serverTime, task.durationMs)) continue;
      n++;
    }
    return n;
  }

  int claimableCount(DailyContext ctx, int nowMs) => fairyTrialSlots(
    ctx.rawInfo,
  ).where((s) => s.claimable(nowMs)).length;

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final now = ctx.serverTime.millisecondsSinceEpoch;
    final slots = fairyTrialSlots(ctx.rawInfo);
    if (slots.any((s) => s.claimable(now))) return null;
    // 有槽在跑 → 交给 pending 说「还剩 N 分钟」，别判死。
    if (slots.any((s) => s.running(now))) return null;
    final counts = fairyTrialCounts(
      ctx.rawInfo,
      ctx.tables?.call('FairySendHelp'),
    );
    if (counts.sendUsedUp) return '今日次数已用尽';
    if (readyCount(ctx, now) > 0) return null;
    if (counts.refresh > 0) return null; // 还能换一批任务看看
    // 到最后都是「派不了」：分清是不要、幻兽凑不齐，还是今天已经来不及跑完。
    final table = ctx.tables?.call('FairySend');
    final order = fairyTrialOrderOf(_paramsOf(ctx)['rewardPref']);
    var hasTask = false;
    var justTooLate = true;
    var anyWanted = false;
    for (final slot in slots) {
      if (slot.dispatched || !slot.hasTask) continue;
      final t = fairyTrialTaskOf(table, slot.taskId);
      if (t == null) continue;
      hasTask = true;
      if (fairyTrialScoreOf(slot.items, order) > 0) anyWanted = true;
      if (fairyTrialEnoughTime(ctx.serverTime, t.durationMs)) justTooLate = false;
    }
    if (!hasTask) return '没有能派的任务';
    if (!anyWanted) return '没有想要的奖励';
    return justTooLate ? '今天来不及跑完' : '没有能派的幻兽';
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    final now = ctx.serverTime.millisecondsSinceEpoch;
    if (claimableCount(ctx, now) > 0) return null;
    final running = fairyTrialSlots(
      ctx.rawInfo,
    ).where((s) => s.running(now)).toList(growable: false);
    if (running.isEmpty) return null;
    final minutes = <String>[for (final s in running) '${s.remainMinutes(now)}'];
    return '还剩 ${minutes.join('/')} 分钟';
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final now = ctx.serverTime.millisecondsSinceEpoch;
    final claimable = claimableCount(ctx, now);
    if (claimable > 0) return '可领 $claimable 单';
    final ready = readyCount(ctx, now);
    if (ready > 0) return '可派 $ready 单';
    return null;
  }

  /// 次数用尽 + 没有在跑的 + 没有可领的 = 今天真的做完了。
  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final now = ctx.serverTime.millisecondsSinceEpoch;
    final slots = fairyTrialSlots(ctx.rawInfo);
    if (slots.any((s) => s.claimable(now))) return false;
    if (slots.any((s) => s.running(now))) return false;
    return fairyTrialCounts(
      ctx.rawInfo,
      ctx.tables?.call('FairySendHelp'),
    ).sendUsedUp;
  }

  @override
  DateTime? nextCheckAt(DailyContext ctx, DailyTaskInfo task) {
    final nowMs = ctx.serverTime.millisecondsSinceEpoch;
    if (claimableCount(ctx, nowMs) > 0) return ctx.serverTime;
    int? best;
    for (final s in fairyTrialSlots(ctx.rawInfo)) {
      if (!s.running(nowMs)) continue;
      if (best == null || s.expiredTime < best) best = s.expiredTime;
    }
    return best == null ? null : DateTime.fromMillisecondsSinceEpoch(best);
  }
}

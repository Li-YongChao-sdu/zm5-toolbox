import 'dart:math' as math;

import '../../daily_task.dart';
import '../../fairy_feed.dart';

/// 「幻兽喂养」的**详情/完成态**规则（不做不可执行门槛 —— 用户 2026-10-20）。
///
/// * 今日次数用尽 → 「已完成 · 今日次数已用尽」；
/// * 否则后缀给真实剩余 `剩余 N/M 次`；
/// * `check` 永远不拦：没选幻兽 / 没幻兽在配置弹窗点确定时就提示了。
///
/// 配额口径与任务同源：`FairyFeed[当前等级].getFeedDayNum()`（活动期取
/// `feedDayNum_Activity`）+ `VIP[vip级].freeFairyFeedNum`（`FairyActivate.as:118`）。
class FairyFeedRule extends ExecutabilityRule {
  FairyFeedRule();

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final q = _quota(ctx);
    return q != null && q.total > 0 && q.used >= q.total;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final q = _quota(ctx);
    if (q == null || q.total <= 0) return null;
    final left = math.max(0, q.total - q.used);
    return left <= 0 ? '今日次数已用尽' : '剩余 $left/${q.total} 次';
  }

  ({int used, int total})? _quota(DailyContext ctx) {
    if (ctx.fairies.isEmpty) return null; // 没有幻兽 → 不谎报剩余次数
    final feedTable = ctx.tables?.call('FairyFeed');
    // 优先取当前步骤选中的那只；没带参数时取第一只（现有各等级次数一致）。
    final selected = '${ctx.stepParams['entityId'] ?? ''}';
    var level = ctx.fairies.first.level;
    for (final f in ctx.fairies) {
      if (selected.isNotEmpty && f.entityId == selected) {
        level = f.level;
        break;
      }
    }
    final row = fairyFeedRowOf(feedTable, level);
    if (row == null) return null;
    final activityId = _asInt(row['activityId'], orElse: -1);
    final total = fairyFeedQuota(
      feedTable: feedTable,
      vipTable: ctx.tables?.call('VIP'),
      level: level,
      vipLevel: ctx.vipLevel,
      activityActive: fairyActivityActive(ctx, activityId),
    );
    return (used: fairyFeedUsedOf(ctx, ctx.roleIndex), total: total);
  }
}

int _asInt(Object? v, {int orElse = 0}) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? orElse;
  return orElse;
}

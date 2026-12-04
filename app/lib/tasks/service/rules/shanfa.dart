import '../../daily_task.dart';
import '../../shanfa_like.dart';

/// 善法堂点赞的四态（`rules/` 按领域归位）。
///
/// * 等级不够进入场景（`Scene.level`，当前 42）→ **不可执行：需 42 级**；
/// * 今日爱心用尽（`Common.loveGiftFreeNum - everyDaySetting.criticiseTop1 ≤ 0`）
///   → **已完成**（后缀「今日已赠送过爱心」，见任务 `statusCopy.done`）；
/// * 还有次数 → 可执行 + 后缀「今日剩 N 次」；
/// * 配表 / 存档读不到 → **不拦**（判不了就别误报）。
///
/// 依据：客户端悬停提示与点赞前检查都是
/// `CommonConfig.loveGiftFreeNum - EveryDaySetting.getIns().criticiseTop1`
/// （`swf/decompiled/scripts/prefabs/ManRank.as:194-196, 223-228`）。
class ShanfaLikeRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final need = shanfaSceneLevel(ctx.tables);
    final lv = ctx.roleLevel > 0 ? ctx.roleLevel : ctx.slot.roleLevel;
    if (need > 0 && lv > 0 && lv < need) return '需 $need 级';
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final q = shanfaQuota(ctx);
    return q != null && q.remaining <= 0;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final q = shanfaQuota(ctx);
    if (q == null || q.remaining <= 0) return null;
    return '今日剩 ${q.remaining} 次';
  }
}

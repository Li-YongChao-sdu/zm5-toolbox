import '../../../core/util.dart';
import '../../climb_high.dart';
import '../../daily_task.dart';

/// 登高采菊（重阳）：每日免费次数（`ClimbHigh.freeNum` − `everyDaySetting.climbFreeNum`）。
/// * 还有剩余 → 可执行，后缀「今日剩余 N/M 次」（用户要看得见还剩几次）；
/// * 免费次数跑完 → **已完成**（今天这件事做完了）。
///
/// **不表态「没次数」**：用户拍板（2026-10-15）—— 活动开着就一定有免费次数（配置
/// `freeNum ≥ 1`），所以「没次数」不表态；不可执行只由「活动未开放 / 玩法未解锁」给。
class ClimbHighFreeRule extends ExecutabilityRule {
  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final s = _state(ctx);
    if (s == null) return false;
    final used = asInt(ctx.everyDay['climbFreeNum']);
    return s.left <= 0 && used > 0;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = _state(ctx);
    if (s == null || s.left <= 0) return null;
    return '剩余 ${s.left}/${s.total} 次';
  }

  ({int left, int total})? _state(DailyContext ctx) =>
      climbHighFreeState(ctx.tables?.call('ClimbHigh'), ctx.everyDay);
}

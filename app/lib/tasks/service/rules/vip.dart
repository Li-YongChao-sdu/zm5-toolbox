import '../../daily_task.dart';
import '../../vip_gift.dart';

/// VIP 每日礼包的可执行性规则（按领域归位，本目录 `lib/tasks/service/rules/`）。

/// VIP 每日礼包（每日的那个，`VIP[vipLevel].giftBagId`）。
/// * 未开通 VIP → **不可执行：未开通 VIP**；
/// * 今日已领（`everyDaySetting.gift` 含该 id）→ **已完成**（后缀「今日已领」）。
class VipGiftRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.vipLevel <= 0) return '未开通 VIP';
    return null; // 有 VIP：剩下交给 isCompleted（今日是否已领）
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final id = vipDailyGiftId(ctx.tables?.call('VIP'), ctx.vipLevel);
    return id != null &&
        vipGiftClaimed(ctx.everyDay, id, everyWeek: ctx.everyWeek);
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.vipLevel <= 0) return null;
    if (isCompleted(ctx, task)) return null; // 已领 → 交给 done 文案「今日已领」
    return 'VIP${ctx.vipLevel} 每日礼包';
  }
}

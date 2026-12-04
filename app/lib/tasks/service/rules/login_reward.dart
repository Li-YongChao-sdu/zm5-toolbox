import '../../../core/util.dart';
import '../../daily_task.dart';
import '../../login_reward.dart';

/// 「登录有礼」—— **当期限时登录活动**（官方 `landingReward15`）的六面判据。
///
/// * 活动 id **动态**取 `LandingReward15Helper[1].activityId`（**不硬编码 2042**）；
/// * 天数 / 逐天礼包也从配置读（`Helper[1].day` + `LandingReward15`）；
/// * 「今天领没领」= 存档 `info.summerLogin[活动id]` 里还有没有免费档没领
///   （官方 `LR15Manager.canGetVos`：`day<=days && levelType==1 && totalReward[day]` 未记）；
/// * 详情形态照**盛典福利**（`rules/activity.dart`）：`summary` 一句现状 + 分组逐行
///   「标签 / 状态」+ 状态上色（已领 / 可领 / 未解锁）。
///
/// 认不出（无 `LandingReward15Helper` / 无 `LandingReward15`）→ 不表态（**不猜**）。
class LoginRewardRule extends ExecutabilityRule {
  LoginRewardRule();

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final actId = loginRewardActivityId(ctx.tables);
    if (actId == null) return false;
    final data = loginRewardData(ctx.summerLogin, actId);
    if (data == null || data.days <= 0) return false;
    final rows = loginRewardRows(ctx.tables?.call('LandingReward15'));
    return loginRewardClaimableDays(rows, data.days, data.claimed).isEmpty;
  }

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    // 配置读不到 → 不拦（交给任务跑一次让服务端如实回答）。
    final actId = loginRewardActivityId(ctx.tables);
    if (actId == null) return null;
    final act = ctx.catalog.getActivity(actId);
    if (act != null && !act.isActive(ctx.serverTime)) return '活动未开放';
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final actId = loginRewardActivityId(ctx.tables);
    if (actId == null) return null;
    final data = loginRewardData(ctx.summerLogin, actId);
    if (data == null) return null;
    final rows = loginRewardRows(ctx.tables?.call('LandingReward15'));
    final claimable = loginRewardClaimableDays(rows, data.days, data.claimed);
    return claimable.isEmpty ? null : '可领 ${claimable.length} 天';
  }

  /// 卡片标题覆写 = **当期活动名**（`Activity[Helper[1].activityId].name`，如
  /// 「登录15天领好礼」），与盛典福利同一套机制（`displayTitle`）→ 换期自动跟随；
  /// 拿不到 → null（UI 退回任务静态名「登录有礼」）。
  @override
  String? displayTitle(DailyContext ctx, DailyTaskInfo task) {
    final actId = loginRewardActivityId(ctx.tables);
    if (actId == null) return null;
    return ctx.catalog.getActivity(actId)?.name;
  }

  /// 有 ⓘ 详情 = 活动 id 取得到，且 `LandingReward15` 里有能生成行（`day > 0`）的档。
  /// 与 [fullDetail] 的 null 条件等价：`day <= 0` 的行两边都跳过。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) {
    final actId = loginRewardActivityId(ctx.tables);
    if (actId == null) return false;
    final rows = loginRewardRows(ctx.tables?.call('LandingReward15'));
    return rows.any((r) => asInt(r['day']) > 0);
  }

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final actId = loginRewardActivityId(ctx.tables);
    if (actId == null) return null;
    final rows = loginRewardRows(ctx.tables?.call('LandingReward15'));
    if (rows.isEmpty) return null;

    final data = loginRewardData(ctx.summerLogin, actId);
    final days = data?.days ?? 0;
    final zhizun = data?.zhizun ?? false;
    final claimed = data?.claimed ?? const <int>{};

    final freeRows = <DetailRow>[];
    final vipRows = <DetailRow>[];
    var claimedDays = 0;
    for (final r in rows) {
      final day = asInt(r['day']);
      if (day <= 0) continue;
      final unlocked = day <= days;
      final done = unlocked && claimed.contains(day);
      final String state;
      final DetailTone tone;
      if (!unlocked) {
        state = '未解锁';
        tone = DetailTone.plain;
      } else if (done) {
        state = '已领';
        tone = DetailTone.done;
      } else {
        state = '可领';
        tone = DetailTone.claimable;
      }
      final items = loginRewardGiftText(r, ctx.itemName);
      final label = '第 $day 天${items == null ? '' : ' · $items'}';
      if (asInt(r['levelType']) == 2) {
        // 高级档：没激活就照盛典那样列出来但标「需激活」（我们**不发**购买那条）。
        vipRows.add(DetailRow(label, zhizun ? state : '需激活',
            zhizun ? tone : DetailTone.plain));
      } else {
        if (done) claimedDays++;
        freeRows.add(DetailRow(label, state, tone));
      }
    }
    if (freeRows.isEmpty && vipRows.isEmpty) return null;

    final dayMax = loginRewardDayMax(ctx.tables) ?? freeRows.length;
    final act = ctx.catalog.getActivity(actId);
    final when = act == null ? '' : '（${act.shelfTime} ~ ${act.underTime}）';
    return TaskDetail(
      <DetailGroup>[
        if (freeRows.isNotEmpty) DetailGroup('每日奖励', freeRows),
        if (vipRows.isNotEmpty) DetailGroup('高级奖励', vipRows),
      ],
      summary: '${act?.name ?? '登录有礼'}$when · 已领 $claimedDays/$dayMax 天',
    );
  }
}

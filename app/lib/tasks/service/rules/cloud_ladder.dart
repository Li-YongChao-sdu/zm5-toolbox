import '../../../core/util.dart';
import '../../cloud_ladder.dart';
import '../../daily_task.dart';
import '../../reward_text.dart';

/// 云梯（`登云梯`，`Activity 2027`）的可执行性规则（按领域归位 `lib/tasks/service/rules/`）。
///
/// 六面（`docs/TASK-FACES.md`）：
/// * 🟢 **可执行** —— 今日还有免费步数 → 后缀「剩余 N/M 次」；只剩可领里程碑
///   （免费用完但 `pos ≥ 阈值` 且未领）→ 后缀「可领 N 档」；
/// * 🔵 **已完成** —— 今日免费步数走完（已用 > 0 且剩余 ≤ 0）→ 后缀「今日已领」；
/// * 🔴 **不可执行** —— 活动未开放 / 活动已结束 / 仅周末开放 / 活动配置加载失败
///   （由 `functionUnlock` / `activityOpen` 给，本规则不重复表态）；需 6 级。
/// * **详情**（ⓘ）—— 里程碑逐行：`第 X 格：<奖励内容> → 已领 / 可领 / 还差 N 格`。
///
/// **不猜**：缺 `CloudLadderHelp` / 拿不到 `everyDaySetting` → 不表态。
class CloudLadderRule extends ExecutabilityRule {
  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final st = _free(ctx);
    if (st == null) return false;
    final used = asInt(ctx.everyDay['cloudLadderCount']);
    // 今天走过、免费步数已用完、且**没有待领的里程碑** → 完成。
    if (used <= 0 || st.left > 0) return false;
    return _claimable(ctx).isEmpty;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final st = _free(ctx);
    if (st == null) return null;
    if (st.left > 0) return '剩余 ${st.left}/${st.total} 次';
    // 免费步数走完、但还有已到未领的里程碑 → 显示「可领 N 档」。
    final n = _claimable(ctx).length;
    if (n > 0) return '可领 $n 档';
    final used = asInt(ctx.everyDay['cloudLadderCount']);
    return used > 0 ? '今日已领' : null;
  }

  /// 有 ⓘ 详情 = 配置读得到且门槛列表非空（与 [fullDetail] 的行生成条件等价）。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) {
    final cfg = cloudLadderConfig(ctx.tables?.call('CloudLadderHelp'));
    return cfg != null && cfg.thresholds.isNotEmpty;
  }

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final cfg = cloudLadderConfig(ctx.tables?.call('CloudLadderHelp'));
    if (cfg == null) return null;
    final rewards = ctx.tables?.call('Reward');
    final pos = cloudLadderPos(ctx.cloudLadder);
    final claimed = cloudLadderClaimed(ctx.cloudLadder);
    final ids = cfg.rewardId.split(';');
    final rows = <DetailRow>[];
    for (var i = 0; i < cfg.thresholds.length; i++) {
      final rewardId = i < ids.length ? ids[i].trim() : '';
      final reward = rewardTextById(rewards, rewardId,
          itemName: ctx.itemName, tables: ctx.tables);
      final label =
          reward == null ? '第 ${cfg.thresholds[i]} 格' : '第 ${cfg.thresholds[i]} 格：$reward';
      final String value;
      final DetailTone tone;
      if (claimed.contains(i)) {
        value = '已领';
        tone = DetailTone.done;
      } else if (pos >= cfg.thresholds[i]) {
        value = '可领';
        tone = DetailTone.claimable;
      } else {
        value = '还差 ${cfg.thresholds[i] - pos} 格';
        tone = DetailTone.gap;
      }
      rows.add(DetailRow(label, value, tone));
    }
    if (rows.isEmpty) return null;
    final used = asInt(ctx.everyDay['cloudLadderCount']);
    final left = cloudLadderFreeLeft(dayFreeCount: cfg.dayFreeCount, used: used);
    return TaskDetail(
      <DetailGroup>[DetailGroup('里程碑', rows)],
      summary: '当前第 $pos 格 · 今日剩余 $left/${cfg.dayFreeCount} 次',
    );
  }

  ({int left, int total})? _free(DailyContext ctx) =>
      cloudLadderFreeState(ctx.tables?.call('CloudLadderHelp'), ctx.everyDay);

  List<int> _claimable(DailyContext ctx) {
    final cfg = cloudLadderConfig(ctx.tables?.call('CloudLadderHelp'));
    if (cfg == null) return const <int>[];
    return cloudLadderClaimable(
      thresholds: cfg.thresholds,
      pos: cloudLadderPos(ctx.cloudLadder),
      claimed: cloudLadderClaimed(ctx.cloudLadder),
    );
  }
}

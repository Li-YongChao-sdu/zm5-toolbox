import '../../../core/util.dart';
import '../../../domain/reward_text.dart';
import '../../daily_task.dart';
import '../../growth_reward.dart';
import 'activity_common.dart';

/// 新成长登录有礼（`growthChallenge` 页签 2「登录奖励」）。
///
/// * 🟢 **可执行** —— 今天还没领、且没领满 8 天（后缀「可领第 N 天」）；
/// * 🔵 **已完成** —— 今天已领 / 8 天领满；
/// * 🔴 **不可执行** —— `Activity[GrowthHelper.growthLandingReward]` 不在窗口。
/// * **详情** —— 8 档逐行（第 N 天 · 奖励 → 已领 / 可领 / 未解锁）。
///
/// **不猜**：缺 `GrowthHelper.growthLandingReward` / `LandingReward` /
/// `info.landingReward` → 不表态（返回 null）。
class GrowthLoginRewardRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final actId = growthLandingActivityId(ctx.tables);
    if (actId == null) return null;
    final act = ctx.catalog.getActivity(actId);
    if (act == null) return null;
    if (act.endedAt(ctx.serverTime)) return '活动已结束';
    if (!act.inDateWindow(ctx.serverTime)) return '活动未开放';
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final snap = growthLandingSnapshot(ctx);
    if (snap == null) return false;
    return snap.day >= snap.totalDays ||
        growthLandingTodayClaimed(snap, ctx.serverTime);
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final snap = growthLandingSnapshot(ctx);
    if (snap == null) return null;
    final day = growthLandingClaimableDay(snap, ctx.serverTime);
    return day == null ? null : '可领第 $day 天';
  }

  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) =>
      growthLandingSnapshot(ctx) != null;

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final snap = growthLandingSnapshot(ctx);
    if (snap == null) return null;
    final nextDay = growthLandingClaimableDay(snap, ctx.serverTime);
    final rows = <DetailRow>[];
    for (final r in snap.rows) {
      final reward = rewardText(
        r.row,
        itemName: ctx.itemName,
        tables: ctx.tables,
      );
      final label = '第 ${r.index} 天${reward == null ? '' : ' · $reward'}';
      final String state;
      final DetailTone tone;
      if (r.index <= snap.day) {
        state = '已领';
        tone = DetailTone.done;
      } else if (r.index == nextDay) {
        state = '可领';
        tone = DetailTone.claimable;
      } else {
        state = '未解锁';
        tone = DetailTone.plain;
      }
      rows.add(DetailRow(label, state, tone));
    }
    final act = ctx.catalog.getActivity(snap.activityId);
    final when = act == null ? '' : '（${act.shelfTime} ~ ${act.underTime}）';
    return TaskDetail(
      <DetailGroup>[DetailGroup('登录奖励', rows)],
      summary:
          '${act?.name ?? '新成长登录有礼'}$when · 已领 ${snap.day}/${snap.totalDays} 天',
    );
  }

  /// 卡片标题覆写 = 当期活动名（`Activity[GrowthHelper.growthLandingReward]`）；
  /// 拿不到 → null（UI 退回静态名）。
  @override
  String? displayTitle(DailyContext ctx, DailyTaskInfo task) {
    final actId = growthLandingActivityId(ctx.tables);
    return actId == null ? null : ctx.catalog.getActivity(actId)?.name;
  }
}

/// 新手有礼（活动 173 / 官方 `newPlayerTask` + 成长版 `GrowthNewPlayerTask`）。
///
/// * 🟢 **可执行** —— 存档里有 `status==2` 的任务（后缀「可领 N 条」）；
/// * 🟡 **待完成** —— 只剩 `status==1`（还没做完，后缀「任务进行中」）；
/// * 🔵 **已完成** —— 存档里的任务全 `status==3`；
/// * 🔴 **不可执行** —— 起始时间 + 总天数已过 →「活动已结束」；
/// * **详情** —— 按天分组逐条（描述 · 奖励 → 已领 / 可领 / 进行中 / 未解锁）。
///
/// **不猜**：缺两张新手表 / 存档里没有对应任务 / 缺起始时间或总天数 → 不表态。
class NewPlayerGiftRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    return newPlayerGiftExpired(ctx) == true ? '活动已结束' : null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final qs = newPlayerQuests(ctx);
    if (qs.isEmpty) return false;
    return qs.every((q) => q.status == 3);
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final qs = newPlayerQuests(ctx);
    if (qs.isEmpty) return null;
    if (qs.any((q) => q.status == 2)) return null;
    if (qs.any((q) => q.status == 1)) return '任务进行中';
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final n = newPlayerClaimableIds(ctx).length;
    return n > 0 ? '可领 $n 条' : null;
  }

  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) =>
      newPlayerRows(ctx).isNotEmpty && newPlayerQuests(ctx).isNotEmpty;

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final qs = newPlayerQuests(ctx);
    if (qs.isEmpty) return null;
    final rows = newPlayerRows(ctx);
    final byId = <int, NewPlayerRow>{};
    for (final r in rows) {
      byId[r.qId] = r;
      if (r.altId > 0) byId[r.altId] = r;
    }
    final rewards = ctx.tables?.call('Reward');
    final byDay = <int, List<DetailRow>>{};
    var claimed = 0;
    for (final q in qs) {
      final r = byId[q.id];
      if (r == null) continue;
      if (q.status == 3) claimed++;
      final desc = _label(r.row);
      final reward = rewardTextById(
        rewards,
        r.row['rewardId'],
        itemName: ctx.itemName,
        tables: ctx.tables,
      );
      final label = reward == null ? desc : '$desc · $reward';
      final state = q.status == 0 ? '未解锁' : activityStatusText(q.status);
      final tone = q.status == 0 ? DetailTone.plain : activityStatusTone(q.status);
      (byDay[r.day] ??= <DetailRow>[]).add(DetailRow(label, state, tone));
    }
    if (byDay.isEmpty) return null;
    final days = byDay.keys.toList()..sort();
    return TaskDetail(
      <DetailGroup>[
        for (final d in days)
          DetailGroup(d <= 0 ? '新手任务' : '第 $d 天', byDay[d]!),
      ],
      summary: '新手有礼 · 已领 $claimed/${qs.length} 条',
    );
  }
}

/// 成长挑战（`growthChallenge` 页签 5）。
///
/// * 🟢 **可执行** —— 有可领的挑战任务 / 够档未领的等级奖励（后缀「可领 N 项」）；
/// * 🟡 **待完成** —— 只剩进行中的任务；
/// * 🔵 **已完成** —— 任务全领完、等级奖励也领完（付费未解锁的不算没领）；
/// * 🔴 **不可执行** —— 活动截止时间已过（`growthChallenge.endTime`）。
/// * **详情** —— 「挑战任务」逐条 +「等级奖励」每档两行（免费 / 付费，付费未解锁照列）。
///
/// **不猜**：缺 `GrowthHelper.oneGrowthMoney` / `GrowthChallengeReward` /
/// 存档 `growthChallenge` → 不表态。
class GrowthChallengeRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final snap = growthChallengeSnapshot(ctx);
    if (snap == null) return null;
    if (snap.endTimeMs > 0 &&
        ctx.serverTime.millisecondsSinceEpoch > snap.endTimeMs) {
      return '活动已结束';
    }
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final snap = growthChallengeSnapshot(ctx);
    if (snap == null) return false;
    return growthChallengeAllDone(ctx, snap);
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final snap = growthChallengeSnapshot(ctx);
    if (snap == null) return null;
    if (_claimableCount(ctx, snap) > 0) return null;
    final tasks = growthTaskRows(ctx.tables?.call('GrowthChallengeTask'));
    if (tasks.any((r) => growthTaskStatus(ctx, r) == 1)) return '任务进行中';
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final snap = growthChallengeSnapshot(ctx);
    if (snap == null) return null;
    final n = _claimableCount(ctx, snap);
    return n > 0 ? '可领 $n 项' : null;
  }

  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) {
    if (growthChallengeSnapshot(ctx) == null) return false;
    final taskRows = growthTaskRows(ctx.tables?.call('GrowthChallengeTask'));
    if (taskRows.isNotEmpty) return true;
    return growthRewardRows(ctx.tables?.call('GrowthChallengeReward')).isNotEmpty;
  }

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final snap = growthChallengeSnapshot(ctx);
    if (snap == null) return null;
    final rewards = ctx.tables?.call('Reward');

    final taskRows = <DetailRow>[];
    for (final r in growthTaskRows(ctx.tables?.call('GrowthChallengeTask'))) {
      final st = growthTaskStatus(ctx, r);
      final desc = _label(r.row);
      final reward = rewardTextById(
        rewards,
        r.row['rewardId'],
        itemName: ctx.itemName,
        tables: ctx.tables,
      );
      final label = reward == null ? desc : '$desc · $reward';
      taskRows.add(
        DetailRow(
          label,
          st == 0 ? '未解锁' : activityStatusText(st),
          st == 0 ? DetailTone.plain : activityStatusTone(st),
        ),
      );
    }
    final levelRows = _levelRows(ctx, snap);
    if (taskRows.isEmpty && levelRows.isEmpty) return null;

    final end = snap.endTimeMs <= 0
        ? ''
        : ' · 至 ${_fmtDate(DateTime.fromMillisecondsSinceEpoch(snap.endTimeMs))}';
    return TaskDetail(
      <DetailGroup>[
        if (taskRows.isNotEmpty) DetailGroup('挑战任务', taskRows),
        if (levelRows.isNotEmpty) DetailGroup('等级奖励', levelRows),
      ],
      summary: '成长挑战 · 等级 ${snap.level}$end',
    );
  }

  /// 可领总数 = 可领任务条数 + 可领等级奖励档数。
  int _claimableCount(DailyContext ctx, GrowthChallengeSnapshot snap) =>
      growthChallengeTaskClaimIds(ctx).length +
      growthChallengeClaimable(
        ctx.tables?.call('GrowthChallengeReward'),
        snap,
      ).length;

  /// 等级奖励逐行：一档两行（普通 / 付费），状态写清「已领 / 可领 / 还差 N 档 /
  /// 付费未解锁」。
  List<DetailRow> _levelRows(
    DailyContext ctx,
    GrowthChallengeSnapshot snap,
  ) {
    final rows = growthRewardRows(ctx.tables?.call('GrowthChallengeReward'));
    final byLevel = <int, Map<int, GrowthRewardRow>>{};
    for (final r in rows) {
      (byLevel[r.level] ??= <int, GrowthRewardRow>{})[r.levelType] = r;
    }
    final levels = byLevel.keys.toList()..sort();
    final out = <DetailRow>[];
    for (final level in levels) {
      for (final type in const <int>[1, 2]) {
        final r = byLevel[level]?[type];
        if (r == null) continue;
        final reward = rewardText(
          r.row,
          itemName: ctx.itemName,
          tables: ctx.tables,
        );
        final kind = type == 1 ? '普通奖励' : '付费奖励';
        final label = '第 $level 档 · $kind${reward == null ? '' : '：$reward'}';
        final claimed = snap.claimed.contains(r.id);
        final reached = level <= snap.level;
        final unlocked = snap.lv >= type;
        final String state;
        final DetailTone tone;
        if (claimed) {
          state = '已领';
          tone = DetailTone.done;
        } else if (!reached) {
          state = '还差 ${level - snap.level} 档';
          tone = DetailTone.gap;
        } else if (!unlocked) {
          state = '付费未解锁';
          tone = DetailTone.plain;
        } else {
          state = '可领';
          tone = DetailTone.claimable;
        }
        out.add(DetailRow(label, state, tone));
      }
    }
    return out;
  }
}

/// 配置行的简洁描述（`describe` 优先，其次 `name`）；都没有 → id 原样（不编）。
String _label(Map row) {
  for (final k in const <String>['describe', 'name']) {
    final s = '${row[k] ?? ''}'.trim();
    if (s.isNotEmpty && s != 'null') return s;
  }
  final id = asInt(row['id']);
  return id > 0 ? '$id' : '任务';
}

/// `yyyy-MM-dd`（结束时间文案用）。
String _fmtDate(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

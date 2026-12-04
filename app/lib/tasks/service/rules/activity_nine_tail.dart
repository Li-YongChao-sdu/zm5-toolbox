import '../../../core/util.dart';
import '../../../domain/reward_text.dart';
import '../../daily_task.dart';
import '../../nine_tail_reward.dart';
import '../../white_dragon.dart';

/// 白龙活动的一次性奖励（**九尾奖励**；名字随职业变）。
///
/// * 🟢 **可执行** —— 有 `status==2` 的一次性奖励（后缀「可领 N 条」）；
/// * 🟡 **待完成** —— 只剩 `status==1`（任务还没做完，后缀「任务进行中」）；
/// * 🔵 **已完成** —— 已解锁的那些全领了（高级列未解锁不算没领）；
/// * 🔴 **不可执行** —— `info.whiteDragon.expiredTime` 已过 →「活动已结束」。
/// * **详情** —— 按官方 3 个页签分组（当前等级 / 主线星数 / 战力），逐条
///   「描述 · 奖励 → 已领 / 可领 / 进行中 / 未解锁」；高级列未解锁标「高级未解锁」。
///
/// **不猜**：缺 `WhiteDragonTask` / `info.whiteDragon` → 不表态。
class NineTailRewardRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final expired = whiteDragonExpired(ctx.whiteDragon, ctx.serverTime);
    return expired == true ? '活动已结束' : null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final rows = nineTailRewardRows(ctx);
    if (rows.isEmpty) return false;
    final superOn = nineTailSuperUnlocked(ctx);
    final unlocked = rows.where((r) => r.taskClass == 84 || superOn);
    if (unlocked.any((r) => nineTailStatus(ctx, r) == 2)) return false;
    if (unlocked.any((r) => nineTailStatus(ctx, r) == 1)) return false;
    return unlocked.any((r) => nineTailStatus(ctx, r) == 3) &&
        unlocked.every((r) => nineTailStatus(ctx, r) == 3);
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final rows = nineTailRewardRows(ctx);
    if (rows.isEmpty) return null;
    if (nineTailClaimableIds(ctx).isNotEmpty) return null;
    if (rows.any((r) => nineTailStatus(ctx, r) == 1)) return '任务进行中';
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final n = nineTailClaimableIds(ctx).length;
    return n > 0 ? '可领 $n 条' : null;
  }

  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) =>
      nineTailRewardRows(ctx).isNotEmpty;

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final rows = nineTailRewardRows(ctx);
    if (rows.isEmpty) return null;
    final rewards = ctx.tables?.call('Reward');
    final superOn = nineTailSuperUnlocked(ctx);

    final groups = <DetailGroup>[];
    for (final tab in const <int>[1, 2, 3]) {
      final tabRows = <DetailRow>[];
      for (final r in rows) {
        if (r.tabLabel != tab) continue;
        final st = nineTailStatus(ctx, r);
        final desc = _label(r.row);
        final reward = rewardTextById(
          rewards,
          r.row['rewardId'],
          itemName: ctx.itemName,
          tables: ctx.tables,
        );
        final label = reward == null ? desc : '$desc · $reward';
        final String state;
        final DetailTone tone;
        if (st == 3) {
          state = '已领';
          tone = DetailTone.done;
        } else if (r.taskClass == 85 && !superOn) {
          // 高级列未解锁：服务端就算给了 status 也领不到 —— 先说清「没解锁」。
          state = '高级未解锁';
          tone = DetailTone.plain;
        } else if (st == 2) {
          state = '可领';
          tone = DetailTone.claimable;
        } else if (st == 1) {
          state = '进行中';
          tone = DetailTone.plain;
        } else {
          state = '未解锁';
          tone = DetailTone.plain;
        }
        tabRows.add(DetailRow(label, state, tone));
      }
      if (tabRows.isNotEmpty) {
        groups.add(DetailGroup(nineTailTabName(tab), tabRows));
      }
    }
    if (groups.isEmpty) return null;

    final visible = rows.where((r) => r.taskClass == 84 || superOn);
    final claimed = visible.where((r) => nineTailStatus(ctx, r) == 3).length;
    final name = nineTailRewardTitle(ctx) ?? '九尾奖励';
    final ms = whiteDragonExpiredMs(ctx.whiteDragon);
    final end = ms == null
        ? ''
        : ' · 至 ${_fmtDate(DateTime.fromMillisecondsSinceEpoch(ms))}';
    return TaskDetail(
      groups,
      summary: '$name$end · 已领 $claimed/${visible.length} 条',
    );
  }

  /// 卡片标题覆写 = 当前活动「奖励」页签名（如「九尾奖励」；职业不同名字不同）。
  @override
  String? displayTitle(DailyContext ctx, DailyTaskInfo task) =>
      nineTailRewardTitle(ctx);
}

/// 配置行的简洁描述（`describe` 优先，其次 `name`）；都没有 → id 原样（不编）。
String _label(Map row) {
  for (final k in const <String>['describe', 'name']) {
    final s = '${row[k] ?? ''}'.trim();
    if (s.isNotEmpty && s != 'null') return s;
  }
  final id = asInt(row['id']);
  return id > 0 ? '$id' : '奖励';
}

/// `yyyy-MM-dd`（结束时间文案用）。
String _fmtDate(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

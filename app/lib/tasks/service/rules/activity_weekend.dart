import '../../../core/util.dart';
import '../../daily_task.dart';
import '../../reward_text.dart';
import '../../weekend_online.dart';
import 'activity_lookup.dart';

/// 周末在线奖励（`Activity 230`）。**两条任务共用这条规则**：`weekend_online_buff`
/// 只管**发 buff 的档**，`weekend_online` 管**其余档**（子集按 `task.type` 现算）。
/// * 有 `status==2` 的档位（含**本地推导**够了的）→ **可执行**，后缀「可领 N 档」；
/// * 领过、且现在没有可领的档 → **已完成**（后缀「今日档位已领完」）；
/// * 一档都不可领、**且是周末** → **待完成（黄）**：给确定的数字 ——
///   时间档给「在线还差 N 分钟」（`targetNum − 推导进度`），只剩累计档时给「还差 N 档」；
///   非周末交给 `weekendOnly` 报「仅周末开放」（不可执行）。
///   2026-10-15 用户拍板：这是「还没做完」（挂满时长就能领），改成第 4 态，不再报不可执行。
/// * **详情**：该子集逐档 `在线 N 分钟 · 该档奖励 → 已领 / 可领 / 还差 N 分钟`。
///
/// 进度一律走**唯一模型** `service/online_progress.dart`（镜像里的进度快照 + 服务器
/// 时间本地推导）—— 与官方 `OnlineTaskCmd` 的本地倒计时同源，**不轮询服务器**。
class WeekendOnlineRule extends ExecutabilityRule {
  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    // 活动窗门（**防御性**）：活动已结束 / 还没开始 = 玩法不存在，再报
    // 「还差 N 分钟」会误导用户以为今天还能挂时长。判据复用 `ActivityOpenRule`
    // 那套（`currentActivity` + `ActivityEntry.inDateWindow`，
    // `domain/function_open.dart:78`），**不自己解析时间串**；catalog 拿不到
    // 活动行 → 不拦（照 `ActivityOpenRule` 现有写法，不猜口径）。
    // **防御性说明**：现网 `Activity.json` 230 行 end=2119/6/30-23:59:59
    // （100 年哨兵 = 常驻），官方 `AOnlineRewardMediator.as:65-73` 对 230 也无
    // 日期判据 → 现网数据下这道门不可达；防的是以后表被改成短期活动。
    // `weekDay` 不在这里判 —— 那是 `weekendOnly` 的职责，且非周末时下面本来
    // 就返回 null（两处语义已在 `_isWeekend` 分开）。
    final act = currentActivity(ctx.catalog, task);
    if (act != null && !act.inDateWindow(ctx.serverTime)) return null;
    if (isCompleted(ctx, task)) return null;
    final tiers = _tiers(ctx, task);
    if (tiers == null) return null;
    final ids = weekendOnlineClaimableIds(
      tiers,
      ctx.questMap,
      ctx.progressSnaps,
      ctx.serverTime,
      allTiers: _allTiers(ctx),
    );
    if (ids.isNotEmpty) return null;
    // 0 可领：非周末让 `weekendOnly` 报「仅周末开放」，这里不重复表态。
    if (!_isWeekend(ctx, task)) return null;
    final gap = weekendOnlineNearestGapMinutes(
      tiers,
      ctx.questMap,
      ctx.progressSnaps,
      ctx.serverTime,
    );
    if (gap != null) return '还差 $gap 分钟';
    // 时间档都算不出差（如只剩累计档）→ 用「还差 N 档」这个确定数字。
    final remain = weekendOnlineCumulativeRemaining(tiers, ctx.questMap);
    return remain == null ? null : '还差 $remain 档';
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final tiers = _tiers(ctx, task);
    if (tiers == null) return false;
    return weekendOnlineCompleted(
      tiers,
      ctx.questMap,
      ctx.progressSnaps,
      ctx.serverTime,
      // 累计档（累计领 5 档）要拿全集算；能领 → 不算完成。
      allTiers: _allTiers(ctx),
    );
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final tiers = _tiers(ctx, task);
    if (tiers == null) return null;
    final allTiers = _allTiers(ctx);
    final ids = weekendOnlineClaimableIds(
      tiers,
      ctx.questMap,
      ctx.progressSnaps,
      ctx.serverTime,
      allTiers: allTiers,
    );
    if (ids.isEmpty) return null;
    // 一趟能拿全（时间档全可领、buff 已领、累计档未领）→ 数字 +1，
    // 把领完时间档后才出现的累计档提前算进提示。
    var n = ids.length;
    if (allTiers != null &&
        weekendOnlineAllClaimableNow(tiers, ids, allTiers, ctx.questMap)) {
      n += 1;
    }
    return '可领 $n 档';
  }

  @override
  DateTime? nextCheckAt(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final tiers = _tiers(ctx, task);
    if (tiers == null || tiers.isEmpty) return null;
    return weekendOnlineNextCheckAt(
      tiers,
      ctx.questMap,
      ctx.progressSnaps,
      ctx.serverTime,
    );
  }

  /// 有 ⓘ 详情 = 不是 buff 档、`OnlineReward` 表是 Map、且该任务的档位非空。
  /// 与 [fullDetail] 的 null 条件等价。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) {
    // buff 是登录即领的单档，不展示逐档进度（同 `fullDetail` 的排除）。
    if (task.type == 'weekend_online_buff') return false;
    final table = ctx.tables?.call('OnlineReward');
    if (table is! Map) return false;
    final tiers = _tiers(ctx, task);
    return tiers != null && tiers.isNotEmpty;
  }

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    // buff 是登录即领的单档，不需要再展示逐档进度；行尾也不再出现详情图标。
    if (task.type == 'weekend_online_buff') return null;
    final table = ctx.tables?.call('OnlineReward');
    final tiers = _tiers(ctx, task);
    if (table is! Map || tiers == null || tiers.isEmpty) return null;
    final rewards = ctx.tables?.call('Reward');
    final rows = <DetailRow>[];
    var claimed = 0;
    final cum = weekendOnlineCumulativeClaimable(
      _allTiers(ctx) ?? tiers,
      ctx.questMap,
    );
    for (final t in tiers) {
      final st = weekendOnlineTierStatus(
        t,
        ctx.questMap,
        ctx.progressSnaps,
        ctx.serverTime,
        cumulativeClaimable: cum,
      );
      final base = t.describe.isEmpty ? '第 ${t.id - 960000} 档' : t.describe;
      // 该档奖励内容（`OnlineReward[id].rewardId` → `Reward[id]`）；缺则只给门槛。
      final cfg = table['${t.id}'];
      final reward = cfg is Map
          ? rewardTextById(
              rewards,
              cfg['rewardId'],
              itemName: ctx.itemName,
              tables: ctx.tables,
            )
          : null;
      final label = reward == null ? base : '$base · $reward';
      final String value;
      final DetailTone tone;
      if (st == 3) {
        value = '已领';
        tone = DetailTone.done;
        claimed++;
      } else if (st == 2) {
        value = '可领';
        tone = DetailTone.claimable;
      } else {
        final gap = weekendOnlineTierGapMinutes(
          t,
          ctx.questMap,
          ctx.progressSnaps,
          ctx.serverTime,
        );
        if (gap != null && gap > 0) {
          value = '还差 $gap 分钟';
          tone = DetailTone.gap;
        } else {
          value = '未达成';
          tone = DetailTone.plain;
        }
      }
      rows.add(DetailRow(label, value, tone));
    }
    return TaskDetail(<DetailGroup>[
      DetailGroup('在线奖励', rows),
    ], summary: '已领 $claimed/${tiers.length} 档');
  }

  /// **全部**在线奖励档位（含 buff 档）：判「累计领 5 档」时必须看全集。
  /// 缺表 → null。
  List<WeekendOnlineTier>? _allTiers(DailyContext ctx) {
    final table = ctx.tables?.call('OnlineReward');
    if (table is! Map) return null;
    return weekendOnlineTiers(table);
  }

  /// 该任务对应的档位子集（buff 任务 → 发 buff 的档；其余 → 其余档）。
  /// 缺 `OnlineReward` 表 → null（**不表态**，不猜）。
  List<WeekendOnlineTier>? _tiers(DailyContext ctx, DailyTaskInfo task) {
    final table = ctx.tables?.call('OnlineReward');
    if (table is! Map) return null;
    return weekendOnlineTiersOf(
      ctx.tables,
      table,
      buff: task.type == 'weekend_online_buff',
    );
  }

  /// 现在是不是该活动的开放日（读 Activity 表的 `weekDay`，与 `weekendOnly` 同源）。
  /// 认不出（没声明 activityId / 表没加载 / weekDay 空）→ **当作开放**（不因此少表态）。
  bool _isWeekend(DailyContext ctx, DailyTaskInfo task) {
    final id = task.activityId;
    if (id == null) return true;
    final act = ctx.catalog.getActivity(id);
    if (act == null) return true;
    // 宽容解析（与 `ActivityEntry.isActive` 共用一处实现，防两套解析口径）。
    final days = parseWeekDays(act.weekDay);
    if (days.isEmpty) return true;
    return days.contains(ctx.serverTime.weekday % 7);
  }
}

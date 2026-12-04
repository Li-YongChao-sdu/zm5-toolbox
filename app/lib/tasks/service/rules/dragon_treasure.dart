import '../../../core/util.dart';
import '../../../domain/function_open.dart';
import '../../daily_task.dart';
import '../../dragon_treasure.dart';
import '../../reward_text.dart';
import 'activity_lookup.dart';

/// 龙宫寻宝（`Activity 2044`）的可执行性规则（按领域归位，本目录 `lib/tasks/service/rules/`）。
///
/// 六面（`docs/TASK-FACES.md`）：
/// * 🟢 **可执行** —— 有寻宝骰子 → 后缀「{道具名} N 个」（道具名从配置读，见
///   `dragonDiceName`）；只剩可领奖励（骰子 0 个）→ 后缀走任务声明的「有可领奖励」；
/// * 🔵 **已完成** —— 寻宝骰子用尽、没有待领、且今天确实动过（有已领/进行中的龙宫任务）
///   → 「今日已领」；
/// * 🔴 **不可执行** —— 活动已结束 / 活动未开放 / 仅周末开放（按 Activity 表区分）；
///   整表配置加载失败 → 「活动配置加载失败」；没有寻宝骰子且无可领 →「没有{道具名}」；
/// * **详情**（ⓘ）—— 龙宫任务（`taskClass==91`）逐条一行：任务**简洁描述**
///   （`DragonTreasureTask[id].describe`/`name`，别再只显示编号）+ **奖励内容**
///   （该行 `rewardId` → `Reward[id]` 展开成「道具名×N」）+ 状态（已领 / 可领 / 进行中）。
///   （**刷图频率不再放详情**：用户拍板 —— 写进任务**补充说明** `description`。）
///
/// **不猜**：拿不到骰子数量（`ctx.bagCount` 为 null）就不表态；拿不到 quest 就不给详情。
class DragonTreasureRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final problem = _activityProblem(ctx, task);
    if (problem != null) return problem;
    if (isCompleted(ctx, task)) return null;
    final dice = _dice(ctx);
    final hasClaimable = dragonClaimableIds(ctx.questMap).isNotEmpty;
    if (dice != null && dice <= 0 && !hasClaimable) {
      return '没有${dragonDiceName(ctx.itemName)}';
    }
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    // 活动已结束 / 未开放 / 周末未到 / 配置加载失败 → 今天根本不是「已完成」，
    // 交给 check 报活动原因（引擎也会让活动原因压过完成态）。
    if (_activityProblem(ctx, task) != null) return false;
    final dice = _dice(ctx);
    if (dice == null || dice > 0) return false;
    final quests = dragonQuests(ctx.questMap);
    if (quests.any((q) => q.status == 2)) return false; // 还有待领 → 不能叫「已完成」
    // 今天确实动过（掷过骰：有进行中；领过奖：有已领）才算「走完 / 领完」。
    return quests.any((q) => q.status == 3 || q.status == 1);
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    // 用户 2026-10-19 拍板：完成态统一说「今日已领」（不再分「领完」/「走完」两套说法）。
    if (isCompleted(ctx, task)) return '今日已领';
    final dice = _dice(ctx);
    return (dice != null && dice > 0)
        ? '${dragonDiceName(ctx.itemName)} $dice 个'
        : null;
  }

  /// 有 ⓘ 详情 = 拿得到龙宫任务（非空），与 [fullDetail] 的 null 条件等价。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) =>
      dragonQuests(ctx.questMap).isNotEmpty;

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final quests = dragonQuests(ctx.questMap);
    if (quests.isEmpty) return null;
    final config = ctx.tables?.call('DragonTreasureTask');
    final rewards = ctx.tables?.call('Reward');
    final rows = <DetailRow>[];
    var claimable = 0;
    for (final q in quests) {
      final (String value, DetailTone tone) = switch (q.status) {
        3 => ('已领', DetailTone.done),
        2 => ('可领', DetailTone.claimable),
        1 => ('进行中', DetailTone.plain),
        _ => ('未开始', DetailTone.plain),
      };
      if (q.status == 2) claimable++;
      // 每行 = 任务**简洁描述**（配置表 `describe`/`name`，别再只显示编号）+ 奖励内容。
      final cfg = dragonTaskRow(config, q.id);
      final desc = dragonTaskDescribe(cfg) ?? '${q.id}';
      final reward = cfg == null
          ? null
          : rewardTextById(rewards, cfg['rewardId'],
              itemName: ctx.itemName, tables: ctx.tables);
      rows.add(
        DetailRow(reward == null ? desc : '$desc · $reward', value, tone),
      );
    }
    return TaskDetail(
      <DetailGroup>[
        DetailGroup('龙宫任务', rows),
      ],
      summary: '可领 $claimable 条',
    );
  }

  /// 背包里的寻宝骰子数量（`info.bag.item[101048051].count`）；拿不到 → null（不猜）。
  int? _dice(DailyContext ctx) => ctx.counterOf()('$kDragonDiceItemId');

  /// 活动不能执行的原因（读 Activity 表，与 `activityOpen` 同源）。
  ///
  /// 认不出活动行 → null（官方 `_loc5_` 为 null 时不改判定，不编原因）；
  /// 整表加载失败 → 配置原因（fail-closed），本任务别在没配置时乱跑。
  String? _activityProblem(DailyContext ctx, DailyTaskInfo task) {
    if (configLoadFailed(ctx.catalog)) return '活动配置加载失败';
    // 按 `functionOpenName=game45` 现取当期活动 id（返场可能换新 id / 新名字），
    // 不再依赖任务文件里写死的 2044。
    final act = currentActivity(ctx.catalog, task);
    if (act == null) return null;
    if (act.endedAt(ctx.serverTime)) return '活动已结束';
    if (!act.inDateWindow(ctx.serverTime)) return '活动未开放';
    if (!act.isOpenWeekday(ctx.serverTime)) return '仅周末开放';
    return null;
  }
}

/// 龙宫任务配置行 `DragonTreasureTask[id]`：先按键取，取不到再按行内 `id` 匹配
/// （表键如 `9110285` 与行内 `id` 如 `4555149` **不是一回事**，见 `dragon_treasure.dart`
/// 文件头与 `nextTaskId` 链）。表 / 行缺 → null（不猜）。
Map? dragonTaskRow(Object? table, int id) {
  if (table is! Map) return null;
  final direct = table['$id'];
  if (direct is Map) return direct;
  for (final v in table.values) {
    if (v is Map && asInt(v['id']) == id) return v;
  }
  return null;
}

/// 龙宫任务的**简洁描述**（官方 `describe` 优先，其次 `name`；都没有 → null）。
String? dragonTaskDescribe(Object? cfg) {
  if (cfg is! Map) return null;
  for (final k in const ['describe', 'name']) {
    final s = '${cfg[k] ?? ''}'.trim();
    if (s.isNotEmpty && s != 'null') return s;
  }
  return null;
}

import '../../../core/util.dart';
import '../../daily_task.dart';
import '../../reward_text.dart';
import '../../white_dragon.dart';
import 'activity_common.dart';

/// 新手养成（`whiteDragonTask`）—— **只看每日那一批**
/// （`WhiteDragonTask` 里 `taskClass==84 && resetType==1`，共 8 条；一次性任务不进状态/详情）：
/// * 🟢 **可执行** —— 每日任务里有 `status==2`（后缀「有 N 条可领」）；
/// * 🟡 **待完成** —— 每日任务只剩 `status==1`（还没做完），且一时没有可领的
///   （后缀「今日任务进行中」）；
/// * 🔵 **已完成** —— 每日任务全 `status==3`（后缀「今日已领」）；
/// * 🔴 **不可执行** —— `serverTime > whiteDragon.expiredTime` →「新手活动已结束」。
/// * **详情**（ⓘ）—— 活动名（**按 `activityId` 自动判定的职业变体**）+ 结束时间；
///   逐条**每日**任务（描述 + 奖励 + 状态）。
///
/// **不猜**：拿不到 `info.whiteDragon` / `WhiteDragonTask`（认不出每日那批）→ 不表态。
class WhiteDragonRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final expired = whiteDragonExpired(ctx.whiteDragon, ctx.serverTime);
    return expired == true ? '新手活动已结束' : null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final qs = whiteDragonDailyQuests(ctx);
    if (qs.isEmpty) return false; // 认不出每日那批 → 判不了
    return qs.every((q) => q.status == 3);
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    // 与 `check` 同一道过期门（同一来源 `whiteDragonExpired`，P4 单一来源）：
    // 活动已结束 = 玩法不存在，再报「今日进行中」会误导用户以为今天还能做。
    // 过期判据本身是官方口径：`ToolProxy.as:436-440` 把 `showUnderTime` 写进存档
    // `whiteDragon.expiredTime`（毫秒）。
    if (whiteDragonExpired(ctx.whiteDragon, ctx.serverTime) == true) {
      return null;
    }
    if (isCompleted(ctx, task)) return null;
    final qs = whiteDragonDailyQuests(ctx);
    if (qs.isEmpty) return null;
    if (qs.any((q) => q.status == 2)) return null; // 还有得领 → 可执行
    if (qs.any((q) => q.status == 1)) return '今日进行中';
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null; // 完成态走后缀「今日已领」
    final n = whiteDragonDailyQuests(ctx).where((q) => q.status == 2).length;
    return n > 0 ? '可领 $n 条' : null;
  }

  /// 下一次检查（服务器时间）—— 与后台触发声明 `WhiteDragonTrigger.nextAt`
  /// **同一个来源**（`whiteDragonNextCheckAt`），两处不会漂。
  @override
  DateTime? nextCheckAt(DailyContext ctx, DailyTaskInfo task) =>
      whiteDragonNextCheckAt(ctx);

  /// 有 ⓘ 详情 = 存档有 `whiteDragon`，且认得出每日那批任务（非空）。
  /// 与 [fullDetail] 的 null 条件等价。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) =>
      ctx.whiteDragon is Map && whiteDragonDailyQuests(ctx).isNotEmpty;

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    final wd = ctx.whiteDragon;
    if (wd is! Map) return null;
    final qs = whiteDragonDailyQuests(ctx);
    if (qs.isEmpty) return null;
    final name = _wdName(ctx) ?? '新手养成';
    final table = ctx.tables?.call('WhiteDragonTask');
    final rewards = ctx.tables?.call('Reward');
    final rows = <DetailRow>[];
    for (final q in qs) {
      final cfg = _wdtRow(table, q.id);
      final desc = _wdtDescribe(cfg) ?? '${q.id}';
      final reward = cfg == null
          ? null
          : rewardTextById(
              rewards,
              cfg['rewardId'],
              itemName: ctx.itemName,
              tables: ctx.tables,
            );
      rows.add(
        DetailRow(
          reward == null ? desc : '$desc · $reward',
          activityStatusText(q.status),
          activityStatusTone(q.status),
        ),
      );
    }
    final ms = whiteDragonExpiredMs(wd);
    final end = ms == null
        ? ''
        : ' · 至 ${_fmtDate(DateTime.fromMillisecondsSinceEpoch(ms))}';
    return TaskDetail(<DetailGroup>[
      DetailGroup('新手任务', rows),
    ], summary: '$name$end');
  }

  /// **卡片标题覆写 = 职业变体活动名**（如孙悟空号显示「斗战胜佛」）。
  ///
  /// 用户 2026-10-16：任务一直只显示通用名「新手养成」。标题是静态的
  /// `TaskInfo.title`，所以这里按 `info.whiteDragon.activityId` 现算一个覆写名给 UI 用；
  /// 算不出 → null（**不猜**，UI 退回「新手养成」）。
  @override
  String? displayTitle(DailyContext ctx, DailyTaskInfo task) => _wdName(ctx);

  /// 活动名（职业变体）：`Activity[activityId].name` → `WhiteDragonHelper[].titleName` → null。
  /// `activityId` **按值匹配** `WhiteDragonHelper` 行（不按行序号，九尾是 1858）。
  String? _wdName(DailyContext ctx) {
    final wd = ctx.whiteDragon;
    if (wd is! Map) return null;
    final actId = whiteDragonActivityId(wd);
    final act = actId == null ? null : ctx.catalog.getActivity(actId);
    final helper = whiteDragonHelperRow(
      ctx.tables?.call('WhiteDragonHelper'),
      actId ?? -1,
    );
    return act?.name ?? _wdHelperTitle(helper);
  }
}

/// `WhiteDragonHelper` 行的 `titleName`（职业名，取 `;` 分段第一段）；认不出 → null。
String? _wdHelperTitle(Map? helper) {
  if (helper == null) return null;
  final t = '${helper['titleName'] ?? ''}'.split(';').first.trim();
  return (t.isEmpty || t == 'null') ? null : t;
}

/// `WhiteDragonTask` 行：先按键取，取不到再按行内 `id` 匹配
/// （表键 `8440201` 与行内 `id` `4220041` **不是一回事**）。表 / 行缺 → null（不猜）。
Map? _wdtRow(Object? table, int id) {
  if (table is! Map) return null;
  final direct = table['$id'];
  if (direct is Map) return direct;
  for (final v in table.values) {
    if (v is Map && asInt(v['id']) == id) return v;
  }
  return null;
}

/// 新手任务的**简洁描述**（官方 `describe` 优先，其次 `name`）；都没有 → null。
String? _wdtDescribe(Object? cfg) {
  if (cfg is! Map) return null;
  for (final k in const <String>['describe', 'name']) {
    final s = '${cfg[k] ?? ''}'.trim();
    if (s.isNotEmpty && s != 'null') return s;
  }
  return null;
}

/// `yyyy-MM-dd`（结束时间文案用）。
String _fmtDate(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

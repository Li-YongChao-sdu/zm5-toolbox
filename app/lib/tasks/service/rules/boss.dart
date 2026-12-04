import '../../activity_boss.dart';
import '../../daily_task.dart';

/// 活动 boss（挑战魔龙 / GM切磋 / 挑战GM / 快速养成·挑战）的**六面判据**。
///
/// 只做三件本地判得了的事（**不猜官方没有的读取**）：
/// * **次数**：整组共享剩余（`DungeonHelper` 首关 `Dungeon.dailyCountMax` − 已刷；
///   官方 `ItemVoManager.getDungeonHelperNumRemain:970-994`）。全组都打满 → 已完成。
/// * **战力**：官方客户端本地门槛 `Dungeon[mid].powerMin2`
///   （`FightPowerManager.checkFightPowerById:89-98`）——按当前「挑战噩梦」选择判。
///   ⚠️ 真服 2026-10-18 探针实测：**服务端也卡**（噩梦关返回 `500 战力不足750000`），
///   所以本地判不足就**不该发包**（与客户端一致：本地不过就直接 return，不发 `canEnterCopy`）。
/// * **活动窗**：本地**判不了** —— `Activity` 表里同名活动有多条历史行、且魔龙这类
///   时间窗早就过了服务端却仍放行（探针实证）。故这里**不表态**，交给任务进本前的
///   `canEnterCopy` 如实报服务端的原因（`活动已经结束` / `战力不足…`）。
class ActivityBossRule extends ExecutabilityRule {
  ActivityBossRule();

  /// 这个任务涉及哪几组 `DungeonHelper.type`：固定表（魔龙 7 / GM切磋 20）或
  /// 「快速养成」当周 `SpeedDevelop.dungeonHelperType`。读不到 → 空（不表态）。
  List<int> _types(DailyContext ctx, DailyTaskInfo task) {
    final fixed = kActivityBossHelperTypes[task.type];
    if (fixed != null) return <int>[fixed];
    if (task.type == 'speed_grow_boss') return speedGrowBossTypes(ctx.tables);
    return const <int>[];
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final types = _types(ctx, task);
    if (types.isEmpty) return false;
    if (_allSelectedFreeExhausted(ctx, types)) {
      return true;
    }
    for (final t in types) {
      final r = activityBossRemain(ctx.tables, ctx.dungeonDaily, t);
      if (r == null || r > 0) return false;
    }
    return true;
  }

  /// 这一步实际会进的那一关（选噩梦但战力不够 → 自动改打普通）。
  ({int mid, bool fellBack}) _effective(DailyContext ctx, int type) =>
      activityBossEffectiveMid(
        ctx.tables,
        ctx.power,
        activityBossPairMids(ctx.tables, type),
        ctx.stepParams['nightmare'] == true,
      );

  /// 任务选中的每个 boss 组是否都已被服务端确认“免费次数用完”。
  ///
  /// 本地 `dungeonDaily` 可能还没刷新；只要本次运行真的收到过 `canEnterCopy 500
  /// 次数已用完`，UI 就不该继续显示可执行（freeOnly 下再进就是点券兜底）。
  bool _allSelectedFreeExhausted(DailyContext ctx, List<int> types) {
    var any = false;
    for (final t in types) {
      final mid = _effective(ctx, t).mid;
      if (mid <= 0) return false;
      any = true;
      if (!ctx.freeExhaustedMids.contains(mid)) return false;
    }
    return any;
  }

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final types = _types(ctx, task);
    if (types.isEmpty) return null; // 配置读不到 → 不拦（交给任务自己如实失败）
    var anyRemain = false;
    for (final t in types) {
      final remain = activityBossRemain(ctx.tables, ctx.dungeonDaily, t);
      if (remain == null) return null;
      if (remain > 0) anyRemain = true;
    }
    if (!anyRemain) return '今日次数已用尽';
    if (_allSelectedFreeExhausted(ctx, types)) {
      return '今日免费次数已用完';
    }
    for (final t in types) {
      final mid = _effective(ctx, t).mid;
      final reason = activityBossPowerReason(ctx.tables, ctx.power, mid);
      if (reason.isNotEmpty) return reason;
    }
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final types = _types(ctx, task);
    if (types.isEmpty) return null;
    if (_allSelectedFreeExhausted(ctx, types)) {
      return '剩余 0 次';
    }
    var sum = 0;
    var fellBack = false;
    for (final t in types) {
      final r = activityBossRemain(ctx.tables, ctx.dungeonDaily, t);
      if (r == null) return null; // 有一组判不了 → 整体不表态
      sum += r;
      fellBack = fellBack || _effective(ctx, t).fellBack;
    }
    return fellBack ? '剩余 $sum 次 · 噩梦战力不足，改打普通' : '剩余 $sum 次';
  }

  /// 有 ⓘ 详情 = 不在「不做详情」的三条任务里，且任务对应的 boss 组里
  /// 至少能选出一个 mid（与 [fullDetail] 的 `activityBossPickMid(...) > 0` 同判据）。
  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) {
    // 魔龙 / GM切磋 / 挑战GM / 挑战刑天 / 挑战牛魔：用户要求去掉详情。
    if (task.type == 'challenge_mo_long' ||
        task.type == 'gm_spar' ||
        task.type == 'challenge_gm' ||
        task.type == 'challenge_xing_tian' ||
        task.type == 'challenge_bull_king') {
      return false;
    }
    final types = _types(ctx, task);
    if (types.isEmpty) return false;
    for (final t in types) {
      if (_effective(ctx, t).mid > 0) return true;
    }
    return false;
  }

  /// **详情**（ⓘ）—— 按任务区分（用户 2026-10-18 拍板）：
  ///
  /// * 「挑战魔龙」「GM切磋」→ **不做详情**（返回 null，UI 不显示 ⓘ）；
  /// * 「快速养成·挑战」→ **只留本轮 boss 名 + 今日剩余次数**（本轮时间 / 难度 / 掉落都不要）。
  ///
  /// 认不出（配置缺 / 组为空）→ null（**不猜**）。
  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) {
    // 魔龙 / GM切磋 / 挑战GM / 挑战刑天 / 挑战牛魔：用户要求去掉详情。
    if (task.type == 'challenge_mo_long' ||
        task.type == 'gm_spar' ||
        task.type == 'challenge_gm' ||
        task.type == 'challenge_xing_tian' ||
        task.type == 'challenge_bull_king') {
      return null;
    }

    final types = _types(ctx, task);
    if (types.isEmpty) return null;
    final bossRows = <DetailRow>[];
    for (final t in types) {
      final effective = _effective(ctx, t);
      final mid = effective.mid;
      if (mid <= 0) continue;
      final base = activityBossLevelName(ctx.tables, mid) ?? '当前 boss';
      final name = effective.fellBack ? '$base（噩梦战力不足，改打普通）' : base;
      final remain = activityBossRemain(ctx.tables, ctx.dungeonDaily, t);
      bossRows.add(DetailRow(
        name,
        remain == null ? '不限次' : '剩余 $remain 次',
        (remain == null || remain > 0) ? DetailTone.claimable : DetailTone.plain,
      ));
    }
    if (bossRows.isEmpty) return null;
    return TaskDetail(<DetailGroup>[DetailGroup('当前 boss', bossRows)]);
  }
}

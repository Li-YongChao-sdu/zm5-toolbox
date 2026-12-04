/// 「已完成」判据表 —— 取代 `AlreadyCompletedRule` 里的硬编码 `switch`。
///
/// 每条判据 = 「在 [CheckScope] 里，匹配 [CompletedCheck.key] 的值满足 [CompletedCheck.op]」。
/// 加新任务通常**只加一行**，不改判定代码（`docs/archive/DAILY-PLAN.md` §4.3）。
library;

import '../../core/util.dart';
import '../../tasks/daily_task.dart';

/// 判据作用域（对应 `DailyContext` 上的字段）。
enum CheckScope {
  /// `everyDaySetting`（当日计数，官方 `EveryDaySetting`）。
  everyDay,

  /// `everyWeekSetting`（周计数，官方 `EveryWeekSetting`）。
  everyWeek,

  /// `league`（官方 `UnionManager`，联盟捐献 `leagueDevote`）。
  league,

  /// 进档补拉的面板事实（官方 `CMD_START_REQUEST_DATA`，见 `panel_facts.dart`）。
  panel,

  /// `quest` 状态（3 = 已领，官方 `TaskProxy.stateGetReward`）。
  quest,
}

/// 比较方式。
enum CheckOp {
  /// 值 ≥ [CompletedCheck.value]（计数类，默认）。
  atLeast,

  /// 值 == 0（「没有可领的」类，如无邮件）。
  isZero,
}

/// 一条判据。
class CompletedCheck {
  const CompletedCheck(
    this.scope,
    this.key, {
    this.op = CheckOp.atLeast,
    this.value = 1,
  });

  final CheckScope scope;

  /// 键名；`null` = **任意键**（如 `{devoteId: 次数}` 的字典）。
  final String? key;

  final CheckOp op;
  final int value;
}

/// `type → 判据列表`（**任一命中即已完成**）。
const Map<String, List<CompletedCheck>> kCompletedChecks =
    <String, List<CompletedCheck>>{
  // 联盟捐献是**周**计数：`EveryWeekSetting.devote` = `{devoteId: 已捐次数}`
  // （官方 `UnionProxy.devoteBack` → `EveryWeekSetting.initData`）；
  // `UnionManager.leagueDevote`（entry/回包 `self.leagueDevote`）同源。
  'union_devote': <CompletedCheck>[
    CompletedCheck(CheckScope.everyWeek, 'devote'),
    // `ctx.leagueDevote` 本身就是 `{devoteId: 已捐次数}`（官方 `self.leagueDevote`）。
    CompletedCheck(CheckScope.league, null),
    CompletedCheck(CheckScope.everyDay, 'leagueDevote'),
  ],
  // 师徒学艺：官方 `EveryDaySetting.personFreeLearnNum / personPayLearnNum`
  // （免费/付费学艺次数，任一 ≥ 1 即算做过）。
  'apprentice_data': <CompletedCheck>[
    CompletedCheck(CheckScope.everyDay, 'personFreeLearnNum'),
    CompletedCheck(CheckScope.everyDay, 'personPayLearnNum'),
  ],
  // 师徒授课：官方 `EveryDaySetting.giveLessonCnt`（今日已授课次数；`TSManager.as:399`）。
  // 注意 **不是** `teachFreeNum`（那是教师节玩法，`TeacherDayModule.as:58`）。
  'apprentice_lesson': <CompletedCheck>[
    CompletedCheck(CheckScope.everyDay, 'giveLessonCnt'),
  ],
};

/// `type → questId`（`status == 3` 即已领）。
const Map<String, int> kCompletedQuestIds = <String, int>{
  'quest_commit': 1001,
  'quest_daily_reward': 1002,
  'signin_daily': 2001,
};

/// 任务是否今日已完成。
bool isDailyCompleted(DailyContext ctx, String type) {
  for (final check in kCompletedChecks[type] ?? const <CompletedCheck>[]) {
    if (_hit(ctx, check)) return true;
  }
  final qid = kCompletedQuestIds[type];
  if (qid != null) return asInt(ctx.questMap[qid]?['status']) == 3;
  return false;
}

/// 单条判据是否命中 —— **对测试开放**（`_hit` 是私有的，用它才验得了
/// 「缺键不算命中」这类口径；不暴露任何新能力，只是把同一处判定开个只读口子）。
bool matchesCompletedCheck(DailyContext ctx, CompletedCheck c) => _hit(ctx, c);

bool _hit(DailyContext ctx, CompletedCheck c) {
  switch (c.scope) {
    case CheckScope.everyDay:
      return _hitMap(ctx.everyDay, c);
    case CheckScope.everyWeek:
      return _hitMap(ctx.everyWeek, c);
    case CheckScope.league:
      final m = ctx.leagueDevote;
      return m is Map ? _hitMap(m, c) : false;
    case CheckScope.panel:
      return _hitPanel(ctx, c);
    case CheckScope.quest:
      final qid = int.tryParse(c.key ?? '');
      return qid != null && asInt(ctx.questMap[qid]?['status']) == 3;
  }
}

bool _hitMap(Map<dynamic, dynamic> m, CompletedCheck c) {
  if (c.key == null) {
    // 任意键（如 `{devoteId: 次数}` 字典）：`atLeast` = 任一 ≥ 阈值；
    // `isZero` = 全为 0（「没有可领的」）。
    final vals = m.values;
    return c.op == CheckOp.isZero
        ? !vals.any((v) => asInt(v) != 0)
        : vals.any((v) => asInt(v) >= c.value);
  }
  // **缺键 = 判不了，不算命中**。旧实现直接 `asInt(null)` → 0，于是
  // `isZero` 判据会把「字段根本没下发」误判成「已完成」（2026-10-15 审计）。
  if (!m.containsKey(c.key)) return false;
  final v = m[c.key];
  if (v is Map) {
    final vals = v.values;
    return c.op == CheckOp.isZero
        ? !vals.any((x) => asInt(x) != 0)
        : vals.any((x) => asInt(x) >= c.value);
  }
  return c.op == CheckOp.isZero ? asInt(v) == 0 : asInt(v) >= c.value;
}

bool _hitPanel(DailyContext ctx, CompletedCheck c) {
  final p = ctx.panel;
  if (p == null) return false;
  final n = switch (c.key) {
    'mailCount' => p.mailCount,
    // 神秘商店的 `count` = **今日已购买次数**（`ShopProxy.as:245`）。
    // 读不到 → -1：既不满足 `isZero`（0）也不满足 `atLeast`（≥1），保持「判不了 = 不命中」。
    'mysteryBoughtCount' => p.mysteryBoughtCount ?? -1,
    _ => -1,
  };
  return c.op == CheckOp.isZero ? n == 0 : n >= c.value;
}

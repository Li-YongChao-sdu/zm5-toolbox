import '../../arena.dart';
import '../../daily_task.dart';

/// 竞技场 / 斗宠大会的可执行性规则（按领域归位，本目录 `lib/tasks/service/rules/`）。
///
/// 这两条只服务 `arena` / `pet_arena` / `arena_apply` / `pet_arena_apply` 四个任务；
/// 同一套算法（星期索引、免费上限、报名时段）都在 [arena.dart] 里，**单处实现**。
///
/// **不做 ⓘ 详情**：用户拍板 —— 报名时段、刷图频率都**不放详情弹层**，而是写进
/// **任务名称旁的补充说明**（`TaskInfo.description`，见各任务文件）。

/// 竞技场 / 斗宠大会「打」：今日免费场次（`Challenge.jjcChallengeNum` 按星期取 − 存档已打）。
/// * 还有剩余 → 可执行（后缀「今日剩余 N 场」）；
/// * 免费场次跑完 → **已完成**（后缀「今日免费场次已打完」）；
/// * **斗宠**另有「上阵阵容」判据：存档 `info.petTeam`（`ArenaLayoutMediator.as:29`
///   落盘的斗宠上阵阵容，见 `archive.dart` 的 `petArenaLineupOf`）**不足 3 只** →
///   **不可执行 ·「斗宠阵容不足 3 只」**（服务端真正开打要求正好 3 只，拒绝文案
///   「请前往布阵界面上阵3只宠物」；24 级只是「能不能上阵」的条件，不由我们判）；
///   读不到（无整档 / `petTeam` 不是数组）→ **判不了就不拦**（不谎报）；
/// * 其余「不可执行」由 `functionUnlock` 表态（功能未开启/等级不足）。
class ArenaFreeRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (!task.type.startsWith('pet')) return null; // 上阵阵容只对斗宠
    if (isCompleted(ctx, task)) return null;
    final lineup = ctx.panel?.petLineupCount;
    // 没进档（拿不到上阵阵容）→ **判不了就不拦**（不谎报不可执行）。
    if (lineup == null) return null;
    if (lineup >= 3) return null;
    final blocked = task.statusCopy?.blocked;
    return (blocked != null && blocked.isNotEmpty) ? blocked : '阵容不足 3 只';
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final s = _state(ctx, task.type);
    // **必须 `used > 0`**：一次都没打过就不能叫「已完成」—— 否则当某天的配置上限为
    // 0（或存档里的已打计数越界，`used > limit` 时 `left` 被夹成 0）时，会把没打过的
    // 账号误标成「已完成 · 今日免费场次已打完」。同族规则（`lotteryFree` /
    // `climbHighFree` / `fuLuShouFree`）都带这条守卫。
    return s != null && s.used > 0 && s.left <= 0;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = _state(ctx, task.type);
    if (s == null || s.left <= 0) return null;
    return '剩余 ${s.left} 场';
  }

  ({int left, int limit, int used})? _state(DailyContext ctx, String type) {
    final pet = type.startsWith('pet');
    // 已打场次来源 = 进档整档（`arenaSettingSource` 单点收口：镜像 / everyWeek 桶）。
    final setting = arenaSettingSource(ctx, pet: pet);
    // **判不了 = 压根没进档**（连 `everyWeekSetting` 桶都没有，如未点「登录」）→ 不表态。
    // 进了档却「本周一次没打过」时，服务端会**省略零值 key**（整块 `arenaSetting` 不下发，
    // 真服整档实录如此）—— 那不是判不了，是**已打 0** → 照常给「剩余 N 场」
    // （用户 2026-10-20：竞技场可执行态要带剩余次数）。
    if (setting == null && ctx.everyWeek.isEmpty) return null;
    return arenaFreeState(
      ctx.tables?.call('Challenge'),
      ctx.serverTime,
      pet: pet,
      setting: setting,
    );
  }
}

/// 竞技场 / 斗宠大会「报名」：
/// * 已报名（`applyForArenaTime > 0` / `applyForPetArenaTime > 0`）→ **已完成**；
/// * 不在报名时段（`ChallengeApply` 折成的本周五 16:00 ~ 本周日 22:00 之外）→ **不可执行**；
/// * 其余 → 可执行。
///
/// 原因文案用任务自己声明的 `statusCopy.blocked`（同 `UnionMemberRule`/`TeacherStudentRule`）。
/// **芯片后缀只留一句短话**（「可报名」/「已报名」/「不在报名时段」）；
/// 「报名时段：周五 16:00 至周日 22:00」写进**任务补充说明**（`description`），**不做 ⓘ 详情**。
class ArenaApplyRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return null;
    final open = arenaApplyOpen(
      ctx.serverTime,
      ctx.tables?.call('ChallengeApply'),
      pet: task.type.startsWith('pet'),
    );
    if (open) return null;
    final blocked = task.statusCopy?.blocked;
    return (blocked != null && blocked.isNotEmpty) ? blocked : '不在报名时段';
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) =>
      task.type.startsWith('pet')
          ? ctx.applyForPetArenaTime > 0
          : ctx.applyForArenaTime > 0;
}

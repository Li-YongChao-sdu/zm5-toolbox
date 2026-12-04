import '../../../domain/function_open.dart';
import '../../daily_task.dart';
import '../completed_rules.dart';
import 'activity_lookup.dart';

/// 引擎内置的**通用门槛规则**（与具体玩法领域无关）。
///
/// 原先挤在 `executability_engine.dart` 里，现按领域归位到本目录
/// （`lib/tasks/service/rules/`，见 `docs/STYLE.md` §1）。引擎只保留四态合成与规则注册。
///
/// 六面里的四态合成由引擎统一做（见 `executability_engine.dart`）：`check` 返回非空
/// = 「不可执行 + 原因」；`pending` 返回非空 = 「待完成 + 后缀」；`isCompleted` =
/// 「已完成」；`inlineDetail` = 后缀那句；`fullDetail` = ⓘ 弹层详情。

/// 仅周末开放规则：对照 Activity 表 weekDay 字段（0=周日, 6=周六）。
///
/// 只负责「日期窗口内、但今天不是开放日」这一种情况；已结束 / 还没开始由
/// [ActivityOpenRule]（或 `FunctionUnlockRule` 的官方活动窗）给，避免同一件事
/// 报两条不同结论（2026-10-19 用户拍板：已结束就只说「活动已结束」）。
class WeekendOnlyRule extends ExecutabilityRule {
  WeekendOnlyRule(this.catalog);
  final FunctionOpenCatalogBase catalog;

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (task.activityId == null && task.functionOpenName == null) return null;
    final act = currentActivity(catalog, task);
    if (act == null) return null;
    // 窗口外（已结束 / 没开始）交给日期窗口规则，不在这里抢答。
    if (!act.inDateWindow(ctx.serverTime)) return null;
    return act.isOpenWeekday(ctx.serverTime) ? null : '仅周末开放';
  }
}

/// 功能解锁规则：对照 FunctionOpen 表（等级/副本/任务/月卡/活动窗）。
///
/// ⚠️ 早退条件必须是「**两样都没有**」：只设了 `activityId`（没设 `functionOpenName`）
/// 的任务，解锁判据里那条**活动时间窗**（官方 `FunctionOpenManager.isOpenByVo` 的
/// `activityId > 0` 分支）就落在本规则里；早退会把它整条丢掉（2026-10-18 修复）。
///
/// 等级取 [DailyContext.effectiveRoleLevel]（存档优先、栏位兜底）—— 以前只读栏位
/// 元数据，会拿一个过期的 `Lv.1` 把九十多级的号判成「等级不足」（2026-11-09 修）。
class FunctionUnlockRule extends ExecutabilityRule {
  FunctionUnlockRule(this.catalog);
  final FunctionOpenCatalogBase catalog;

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (task.functionOpenName == null && task.activityId == null) return null;
    final res = catalog.checkUnlocked(
      functionOpenName: task.functionOpenName,
      activityId: task.activityId,
      roleLevel: ctx.effectiveRoleLevel,
      monthCardData: ctx.monthCardData,
      serverTime: ctx.serverTime,
      questMap: ctx.questMap,
      passedLevels: ctx.passedLevels,
      inUnion: ctx.inUnion,
    );
    return res.unlocked ? null : res.reason;
  }
}

/// 活动时间窗规则：对照 Activity 表 showShelfTime/showUnderTime/weekDay。
///
/// 文案三分（用户 2026-10-19 拍板）：
/// * `活动已结束` —— 现在已过结束时间；
/// * `活动未开放` —— 还没到开始时间（或时间串解不出）；
/// * `仅周末开放` —— 日期窗口内、但今天不是开放日。
///
/// 挂了 `weekendOnly` 的任务只查日期窗口：星期的那句由 [WeekendOnlyRule] 给，
/// 这里不重复抢答。
class ActivityOpenRule extends ExecutabilityRule {
  ActivityOpenRule(this.catalog);
  final FunctionOpenCatalogBase catalog;

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (task.activityId == null && task.functionOpenName == null) return null;
    final act = currentActivity(catalog, task);
    if (act == null) return null;
    if (act.endedAt(ctx.serverTime)) return '活动已结束';
    if (!act.inDateWindow(ctx.serverTime)) return '活动未开放';
    if (task.executabilityRules.contains('weekendOnly')) return null;
    if (!act.isOpenWeekday(ctx.serverTime)) return '仅周末开放';
    return null;
  }
}

/// 活跃度达标规则：对照 entry 返回的 liveness 字段。
class ActivityLevelRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (!task.isActivity || task.activityId == null) return null;
    return ctx.liveness >= 100 ? null : '活跃度 ${ctx.liveness}/100';
  }
}

/// 已完成规则：对照 questMap status==3，或 `everyDaySetting` 的当日动作计数。
class AlreadyCompletedRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (isCompleted(ctx, task)) return '今日已完成';
    return null;
  }

  /// 任务是否今日已完成（表驱动，见 `completed_rules.dart`）。
  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) =>
      isDailyCompleted(ctx, task.type);
}

/// 师徒关系规则：学艺需有师父（`info.masterUid`），授课需有徒弟
/// （`getApprenticeshipSimpleData` 的 `my`）。官方 `TSManager.hasTeacher/hasStudent`。
///
/// 这两条原因**就是任务自己声明的三段后缀文案**（`statusCopy.blocked`）：有声明就用声明的，
/// 没声明（旧任务 / 单测里现造的任务）退回这里的默认说法。
class TeacherStudentRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final blocked = task.statusCopy?.blocked;
    final hasCopy = blocked != null && blocked.isNotEmpty;
    switch (task.type) {
      case 'apprentice_data':
        return ctx.hasTeacher ? null : (hasCopy ? blocked : '未拜师');
      case 'apprentice_lesson':
        // 先看**当场拉到的关系数据**（`my.apprenticeCnt`）：它比存档里那个旧布尔新。
        // 连数据都没拉到（补拉失败 / 老存档）→ 不拦，交给服务端裁决，别误报「未收徒」。
        final count = ctx.panel?.apprenticeCount;
        if (count == null) return null; // 判不了 → 不拦（别误报「未收徒」）
        return count > 0 ? null : (hasCopy ? blocked : '未收徒');
      default:
        return null;
    }
  }
}

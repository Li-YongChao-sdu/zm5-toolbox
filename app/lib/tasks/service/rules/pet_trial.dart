import '../../daily_task.dart';
import '../../pet_trial.dart';

/// 「灵宠试炼」的可执行性：只做本地判得了的两件事 ——
/// **有没有上阵宠物**（官方 `PetTowerManager.hasPetFight`：一只都没有 → 服务端拒绝开战）
/// 与**本层进度**（`petDungeonSetting.dungeonHistory`）。
///
/// * 一只宠物都没上阵 → 不可执行 ·「需至少一只宠物上阵」。
///   ⚠️ 存档**没有** `petDungeonTeam`（判不了）→ **不表态**，不乱报。
/// * 本层 6 关全通、且今日免费重置已用完 → 已完成（今天的免费进度做完了；
///   再往上要战力/层数放行，那是服务端判的）。
///
/// 解锁要求（22 级 / 需通关「火舌峡谷」）由通用规则 `functionUnlock` 给
/// （`functionOpenName = petTower`）。
class PetTrialRule extends ExecutabilityRule {
  PetTrialRule();

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final layerId = petTrialLayerId(ctx.petDungeonSetting);
    final history = petTrialHistory(ctx.petDungeonSetting);
    if (!petTrialLayerCleared(ctx.tables, layerId, history)) return false;
    final free = petTrialFreeResetRemain(ctx.tables, ctx.everyDay, layerId);
    return free != null && free <= 0;
  }

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final team = petTrialTeam(ctx.petDungeonTeam);
    if (team != null && team.isEmpty) return '需先上阵宠物';
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final layerId = petTrialLayerId(ctx.petDungeonSetting);
    final history = petTrialHistory(ctx.petDungeonSetting);
    final remain = petTrialLayerRemain(ctx.tables, layerId, history);
    if (remain == null) return null;
    return remain <= 0 ? '第 $layerId 周天已打满' : '第 $layerId 周天 · 本层剩 $remain 关';
  }
}

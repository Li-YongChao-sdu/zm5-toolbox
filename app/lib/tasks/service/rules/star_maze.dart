import '../../daily_task.dart';
import '../../star_maze.dart';

/// 「星斗幻境」的**六面判据**。
///
/// * **没有等级门槛**：`MazeDeploy.roleLevel`（50/60/70）是**星斗大阵里化身/宠物的
///   固定属性等级**（`StarMazeBagView.as:80-83` 的提示「基础属性锁定为 N 级的属性」、
///   `MazeDungeonManager.as:289,1117` 只把它写进战斗用的 `level`），不是入场条件；
///   模块开放只看 `FunctionOpen.starMaze`（`level = 1`）。所以这里**不拦等级**。
/// * **完成态**：本周 `mazeCnt` 已满 `RewardMax`（3 章）且
///   `min(RewardMax, mazeCnt) - rewardMazeCnt <= 0`（免费次数已领完）。
///     周计数缺失按全 0 处理（服务端省略零值），不会误判完成。
/// * **后缀**：
///   - 本周还没通关 → 「本周未通关」；
///   - 还能领 → 「可领 N 次」；
///   - 已领完 → 「本周已领」。
class StarMazeRule extends ExecutabilityRule {
  StarMazeRule();

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final cfg = starMazeDeployOf(ctx.tables);
    if (cfg == null) return false;
    final q = starMazeWeeklyOf(ctx.everyWeek, cfg);
    return q.mazeCnt >= cfg.rewardMax && q.remaining <= 0;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final cfg = starMazeDeployOf(ctx.tables);
    if (cfg == null) return null;
    final q = starMazeWeeklyOf(ctx.everyWeek, cfg);
    if (q.mazeCnt <= 0) return '本周未通关';
    if (q.remaining > 0) return '可领 ${q.remaining} 次';
    return '本周已领';
  }
}

import '../../../core/util.dart';
import '../../daily_task.dart';
import '../../sky_tree.dart';

/// 「噩梦天树王」的**六面判据**。
///
/// * **战力**：客户端本地门槛是 `Dungeon[7006xx].powerMin2`
///   （`modules/treeKing/view/TKDifficultyView.as:117-122`：`passNum > 0 && 战力 >= powerMin2`
///   才点亮「挑战」，否则置灰 + 提示）。三张图都是 `500000`。
/// * **前置关**：`Dungeon[7006xx].prevId == "700301"`（天树王·金翅大鹏雕），
///   须 `passNum > 0`（同一处 `:119-122` 读 `LevelModelManager.getRecordById(prevId)`）。
/// * **次数**：本地存档没有翼链桶，但**进档补拉**会给一份 `getDungeonWingId` 快照
///   （`PanelFacts.dungeonWing`，偏差 DEVIATIONS #15；`beginDungeonWing` 回包会就地更新）——
///   拉到且 `cnt` 有效（0..2）就表态：**`cnt <= 0` → 已完成「本周次数已用尽」**；
///   `cnt > 0` → 可执行、后缀「剩 N 次」。拉不到 → **不猜**（不判完成、不给数字，
///   避免「已完成」把真能打的账号挡在外面）。
class SkyTreeRule extends ExecutabilityRule {
  SkyTreeRule();

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    // 战力：读不到门槛（0）/ 哨兵 → 不拦（判不了就不乱报「战力不足」）。
    final need = skyTreeNeedPower(ctx.tables);
    if (need > 0 && ctx.power < need) {
      return '战力不足（需 ${compactWan(need)}）';
    }
    // 前置关：没有 entry 数据（未进档）= 判不了 → 不拦。
    final passed = ctx.passedLevels;
    if (passed == null) return null;
    final passNum = passed[kSkyTreePrevMid] ?? 0;
    if (passNum <= 0) return '需先通关天树王·金翅大鹏雕';
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    // 同黑市「今日已买完」的口径：额度用尽 = 这件事本周做完了。
    final cnt = _weeklyCnt(ctx);
    return cnt != null && cnt <= 0;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final cnt = _weeklyCnt(ctx);
    if (cnt == null) return null;
    return cnt <= 0 ? '本周次数已用尽' : '剩 $cnt 次';
  }

  /// 进档补拉（或任务跑完后写回）的翼链剩余次数；拉不到 / 越界 → null（不猜）。
  int? _weeklyCnt(DailyContext ctx) {
    final cnt = ctx.panel?.dungeonWingCnt;
    if (cnt == null || cnt < 0 || cnt > kSkyTreeWeeklyLimit) return null;
    return cnt;
  }
}

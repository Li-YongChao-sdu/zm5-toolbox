import '../../daily_task.dart';
import '../../fu_lu_shou.dart';

/// 福禄寿（福 / 禄 / 寿**三关各一个任务**，每关各自的每日免费次数）。
/// * 还有剩余 → **可执行**，后缀「剩余免费 N/M 次」（M = **该关**上限）；
/// * 免费次数跑完 → **已完成**（后缀「今日免费已用满」）；
/// * 一条都没跑却已无次数（配置改了 / 手动跑过）→ **不可执行：今日免费次数已用完**。
///   **不会**自动转「花点券再挑/再扫」那条（那是另一条消耗，我们的 `_routes` 里根本没有）。
///
/// 福禄寿**没有时光能量换次数**（用户 2026-11-11：不做换次数的功能）。
///
/// 是哪一关由 `task.type` 决定（见 [kFuLuShouTypes]）；认不出 → 不表态。
///
/// **注**：福禄寿在 `FunctionOpen` 里**找不到**对应模块名（`FuLuShouMediator` /
/// `FuLuShouModule` 都不查 `FunctionOpen`）→ **刻意不加** `functionUnlock` 门控（不编）。
class FuLuShouFreeRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    // 已经算「今天做完了」就不再报原因：芯片优先显示「已完成」。
    if (isCompleted(ctx, task)) return null;
    final s = _state(ctx, task);
    if (s == null || s.remaining > 0) return null;
    return '今日次数已用尽';
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final s = _state(ctx, task);
    if (s == null) return false;
    return s.remaining <= 0 && s.used > 0;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = _state(ctx, task);
    if (s == null) return null;
    if (s.remaining <= 0) return null;
    return '剩余 ${s.remaining}/${s.total} 次';
  }

  ({int remaining, int total, int used})? _state(
    DailyContext ctx,
    DailyTaskInfo task,
  ) {
    final i = kFuLuShouTypes.indexOf(task.type);
    return i < 0 ? null : fuLuShouLevelState(ctx, i);
  }
}

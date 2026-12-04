import '../../daily_task.dart';
import '../../elite_daily_quest.dart';

/// 精英日常任务（「接取 + 领取」型，不打副本）的可执行性 / 六面文案。
///
/// **这一层一个字都不读方案配置**（用户 2026-10-30）：右侧任务库是 `taskCatalog`
/// 上下文（`ui/widgets/daily/content.dart:174`），`stepParams` 恒空，读配置等于
/// 用一个读不到的值替用户判态。清单只影响 `run()` 接哪几条、`isFinished` 还等不等。
///
/// 四态（细则见 `docs/TASK-FACES.md`）：
/// * 🟢 **可执行** —— 有已完成待领的（后缀「可领 N 条」），或今天真接得到
///   （后缀「可接 N 条」= 候选受剩余名额封顶）；两者都有 → 「可领 N · 可接 M」；
/// * 🟡 **待完成** —— 名额用上了、任务也接好了，但都还没通关（后缀「待通关 N 条」）；
///   或者条件够的关**今天次数已用尽**（后缀「精英次数已用尽」）；
/// * 🔵 **已完成** —— 可领的都领了、进行中的今天也打不动了、也没有还能接的；
/// * 🔴 **不可执行** —— 一条候选都没有（没通关过任何精英关 / 缺任务配置）。
///
/// **本任务不打图**，所以「待完成」是常态：接了以后就挂后台等 `onQuestFinish`
/// 推送（存档镜像 `status` 变 2），一到就自动领掉。
class EliteDailyRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final s = eliteDailyState(ctx);
    if (s == null) return '缺任务配置';
    // 有可领的、有进行中的、或今天真能接上 → 都不是「做不了」。
    if (s.claimable.isNotEmpty || s.ongoing.isNotEmpty) return null;
    if (s.acceptableNow > 0) return null;
    if (s.exhausted > 0) return null; // 待完成（黄）：次数用尽，不是门槛
    return '今日没有可接的精英任务';
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final s = eliteDailyState(ctx);
    if (s == null) return false;
    if (s.claimable.isNotEmpty) return false; // 还有得领
    // 进行中且本关今天还有次数 → 打通就能领，没完成。
    if (s.ongoing.any((q) => (s.remainOf(q.dungeonId) ?? 1) > 0)) return false;
    if (s.acceptableNow > 0) return false; // 今天还能接
    // 「今天打不动了」≠「已完成」：条件够的关次数都打完了 → 第 4 态（黄），
    // 不是蓝色已完成（还能做、只是今天做不了，得说清是哪一种）。
    if (s.exhausted > 0) return false;
    return true;
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    final s = eliteDailyState(ctx);
    if (s == null) return null;
    // 现在就有事可做（能领 / 今天真能接）→ 可执行，不报待完成。
    if (s.claimable.isNotEmpty || s.acceptableNow > 0) return null;
    if (s.ongoing.isNotEmpty) return '待通关 ${s.ongoing.length} 条';
    if (s.exhausted > 0) return '精英次数已用尽';
    return null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = eliteDailyState(ctx);
    if (s == null) return null;
    final parts = <String>[
      if (s.claimable.isNotEmpty) '可领 ${s.claimable.length} 条',
      if (s.acceptableNow > 0) '可接 ${s.acceptableNow} 条',
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    if (s.ongoing.isNotEmpty) return '待通关 ${s.ongoing.length} 条';
    return null;
  }

  // 2026-11-09 用户要求：**不做 ⓘ 详情**（接取清单在配置弹窗里，芯片后缀已够说清）。
}

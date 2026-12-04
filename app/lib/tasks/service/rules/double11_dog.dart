import '../../../domain/double11_dog.dart';
import '../../daily_task.dart';
import '../../double11_dog.dart';

/// 双十一「神汪卡」（`Activity 2075`「2026买就送活动」）的可执行性规则。
///
/// 六面（`docs/TASK-FACES.md`）：
/// * 🟢 **可执行** —— 抽卡还有剩余次数 / **有已拥有但未激活的卡**（激活本身就能给
///   奖池加元宝、并且是赠送的前提，用户 2026-11-11 拍板）/ 今天还没送、
///   激活后还有可送的卡；
/// * 🔵 **已完成** —— 次数抽完 + 没有未激活的卡 + 今天送过（或确实没得送）
///   →「今日已完成」；
/// * 🔴 **不可执行** —— 只由活动状态给：活动未开放 / 活动已结束 / 等级不足
///   （`functionUnlock` / `activityOpen`）。缺 `Double11Common` **不判红**
///   （表没就绪只影响本次执行，用户 2026-11-11 拍板）。
///
/// **不猜**：没进档 / 没补拉到 `getDouble11Data` → 不判完成（当作还能抽），
/// 详情也不给数字。
///
/// ⓘ 详情：11 张卡的激活 / 存量 + 已生成的赠送码（可复制）。
class Double11DogRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) => null;

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final left = double11DrawLeft(
      ctx.tables?.call('Double11Common'),
      ctx.everyDay,
    );
    if (left == null || left > 0) return false;
    if (_cardsKnown(ctx)) {
      if (_activateTargets(ctx).isNotEmpty) return false;
      if (double11GiftBonus(ctx.everyDay) > 0) return true;
      return double11GiftCandidateAfterActivation(
            ctx.tables?.call('Double11Dog'),
            ctx.panel?.double11,
          ) ==
          null;
    }
    return false;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final left = double11DrawLeft(
      ctx.tables?.call('Double11Common'),
      ctx.everyDay,
    );
    if (left == null) return null;
    if (left > 0) return '可抽 $left 次';
    final targets = _activateTargets(ctx);
    if (targets.isNotEmpty) return '可激活 ${targets.length} 张';
    if (!_cardsKnown(ctx)) return null;
    if (double11GiftBonus(ctx.everyDay) > 0) return '今日已完成';
    final pick = double11GiftCandidateAfterActivation(
      ctx.tables?.call('Double11Dog'),
      ctx.panel?.double11,
    );
    return pick == null ? '今日已完成' : '可送「${pick.name}」';
  }

  @override
  bool hasDetail(DailyContext ctx, DailyTaskInfo task) => _cardsKnown(ctx);

  @override
  TaskDetail? fullDetail(DailyContext ctx, DailyTaskInfo task) =>
      double11DogDetail(ctx);
}

/// 卡数据（`Double11Dog` 表 + `getDouble11Data` 回包）读到了没。
bool _cardsKnown(DailyContext ctx) =>
    double11DogCards(ctx.tables?.call('Double11Dog'), ctx.panel?.double11) !=
    null;

/// 已拥有但未激活的卡；卡数据读不到 → 空表（当作「没有要激活的」，不猜）。
List<Double11DogCard> _activateTargets(DailyContext ctx) =>
    double11ActivateTargets(
      ctx.tables?.call('Double11Dog'),
      ctx.panel?.double11,
    ) ??
    const <Double11DogCard>[];

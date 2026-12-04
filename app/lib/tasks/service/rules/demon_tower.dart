import '../../../core/util.dart';
import '../../daily_task.dart';
import '../../demon_tower.dart';
import '../../time_energy_buy.dart';

/// 「镇妖塔」的可执行性：**次数**（`info.demonTower.count`）+ **目标层战力门槛**
/// （`DemonTowerChallenge[layer].needPower`，官方客户端 `hasFight`）。
///
/// * 次数用尽 → 已完成（芯片「已完成」，后缀「剩余 0 次」）。
/// * 战力够的层一层都没有 → 不可执行 ·「战力不足（需 N）」——官方客户端本地就不放行
///   （`DemonTowerModule.as:117-120`），真服服务端也卡（探针实测 `500 战力不足,无法挑战`），
///   所以本地判不足就**不发包**。
/// * 存档里没有 `info.demonTower`（没打过 / 没进档）→ **不表态**（不拦、不给数字）。
///
/// 起始层 = 「战力够 ∩ 已解锁」里的**最高层**（用户 2026-11-07 取消层数选择；
/// 2026-11-08 补回服务端「不能跳层」的闸），与执行侧 `DemonTowerTask.run` 用的是
/// 同一个 `demonTowerTargetLayer` —— 不会再出现「判定按某层、执行按另一层」。
/// 一趟内每打完一局会解锁下一层并自动往上爬，后缀写的是**这一趟的起始层**。
/// 能打第几层这类**账号相关信息只放在后缀** [inlineDetail]，提示文案里不写。
class DemonTowerRule extends ExecutabilityRule {
  DemonTowerRule();

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) =>
      ctx.demonTower != null &&
      ctx.demonTowerCount <= 0 &&
      !_canBuyMore(ctx);

  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.demonTower == null) return null; // 没这个字段 → 不表态
    if (ctx.demonTowerCount <= 0 && !_canBuyMore(ctx)) return '今日次数已用尽';
    final target = demonTowerTargetLayer(ctx.tables, ctx.power, ctx.demonTower);
    if (target > 0) return null;
    final need = demonTowerLowestNeedPower(ctx.tables);
    return need > 0 ? '战力不足（需 ${compactWan(need)}）' : null;
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    if (ctx.demonTower == null) return null;
    if (ctx.demonTowerCount <= 0 && _canBuyMore(ctx)) {
      return '免费次数已用完 · 时光能量可兑换次数';
    }
    final target = demonTowerTargetLayer(ctx.tables, ctx.power, ctx.demonTower);
    return target > 0
        ? '第 $target 层 · 剩余 ${ctx.demonTowerCount} 次'
        : '剩余 ${ctx.demonTowerCount} 次';
  }

  /// 开了兑换开关、且镇妖塔那一行还换得动 → 还能继续打。
  bool _canBuyMore(DailyContext ctx) =>
      ctx.buyAttemptsWithEnergy &&
      timeEnergyCanBuyAttempts(ctx, timeEnergyRowForType(ctx.tables, 2));
}

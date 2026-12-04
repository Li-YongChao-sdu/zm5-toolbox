import '../battle/item_use.dart';
import '../core/util.dart';
import 'task.dart';

/// **复活预算 / 执行的唯一一份逻辑**（用户 2026-10-19 拍板）。
///
/// 官方口径：
/// * 免费复活次数 = `VIP[level].resurrectionNum − everyDaySetting.freeResurrectCnt`
///   （`models/managers/ModelManager.as:398-410` `getFreeResurrection`；
///   `everyDaySetting` 见 `models/vo/PlayerInfoVO.as:143-146`）。
/// * 免费 = `scene.copyHandler.freeResurrect {num:1}`
///   （`controllers/battle/RevivePlayerCmd.as:66`）。
/// * 付费/还魂丹 = `scene.copyHandler.resurrect {num:1}`，**服务端自己扣丹**
///   （`RevivePlayerCmd.as:46-53`；真服 2026-10-18 实测回包 `consume`）。
///
/// 顺序：**先免费、后还魂丹**；免费次数未知（VIP 表缺失）→ 不猜，只走还魂丹。
/// 同一轮任务里**本地递减**免费次数（`TaskContext.daily` 是本轮快照，不会自己更新）。

/// 本轮还剩多少次免费复活；**null = 判不了**（VIP 表 / 等级行缺失）。
///
/// `everyDaySetting.freeResurrectCnt` 缺失 = 今天还没用过（0）。
int? freeResurrectRemaining(DailyContext? ctx) {
  if (ctx == null) return null;
  final vip = ctx.tables?.call('VIP');
  if (vip is! Map) return null;
  final row = vip['${ctx.vipLevel}'] ?? vip[ctx.vipLevel];
  if (row is! Map) return null;
  final raw = row['resurrectionNum'];
  if (raw == null) return null;
  final total = asInt(raw);
  final used = asInt(ctx.everyDay['freeResurrectCnt']);
  final left = total - used;
  return left < 0 ? 0 : left;
}

/// 配置阶段：还魂丹这个候选要不要出现。
///
/// 可用性 = **背包还魂丹数量 + 免费复活剩余次数**；两者都判不了 → 显示
/// （「判不了就显示」，与「道具消耗」候选同一口径）。
bool reviveCandidateVisible(DailyContext ctx) =>
    reviveAvailable(ctx, ctx.bagCount);

/// 运行期：还能不能尝试复活（背包丹 / 免费次数 / 判不了）。
bool reviveAvailable(
  DailyContext? daily,
  int? Function(String itemId)? bagCount,
) {
  if (bagCount == null) return true;
  final n = bagCount(kReviveItemId);
  if (n == null) return true; // 判不了就显示/尝试
  return n > 0 || (freeResurrectRemaining(daily) ?? 0) > 0;
}

/// 本次任务内的免费次数 / 背包丹预算（按 [TaskContext] 实例记忆，身份键）。
class _ReviveBudget {
  _ReviveBudget({required this.free, required this.bag});

  int? free;
  int? bag;
}

final Expando<_ReviveBudget> _budgets = Expando<_ReviveBudget>('reviveBudget');

/// 复活 [want] 次：**先免费复活（最多免费剩余）、再还魂丹**；服务端拒绝就停。
///
/// 返回成功次数。**不新增任何读取类路由**（预算全来自进档快照）。
Future<int> reviveFor(TaskContext ctx, int want) async {
  if (want <= 0) return 0;
  final budget = _budgets[ctx] ??= _ReviveBudget(
    free: freeResurrectRemaining(ctx.daily),
    bag: ctx.bagCount?.call(kReviveItemId),
  );

  var target = want;
  final free = budget.free ?? 0;
  final bag = budget.bag;
  if (free <= 0 && bag != null && bag <= 0) return 0;
  // 能确定的总可用量：免费 + 背包丹。背包未知（null）时不封顶，交给服务端拒绝。
  if (bag != null && target > free + bag) target = free + bag;

  var done = 0;
  while (done < target) {
    final useFree = (budget.free ?? 0) > 0;
    Object? resp;
    try {
      resp = useFree
          ? await freeRevivePlayer(ctx.onRequest)
          : await revivePlayer(ctx.onRequest);
    } on Object catch (e) {
      ctx.log.debug('task', '复活失败（忽略）：$e');
      break;
    }
    if (serverError(resp) != null) {
      ctx.log.debug(
        'task',
        '复活被拒（${useFree ? '免费' : '还魂丹'}）：${resp is Map ? resp['error'] ?? resp['code'] : resp}',
      );
      break;
    }
    done++;
    if (useFree) {
      budget.free = (budget.free ?? 1) - 1;
    } else if (budget.bag != null) {
      budget.bag = budget.bag! - 1;
    }
  }
  return done;
}

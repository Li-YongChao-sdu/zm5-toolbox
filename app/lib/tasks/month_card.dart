import '../core/util.dart';
import 'task.dart';

/// 月卡（**每日领奖**，不牵扯签到；购买是付费 → 不做）。
///
/// 官方 `MonthCardProxy.getReward` → `scene.activityHandler.getMonthCardReward {}`
/// （**空 body**，服务端挑可领的卡；`MonthCardMediator.as:33-34`）。
/// 可领判据照 `JudgmentManager.getMonthCardCount`（`:699-727`）：
/// `MonthCardProxy.monthCardData`（= entry `info.monthCard`，`EnterRecordCmd.as:152`）
/// 里某张卡 `expiredTime > 现在` 且**今日不在** `history`（键 = `getFullDate()`，
/// 形如 `2026/10/11`，**不补零**，`DateModelManager.as:152`）。
const String _route = 'scene.activityHandler.getMonthCardReward';
const List<String> _routes = <String>[_route];

class MonthCardTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'month_card',
        title: '月卡',
        description: '',
        group: '每日',
        sub: '每日领取',
        routes: _routes,
        // 领到什么由领取回包决定。
        bagRewards: BagRewards.deferred(),
        statusCopy: TaskStatusCopy(
          // 可执行后缀（`距到期 N 天`）由详情规则给（monthCardDetail）。
          done: '今日已领',
        ),
        params: <TaskParam>[],
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final data = ctx.daily?.monthCardData;
    if (data == null || data.isEmpty) return const TaskResult.ok('未购买月卡');
    final now = ctx.daily!.serverTime;
    if (!monthCardHasClaimable(data, now)) {
      return const TaskResult.ok('今日已领或无有效月卡');
    }
    await call(ctx, _route);
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return ctx.failures.isEmpty
        ? TaskResult.ok('已领取$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 是否至少有一张「未过期且今日未领」的月卡。
///
/// `data` = `info.monthCard`（键是卡 id 或 `id_rid`，值含 `expiredTime`/`history`）。
///
/// `expiredTime` 是**毫秒**时间戳（官方 `Game.as`：`expiredTime:1736928135334`；
/// `DateModelManager.getRemainDay` 用 `(expiredTime − serverTime)/1000/86400`，
/// `GameData.serverTime` 也是毫秒）—— 原来当秒用会算出「距到期 2000 多万天」。
bool monthCardHasClaimable(Map<String, dynamic> data, DateTime serverTime) {
  final nowMs = serverTime.millisecondsSinceEpoch;
  // 官方 `getFullDate()`：年/月/日，均不补零（`DateModelManager.as:152-156`）。
  final today = '${serverTime.year}/${serverTime.month}/${serverTime.day}';
  for (final v in data.values) {
    if (v is! Map) continue;
    if (asInt(v['expiredTime']) <= nowMs) continue;
    final history = v['history'];
    if (history is Map && history.containsKey(today)) continue; // 今日已领
    return true;
  }
  return false;
}

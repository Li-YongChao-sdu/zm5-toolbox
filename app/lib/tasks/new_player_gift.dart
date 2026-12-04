import '../domain/reward_items.dart';
import 'gain_log.dart';
import 'growth_reward.dart';
import 'task.dart';

/// 新手有礼（官方 `newPlayerTask` 模块 / 活动 173）。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/newPlayerTask/`）：
/// * 页签 = `NewPlayerTask` 表按 `belongDay` 分 7 天（`NewPlayerTaskProxy.initData`）；
///   成长有礼页签用成长版 `GrowthNewPlayerTask`（同结构、`growthNewPlayerTask` 天数）；
/// * 每条任务的 `shopId == -1` 是任务、其它值是礼包购买行（`getDataByDay:126-140`）；
/// * 点任务格：`status == 2` → `scene.questHandler.commitQuest {qId}`，否则跳转玩法
///   （`NPContentMediator.onClick:26-39`）；
/// * 存档 `info.quest`（`taskClass` 98 = 普通版 / 83 = 成长版）里 status
///   1 进行中 / 2 可领 / 3 已领。
///
/// **我们的做法（P0 对齐）**：只领**存档里真有、且 status==2** 的那批（表键 / 行内 id
/// 两套编号都认）；没下发（未解锁）的一律不碰。不买礼包（点券/元宝都不花）。
///
/// **不猜**：缺两张新手表 → 不发包；存档没有对应任务 → 视为今天没有可领的。
const String kNewPlayerCommitRoute = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[kNewPlayerCommitRoute];

class NewPlayerGiftTask implements Task {
  const NewPlayerGiftTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'new_player_gift',
    title: '新手有礼',
    description: '',
    group: '活动',
    sub: '新手福利',
    routes: _routes,
    // 发什么**事前算得出来**：可领那几条的 `rewardId` → `Reward.subType`。
    // 声明 deferred 等于放弃预检 → 包满时照样发，撞「道具背包空间不足」整任务
    // 中止（2026-11-18 日志：20:54:33 新手有礼 · 已中止）。
    bagRewards: BagRewards.itemsOf(newPlayerGiftItemIds),
    statusCopy: TaskStatusCopy(ready: '可领新手奖励', done: '已领完'),
    params: <TaskParam>[],
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    if (daily == null) return const TaskResult.fail('缺存档上下文');
    if (newPlayerRows(daily).isEmpty) {
      return const TaskResult.fail('缺 NewPlayerTask / GrowthNewPlayerTask 配置');
    }
    // 先按「开服第几天 / 等级」过滤：未到天数的不发包（服务端会拒「未到领取时间」）。
    final claim = newPlayerDueClaimableIds(daily);
    final ids = claim.due;
    if (ids.isEmpty) {
      return TaskResult.ok(
        claim.locked > 0 ? '${claim.locked} 条未到领取时间，暂不可领' : '没有可领的新手有礼任务',
      );
    }

    ctx.quietGains = true;
    final tally = ClaimTally();
    for (final id in ids) {
      tally.add(await call(ctx, kNewPlayerCommitRoute, <String, Object?>{
        'qId': id,
      }));
    }
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    final waitTail = claim.locked > 0 ? '；${claim.locked} 条未到领取时间' : '';
    if (tally.allSilent) {
      return TaskResult.fail(
        ctx.failures.isEmpty
            ? '领取 ${tally.sent} 条新手有礼任务未生效（回包没有奖励）$waitTail'
            : '${ctx.summarize()}$tail$waitTail',
      );
    }
    final head = tally.partlySilent
        ? '领取 ${tally.sent} 条新手有礼任务（${tally.gave} 条回奖）'
        : '领取 ${tally.sent} 条新手有礼任务';
    return (ctx.failures.isEmpty && !ctx.aborted)
        ? TaskResult.ok('$head$tail$waitTail')
        : TaskResult.fail('${ctx.summarize()}$tail$waitTail');
  }
}

/// 这一步会发的道具（9 位 `subType`），给 `BagRewards.itemsOf` 用。
///
/// 数据链：`newPlayerDueClaimableIds`（这一刻真会 `commitQuest` 的那批）→
/// `NewPlayerTask / GrowthNewPlayerTask[].rewardId` → `Reward[rewardId]`。
/// 缺表 / 缺奖励行 → 空（判不了不拦，交服务端裁决）。
List<String> newPlayerGiftItemIds(DailyContext ctx) {
  final tables = ctx.tables;
  final reward = tables?.call('Reward');
  if (reward is! Map) return const <String>[];
  final byId = <int, NewPlayerRow>{};
  for (final r in newPlayerRows(ctx)) {
    if (r.gift) continue;
    byId[r.qId] = r;
    if (r.altId > 0) byId[r.altId] = r;
  }
  final out = <String>[];
  for (final id in newPlayerDueClaimableIds(ctx).due) {
    final row = byId[id];
    if (row == null) continue; // 配置认不出的那条照跑，交给服务端
    final ids = rewardItemIdsByRewardId(reward, row.row['rewardId']);
    if (ids == null) return const <String>[];
    for (final item in ids) {
      if (!out.contains(item)) out.add(item);
    }
  }
  return out;
}

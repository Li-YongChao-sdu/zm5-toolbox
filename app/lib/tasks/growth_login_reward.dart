import '../domain/reward_items.dart';
import 'gain_log.dart';
import 'growth_reward.dart';
import 'task.dart';

/// 新成长登录有礼（官方 `growthChallenge` 页签 2「登录奖励」，活动 1840 那套）。
///
/// ⚠️ 与 `login_reward`（当期限时「登录15天领好礼」）**不是一回事**：这条是
/// **新成长体系**里常驻的 8 天登录奖励，活动 id 取 `GrowthHelper.growthLandingReward`
/// （实测 1840），**不硬编码**。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/growthChallenge/view/GCLoginView.as`）：
/// * 8 个 tab = `LandingReward` 表 `landingType==100` 的行（`getDatas(100)`，按 id 升序）；
/// * 点「领取」→ `LoginRewardProxy.getReward({loginAct: actId})` →
///   `scene.activityHandler.getLandingReward`（`LoginRewardProxy.as:20-30`）；
/// * 存档 `info.landingReward = {day, lastGetTime, activeId}`：`day` = 已领到第几天，
///   `todayIsGetReward` = `lastGetTime` 与服务器时间同月同日（`LoginRewardManager.as:29-71`）；
/// * 可领 = 今天还没领 且 `day < 8`（`GCLoginView.update:120-156`）。
///
/// **我们的做法（P0 对齐）**：一次 run 只领**当前这一档**（服务端一天只放一档），
/// 回包更新 `info.landingReward`；日志写清「第 N 天」和回包奖励。
///
/// **不猜**：缺 `LandingReward` / `GrowthHelper` / 存档 `landingReward` → 不发包。
const String kGrowthLandingRoute = 'scene.activityHandler.getLandingReward';
const List<String> _routes = <String>[kGrowthLandingRoute];

class GrowthLoginRewardTask implements Task {
  const GrowthLoginRewardTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'growth_login_reward',
    title: '新成长登录有礼',
    description: '',
    group: '活动',
    sub: '新手福利',
    routes: _routes,
    // 今天这一档在 `LandingReward` 表里写死（`type/subType`）→ 事前算得出来。
    // deferred 时包满照发，撞「道具背包空间不足」（2026-11-18 日志 11:32:59）。
    bagRewards: BagRewards.itemsOf(growthLandingItemIds),
    statusCopy: TaskStatusCopy(ready: '今日可领', done: '今日已领', blocked: '活动已结束'),
    params: <TaskParam>[],
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    if (daily == null) return const TaskResult.fail('缺存档上下文');
    final snap = growthLandingSnapshot(daily);
    if (snap == null) {
      return const TaskResult.fail('缺登录奖励配置或存档，无法确定可领的档位');
    }
    final day = growthLandingClaimableDay(snap, daily.serverTime);
    if (day == null) return const TaskResult.ok('今日已领，没有可领的登录奖励');

    ctx.quietGains = true;
    final resp = await call(ctx, kGrowthLandingRoute, <String, Object?>{
      'loginAct': snap.activityId,
    });
    final err = serverError(resp);
    if (err != null) return TaskResult.fail('第 $day 天登录奖励领取失败：$err');
    if (!responseGaveReward(resp)) {
      return TaskResult.fail('第 $day 天登录奖励领取未生效（回包没有奖励）');
    }
    final got = ctx.gainedSummary;
    return TaskResult.ok('领取第 $day 天登录奖励${got == null ? '' : '：$got'}');
  }
}

/// 今天这一档会发的道具（9 位 `subType`），给 `BagRewards.itemsOf` 用。
///
/// 数据链：`growthLandingClaimableDay`（今天没领、还没领满 → 第 N 天）→
/// `LandingReward` 那张行自己的 `type/subType`（`landingType==100`）。
/// 认不出 / 今天已领 → 空（判不了不拦）。
List<String> growthLandingItemIds(DailyContext ctx) {
  final snap = growthLandingSnapshot(ctx);
  if (snap == null) return const <String>[];
  final day = growthLandingClaimableDay(snap, ctx.serverTime);
  if (day == null || day < 1 || day > snap.rows.length) {
    return const <String>[];
  }
  return rewardItemIdsOfRow(snap.rows[day - 1].row);
}

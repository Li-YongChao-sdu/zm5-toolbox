import '../core/util.dart';
import '../domain/mirror.dart' show successBodyOf;
import 'gain_log.dart';
import 'service/online_progress.dart';
import 'task.dart';

/// 永久时装（官方 `dailyTask` 面板：「每日任务得时装」，`Activity[496]`）。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/dailyTask/`）：
/// * **每日签到**：`DailyTaskProxy.signIn({})` → `scene.dailyTaskHandler.dailyTaskSignIn`；
///   可签判据 = `DailyTaskManager.canSigin` —— `info.dailyTaskSpecial.lastSignInTime`
///   **今天 0 点 − lastSignInTime ≥ 一天**才算新的一天；`day` = 连续天数。
/// * **在线 20 分钟**：`DailyTask` 表 id `970002`（`DailyTaskConst.ONLINE`，`targetNum=1200`
///   秒）；进度由服务端下发（在线时长），可领时存档 `info.quest` 该条 `status==2`；
///   领取 = `DailyTaskProxy.commit({qId:970002})` → `scene.questHandler.commitQuest`。
/// * 面板截止 = `startTime + continueTime天`（官方 `DailyTaskManager.overTime`，
///   `continueTime` 取 `DailyTaskHelper[Common.dailyTaskSpecial]`）。
///
/// **我们的做法（P0 对齐）**：先签到（今天可签时），再把 `status==2` 的在线任务领掉；
/// **绝不自造在线时长** —— 够不够看服务端下发的 `status`。
///
/// **不猜**：存档没有 `info.dailyTaskSpecial` → 判定为**未开启**（该面板按角色创建时间
/// 分发）；算不出截止时间就不表态。
const String kDailyTaskSignInRoute = 'scene.dailyTaskHandler.dailyTaskSignIn';
const String kDailyTaskCommitRoute = 'scene.questHandler.commitQuest';
const String kDailyTaskRewardRoute = 'scene.dailyTaskHandler.getReward';
const List<String> _routes = <String>[
  kDailyTaskSignInRoute,
  kDailyTaskCommitRoute,
  kDailyTaskRewardRoute,
];

/// 每日任务的 `taskClass`（官方 `TaskManager`：label 97 → `daily`）。
const int kDailyTaskClass = 97;

/// 在线任务的 id（官方 `DailyTaskConst.ONLINE` = 970002）。
const int kDailyOnlineTaskId = 970002;

/// 一天毫秒数（官方 `DateModelManager.oneDayMillisecond`）。
const int _oneDayMs = 24 * 60 * 60 * 1000;

class DailyTaskGiftTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
    type: 'daily_task_gift',
    title: '永久时装',
    description: '先每日签到，再领在线奖励（在线时长攒够才能领）',
    group: '活动',
    sub: '新手福利',
    routes: _routes,
    // 奖励（时装积分 / 道具）由领取回包说了算。
    bagRewards: BagRewards.deferred(),
    // 可执行后缀（`今日可签到` / `可领在线奖励`）、不可执行原因（`未开启每日任务`）、
    // 待完成后缀（`在线时长不足`）由门槛规则给（见 rules/growth.dart）。
    statusCopy: TaskStatusCopy(ready: '', done: '今日已领', blocked: '每日任务未开'),
    background: TaskBackgroundMode.waitClaim,
    params: <TaskParam>[],
    isFinished: dailyTaskGiftFinished,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    if (daily == null) return const TaskResult.fail('缺存档上下文');

    final acts = <String>[];
    // ① 今天可签到 → 发一次签到。
    if (dailyTaskCanSignIn(daily) == true) {
      await call(ctx, kDailyTaskSignInRoute, <String, Object?>{});
      acts.add('签到');
    }
    // ② 在线任务可领（`status==2`，含本地推导够了的）→ commitQuest。
    if (dailyOnlineQuestStatusDerived(daily) == 2) {
      final resp = await call(ctx, kDailyTaskCommitRoute, <String, Object?>{
        'qId': kDailyOnlineTaskId,
      });
      // 在线奖励是发奖路由：200 却没回奖 = 领取没生效（抢跑几秒 / 服务端认为已领）。
      // 签到不走这条判据 —— 回包本来就可能不带 `give`。
      if (serverError(resp) == null && !responseGaveReward(resp)) {
        return const TaskResult.fail('领在线奖励未生效（回包没有奖励）');
      }
      acts.add('领在线奖励');
    }
    // ③ 进度档位奖励（`DailyTaskReward` 6 档）：够进度且没领过的，领玉珠那一项。
    final stage = await _claimStageRewards(ctx);
    if (stage != null && stage.count > 0) {
      acts.add('领取 ${stage.count} 档：玉珠 ×${stage.coin}');
    }
    if (acts.isEmpty) return const TaskResult.ok('今日签到与在线奖励均已完成');
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return (ctx.failures.isEmpty && !ctx.aborted)
        ? TaskResult.ok('已${acts.join('、')}$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 领进度档位奖励；返回「领了几档 + 合计玉珠」。被拒 → 记 failure 让收尾报失败。
Future<({int count, int coin})?> _claimStageRewards(TaskContext ctx) async {
  final live = ctx.saveInfo?.call() ?? ctx.daily?.rawInfo;
  final special = dailyTaskSpecialOf(live) ??
      (ctx.daily?.dailyTaskSpecial is Map
          ? ctx.daily!.dailyTaskSpecial as Map
          : null);
  if (special == null) return null;
  final tiers = dailyTaskStageRewardsOf((t) => ctx.tables?.call(t));
  if (tiers.isEmpty) return null;
  var count = 0;
  var coin = 0;
  for (final tier in tiers) {
    if (ctx.aborted || ctx.stopped) break;
    final id = tier.id;
    if (dailyTaskExpOf(special) < id) continue;
    if (dailyTaskStageClaimed(special, id)) continue;
    final i = tier.coinIndex;
    if (i == null) {
      ctx.log.debug('task', '跳过 $id 档：配置里没有玉珠奖励');
      continue;
    }
    final resp = await call(ctx, kDailyTaskRewardRoute, <String, Object?>{
      'dailyTaskExp': id,
      'i': i,
    });
    if (successBodyOf(resp) == null) {
      ctx.failures.add(
        '领 $id 档奖励没成功：${serverError(resp) ?? '没拿到有效回复'}',
      );
      break;
    }
    count++;
    coin += tier.coinAmount;
  }
  return (count: count, coin: coin);
}

/// 一档进度奖励（`DailyTaskReward` 行）。
class DailyTaskStageReward {
  const DailyTaskStageReward({
    required this.id,
    required this.coinIndex,
    required this.coinAmount,
  });

  /// 需要的累计进度（`dailyTaskExp`），也是请求里的 `dailyTaskExp`。
  final int id;

  /// `rewardId` 列表里「玉珠」那一项的**下标**（请求里的 `i`）；配置里没有 → null。
  final int? coinIndex;

  /// 该档玉珠数量（`Reward.count`）。
  final int coinAmount;
}

/// `DailyTaskReward` 全档（按 id 升序）。
List<DailyTaskStageReward> dailyTaskStageRewardsOf(
  Object? Function(String table) tables,
) {
  final table = tables('DailyTaskReward');
  final rewardTable = tables('Reward');
  if (table is! Map) return const <DailyTaskStageReward>[];
  final out = <DailyTaskStageReward>[];
  for (final e in table.entries) {
    final row = e.value;
    if (row is! Map) continue;
    final id = asInt(row['id'], orElse: int.tryParse('${e.key}') ?? 0);
    if (id <= 0) continue;
    final ids = '${row['rewardId'] ?? ''}'.split(';');
    int? coinIndex;
    var coinAmount = 0;
    for (var i = 0; i < ids.length; i++) {
      final reward = rewardTable is Map ? rewardTable[ids[i].trim()] : null;
      if (reward is! Map) continue;
      if ('${reward['type']}' != 'coin') continue;
      if ('${reward['subType']}' != 'dailyTaskMoney') continue;
      coinIndex = i;
      coinAmount = asInt(reward['count']);
      break;
    }
    out.add(
      DailyTaskStageReward(
        id: id,
        coinIndex: coinIndex,
        coinAmount: coinAmount,
      ),
    );
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

/// 存档里的 `dailyTaskSpecial`（面板数据）；读不到 → null。
Map? dailyTaskSpecialOf(Object? info) {
  if (info is! Map) return null;
  final d = info['dailyTaskSpecial'];
  return d is Map ? d : null;
}

/// 累计进度（`dailyTaskSpecial.dailyTaskExp`）；读不到 → 0。
int dailyTaskExpOf(Object? special) {
  if (special is! Map) return 0;
  return asInt(special['dailyTaskExp']);
}

/// 这一档领过没有（官方 `DailyTaskManager.hasReward`：`reward[id] != null`）。
bool dailyTaskStageClaimed(Object? special, int id) {
  if (special is! Map) return false;
  final reward = special['reward'];
  if (reward is! Map) return false;
  return reward['$id'] != null || reward[id] != null;
}

/// 当前还有可领的进度档位（`isFinished` / 详情共用）；判不了 → false。
bool dailyTaskHasClaimableStage(DailyContext ctx) {
  final special = ctx.dailyTaskSpecial is Map
      ? ctx.dailyTaskSpecial as Map
      : dailyTaskSpecialOf(ctx.rawInfo);
  if (special == null) return false;
  final exp = dailyTaskExpOf(special);
  for (final tier in dailyTaskStageRewardsOf((t) => ctx.tables?.call(t))) {
    if (tier.coinIndex == null) continue;
    if (exp >= tier.id && !dailyTaskStageClaimed(special, tier.id)) return true;
  }
  return false;
}

/// 面板剩余天数（`startTime + continueTime 天 − 现在`，向上取整）；算不出 → null。
int? dailyTaskRemainDays(DailyContext ctx) {
  final d = ctx.dailyTaskSpecial is Map
      ? ctx.dailyTaskSpecial as Map
      : dailyTaskSpecialOf(ctx.rawInfo);
  if (d == null) return null;
  final start = asInt(d['startTime']);
  final helper = dailyTaskHelperRow(
    ctx.tables?.call('DailyTaskHelper'),
    ctx.tables?.call('Common'),
  );
  if (helper == null) return null;
  final cont = asInt(helper['continueTime']);
  if (start <= 0 || cont <= 0) return null;
  final left = start + cont * _oneDayMs - ctx.serverTime.millisecondsSinceEpoch;
  if (left <= 0) return 0;
  return (left / _oneDayMs).ceil();
}

/// 今天签到、在线奖励和进度档位都领完了吗（后台续跑判据，见 `TaskInfo.isFinished`）。
///
/// * 面板已过期 → `true`（今天不用再跑）；
/// * 今天还能签到，或判不出能不能签 → `false`（先跑一趟再说）；
/// * 还有可领的进度档位（`DailyTaskReward`）→ `false`；
/// * 在线奖励还没领（进行中 / 已可领）→ `false`；
/// * 在线奖励已领（`status==3`）→ `true`。
bool? dailyTaskGiftFinished(DailyContext ctx, Map<String, Object?> params) {
  if (dailyTaskExpired(ctx) == true) return true;
  if (dailyTaskCanSignIn(ctx) != false) return false;
  if (dailyTaskHasClaimableStage(ctx)) return false;
  return dailyOnlineQuestStatusDerived(ctx) == 3;
}

/// 今天是否可签到（官方 `DailyTaskManager.canSigin`）。存档没有 `dailyTaskSpecial` → null（判不了）。
bool? dailyTaskCanSignIn(DailyContext ctx) {
  final d = ctx.dailyTaskSpecial;
  if (d is! Map) return null;
  final last = asInt(d['lastSignInTime']);
  if (last <= 0) return true;
  final dayStart = DateTime(
    ctx.serverTime.year,
    ctx.serverTime.month,
    ctx.serverTime.day,
  );
  return dayStart.millisecondsSinceEpoch - last >= _oneDayMs;
}

/// 存档里在线任务（`970002`）的状态（1 进行中 / 2 可领 / 3 已领）；读不到 → 0。
int dailyOnlineQuestStatus(DailyContext ctx) {
  final q = ctx.questMap[kDailyOnlineTaskId];
  return q is Map ? asInt(q['status']) : 0;
}

/// 在线任务行（`DailyTask[970002]`，含 `targetNum`/`targetId`）；缺表 / 缺行 → null。
Map? dailyOnlineTaskRow(DailyContext ctx) {
  final t = ctx.tables?.call('DailyTask');
  if (t is! Map) return null;
  final row = t['$kDailyOnlineTaskId'] ?? t[kDailyOnlineTaskId];
  return row is Map ? row : null;
}

/// 在线任务在镜像 `info.quest` 里那一格的**原始进度秒数**（`progress[targetId]`）；
/// 读不到 → null。**只作"没有快照时"的兜底**（正常一律走快照，见模型文件头）。
int? dailyOnlineQuestProgress(DailyContext ctx) {
  final row = dailyOnlineTaskRow(ctx);
  if (row == null) return null;
  final q = ctx.questMap[kDailyOnlineTaskId];
  if (q is! Map) return null;
  final p = q['progress'];
  if (p is! Map) return null;
  final tid = asInt(row['targetId']);
  final v = p['$tid'] ?? p[tid];
  return v == null ? null : asInt(v);
}

/// 推导在线任务**状态**（服务端 `status` 优先；`==1` 且本地已够 → `2`）。
/// 读不到配置行 → 退回服务端原始状态（不猜）。
/// 唯一数学在 `service/online_progress.dart`（所有累计在线型任务共用）。
int dailyOnlineQuestStatusDerived(DailyContext ctx) {
  final raw = dailyOnlineQuestStatus(ctx);
  final row = dailyOnlineTaskRow(ctx);
  if (row == null) return raw;
  return derivedStatus(
    raw,
    ctx.progressSnaps[kDailyOnlineTaskId],
    asInt(row['targetId']),
    asInt(row['targetNum']),
    ctx.serverTime,
  );
}

/// 在线任务离可领还差多少**分钟**（推导，向上取整）；配置行都读不到 → null。
///
/// **尽量给确定数字**（不退化成"在线时长不足"）：优先用快照推导；没有快照 → 退回镜像
/// 里那一格的原始值；连原始值都没有（新号还没攒过）→ 当作"还没攒"给满时长。
int? dailyOnlineGapMinutesDerived(DailyContext ctx) {
  final row = dailyOnlineTaskRow(ctx);
  if (row == null) return null;
  final targetId = asInt(row['targetId']);
  final target = asInt(row['targetNum']);
  final g = gapMinutes(
    ctx.progressSnaps[kDailyOnlineTaskId],
    targetId,
    target,
    ctx.serverTime,
  );
  if (g != null) return g;
  final raw = dailyOnlineQuestProgress(ctx);
  if (raw != null && target > 0) {
    final remain = target - raw;
    return remain <= 0 ? 0 : (remain / 60).ceil();
  }
  return target > 0 ? (target / 60).ceil() : null;
}

/// 下一次值得检查的**服务器时刻**：可领 → 现在；进行中且有快照 → 到期时刻；
/// 读不到配置 / 快照 → null（不猜）。
DateTime? dailyOnlineNextCheckAt(DailyContext ctx) {
  final st = dailyOnlineQuestStatusDerived(ctx);
  if (st == 2) return ctx.serverTime;
  if (st != 1) return null;
  final row = dailyOnlineTaskRow(ctx);
  if (row == null) return null;
  final targetId = asInt(row['targetId']);
  final targetNum = asInt(row['targetNum']);
  if (targetNum <= 0) return null;
  // 到点 = 本地推导 + 领取余量（`claimDueAt`，见 online_progress 的 kClaimMargin）：
  // 拿到的永远是未来时刻，服务端翻状态前不会抢跑。
  final due = claimDueAt(
    ctx.progressSnaps[kDailyOnlineTaskId],
    targetId,
    targetNum,
  );
  if (due == null) return null;
  return due.isBefore(ctx.serverTime) ? ctx.serverTime : due;
}

/// 面板是否已过期（`startTime + continueTime天`，官方 `DailyTaskManager.overTime`）。
/// 拿不到 `startTime` / `continueTime` → null（**不猜**）。
bool? dailyTaskExpired(DailyContext ctx) {
  final d = ctx.dailyTaskSpecial;
  if (d is! Map) return null;
  final start = asInt(d['startTime']);
  final helper = dailyTaskHelperRow(
    ctx.tables?.call('DailyTaskHelper'),
    ctx.tables?.call('Common'),
  );
  if (helper == null) return null;
  final cont = asInt(helper['continueTime']);
  if (start <= 0 || cont <= 0) return null;
  final over = start + cont * _oneDayMs;
  return ctx.serverTime.millisecondsSinceEpoch > over;
}

/// `DailyTaskHelper` 里目标行；拿不到 → null。
///
/// 两种表结构都兼容：测试夹具的键就是 helper id（直接按键查）；内置真实表按
/// **日期**当键（如 `20230310`），helper id 藏在每行的 `id` 字段里，需遍历匹配。
Map? dailyTaskHelperRow(Object? helperTable, Object? commonTable) {
  if (helperTable is! Map) return null;
  final id = dailyTaskSpecialId(commonTable);
  if (id == null) return null;
  final direct = helperTable['$id'] ?? helperTable[id];
  if (direct is Map) return direct;
  for (final row in helperTable.values) {
    if (row is Map && asInt(row['id']) == id) return row;
  }
  return null;
}

/// `Common.dailyTaskSpecial`（= `DailyTaskHelper` 的表键，实测 `10115110`）；拿不到 → null。
int? dailyTaskSpecialId(Object? commonTable) {
  if (commonTable is! Map) return null;
  final row = commonTable['1'] ?? commonTable[1];
  if (row is! Map) return null;
  final v = asInt(row['dailyTaskSpecial'], orElse: -1);
  return v <= 0 ? null : v;
}

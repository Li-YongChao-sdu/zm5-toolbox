import '../core/util.dart';
import 'task.dart';

/// 云梯（登云梯），官方模块 `modules/cloudLadder/`，活动名 `cloudLadder`。
///
/// **官方怎么跑**（反编译源码 `swf/decompiled/scripts/modules/cloudLadder/`）：
/// * 棋盘走到 `CloudLadderHelp[1].maxCount`（=120）格：免费档
///   `scene.activityHandler.cloudLadder {}`（`CloudLadderProxy.as:90`）；花点券的
///   「再来一次」档 `cloudLadderWithTicket {type:0}`（100 点券）**我们不发**。
/// * 免费次数 = `CloudLadderHelp[1].dayFreeCount` − 存档 `everyDaySetting.cloudLadderCount`
///   （已用；`CloudLadderModule.as:158` `updateText`）。
/// * 落点 `event==1`（「再来一次」格）→ 客户端 `isFree` 为真，可**再免费走一次**
///   （`CloudLadderMediator.as:48-52` → `viewer.updateFree()`；再走判据
///   `remain > 0 || isFree`，`CloudLadderMediator.as:88-93`）。
/// * 领奖 `scene.activityHandler.getCloudLadderReward {i}`，`i` = 里程碑下标
///   （阈值 `CloudLadderHelp[1].cloudLadder = "6;40;80;120"` ↔ 奖励 `rewardId = "4450;4451;4452;4453"`）。
///   可领判据 = `pos ≥ 阈值[i]` 且 `cloudLadder.reward` 里没有 `i`（`CloudLadderProxy.as:59-88`）。
///
/// **我们的做法（P0 对齐）**：一次 run = 把今天的免费步数走完（含「再来一次」续走），
/// 再把**已到、未领**的里程碑逐个领掉。免费次数与棋盘位置都由服务端回包给，我们照读。
/// **绝不碰点券那条**（`cloudLadderWithTicket` 不在本任务路由里）。
///
/// **✅ 真服已验证**（2026-10-20，账号 test，`tool/probe_cloud_ladder.dart --play`）：
/// `cloudLadder {}` → `code 200` + `operate[{start:0,point:6,endPos:6,event:0,give:[]}]`
/// + `everyDaySetting.cloudLadderCount` 0→1 + `cloudLadder{pos:6,event:0}`；
/// `getCloudLadderReward {i:0}` → `code 200` + `give`（3 件道具）+ `cloudLadder.reward["0"]`。
const String kCloudLadderChessRoute = 'scene.activityHandler.cloudLadder';
const String kCloudLadderRewardRoute =
    'scene.activityHandler.getCloudLadderReward';
const List<String> cloudLadderRoutes = <String>[
  kCloudLadderChessRoute,
  kCloudLadderRewardRoute,
];

/// 活动 id 的**兜底值**（`Activity 2027`）。
///
/// 活动返场时以 `FunctionOpen.cloudLadder` 的当期 `activityId` 为准
/// （见 `service/rules/activity_lookup.dart`）；这里只在 catalog 认不出 FunctionOpen 时兜底。
const int kCloudLadderActivityId = 2027;

/// 「再来一次」续走的**兜底上限**：防服务端反复给 `event==1` 时无限打转
/// （真服一次 run 正常只走 `dayFreeCount` 步 + 少量续走，远小于这个数）。
const int kCloudLadderMaxRolls = 20;

/// 「登云梯」—— 掷骰走云梯 + 到里程碑领奖（每日免费次数）。
class CloudLadderTask implements Task {
  const CloudLadderTask();

  @override
  TaskInfo get info => TaskInfo(
        type: 'cloud_ladder',
        title: '登云梯',
        // 用户 2026-10-20：不要问号提示。
        description: '',
        group: '活动',
        sub: '活动玩法',
        routes: cloudLadderRoutes,
        // 活动门控：当期 `Activity`（`FunctionOpen.cloudLadder` 指过去）+ 6 级。
        isActivity: true,
        activityId: kCloudLadderActivityId,
        functionOpenName: 'cloudLadder',
        // 掷骰落点 / 领奖发什么是回包说了算 → 判不了。
        bagRewards: BagRewards.deferred(),
        // 但服务端在**掷骰那一刻**要求「材料背包和消耗品背包需各预留一个格子」
        // （2026-11-18 日志 11:33 / 20:33 被拒 → 走 0 步）。这是配置里的硬门槛，
        // 不依赖「发什么」，单独声明后引擎会先腾位再开跑。
        bagReserve: const BagReserve(material: 1, consume: 1),
        // 可执行后缀（「剩余 N/M 次」）由门槛规则（cloudLadder）给；完成态文案在这里兜底。
        statusCopy: const TaskStatusCopy(done: '今日已领'),
        params: const <TaskParam>[],
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => runCloudLadder(ctx);
}

/// 云梯配置（`CloudLadderHelp` 唯一一行）。
class CloudLadderConfig {
  const CloudLadderConfig({
    required this.dayFreeCount,
    required this.maxCount,
    required this.thresholds,
    required this.rewardId,
  });

  /// 每日免费次数（`dayFreeCount`）。
  final int dayFreeCount;

  /// 棋盘总格数（`maxCount`）。
  final int maxCount;

  /// 里程碑阈值（`cloudLadder`，如 `[6,40,80,120]`）。
  final List<int> thresholds;

  /// 里程碑奖励 id（`rewardId`，分号分隔，与 [thresholds] 一一对应）。
  final String rewardId;
}

/// 读 `CloudLadderHelp` 配置；**表缺失 / `dayFreeCount` 不合法** → null（调用方失败，不猜）。
CloudLadderConfig? cloudLadderConfig(Object? table) {
  if (table is! Map) return null;
  Object? row;
  for (final v in table.values) {
    if (v is Map) {
      row = v;
      break;
    }
  }
  if (row is! Map) return null;
  final free = asInt(row['dayFreeCount'], orElse: -1);
  if (free < 0) return null;
  final thresholds = <int>[
    for (final s in '${row['cloudLadder'] ?? ''}'.split(';'))
      if (int.tryParse(s.trim()) != null) int.parse(s.trim()),
  ];
  return CloudLadderConfig(
    dayFreeCount: free,
    maxCount: asInt(row['maxCount']),
    thresholds: thresholds,
    rewardId: '${row['rewardId'] ?? ''}',
  );
}

/// 今天**还能免费走几步** = `dayFreeCount` − 已用；不为负。
int cloudLadderFreeLeft({required int dayFreeCount, required int used}) {
  final left = dayFreeCount - used;
  return left < 0 ? 0 : left;
}

/// 今日免费「剩余 / 上限」（任务与状态规则**共用这一处算法**）；表缺失 → null（不猜）。
({int left, int total})? cloudLadderFreeState(
  Object? table,
  Map<String, dynamic> everyDay,
) {
  final cfg = cloudLadderConfig(table);
  if (cfg == null) return null;
  final used = asInt(everyDay['cloudLadderCount']);
  return (
    left: cloudLadderFreeLeft(dayFreeCount: cfg.dayFreeCount, used: used),
    total: cfg.dayFreeCount,
  );
}

/// 棋盘当前位置（`info.cloudLadder.pos`）；缺失 / 认不出 → 0（服务端零值会省略字段）。
int cloudLadderPos(Object? cloudLadder) =>
    cloudLadder is Map ? asInt(cloudLadder['pos']) : 0;

/// 最后一次落点事件（`info.cloudLadder.event`）；缺失 → 0。
/// `1` = 「再来一次」→ 可再免费走一步。
int cloudLadderEvent(Object? cloudLadder) =>
    cloudLadder is Map ? asInt(cloudLadder['event']) : 0;

/// 已领里程碑下标（`info.cloudLadder.reward` 的键，按升序）。
List<int> cloudLadderClaimed(Object? cloudLadder) {
  if (cloudLadder is! Map) return const <int>[];
  final r = cloudLadder['reward'];
  if (r is! Map) return const <int>[];
  final out = <int>[
    for (final k in r.keys)
      if (int.tryParse('$k') != null) int.parse('$k'),
  ];
  out.sort();
  return out;
}

/// 已到（`pos ≥ 阈值`）、未领的里程碑下标（按升序）。
List<int> cloudLadderClaimable({
  required List<int> thresholds,
  required int pos,
  required List<int> claimed,
}) {
  final out = <int>[];
  for (var i = 0; i < thresholds.length; i++) {
    if (pos < thresholds[i]) break;
    if (!claimed.contains(i)) out.add(i);
  }
  return out;
}

/// 回包里的 `everyDaySetting.cloudLadderCount`（今日已用）；判不了 → null。
int? cloudLadderCountOf(Object? resp) {
  if (resp is! Map) return null;
  final ed = resp['everyDaySetting'];
  return ed is Map ? asInt(ed['cloudLadderCount']) : null;
}

/// 回包里的 `cloudLadder` 棋盘对象（`{pos, event, reward}`）；没有 → null。
Object? cloudLadderBoardOf(Object? resp) {
  if (resp is! Map) return null;
  final cl = resp['cloudLadder'];
  return cl is Map ? cl : null;
}

/// 执行本体：走免费步（含「再来一次」续走）→ 领已到未领的里程碑。
Future<TaskResult> runCloudLadder(TaskContext ctx) async {
  final cfg = cloudLadderConfig(ctx.tables?.call('CloudLadderHelp'));
  if (cfg == null) return const TaskResult.fail('登云梯：缺 CloudLadderHelp 配置表');

  var used = asInt(ctx.daily?.everyDay['cloudLadderCount']);
  var board = ctx.daily?.cloudLadder;
  var pos = cloudLadderPos(board);
  var lastEvent = cloudLadderEvent(board);

  var rolled = 0;
  String? lastErr;
  for (var i = 0; i < kCloudLadderMaxRolls; i++) {
    final left = cloudLadderFreeLeft(dayFreeCount: cfg.dayFreeCount, used: used);
    // 有免费步，或上一次落在「再来一次」格 → 都还能免费走。
    if (left <= 0 && lastEvent != 1) break;
    final resp = await safeRequest(ctx, kCloudLadderChessRoute, <String, Object?>{});
    final err = resp == null ? '无回包' : serverError(resp);
    if (err != null) {
      ctx.log.warn('task', '登云梯 第 ${i + 1} 次被拒（$err），停止后续');
      lastErr = err;
      break;
    }
    rolled++;
    final u = cloudLadderCountOf(resp);
    if (u != null) used = u;
    board = cloudLadderBoardOf(resp) ?? board;
    pos = cloudLadderPos(board);
    lastEvent = cloudLadderEvent(board);
    // 逐步明细只进 debug（含格号）；用户看结尾那行汇总即可。
    ctx.log.debug('task', '登云梯 第 $rolled 步 → 棋盘第 $pos 格（event=$lastEvent）');
  }

  // 领奖：把**已到、未领**的里程碑逐个领取（i = 里程碑下标）。
  final claimed = cloudLadderClaimed(board);
  final claimable = cloudLadderClaimable(
    thresholds: cfg.thresholds,
    pos: pos,
    claimed: claimed,
  );
  var gained = 0;
  for (final idx in claimable) {
    final resp =
        await safeRequest(ctx, kCloudLadderRewardRoute, <String, Object?>{'i': idx});
    if (resp == null || serverError(resp) != null) {
      ctx.log.debug('task', '登云梯 里程碑 #$idx 领奖未成功');
      continue;
    }
    gained++;
  }
  if (claimable.isNotEmpty) {
    ctx.log.debug('task', '登云梯 本次新领 ${claimable.join('、')} 档里程碑');
  }

  final head = '登云梯：走 $rolled 步、领 $gained 档';
  final got = ctx.gainedSummary;
  final tail = got == null ? '' : '：$got';
  if (lastErr != null) return TaskResult.fail('$head$tail（$lastErr）');
  if (ctx.failures.isNotEmpty || ctx.aborted) {
    return TaskResult.fail('${ctx.summarize()}$tail');
  }
  if (rolled == 0 && gained == 0) {
    return TaskResult.ok('登云梯：今日免费次数已用尽$tail');
  }
  return TaskResult.ok('$head$tail');
}

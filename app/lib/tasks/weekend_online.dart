import '../core/util.dart';
import 'gain_log.dart';
import 'service/online_progress.dart';
import 'task.dart';

/// 周末在线奖励（`Activity id=230`，档位来自 `OnlineReward` 表 `960001..960006`）。
///
/// **官方怎么跑**：
/// * 档位 = `OnlineReward` 表 `taskClass==96` 那 6 条（`label` 是 getter、存不住，
///   一律按 `taskClass` 筛）；`targetNum` 单位是**秒**（960002=120s=在线 2 分钟、
///   960003=300、960004=600、960005=1200）；960001=1s 是首档；
///   **960006 `targetNum=0`** 是「累计领取 5 档」的累计奖
///   （官方 `OnlineRewardManager.currAndTotal` 固定 `total=5`）。
/// * 档位状态在存档 `info.quest` 里：`status` 1 进行中 / 2 可领 / 3 已领。
/// * 领取 = `scene.questHandler.commitQuest {qId}`
///   （`modules/onlineReward/OnlineRewardMediator.as:24-33`、
///   `modules/activity/view/AOnlineRewardMediator.as:28-37`）：拿当前可领（`status==2`）
///   那一条发包，回包 `give`（末项可能是 `type=="buff"`）+ `newQuest` + `quest{id,status}`。
/// * 时间窗：Activity 230 `weekDay="0;5;6"`（周五/六/日）→ 用 `weekendOnly` 规则；
///   同时挂 `activityOpen`（`shelfTime/underTime` 窗口）。
///
/// **我们拆成两条任务**（用户 2026-10-18 拍板，按奖励类型分）：
/// * [WeekendOnlineBuffTask]（`weekend_online_buff`）—— 只领**发 buff 的档**
///   （`OnlineReward[id].rewardId → Reward[rewardId].type=="buff"`，即首档 960001）。
/// * [WeekendOnlineTask]（`weekend_online`）—— 领**其余档**（960002..960006）。
///   两条任务**互不依赖**：不做「先领 buff 档再领其余档」的专门编排；若累计档
///   因为 buff 档还没领而下发不到，[WeekendOnlineTask] 只在**日志里提示一句**
///   「需要先领 buff 档」。
///
/// **我们的做法（P0 对齐）**：逐条把（**推导**）`status==2` 的档位 `commitQuest` 领掉；
/// **绝不自造倒计时** —— 够不够看服务端下发的 `status`，但**「还差几分钟」的推导**
/// 一律走**唯一模型** `service/online_progress.dart`（快照底数 + 本地流逝，与官方
/// `OnlineTaskCmd` 的本地倒计时同源；不轮询服务器）。
const String _routeCommitQuest = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[_routeCommitQuest];

/// 周末在线奖励的父活动 id（`Activity` 表：`weekDay="0;5;6"`）。
const int kWeekendOnlineActivityId = 230;

/// 周末在线·**buff 档**（发的是 buff 的那几档；当前配置里 = 首档 960001）。
class WeekendOnlineBuffTask implements Task {
  const WeekendOnlineBuffTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'weekend_online_buff',
    title: '周末在线·buff',
    description: '只领发 buff 的档位；其余档用「周末在线奖励」领',
    group: '每日',
    sub: 'Buff祝福',
    routes: _routes,
    isActivity: true,
    activityId: kWeekendOnlineActivityId,
    bagRewards: BagRewards.deferred(),
    statusCopy: TaskStatusCopy(done: '今日已领'),
    // buff 档不进后台：它登录即可领、没有等待到点的必要，弹窗不显示后台开关
    //（用户 2026-11-05）。「周末在线奖励」仍保留后台候领，两条任务分开。
    params: <TaskParam>[],
  );

  @override
  Future<TaskResult> run(TaskContext ctx) =>
      _runWeekendOnline(ctx, buff: true, label: '周末在线·buff');
}

/// 周末在线奖励（**其余档**：领道具 / 累计奖那几档）。
class WeekendOnlineTask implements Task {
  const WeekendOnlineTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'weekend_online',
    title: '周末在线奖励',
    description: '领除 buff 外的在线奖励档',
    group: '每日',
    sub: '每日领取',
    routes: _routes,
    // 活动门控：Activity 230（周末 weekDay=0;5;6 + shelf/under 窗口）。
    isActivity: true,
    activityId: kWeekendOnlineActivityId,
    // 领到什么是领取回包说了算（`give`，末项可能是 buff）。
    bagRewards: BagRewards.deferred(),
    // 可执行后缀（`可领 N 档`）、不可执行原因（「仅周末开放」）、待完成后缀
    // （`在线还差 N 分钟` / `还差 N 档`）、结构化详情（逐档）都由门槛/详情规则给。
    statusCopy: TaskStatusCopy(done: '今日已领'),
    background: TaskBackgroundMode.waitClaim,
    params: <TaskParam>[],
    isFinished: weekendOnlineRewardsFinished,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) =>
      _runWeekendOnline(ctx, buff: false, label: '周末在线奖励');
}

/// 两条周末在线任务的**公共执行体**（唯一差别 = 领哪一子集的档位）。
Future<TaskResult> _runWeekendOnline(
  TaskContext ctx, {
  required bool buff,
  required String label,
}) async {
  final table = ctx.tables?.call('OnlineReward');
  if (table is! Map) return const TaskResult.fail('缺 OnlineReward 配置表');
  final tiers = weekendOnlineTiersOf(ctx.tables, table, buff: buff);
  final daily = ctx.daily;
  if (daily == null) return const TaskResult.fail('缺少存档任务列表');

  final now = daily.serverTime;
  final snaps = daily.progressSnaps;
  // **循环领**：每轮从**最新镜像**重取可领（推导 `status==2`）档位，直到一轮里
  // 一个新档都没有为止。原因：累计档 `960006`（累计领 5 档）会在前 5 档领完后
  // **当场**变可领 —— 开工前一次性算好 ids 会漏掉它（用户报「一次领不完」）。
  // 上限取档位数（+1）防死循环。
  final sent = <int>{};
  // 领取回执：发出几条 commitQuest、其中几条真的回了奖励（见 `ClaimTally`）。
  final tally = ClaimTally();
  final maxRounds = tiers.length + 1;
  // 累计档要拿**全集**（含 buff 档）判：两条任务各看一个子集，单看"其余档"永远凑不齐 5 档。
  final all = weekendOnlineTiers(table);
  for (var round = 0; round < maxRounds; round++) {
    final qm = daily.liveQuestMap?.call() ?? daily.questMap;
    final cum = weekendOnlineCumulativeClaimable(all, qm);
    final ids = <int>[
      for (final t in tiers)
        if (!sent.contains(t.id) &&
            weekendOnlineTierStatus(t, qm, snaps, now,
                    cumulativeClaimable: cum) ==
                2)
          t.id,
    ];
    if (ids.isEmpty) break;
    for (final id in ids) {
      sent.add(id);
      tally.add(
        await call(ctx, _routeCommitQuest, <String, Object?>{'qId': id}),
      );
    }
  }
  if (sent.isEmpty) {
    if (!buff) _hintBuffFirst(ctx, table);
    return const TaskResult.ok('今日没有可领的在线奖励档位');
  }

  // 文案要说清**领到了什么**（`ctx.gainedSummary` 由 `request` 单点收口累加）。
  final got = ctx.gainedSummary;
  final tail = got == null ? '' : '：$got';
  // 200 却一条奖励都没回 = 领取没生效（多半是本地倒计时抢跑了几秒，服务端还没翻
  // 状态 / 认为已领）。报失败 → 后台条目暂停标红等你，而不是一遍遍静默重领。
  if (tally.allSilent) {
    // 真发失败（超时/错误码）已经记在 `failures` 里 → 用那句更具体的；
    // 200 却没回奖才是「领取未生效」。
    return TaskResult.fail(
      ctx.failures.isEmpty
          ? '领取 ${tally.sent} 个在线奖励档位未生效（回包没有奖励）'
          : '${ctx.summarize()}$tail',
    );
  }
  final head = tally.partlySilent
      ? '领取 ${tally.sent} 个在线奖励档位（${tally.gave} 个回奖）'
      : '领取 ${tally.sent} 个在线奖励档位';
  return ctx.failures.isEmpty
      ? TaskResult.ok('$head$tail')
      : TaskResult.fail('${ctx.summarize()}$tail');
}

/// 其余档一档都领不到、而 **buff 档还没领**时，日志提示一句（用户 2026-10-18 拍板：
/// 不做「先领 buff 再领其余」的专门编排，靠日志提示）。
///
/// 判据：配置里确实有 buff 档，且它还没被领（存档 `status != 3`）。
void _hintBuffFirst(TaskContext ctx, Object table) {
  final buffTiers = weekendOnlineTiersOf(ctx.tables, table, buff: true);
  if (buffTiers.isEmpty) return;
  final qm = ctx.daily?.liveQuestMap?.call() ?? ctx.daily?.questMap ?? const {};
  final unclaimed = buffTiers.any(
    (t) => weekendOnlineQuestStatus(qm, t.id) != 3,
  );
  if (!unclaimed) return;
  ctx.log.warn('task', '周末在线：还有 buff 档没领，累计奖励要等它领完才会出现（先跑「周末在线·buff」）');
}

/// 一个在线奖励档位（来自 `OnlineReward` 表）。
class WeekendOnlineTier {
  const WeekendOnlineTier({
    required this.id,
    required this.targetNum,
    required this.targetId,
    required this.rewardId,
    required this.describe,
  });

  /// 档位 id（`960001..960006`）。
  final int id;

  /// 门槛，**单位秒**（0 = 累计奖，无倒计时）。
  final int targetNum;

  /// `progress` 字典里对应的键（`OnlineTaskCmd` 读 `progress[configVo.targetId]`）。
  final int targetId;

  /// 奖励配置 id（`OnlineReward.rewardId` → `Reward[id]`，判 buff / 领奖文案用）。
  final int rewardId;

  /// 官方说明（`describe`，如 `在线2分钟` / `累计领取5档`）。
  final String describe;
}

/// `OnlineReward` 表里 `taskClass==96` 的档位（按 id 升序）。表缺失 → 空列表。
///
/// **筛法**：`label` 是 getter、存不住，只按 `taskClass` 筛（表里 6 条全是 96）。
List<WeekendOnlineTier> weekendOnlineTiers(Object? table) {
  if (table is! Map) return const <WeekendOnlineTier>[];
  final out = <WeekendOnlineTier>[];
  for (final v in table.values) {
    if (v is! Map) continue;
    if (asInt(v['taskClass']) != 96) continue;
    final id = asInt(v['id'], orElse: -1);
    if (id < 0) continue;
    out.add(
      WeekendOnlineTier(
        id: id,
        targetNum: asInt(v['targetNum']),
        targetId: asInt(v['targetId']),
        rewardId: asInt(v['rewardId'], orElse: -1),
        describe: '${v['describe'] ?? ''}',
      ),
    );
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

/// 某一档是不是**发 buff** 的档：`OnlineReward.rewardId → Reward[rewardId].type == "buff"`。
///
/// 认不出（没 `Reward` 表 / 没有该行 / 没有 `type`）→ false（不猜成 buff）。
bool weekendOnlineTierIsBuff(
  Object? Function(String)? tables,
  WeekendOnlineTier t,
) {
  final reward = tables?.call('Reward');
  if (reward is! Map || t.rewardId <= 0) return false;
  final row = reward['${t.rewardId}'] ?? reward[t.rewardId];
  return row is Map && '${row['type']}' == 'buff';
}

/// 按奖励类型筛档位：`buff=true` → 发 buff 的档；`false` → 其余档。
List<WeekendOnlineTier> weekendOnlineTiersOf(
  Object? Function(String)? tables,
  Object? table, {
  required bool buff,
}) => <WeekendOnlineTier>[
  for (final t in weekendOnlineTiers(table))
    if (weekendOnlineTierIsBuff(tables, t) == buff) t,
];

/// 某档在存档 `info.quest` 里的状态（1 进行中 / 2 可领 / 3 已领）；读不到 → 0。
int weekendOnlineQuestStatus(Map<int, dynamic> questMap, int id) {
  final q = questMap[id];
  return q is Map ? asInt(q['status']) : 0;
}

/// 某档在镜像 `info.quest` 里那一格的**原始进度秒数**（`progress[targetId]`）；
/// 读不到 → null。**只作"没有快照时"的兜底**（正常一律走快照，见模型文件头）。
int? weekendOnlineQuestProgress(
  Map<int, dynamic> questMap,
  WeekendOnlineTier t,
) {
  final q = questMap[t.id];
  if (q is! Map) return null;
  final p = q['progress'];
  if (p is! Map) return null;
  final v = p[t.targetId] ?? p['${t.targetId}'];
  return v == null ? null : asInt(v);
}

/// 某档的**推导状态**（服务端 `status` 优先；`==1` 且本地已够 → `2`）。
///
/// 唯一数学在 `service/online_progress.dart`（所有累计在线型任务共用，别在这里另写）。
int weekendOnlineTierStatus(
  WeekendOnlineTier t,
  Map<int, dynamic> questMap,
  Map<int, QuestProgressSnapshot> snaps,
  DateTime now, {
  /// 「累计领取 N 档」这类**没有倒计时**的累计档（`targetNum <= 0`）现在能不能领。
  ///
  /// 服务端不一定当场把它的 `status` 推成 2，本地按官方规则推（见
  /// [weekendOnlineCumulativeClaimable]）—— 与"时间档按本地倒计时抬成可领"同一套做法。
  bool cumulativeClaimable = false,
}) {
  final raw = weekendOnlineQuestStatus(questMap, t.id);
  // buff 档在配置里是 targetNum=1（文案「在线0分钟」）：登录即可领。
  // 没有进度快照时不能等 1 秒推导，否则会一直卡在「待完成/还差1档」。
  if (raw == 1 && t.targetNum == 1) return 2;
  // 累计档（targetNum<=0）服务端不一定下发 quest；只要时间档全领完，
  // 缺记录（raw==0）和进行中（raw==1）都应当按「可领」处理。否则会永远
  // 显示「已完成」但第 5 档从不出现（bug#10）。
  if ((raw == 0 || raw == 1) && cumulativeClaimable && t.targetNum <= 0) {
    return 2;
  }
  return derivedStatus(raw, snaps[t.id], t.targetId, t.targetNum, now);
}

/// **累计档**（`targetNum <= 0`，如 `960006`「累计领取 5 档」）现在能不能领。
///
/// 判据（官方 `OnlineRewardManager.currAndTotal` 的固定 `total=5`）：**所有时间档
/// （含 buff 档）都已领（`status==3`）**，且累计档自己**还没领**。
///
/// 为什么要本地判：这类档没有 `targetNum`，[derivedStatus] 算不出来 → 只能干等服务器
/// 下发 `status=2`；可「可领 N 档」只数 `status==2`，于是永远少数这一档（bug#10）。
bool weekendOnlineCumulativeClaimable(
  List<WeekendOnlineTier> allTiers,
  Map<int, dynamic> questMap,
) {
  if (allTiers.isEmpty) return false;
  final timeTiers = <WeekendOnlineTier>[
    for (final t in allTiers)
      if (t.targetNum > 0) t,
  ];
  final cumTiers = <WeekendOnlineTier>[
    for (final t in allTiers)
      if (t.targetNum <= 0) t,
  ];
  if (timeTiers.isEmpty || cumTiers.isEmpty) return false;
  for (final t in timeTiers) {
    if (weekendOnlineQuestStatus(questMap, t.id) != 3) return false;
  }
  return cumTiers.any((t) => weekendOnlineQuestStatus(questMap, t.id) != 3);
}

/// 奖励任务此刻是否「一趟能拿全」（用于「可领 N 档」提示数字 +1）。
///
/// 三个条件同时成立：
/// 1. 该子集（除 buff 外）的**所有时间档**此刻都可领（id 在 [claimableIds] 里）；
/// 2. 全部时间档（含 buff 首档）此刻都已领（status==3）或可领（status==2）——
///    buff 档不在该子集，必须已领，否则累计档凑不齐；
/// 3. 累计档（targetNum<=0）自己还没领。
///
/// 只改提示数字：累计档仍要等时间档真正领完（status==3）才会发包，执行逻辑不变。
bool weekendOnlineAllClaimableNow(
  List<WeekendOnlineTier> subTiers,
  List<int> claimableIds,
  List<WeekendOnlineTier> allTiers,
  Map<int, dynamic> questMap,
) {
  final subTime = <WeekendOnlineTier>[
    for (final t in subTiers)
      if (t.targetNum > 0) t,
  ];
  if (subTime.isEmpty || subTime.any((t) => !claimableIds.contains(t.id))) {
    return false;
  }
  final subTimeIds = subTime.map((t) => t.id).toSet();
  final allTime = <WeekendOnlineTier>[
    for (final t in allTiers)
      if (t.targetNum > 0) t,
  ];
  for (final t in allTime) {
    final st = weekendOnlineQuestStatus(questMap, t.id);
    if (subTimeIds.contains(t.id)) {
      // 子集内时间档：可领（2）或已领（3）都行。
      if (st != 2 && st != 3) return false;
    } else {
      // 不在该子集的时间档（buff 首档）必须已领，否则累计档凑不齐。
      if (st != 3) return false;
    }
  }
  final cumTiers = <WeekendOnlineTier>[
    for (final t in allTiers)
      if (t.targetNum <= 0) t,
  ];
  return cumTiers.any(
    (t) => weekendOnlineQuestStatus(questMap, t.id) != 3,
  );
}

/// 可领档位 id（**推导**状态 == 2，按档位顺序）。[tiers] 空 → 空列表。
List<int> weekendOnlineClaimableIds(
  List<WeekendOnlineTier> tiers,
  Map<int, dynamic> questMap,
  Map<int, QuestProgressSnapshot> snaps,
  DateTime now, {
  /// **全部**档位（含 buff 档）：判累计档要用它。
  ///
  /// 两条周末在线任务只各看一个子集（buff 档 / 其余档），而「累计领 5 档」要把
  /// 两个子集合起来才算得清 → 子集调用方把全集传进来；不传 = 就用 [tiers]。
  List<WeekendOnlineTier>? allTiers,
}) {
  final all = allTiers ?? tiers;
  final cum = weekendOnlineCumulativeClaimable(all, questMap);
  return <int>[
    for (final t in tiers)
      if (weekendOnlineTierStatus(t, questMap, snaps, now,
              cumulativeClaimable: cum) ==
          2)
        t.id,
  ];
}

/// 是否「这一子集里该领的都领完了」（用**推导**状态）：
/// **没有可领档位** 且 **整档里有的档都领了**。
///
/// * 旧写法只要"领过至少一档"就算完成 —— 于是"领了 4 档、第 5 档还差 10 分钟"也显示
///   已完成（2026-10-17 用户实测截图）。现在：整档 `quest` 里但凡有一个档还没领
///   （进行中 / 未开始）→ 未完成。
/// * **整档里没有这条 quest 的档不参与判定**（`!questMap.containsKey(t.id)` 跳过）：
///   实测（2026-10-17 只读探针，账号 `test`，quest 共 700 条）`960001..960005` 都在整档里，
///   **`960006`（累计领 5 档）不在这 700 条里**。若改成"每条配置档都必须已领"，
///   这个不存在于整档的条件永远不成立 → 「已完成」永远出不来。
bool weekendOnlineCompleted(
  List<WeekendOnlineTier> tiers,
  Map<int, dynamic> questMap,
  Map<int, QuestProgressSnapshot> snaps,
  DateTime now, {
  List<WeekendOnlineTier>? allTiers,
}) {
  if (tiers.isEmpty) return false;
  // 还有可领 → 未完成（累计档的"可领"也要算进来，否则领完 5 档就报已完成）。
  if (weekendOnlineClaimableIds(tiers, questMap, snaps, now,
          allTiers: allTiers)
      .isNotEmpty) {
    return false;
  }
  var claimedAny = false;
  for (final t in tiers) {
    if (!questMap.containsKey(t.id)) {
      // 时间档缺失 = 还没解锁 / 服务端还没同步，不能当「已领」跳过。
      // 累计档缺失已在上面按推导状态处理（可领 → 提前 return）。
      if (t.targetNum > 0) return false;
      continue;
    }
    if (weekendOnlineQuestStatus(questMap, t.id) == 3) {
      claimedAny = true;
    } else {
      return false; // 整档里有却没领完（进行中 / 未开始）→ 未完成
    }
  }
  return claimedAny; // 一档都没领 → 也不算完成
}

/// [TaskInfo.isFinished] 用：**其余档**那一条今天做完了吗。
bool? weekendOnlineRewardsFinished(
  DailyContext ctx,
  Map<String, Object?> params,
) => weekendOnlineFinished(ctx, buff: false);

/// 今天这一子集的在线奖励**做完了吗**（后台续跑判据，见 `TaskInfo.isFinished`）。
///
/// * 玩法今天根本不开放（活动窗过了 / 今天不是配置的开放日）→ `true`：
///   今天不用再跑，后台条目该出队，别挂着一句「仅周末开放」等一整个工作日；
/// * 子集里该领的都领了（[weekendOnlineCompleted]）→ `true`；
/// * 还有没到手的（可领 / 在计时 / 累计档没凑齐）→ `false`，什么时候再来交给
///   `nextCheckAt`（`weekendOnlineNextCheckAt`）；
/// * 认不出（缺 `OnlineReward` 表）→ `null`，不猜。
bool? weekendOnlineFinished(DailyContext ctx, {required bool buff}) {
  final table = ctx.tables?.call('OnlineReward');
  if (table is! Map) return null;
  final tiers = weekendOnlineTiersOf(ctx.tables, table, buff: buff);
  if (tiers.isEmpty) return null;
  if (!_weekendOnlineOpenToday(ctx)) return true;
  return weekendOnlineCompleted(
    tiers,
    ctx.questMap,
    ctx.progressSnaps,
    ctx.serverTime,
    allTiers: weekendOnlineTiers(table),
  );
}

/// 这个玩法今天还开不开（活动日期窗 + 配置的开放日）。
///
/// 口径与门槛规则 `WeekendOnlineRule` 里那道周末门同源（`ActivityEntry` +
/// [parseWeekDays]，都不自己解析时间串）；**认不出 → 当作开放**（不因此少表态）。
bool _weekendOnlineOpenToday(DailyContext ctx) {
  final act = ctx.catalog.getActivity(kWeekendOnlineActivityId);
  if (act == null) return true;
  if (!act.isActive(ctx.serverTime)) return false;
  final days = parseWeekDays(act.weekDay);
  if (days.isEmpty) return true;
  return days.contains(ctx.serverTime.weekday % 7);
}

/// 某档离可领还差多少**分钟**（推导，向上取整）；累计档 / 算不出 → null。
/// **只要能推导出秒数就一定有分钟数**（`online_progress.dart` 保证）；
/// 万一没有快照（如未进档 / 单测），退回镜像里那一格的原始值，仍是数字。
int? weekendOnlineTierGapMinutes(
  WeekendOnlineTier t,
  Map<int, dynamic> questMap,
  Map<int, QuestProgressSnapshot> snaps,
  DateTime now,
) {
  if (t.targetNum <= 0) return null; // 累计档没有"时间差"
  final g = gapMinutes(snaps[t.id], t.targetId, t.targetNum, now);
  if (g != null) return g;
  final raw = weekendOnlineQuestProgress(questMap, t);
  if (raw == null) return null;
  final remain = t.targetNum - raw;
  return remain <= 0 ? 0 : (remain / 60).ceil();
}

/// 下一次值得检查的**服务器时刻**：有档位现在可领 → 返回 [now]；否则取最近一个
/// “还在进行、且快照能算出到期时刻”的时间档。算不出 / 只剩累计档 → null（不猜）。
DateTime? weekendOnlineNextCheckAt(
  List<WeekendOnlineTier> tiers,
  Map<int, dynamic> questMap,
  Map<int, QuestProgressSnapshot> snaps,
  DateTime now,
) {
  DateTime? best;
  for (final t in tiers) {
    final st = weekendOnlineTierStatus(t, questMap, snaps, now);
    if (st == 2) return now;
    if (st != 1 || t.targetNum <= 0) continue;
    // 到点 = 本地推导 + 领取余量（`claimDueAt`）：不抢在服务端翻状态之前发包。
    final due = claimDueAt(snaps[t.id], t.targetId, t.targetNum);
    if (due == null) continue;
    final at = due.isBefore(now) ? now : due;
    if (best == null || at.isBefore(best)) best = at;
  }
  return best;
}

/// 离「下一档可领」最近还差多少分钟（推导）；算不出 → null。
int? weekendOnlineNearestGapMinutes(
  List<WeekendOnlineTier> tiers,
  Map<int, dynamic> questMap,
  Map<int, QuestProgressSnapshot> snaps,
  DateTime now,
) {
  var best = -1;
  for (final t in tiers) {
    final st = weekendOnlineTierStatus(t, questMap, snaps, now);
    if (st == 2 || st == 3) continue;
    final gap = weekendOnlineTierGapMinutes(t, questMap, snaps, now);
    if (gap == null || gap <= 0) continue;
    if (best < 0 || gap < best) best = gap;
  }
  return best < 0 ? null : best;
}

/// 「**还差几档**」—— 只作**没有分钟可算时的兜底数字**（如时间档已全领、只剩累计档），
/// 仍是确定数字（不退化成定性）。
///
/// 先看时间档还差几档；时间档全领完 → 看累计档（`targetNum<=0`）领没领。
int? weekendOnlineCumulativeRemaining(
  List<WeekendOnlineTier> tiers,
  Map<int, dynamic> questMap,
) {
  if (tiers.isEmpty) return null;
  final timeTiers = <WeekendOnlineTier>[
    for (final t in tiers)
      if (t.targetNum > 0) t,
  ];
  final claimedTime = timeTiers
      .where((t) => weekendOnlineQuestStatus(questMap, t.id) == 3)
      .length;
  if (claimedTime < timeTiers.length) return timeTiers.length - claimedTime;
  // 时间档全领完 → 只剩累计档。
  final cumTiers = <WeekendOnlineTier>[
    for (final t in tiers)
      if (t.targetNum <= 0) t,
  ];
  final claimedCum = cumTiers
      .where((t) => weekendOnlineQuestStatus(questMap, t.id) == 3)
      .length;
  return claimedCum < cumTiers.length ? cumTiers.length - claimedCum : null;
}

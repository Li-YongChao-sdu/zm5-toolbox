import '../core/util.dart';
import '../domain/function_open.dart';
import '../domain/reward_items.dart';
import '../game/archive.dart';
import 'gain_log.dart';
import 'service/online_progress.dart';
import 'task.dart';
import 'trigger.dart';

/// 盛典福利（官方模块 `holidayWelfare`，当期父活动见 `HolidayWelfareHelper[1].activityId`）。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/holidayWelfare/`）：
/// * 任务 = 存档 `info.quest` 里 **`taskClass==95`**（表 `HolidayWelfareTask`：
///   `activityId` 指向当日/各周子条目、`rewardId`、`describe`）；status 1 进行中 /
///   2 可领 / 3 已领。
/// * 领任务 = `scene.questHandler.commitQuest {qId}`（`HW2Mediator` / `GetRewardCommand`
///   type 2）；回包 `give` 给 **`coin/holidayMoney`**（积分）。
/// * 领**等级奖励** = `scene.activityHandler.getHolidayWelfare {id}`（`HW1Mediator` /
///   `GetRewardCommand` type 1）。`id = levelType*1000 + level`；`level` = 当前等级，
///   等级 = `floor(积分 / oneHolidayMoney) + 1`（封顶 `levelMax`，官方 `HWManager.updateLevel`）；
///   `HolidayWelfare` 行 `subType=="-1"` 是空档；`open`（`info.holidayWelfare.open`，
///   缺省 `{1:1}`）里有的 `levelType` 才可领；`rewardHistory` 里有的 id 是已领。
///
/// **我们的做法（P0 对齐）**：**先领所有 `status==2` 的盛典任务（拿积分）→ 再把回包
/// 新给的积分加上，按积分逐档领等级奖励（够档未领的）** —— 顺序与「一键把能领的都领了」
/// 一致；等级奖励里**绝不碰付费档**（真要买 `buyHolidayWelfare` 的 `open` 里才有的
/// levelType，我们只领 `open` 已开的）。
///
/// **不猜**：缺 `HolidayWelfareHelper` / 存档没有 `holidayWelfare` → 不表态（规则返回 null）。
const String kHolidayLevelRoute = 'scene.activityHandler.getHolidayWelfare';
const String kHolidayCommitRoute = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[kHolidayLevelRoute, kHolidayCommitRoute];

/// 盛典任务的 `taskClass`（官方 `TaskManager`：label 95 → `holidays`）。
const int kHolidayTaskClass = 95;

/// 盛典积分的币子类型（官方 `Reward` 表 `10857/10858` → `coin/holidayMoney`）。
const String kHolidayMoneyCoin = 'holidayMoney';

class HolidayWelfareTask implements Task {
  @override
  TaskInfo get info => TaskInfo(
    type: 'holiday_welfare',
    title: '盛典福利',
    description: '先领可领的盛典任务拿积分，再按积分领等级奖励',
    group: '活动',
    sub: '活动福利',
    routes: _routes,
    // 发什么**事前算得出来**：任务奖励的 `rewardId` + 够档等级奖励行的 `subType`。
    // 声明 deferred 等于放弃预检 → 包满照发 → 「道具背包空间不足」整任务中止
    // （2026-11-18 日志：19:42 盛典福利中止 + 7 条后续全跳过）。
    bagRewards: BagRewards.itemsOf(holidayWelfareItemIds),
    // 可执行后缀（`有 N 条可领` / `有 N 档奖励可领`）、不可执行原因
    // （`活动未开放`）、结构化详情都由门槛/详情规则给（见 rules/activity.dart）。
    statusCopy: TaskStatusCopy(blocked: '活动未开放'),
    background: TaskBackgroundMode.waitClaim,
    params: <TaskParam>[],
    isFinished: holidayWelfareFinished,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    if (daily == null) return const TaskResult.fail('缺存档上下文');
    final snap = holidaySnapshot(daily);
    if (snap == null) {
      return const TaskResult.fail('缺 HolidayWelfareHelper 配置或盛典存档');
    }

    // 逐条领可领（**有效**状态==2，含累计在线型本地推导够了的）的盛典任务 —— 回包给积分。
    final commitIds = holidayClaimableQuestIds(daily);
    ctx.quietGains = true;
    var money = snap.money;
    final quests = ClaimTally();
    for (final id in commitIds) {
      final resp = await call(ctx, kHolidayCommitRoute, <String, Object?>{
        'qId': id,
      });
      quests.add(resp);
      money += holidayMoneyGained(resp);
    }

    // 领奖后按**新积分**算可领的等级奖励（够档未领的），逐档领。
    final levelIds = holidayClaimableLevelIds(
      table: ctx.tables?.call('HolidayWelfare'),
      money: money,
      oneHolidayMoney: snap.oneHolidayMoney,
      levelMax: snap.levelMax,
      claimed: snap.claimed,
      openTypes: snap.openTypes,
    );
    if (levelIds == null) return const TaskResult.fail('缺 HolidayWelfare 配置表');
    final levels = ClaimTally();
    for (final id in levelIds) {
      levels.add(await call(ctx, kHolidayLevelRoute, <String, Object?>{'id': id}));
    }

    // 200 却一条奖励都没回 = 领取没生效（抢跑 / 服务端认为已领）：
    // 报失败让后台条目暂停标红，而不是静默地一遍遍重领。
    final silent = <String>[
      if (quests.allSilent) '${quests.sent} 条盛典任务',
      if (levels.allSilent) '${levels.sent} 档等级奖励',
    ];
    if (silent.isNotEmpty) {
      final got = ctx.gainedSummary;
      return TaskResult.fail(
        ctx.failures.isEmpty
            ? '领取未生效：${silent.join('、')}没有回奖'
            : '${ctx.summarize()}${got == null ? '' : '：$got'}',
      );
    }

    final head = '领 ${commitIds.length} 条盛典任务、${levelIds.length} 档等级奖励';
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return (ctx.failures.isEmpty && !ctx.aborted)
        ? TaskResult.ok('$head$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 今天盛典还有没领完的吗（后台续跑判据，见 `TaskInfo.isFinished`）。
///
/// * 活动窗已过 → `true`（今天不用再跑，条目出队）；
/// * 还有可领的盛典任务 / 可领的等级奖励 → `false`；
/// * 还有「累计在线」型任务在计时 → `false`（到点就能领，`nextCheckAt` 给时刻）；
/// * 只剩「挑战 / 消费」型进行中 → 也不会自己变可领，但那说明今天还没做完 → `false`
///   （`nextCheckAt` 为 null，后台等信号，你打完它会立刻再来领）；
/// * 认不出存档 / 配置表 → `null`，不猜。
bool? holidayWelfareFinished(
  DailyContext ctx,
  Map<String, Object?> params,
) {
  final snap = holidaySnapshot(ctx);
  if (snap == null) return null;
  final act = ctx.catalog.getActivity(snap.activityId);
  if (act != null && !act.isActive(ctx.serverTime)) return true;
  if (holidayClaimableQuestIds(ctx).isNotEmpty) return false;
  final levelIds = holidayClaimableLevelIds(
    table: ctx.tables?.call('HolidayWelfare'),
    money: snap.money,
    oneHolidayMoney: snap.oneHolidayMoney,
    levelMax: snap.levelMax,
    claimed: snap.claimed,
    openTypes: snap.openTypes,
  );
  if (levelIds == null) return null;
  if (levelIds.isNotEmpty) return false;
  final quests = questsOfClass(ctx.questMap, kHolidayTaskClass);
  return !quests.any((q) => holidayEffectStatus(ctx, q.id, q.status) == 1);
}

/// 盛典「当期」快照（父活动 id + 档位参数 + 当前积分/等级/已领/开放档位）。
class HolidayWelfareSnapshot {
  const HolidayWelfareSnapshot({
    required this.activityId,
    required this.oneHolidayMoney,
    required this.levelMax,
    required this.money,
    required this.level,
    required this.openTypes,
    required this.claimed,
  });

  /// 当期父活动 id（`Activity` 表 id，如 `2057` 「2026秋枫盛典」）。
  final int activityId;

  /// 每级所需积分（`HolidayWelfareHelper.oneHolidayMoney`，实测 100）。
  final int oneHolidayMoney;

  /// 等级上限（`HolidayWelfareHelper.levelMax`）。
  final int levelMax;

  /// 当前积分（`info.holidayWelfare.holidayMoney`）。
  final int money;

  /// 当前等级 = `floor(积分 / oneHolidayMoney) + 1`（封顶 `levelMax`）。
  final int level;

  /// 已开的档位类型（`info.holidayWelfare.open` 的键；缺省 `{1}` = 只开免费档）。
  final Set<int> openTypes;

  /// 已领等级奖励 id（`info.holidayWelfare.rewardHistory` 的键）。
  final Set<int> claimed;
}

/// `HolidayWelfareHelper[1]` 行的 `activityId`（当期父活动 id）；拿不到 → null。
int? holidayActivityId(Object? helperTable) {
  final row = _helperRow(helperTable);
  if (row == null) return null;
  final v = asInt(row['activityId'], orElse: -1);
  return v <= 0 ? null : v;
}

/// `HolidayWelfareHelper[1]` 行的 `activityTimeId`（当日 + 各周子条目 id，如
/// `"2058;2059;…;2065"`）；拿不到 → 空列表。
List<int> holidayActivityTimeIds(Object? helperTable) {
  final row = _helperRow(helperTable);
  if (row == null) return const <int>[];
  final raw = '${row['activityTimeId'] ?? ''}';
  return raw
      .split(';')
      .map((s) => int.tryParse(s.trim()))
      .whereType<int>()
      .toList(growable: false);
}

/// 盛典「当期」快照（父活动 + 档位 + 当前积分/等级/已领）。判不了 → null（不猜）。
HolidayWelfareSnapshot? holidaySnapshot(DailyContext ctx) {
  final row = _helperRow(ctx.tables?.call('HolidayWelfareHelper'));
  if (row == null) return null;
  final activityId = asInt(row['activityId'], orElse: -1);
  if (activityId <= 0) return null;
  final hw = ctx.holidayWelfare;
  if (hw is! Map) return null;
  final one = asInt(row['oneHolidayMoney'], orElse: 100);
  final levelMax = asInt(row['levelMax']);
  final money = asInt(hw['holidayMoney']);
  final open = hw['open'];
  return HolidayWelfareSnapshot(
    activityId: activityId,
    oneHolidayMoney: one <= 0 ? 100 : one,
    levelMax: levelMax,
    money: money,
    level: holidayLevel(money, one <= 0 ? 100 : one, levelMax),
    // `open` 缺省 = `{1:1}`（官方 `HWManager.initData`：`open = data.open || {1:1}`）。
    openTypes: _openTypes(open),
    claimed: _idsOf(hw['rewardHistory']),
  );
}

/// 等级 = `floor(积分 / oneHolidayMoney) + 1`，封顶 [levelMax]（官方 `HWManager.updateLevel`）。
int holidayLevel(int money, int oneHolidayMoney, int levelMax) {
  if (oneHolidayMoney <= 0) return 1;
  var lv = (money < 0 ? 0 : money) ~/ oneHolidayMoney + 1;
  if (levelMax > 0 && lv >= levelMax) lv = levelMax;
  return lv;
}

/// 可领的**等级奖励** id（升序）。表缺失 → null（调用方失败，不猜）。
///
/// 一条可领 = `id=levelType*1000+level` 里 `level <= 当前等级`、`subType != "-1"`、
/// `openTypes` 里有该 `levelType`、且 `claimed` 里没有。
List<int>? holidayClaimableLevelIds({
  required Object? table,
  required int money,
  required int oneHolidayMoney,
  required int levelMax,
  required Set<int> claimed,
  required Set<int> openTypes,
}) {
  if (table is! Map) return null;
  final lv = holidayLevel(money, oneHolidayMoney, levelMax);
  final out = <int>[];
  for (final v in table.values) {
    if (v is! Map) continue;
    final id = asInt(v['id'], orElse: -1);
    if (id <= 0) continue;
    if (id % 1000 > lv) continue;
    if ('${v['subType']}' == '-1') continue;
    if (!openTypes.contains(id ~/ 1000)) continue;
    if (claimed.contains(id)) continue;
    out.add(id);
  }
  out.sort();
  return out;
}

/// 回包里 `give` 给到的盛典积分（`coin/holidayMoney`）合计；认不出 → 0。
int holidayMoneyGained(Object? resp) {
  if (resp is! Map) return 0;
  final give = resp['give'];
  if (give is! List) return 0;
  var sum = 0;
  for (final e in give) {
    if (e is! Map) continue;
    if ('${e['type']}' != 'coin') continue;
    if ('${e['subType']}' != kHolidayMoneyCoin) continue;
    sum += asInt(e['count']);
  }
  return sum;
}

/// `HolidayWelfareTask[id]` 行（表值里 `id` 与表键一致）；查不到 → null。
Map? holidayTaskRow(Object? table, int id) {
  if (table is! Map) return null;
  final v = table['$id'] ?? table[id];
  return v is Map ? v : null;
}

/// 盛典任务在某刻的**有效状态**：累计在线型（配置 `HolidayWelfareTask.taskType==27`，
/// 如「累计在线 15 分钟」）走**唯一模型** `service/online_progress.dart` 推导；
/// 其余（挑战 / 消费类）取服务端原始 `status`。
/// 这样"够没够"不再等服务器，与周末在线 / 永久时装同一套数学。
int holidayEffectStatus(DailyContext ctx, int id, int rawStatus) {
  final row = holidayTaskRow(ctx.tables?.call('HolidayWelfareTask'), id);
  if (row == null) return rawStatus;
  final targetNum = asInt(row['targetNum']);
  if (!isTimeAccumulating(asInt(row['taskType'], orElse: -1), targetNum)) {
    return rawStatus;
  }
  return derivedStatus(
    rawStatus,
    ctx.progressSnaps[id],
    asInt(row['targetId']),
    targetNum,
    ctx.serverTime,
  );
}

/// 下一次值得检查的**服务器时刻**（只认累计在线型任务）：
/// 有可领 → 现在；否则取最近一个“进行中 + 快照能算到期”的时刻。算不出 → null。
DateTime? holidayNextCheckAt(DailyContext ctx) {
  final table = ctx.tables?.call('HolidayWelfareTask');
  DateTime? best;
  for (final q in questsOfClass(ctx.questMap, kHolidayTaskClass)) {
    final row = holidayTaskRow(table, q.id);
    if (row == null) continue;
    final targetNum = asInt(row['targetNum']);
    if (!isTimeAccumulating(asInt(row['taskType'], orElse: -1), targetNum)) {
      continue;
    }
    final st = holidayEffectStatus(ctx, q.id, q.status);
    if (st == 2) return ctx.serverTime;
    if (st != 1) continue;
    final targetId = asInt(row['targetId']);
    // 到点 = 本地推导 + 领取余量（`claimDueAt`）：不抢在服务端翻状态之前发包。
    final due = claimDueAt(ctx.progressSnaps[q.id], targetId, targetNum);
    if (due == null) continue;
    final at = due.isBefore(ctx.serverTime) ? ctx.serverTime : due;
    if (best == null || at.isBefore(best)) best = at;
  }
  return best;
}

/// 盛典里**可领**（有效状态 == 2）的任务 id（升序）。
List<int> holidayClaimableQuestIds(DailyContext ctx) => <int>[
  for (final q in questsOfClass(ctx.questMap, kHolidayTaskClass))
    if (holidayEffectStatus(ctx, q.id, q.status) == 2) q.id,
];

/// 后台/引擎共用的「下一次值得检查」的**服务器时刻**（守卫 + 时间计算一处写清）。
///
/// * 快照认不出（缺 `HolidayWelfareHelper` / 存档没有 `holidayWelfare`）→ null（不猜）；
/// * 活动窗不在（已结束 / 未开放）= 这个玩法已经不存在 → null，不排后台检查
///   （与规则 `check` 的「活动未开放」同一判据，P4 单一来源）；
/// * 其余交给 [holidayNextCheckAt]：可领 → 现在，累计在线型任务 → 到期时刻。
DateTime? holidayWelfareNextCheckAt(DailyContext ctx) {
  final snap = holidaySnapshot(ctx);
  if (snap == null) return null;
  final act = ctx.catalog.getActivity(snap.activityId);
  if (act != null && !act.isActive(ctx.serverTime)) return null;
  return holidayNextCheckAt(ctx);
}

/// 盛典福利的**触发声明**（契约见 `tasks/trigger.dart`）。
///
/// 只会「等」不会「轮询服务器」：进度靠游戏内行为（挑战 / 消费 / 累计在线）推进，
/// 那些回包我们看不到，所以任何「状态可能变了」的信号都要重新评估一次。
class HolidayWelfareTrigger implements TaskTrigger {
  const HolidayWelfareTrigger();

  @override
  DateTime? nextAt(DailyContext ctx) => holidayWelfareNextCheckAt(ctx);

  @override
  Set<TriggerSignal> wakeOn(DailyContext ctx) => const <TriggerSignal>{
    TriggerSignal.taskSettled,
    TriggerSignal.saveChanged,
    TriggerSignal.activityChanged,
    TriggerSignal.loginChanged,
    TriggerSignal.appResumed,
  };
}

/// 这一步会发的道具（9 位 `subType`），给 `BagRewards.itemsOf` 用。
///
/// 与 [HolidayWelfareTask.run] 同口径：
/// ① 可领盛典任务的 `rewardId` → `Reward`（多是积分，不占包；积分一并算进
///   ② 的档位判定）；② 用「当前积分 + 这趟任务会给的积分」算够档未领的等级奖励，
///   取 `HolidayWelfare` 行自己的 `subType`。
/// 缺表 / 缺奖励行 → 空（判不了不拦，交服务端裁决）。
List<String> holidayWelfareItemIds(DailyContext ctx) {
  final tables = ctx.tables;
  final snap = holidaySnapshot(ctx);
  final reward = tables?.call('Reward');
  if (snap == null || tables == null || reward is! Map) return const <String>[];
  final out = <String>[];
  var money = snap.money;

  final taskTable = tables('HolidayWelfareTask');
  for (final id in holidayClaimableQuestIds(ctx)) {
    final row = holidayTaskRow(taskTable, id);
    if (row == null) return const <String>[];
    final r = reward['${asInt(row['rewardId'])}'];
    if (r is! Map) return const <String>[];
    money += _coinCountOf(r, kHolidayMoneyCoin);
    for (final item in rewardItemIdsOfRow(r)) {
      if (!out.contains(item)) out.add(item);
    }
  }

  final levelTable = tables('HolidayWelfare');
  final levelIds = holidayClaimableLevelIds(
    table: levelTable,
    money: money,
    oneHolidayMoney: snap.oneHolidayMoney,
    levelMax: snap.levelMax,
    claimed: snap.claimed,
    openTypes: snap.openTypes,
  );
  if (levelIds == null) return const <String>[];
  for (final id in levelIds) {
    final row = levelTable is Map ? (levelTable['$id'] ?? levelTable[id]) : null;
    if (row is! Map) return const <String>[];
    for (final item in rewardItemIdsOfRow(row)) {
      if (!out.contains(item)) out.add(item);
    }
  }
  return out;
}

/// 奖励行里某币种的合计数量（形状同 `reward_text.dart`：分号分组、逗号并列）。
int _coinCountOf(Map row, String coin) {
  final types = '${row['type'] ?? ''}'.split(';');
  final subs = '${row['subType'] ?? ''}'.split(';');
  final counts = '${row['count'] ?? ''}'.split(';');
  var sum = 0;
  for (var i = 0; i < subs.length; i++) {
    final t = types.isEmpty
        ? ''
        : types[i < types.length ? i : types.length - 1].trim();
    if (t != 'coin') continue;
    final parts = subs[i].split(',');
    final cnt = (counts.isEmpty
            ? const <String>[]
            : counts[i < counts.length ? i : counts.length - 1]
                .split(','))
        .map((e) => e.trim())
        .toList();
    for (var j = 0; j < parts.length; j++) {
      if (parts[j].trim() != coin) continue;
      sum += asInt(
        j < cnt.length ? cnt[j] : (cnt.isEmpty ? '' : cnt.last),
        orElse: 0,
      );
    }
  }
  return sum;
}

/// 盛典任务/奖励的**简洁描述**（`describe` 优先，其次 `name`）；都没有 → null。
String? holidayTaskDescribe(Object? row) {
  if (row is! Map) return null;
  for (final k in const <String>['describe', 'name']) {
    final s = '${row[k] ?? ''}'.trim();
    if (s.isNotEmpty && s != 'null') return s;
  }
  return null;
}

/// 该任务行所属的「当日 / 某周」子条目 id（`HolidayWelfareTask.activityId`）；拿不到 → null。
int? holidayTaskEntryId(Object? row) {
  if (row is! Map) return null;
  final v = asInt(row['activityId'], orElse: -1);
  return v <= 0 ? null : v;
}

/// 盛典「每日任务」那一期的子活动 id（`activityTimeId` 里对应 `labelNames` 含「每日」的那一段）。
///
/// Helper 的 `labelNames`（`每日挑战;第一周;…;第七周`）与 `activityTimeId`（`2058;2059;…`）
/// **一一对应**，所以「每日」不再靠「取第一项」猜 —— 换期时顺序变了也不会分错组。
/// 认不出（缺 labelNames / 都对不上）→ null，由调用方退回第一项。
int? holidayDailyEntryId(Object? helperTable) {
  final row = _helperRow(helperTable);
  if (row == null) return null;
  final ids = holidayActivityTimeIds(helperTable);
  if (ids.isEmpty) return null;
  final labels = '${row['labelNames'] ?? ''}'.split(';');
  for (var i = 0; i < ids.length && i < labels.length; i++) {
    if (labels[i].contains('每日')) return ids[i];
  }
  return null;
}

/// 盛典奖励行的 `subType`（**8 位道具 id**）→ 道具真名。
///
/// 为什么不能按表键查：`Prop` 表的**键是 9 位配置 id**（如 `101022092`），行里的 `id`
/// 字段才是那个 8 位真道具 id（`50510988` = 秋枫兑奖券）。盛典表写的是 8 位（
/// `Reward` 表 8434 个 subType 全是 9 位，属这张表自己的写法），所以扫一遍 `Prop`
/// 建 `8位 id → name` 映射，一次构建、多次查（结果按表实例缓存，见 [_propNamesCache]）。
Map<String, String> holidayPropNames(Object? propTable) {
  if (propTable is! Map) return const <String, String>{};
  final cached = _propNamesCache;
  if (cached != null && identical(cached.table, propTable)) return cached.names;
  final out = <String, String>{};
  for (final v in propTable.values) {
    if (v is! Map) continue;
    final id = asInt(v['id'], orElse: -1);
    if (id <= 0) continue;
    final n = '${v['name'] ?? ''}'.trim();
    if (n.isEmpty || n == 'null') continue;
    out.putIfAbsent('$id', () => n);
  }
  _propNamesCache = (table: propTable, names: out);
  return out;
}

/// [holidayPropNames] 的结果缓存：**表实例 → 映射**。
///
/// 配置表整份是只读的、进程内只有一份；盛典详情每次判定都要反查，而扫全表（上万行）
/// 只为建一份「8 位道具 id → 名字」。这里按**表实例**缓存：同一份表第二次直接返回
/// 同一份映射；换了表实例（另一份配置包）则重建，不混用旧结果。
/// `Prop` 表极小概率被原地改（配置加载是整表替换）—— 不改，只靠实例身份判定。
({Object table, Map<String, String> names})? _propNamesCache;

/// 等级奖励行的奖励文案 = **道具真名×数量**（如 `秋枫兑奖券×20`）；认不出 → null（不编）。
///
/// 不用配置行的 `describe`：它只是配置备注，会和真名不符（配置写「扫荡水晶」，
/// `Prop` 真名是「速通水晶」），官方界面（`HW1View.ItemProp`）也只显示道具图标 + 数量。
String? holidayRewardText(Object? row, Map<String, String> propNames) {
  if (row is! Map) return null;
  final sub = asInt(row['subType'], orElse: -1);
  if (sub <= 0) return null;
  final name = propNames['$sub'];
  if (name == null) return null;
  final count = asInt(row['count'], orElse: 1);
  return '$name×${count <= 0 ? 1 : count}';
}

// ------------------------------------------------------------------
// 内部

Map? _helperRow(Object? table) {
  if (table is! Map) return null;
  final v = table['1'] ?? table[1];
  return v is Map ? v : null;
}

/// `{id: …}` → id 集合（键名宽容解析）。
Set<int> _idsOf(Object? v) {
  if (v is! Map) return const <int>{};
  final out = <int>{};
  for (final k in v.keys) {
    final id = int.tryParse('$k');
    if (id != null) out.add(id);
  }
  return out;
}

/// `open` → 已开档位类型集合；缺 / 非 Map / 空 → `{1}`（官方缺省 `{1:1}`）。
Set<int> _openTypes(Object? open) {
  if (open is Map && open.isNotEmpty) {
    final out = <int>{};
    for (final k in open.keys) {
      final t = int.tryParse('$k');
      if (t != null) out.add(t);
    }
    if (out.isNotEmpty) return out;
  }
  return const <int>{1};
}

/// 盛典当期活动的**显示名与起止**（`Activity[父id]`）；拿不到 → null。
ActivityEntry? holidayActivityOf(DailyContext ctx, int activityId) =>
    ctx.catalog.getActivity(activityId);

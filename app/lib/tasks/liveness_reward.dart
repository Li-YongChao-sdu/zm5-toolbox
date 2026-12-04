import '../core/util.dart';
import '../domain/reward_items.dart';
import 'gain_log.dart';
import 'task.dart';

/// 成长之路·活跃度奖励（**档位自动遍历**）。
///
/// 官方 `GrowthProxy.getReward` → `scene.livenessHandler.getReward {rewardId}`
/// （`GrowthProxy.as:43-46`）；可领判据照 `GrowthActiveView.update`（`:183-238`）：
/// * `livenessType==0`（日）：`everyDaySetting.activePoint >= activePoint`
///   且 `everyDaySetting.livenessReward` **没有**该 id；
/// * `livenessType==1`（周）：`everyWeekSetting.activePoint >= activePoint`
///   且 `everyWeekSetting.livenessReward` 没有该 id；
/// * `count==0`（灰）/ `livenessType==2`（隐藏）跳过。
///
/// **任务奖励**走通用任务领取（`Liveness` 表那 32 条「完成X得 N 点」的任务也在
/// `info.quest` 里，`status==2` 就是做完了可领）。
///
/// 成功/已领/失败只记日志（P1），遍历到底。
const String _routeReward = 'scene.livenessHandler.getReward';
const String _routeQuest = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[_routeReward, _routeQuest];

class LivenessRewardTask implements Task {
  @override
  TaskInfo get info => TaskInfo(
        type: 'liveness_reward',
        title: '成长之路·活跃度',
        description: '',
        group: '每日',
        sub: '任务',
        routes: _routes,
        // 发什么**事前算得出来**：可领任务的 `rewardId` + 够档档位行自己的
        // `subType`。deferred 时包满照发，撞「道具背包空间不足」整任务中止
        // （2026-11-18 日志：20:54:28 成长之路·活跃度 · 已中止）。
        bagRewards: BagRewards.itemsOf(livenessRewardItemIds),
        // 可执行后缀（`可领 N 档`）、不可执行原因（`活跃度还差 N 点`）、
        // 结构化详情都由门槛规则给（见 rules/growth.dart）；这里三段皆空。
        statusCopy: TaskStatusCopy.plain,
        // 候领：活跃度点数靠**别的任务**涨，涨到某档就自动领掉（等存档变化信号，不轮询）。
        background: TaskBackgroundMode.waitClaim,
        params: <TaskParam>[],
        isFinished: livenessFinished,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    // ① **先领任务奖励**：活跃度不只领档位 —— `Liveness` 表里的任务做完了也是「可领」
    //    （「每日登录」「神秘商店购买3次」「完成灵宠采集1次」…，用户 2026-10-25 报的就是
    //    这些亮着绿字却没人领）。这些任务的奖励里含活跃度点数，不领点数就不涨，
    //    档位永远差那么几点 —— 所以顺序必须是**任务在前、档位在后**。
    final tasks = livenessTasks(ctx.tables?.call('Liveness'));
    final questMap = daily?.questMap ?? const <int, dynamic>{};
    final claimable = claimableQuestIdsOf(
      ctx.tables?.call('Liveness'),
      questMap,
    ).toSet();
    var questClaimed = 0;
    var gainedPoints = 0;
    for (final t in tasks) {
      if (!claimable.contains(t.id)) continue;
      final resp = await call(ctx, _routeQuest, <String, Object?>{'qId': t.id});
      // 失败已在 `call` 里记进 `failures`；**只有成功才算点数涨了**。
      if (serverError(resp) != null) continue;
      questClaimed++;
      // 万一回包自己带了点数（服务端下发新值），镜像已经是最新 —— 这时**不能再本地加**，
      // 否则点数会算两遍（多算 = 去领根本不够门槛的档）。本趟不领档位，下一趟按新镜像算。
      if (_respCarriesPoint(resp)) continue;
      // 官方 `GrowthProxy.commitBack`：领到就用**客户端本地**把这条任务的
      // `activePoint` 加进当日 + 当周活跃度（`swf/.../GrowthProxy.as:35-41`）。
      // `commitQuest` 回包不带 `everyDaySetting`，不本地加就要等重登才看到新点数
      // —— 用户 2026-10-25「领了但档位还差 30，重登才能领」就是这个。
      ctx.onLivenessPointGained?.call(t.points);
      gainedPoints += t.points;
    }

    // ② 再领档位。点数 = run 开始时的存档 + **这一趟刚领到的点数**（本地累加，
    //    与官方同构）—— 所以「领完任务刚好凑够某一档」在同一个 run 里就能领掉，
    //    不用等下一趟、更不用重登。
    final day = daily?.everyDay ?? const <String, dynamic>{};
    final week = daily?.everyWeek ?? const <String, dynamic>{};
    final ids = claimableLivenessIds(
      ctx.tables?.call('LivenessReward'),
      dayPoint: asInt(day['activePoint']) + gainedPoints,
      weekPoint: asInt(week['activePoint']) + gainedPoints,
      dayClaimed: claimedIds(day['livenessReward']),
      weekClaimed: claimedIds(week['livenessReward']),
    );
    if (ids == null) return TaskResult.fail('缺 LivenessReward 配置表');
    final tally = ClaimTally();
    for (final id in ids) {
      tally.add(await call(ctx, _routeReward, <String, Object?>{'rewardId': id}));
    }
    // 文案要说清**领到了什么**（`ctx.gainedSummary` 由 `request` 单点收口累加）。
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    // 200 却一条奖励都没回 = 领取没生效 → 报失败，后台条目暂停标红（同其它候领任务）。
    // 只对**档位**套这条判据：任务奖励可能只加活跃度点数、回包本来就没有 `give`，
    // 拿它判会把成功当失败（`commitQuest` 的失败会以 `code != 200` 进 `failures`）。
    if (tally.allSilent) {
      return TaskResult.fail(
        ctx.failures.isEmpty
            ? '领取 ${tally.sent} 个档位未生效（回包没有奖励）'
            : '${ctx.summarize()}$tail',
      );
    }
    final heads = <String>[
      if (questClaimed > 0) '领 $questClaimed 条任务奖励',
      if (tally.sent > 0) '领 ${tally.sent} 个档位',
    ];
    if (heads.isEmpty) return const TaskResult.ok('无新任务或档位可领');
    final head = heads.join('、');
    return ctx.failures.isEmpty
        ? TaskResult.ok('$head$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// `Liveness` 表里的一条**每日活跃度任务**（配置行，`taskClass/label == 99`）。
///
/// 表里 32 行，每行 = 一条「完成X得 N 点」；存档 `info.quest[id]` 是它的状态。
/// **显示要按养成藏**（客户端也这么干）：等级不够 / 功能没开 / 前置没做 → 不显示。
class LivenessTask {
  const LivenessTask({
    required this.id,
    required this.name,
    required this.describe,
    required this.points,
    required this.targetNum,
    required this.minLevel,
    required this.maxLevel,
    required this.openModule,
    required this.openParam,
    required this.dungeonId,
    required this.preTaskId,
    required this.order,
  });

  /// 存档 `info.quest` 里的任务 id（= 表键 = 行内 `id`）。
  final int id;
  final String name;

  /// 官方说明（「完成一轮星斗挑战」）；空则退回 [name]。
  final String describe;

  /// `activePoint`：这条值多少活跃度点。
  final int points;

  /// `targetNum`：目标次数（`describe` 里通常已经写清楚）。
  final int targetNum;

  /// 显示所需角色等级区间（`level`..`levelMax`，0 / 999 = 不卡）。
  final int minLevel;
  final int maxLevel;

  /// 所属功能（`openModule`，如 `starMaze`）；空 = 不卡功能。
  final String openModule;

  /// `openModuleParam`（解析成正数才有值，作为功能开放校验的 `activityId`）。
  final int? openParam;

  /// `dungeonId`：**要先通关这个副本**这条任务才会出现在列表里（`-1` = 不要求）。
  ///
  /// 官方 `Unify.checkOpen` 的 `dungeonId` 分支：`dungeonId == -1 ||
  /// isPassLevel(dungeonId)`（`Unify.as:755-765`）。配置表 32 条里 **22 条**带它，
  /// 漏判就会把「副本还没打到」的任务全列出来 —— 它们当然是「未开始」。
  final int dungeonId;

  /// 前置任务 id（`showPreTaskId`，-1 = 无）。
  final int preTaskId;

  /// 官方排序（`order`）。
  final int order;
}

/// `Liveness` 表的全部任务（按 `order` 升序、id 去重）。缺表 / 行不合法 → 跳过。
List<LivenessTask> livenessTasks(Object? table) {
  if (table is! Map) return const <LivenessTask>[];
  final out = <LivenessTask>[];
  final seen = <int>{};
  for (final v in table.values) {
    if (v is! Map) continue;
    final id = asInt(v['id'], orElse: -1);
    if (id <= 0 || !seen.add(id)) continue;
    final param = asInt(v['openModuleParam'], orElse: -1);
    out.add(
      LivenessTask(
        id: id,
        name: _text(v['name']),
        describe: _text(v['describe']),
        points: asInt(v['activePoint']),
        targetNum: asInt(v['targetNum']),
        minLevel: asInt(v['level']),
        maxLevel: asInt(v['levelMax'], orElse: 999),
        openModule: _module(v['openModule']),
        openParam: param > 0 ? param : null,
        dungeonId: asInt(v['dungeonId'], orElse: -1),
        preTaskId: asInt(v['showPreTaskId'], orElse: -1),
        order: asInt(v['order'], orElse: 999),
      ),
    );
  }
  out.sort((a, b) => a.order != b.order ? a.order - b.order : a.id - b.id);
  return out;
}

/// 配置里的文案字段：`null` / `"null"` / 空白 → 空串。
String _text(Object? v) {
  final t = '${v ?? ''}'.trim();
  return t == 'null' ? '' : t;
}

/// `openModule` 归一：`null` / `"null"` / `-1` 都是「不卡功能」→ 空串。
String _module(Object? v) {
  final t = _text(v);
  return t == '-1' ? '' : t;
}

/// `level`：**按字面**（不把 `9999` 当哨兵）。
///
/// 官方 `Unify.checkOpen` 的 `level` 分支就是 `玩家等级 >= vo.level`
/// （`Unify.as:741-747`），所以 `level: 9999`（「联盟贡献」）在客户端**永远不显示**。
/// 之前我按「不卡等级」处理，把这条多列出来了 —— 那是猜的，现在按源码。

/// 这条任务在**当前账号**上该不该显示 —— 严格照官方 `GrowthActiveView.createItem`
/// （`GrowthActiveView.as:145-166`）：
///
/// ```as
/// var keys = ["level","dungeonId","showPreTaskId","levelMax"];
/// if (Unify.checkOpen(vo, keys) || TaskManager.getIns().getLivenessData(vo.id)) 显示
/// ```
///
/// 也就是：**四个开放条件全满足**，或 **存档里已经有这条任务的记录**（已接取/有进度）。
///
/// | 条件 | 官方判据（`Unify.checkOpen`） |
/// |---|---|
/// | `level` | `玩家等级 >= level`（`9999` 就永远不满足 → 不显示） |
/// | `levelMax` | `玩家等级 < levelMax`（**严格小于**） |
/// | `dungeonId` | `-1` 或**已通关该副本**（`isPassLevel`，`passNum > 0`） |
/// | `showPreTaskId` | `-1` 或那条前置任务**已完成**（`status == 3`） |
///
/// **`openModule` 不参与隐藏**：官方只拿它决定按钮是「前往」还是「领取」。
/// （我们曾拿它判功能解锁，会把本来能做的任务藏掉。）
///
/// **认不出就不隐藏**：玩家等级 0（未进档）、`passedLevels` 为 null（还没读到档）、
/// 前置任务在存档里没有记录 —— 这些情况都按「条件满足」处理，宁可多显示一条，
/// 也不能把真有事可做的任务藏掉。
bool livenessTaskVisible(DailyContext ctx, LivenessTask t) {
  // 官方那个 `||`：存档里有记录 → 无条件显示（哪怕等级已超、副本条件变了）。
  if (ctx.questMap.containsKey(t.id)) return true;

  final lv = ctx.roleLevel;
  if (lv > 0) {
    if (lv < t.minLevel) return false; // 含 level=9999（永不满足）
    if (t.maxLevel > 0 && lv >= t.maxLevel) return false; // 严格小于
  }
  if (t.dungeonId > 0) {
    final passed = ctx.passedLevels;
    // null = 还没进档 / 没有通关数据 → 认不出，不隐藏。
    if (passed != null && (passed[t.dungeonId] ?? 0) <= 0) return false;
  }
  if (t.preTaskId > 0) {
    final q = ctx.questMap[t.preTaskId];
    if (q is Map && asInt(q['status']) != 3) return false;
  }
  return true;
}

/// 这条领取回包自己带没带活跃度点数（`everyDaySetting` / `everyWeekSetting` 的
/// `activePoint`）。
///
/// 带了就说明服务端把新点数下发过来了、镜像已经是最新 —— 我们再本地加就会**算两遍**。
/// 实测 `commitQuest` 不带（正因如此才要本地累加，见 `SaveState.addLivenessPoint`
/// 的注释），这里只是防御：真有那么一天，宁可本趟不领档位，也不能把点数算错。
bool _respCarriesPoint(Object? resp) {
  if (resp is! Map) return false;
  for (final k in const <String>['everyDaySetting', 'everyWeekSetting']) {
    final v = resp[k];
    if (v is Map && v.containsKey('activePoint')) return true;
  }
  return false;
}

/// 可领的活跃度**任务** id（按表里 `order` 升序）。
///
/// 判据只有一条：存档 `info.quest[id].status == 2`（做完了、奖励还没领）。
/// **不按显示隐藏过滤** —— 等级已超上限的老任务如果还亮着「可领」，也该顺手领干净。
/// 表里没有的 id 不管（配置是唯一真源）。表缺失 → 空（调用方不能据此判「做完了」）。
List<int> claimableLivenessQuestIds(DailyContext ctx) =>
    claimableQuestIdsOf(ctx.tables?.call('Liveness'), ctx.questMap);

/// [claimableLivenessQuestIds] 的纯版本（表 + 存档各自传入）。
///
/// 执行时用 `TaskContext.tables`（任务手上有配置源），判定时用 `DailyContext.tables`
/// —— 两处同源，但任一侧缺表时不会因为拿不到表就静默不领。
List<int> claimableQuestIdsOf(
  Object? table,
  Map<int, dynamic> questMap,
) {
  final tasks = livenessTasks(table);
  if (tasks.isEmpty) return const <int>[];
  final out = <int>[];
  for (final t in tasks) {
    final q = questMap[t.id];
    if (q is Map && asInt(q['status']) == 2) out.add(t.id);
  }
  return out;
}

/// 这一步会发的道具（9 位 `subType`），给 `BagRewards.itemsOf` 用。
///
/// 与 run 同口径：① 可领任务的 `rewardId` → `Reward`；② 用「当前活跃度 +
/// 这趟任务会给的点数」算够档未领的档位，取 `LivenessReward` 行自己的 `subType`。
/// 缺表 / 缺奖励行 → 空（判不了不拦，交服务端裁决）。
List<String> livenessRewardItemIds(DailyContext ctx) {
  final tables = ctx.tables;
  if (tables == null) return const <String>[];
  final reward = tables('Reward');
  final tierTable = tables('LivenessReward');
  final taskTable = tables('Liveness');
  if (reward is! Map || tierTable is! Map || taskTable is! Map) {
    return const <String>[];
  }
  final out = <String>[];
  void addAll(Iterable<String> ids) {
    for (final item in ids) {
      if (!out.contains(item)) out.add(item);
    }
  }

  var gained = 0;
  final claimable = claimableLivenessQuestIds(ctx).toSet();
  for (final t in livenessTasks(taskTable)) {
    if (!claimable.contains(t.id)) continue;
    final row = taskTable['${t.id}'] ?? taskTable[t.id];
    if (row is! Map) return const <String>[];
    final ids = rewardItemIdsByRewardId(reward, row['rewardId']);
    if (ids == null) return const <String>[];
    addAll(ids);
    gained += t.points;
  }

  final tierIds = claimableLivenessIds(
    tierTable,
    dayPoint: asInt(ctx.everyDay['activePoint']) + gained,
    weekPoint: asInt(ctx.everyWeek['activePoint']) + gained,
    dayClaimed: claimedIds(ctx.everyDay['livenessReward']),
    weekClaimed: claimedIds(ctx.everyWeek['livenessReward']),
  );
  if (tierIds == null) return const <String>[];
  for (final id in tierIds) {
    final row = tierTable['$id'] ?? tierTable[id];
    if (row is! Map) return const <String>[];
    addAll(rewardItemIdsOfRow(row));
  }
  return out;
}

/// 活跃度**全做完了吗** —— 状态芯片（`isCompleted`）和后台续跑（`isFinished`）
/// **共用这一个函数**，两处口径永远一致。
///
/// 三件事都满足才算完：
/// 1. 没有可领的**任务**（`Liveness` 表里 `status==2` 的）；
/// 2. 没有可领的**档位**；
/// 3. 日档、周档的**有效档位全部已领**。
///
/// 缺表 / 表里没有有效档 → `null`（认不出，不猜）。
bool? livenessAllDone(DailyContext ctx) {
  final table = ctx.tables?.call('LivenessReward');
  if (table is! Map) return null;
  if (claimableLivenessQuestIds(ctx).isNotEmpty) return false;
  final dayClaimed = claimedIds(ctx.everyDay['livenessReward']);
  final weekClaimed = claimedIds(ctx.everyWeek['livenessReward']);
  final ids = claimableLivenessIds(
    table,
    dayPoint: asInt(ctx.everyDay['activePoint']),
    weekPoint: asInt(ctx.everyWeek['activePoint']),
    dayClaimed: dayClaimed,
    weekClaimed: weekClaimed,
  );
  if (ids == null) return null;
  if (ids.isNotEmpty) return false;
  final dayTiers = livenessTiers(table, 0);
  final weekTiers = livenessTiers(table, 1);
  if (dayTiers.isEmpty && weekTiers.isEmpty) return null;
  bool allClaimed(List<Map<Object?, Object?>> tiers, Set<int> claimed) =>
      tiers.every((r) => claimed.contains(asInt(r['id'])));
  return allClaimed(dayTiers, dayClaimed) && allClaimed(weekTiers, weekClaimed);
}

/// 活跃度**今天做完了吗**（后台续跑判据，见 `TaskInfo.isFinished`）。
///
/// 口径 = 状态芯片的「已完成」= [livenessAllDone]（用户 2026-10-25 拍板选 A：
/// 日 + 周都算，且**可领任务也算没做完**）。
///
/// * 还有可领任务 / 可领档位 → `false`（立刻就能领）；
/// * 全领完 → `true`（出队）；
/// * 认不出（缺表 / 没有有效档）→ `null`，不猜。
///
/// 注意：**周档也参与**，所以周档没凑够 900 点时，条目会整周挂在后台
/// 「等待条件 · 活跃度还差 N 点」——这是刻意的：活跃度靠你做别的任务涨点，
/// 挂着才能在涨够的瞬间自动领掉，不必等下一次定时。
bool? livenessFinished(DailyContext ctx, Map<String, Object?> params) =>
    livenessAllDone(ctx);

/// 可领档位 id（按 id 升序）。表缺失 → null（调用方失败，不猜）。
List<int>? claimableLivenessIds(
  Object? table, {
  required int dayPoint,
  required int weekPoint,
  required Set<int> dayClaimed,
  required Set<int> weekClaimed,
}) {
  if (table is! Map) return null;
  final rows = <Map<Object?, Object?>>[
    for (final v in table.values)
      if (v is Map) v.cast<Object?, Object?>(),
  ]..sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));

  final out = <int>[];
  for (final r in rows) {
    final type = asInt(r['livenessType']);
    // `count` 是「N1;N2」计数串，**不能**当数字解析；官方 `count == 0`（宽松相等）
    // 只在计数确为 0/`"0"` 时为真 → 表示该档不可领（灰）。
    if (_livenessCountZero(r['count'])) continue;
    final id = asInt(r['id']);
    final threshold = asInt(r['activePoint']);
    switch (type) {
      case 0:
        if (dayPoint >= threshold && !dayClaimed.contains(id)) out.add(id);
      case 1:
        if (weekPoint >= threshold && !weekClaimed.contains(id)) out.add(id);
      default:
        break; // type==2 隐藏
    }
  }
  return out;
}

/// `count` 是否为 0（官方 `vo.count == 0` 的宽松相等语义：数字 0 或字符串 `"0"`）。
bool _livenessCountZero(Object? c) => c is num ? c == 0 : '$c' == '0';

/// 活跃度进度提示（状态芯片的「详情」，**尽量短**，别把行挤变形）：
/// `日10点 0/1差20；周0点 0/2差30`。
///
/// 每段 = `日|周` + **当前活跃度** + **已领/总档数** + 下一档的情况：
/// * 达标可领 → `可领N档`；
/// * 还差 → `差N`（**差多少**）；
/// * 全领完 → 不加后缀（`日40点 4/4`）。
///
/// 只统计 `count != 0` 的有效档；按 `activePoint` 升序。表缺失 → 空串。
String livenessProgress(
  Object? table, {
  required Map<String, dynamic> everyDay,
  required Map<String, dynamic> everyWeek,
}) {
  if (table is! Map) return '';
  final parts = <String>[];
  final day = _tierProgress(
      table, 0, asInt(everyDay['activePoint']), claimedIds(everyDay['livenessReward']));
  if (day != null) parts.add(day);
  final week = _tierProgress(
      table, 1, asInt(everyWeek['activePoint']), claimedIds(everyWeek['livenessReward']));
  if (week != null) parts.add(week);
  return parts.join('；');
}

String? _tierProgress(Map table, int type, int point, Set<int> claimed) {
  final rows = _tiersOf(table, type);
  if (rows.isEmpty) return null;

  final total = rows.length;
  final done = rows.where((r) => claimed.contains(asInt(r['id']))).length;
  final s = '${type == 0 ? '日' : '周'}$point点 $done/$total';

  final unclaimed = rows.where((r) => !claimed.contains(asInt(r['id']))).toList();
  if (unclaimed.isEmpty) return s;
  if (point >= asInt(unclaimed.first['activePoint'])) {
    return '$s 可领${unclaimed.where((r) => point >= asInt(r['activePoint'])).length}档';
  }
  return '$s 差${asInt(unclaimed.first['activePoint']) - point}';
}

/// 某一类（日=0 / 周=1）的有效档位（`count != 0`），按 `activePoint` 升序。
///
/// 供状态规则的**结构化详情**用（`rules/growth.dart` 的 `LivenessRewardRule`）。
/// 表缺失 → 空列表（**不猜**）。
List<Map<Object?, Object?>> livenessTiers(Object? table, int type) =>
    table is Map ? _tiersOf(table, type) : const <Map<Object?, Object?>>[];

List<Map<Object?, Object?>> _tiersOf(Map table, int type) {
  final rows = <Map<Object?, Object?>>[
    for (final v in table.values)
      if (v is Map &&
          asInt(v['livenessType']) == type &&
          !_livenessCountZero(v['count']))
        v.cast<Object?, Object?>(),
  ]..sort((a, b) => asInt(a['activePoint']).compareTo(asInt(b['activePoint'])));
  return rows;
}

/// 离「下一档达标」最近还差多少点（日/周两类里取**最小**的那个正数）。
///
/// 全领完 / 一档都不够以外的情况（表缺失等）→ null（**不猜**，调用方不拦）。
int? livenessNearestGap(
  Object? table, {
  required int dayPoint,
  required int weekPoint,
  required Set<int> dayClaimed,
  required Set<int> weekClaimed,
}) {
  if (table is! Map) return null;
  var best = -1;
  for (final t in <(int, int, Set<int>)>[(0, dayPoint, dayClaimed), (1, weekPoint, weekClaimed)]) {
    for (final r in _tiersOf(table, t.$1)) {
      if (t.$3.contains(asInt(r['id']))) continue;
      final gap = asInt(r['activePoint']) - t.$2;
      if (gap <= 0) continue;
      if (best < 0 || gap < best) best = gap;
    }
  }
  return best < 0 ? null : best;
}

/// `{id: 次数/true}` → 已领 id 集合（`EveryDaySetting.livenessReward` 的 key 是 id）。
Set<int> claimedIds(Object? v) {
  if (v is! Map) return const <int>{};
  final out = <int>{};
  for (final k in v.keys) {
    final id = int.tryParse('$k');
    if (id != null) out.add(id);
  }
  return out;
}

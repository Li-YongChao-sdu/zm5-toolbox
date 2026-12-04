import '../core/util.dart';
import '../domain/reward_items.dart';
import '../game/archive.dart';
import 'gain_log.dart';
import 'task.dart';
import 'trigger.dart';

/// 新手养成（官方模块 `whiteDragonTask`，档名随职业，如「斗战胜佛」）。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/whiteDragonTask/`）：
/// * 存档 `info.whiteDragon = {activityId, enable, expiredTime(毫秒), openTaskType}`；
///   显示名取 `Activity[activityId].name`（按职业，如「悟空新手养成」），结束时间 =
///   `whiteDragon.expiredTime`（`WhiteDragonTaskModule.createTime`）。
/// * 每日任务 = 存档 `info.quest` 里 **`taskClass==84`**（官方 `TaskManager`：
///   label 84 → `whiteDragonTask1`）；status 1 进行中 / 2 可领 / 3 已领。
/// * 领奖 = `scene.questHandler.commitQuest {qId}`（`WDTTaskMediator.onSendMessage`）；
///   奖励（速通水晶 / 仙晶等）由服务端回包 `give` 发。
///
/// **我们的做法（P0 对齐）**：**只领每日那一批**（`WhiteDragonTask` 里
/// `taskClass==84 && resetType==1`，共 8 条）里 `status==2` 的 `commitQuest` 领掉；
/// 一次性任务（等级/战力/星数，`resetType==0`）**不碰**；
/// **不自造进度** —— 够不够看服务端下发的 `status`。
///
/// **不猜**：拿不到 `info.whiteDragon` 或其 `expiredTime` → 不表态（规则返回 null）；
/// 拿不到 `WhiteDragonTask` 表（认不出每日那 8 条）→ 不发包。
const String kWhiteDragonCommitRoute = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[kWhiteDragonCommitRoute];

/// 新手养成任务的 `taskClass`（官方 `TaskManager`：label 84 → `whiteDragonTask1`）。
const int kWhiteDragonTaskClass = 84;

class WhiteDragonTask implements Task {
  @override
  TaskInfo get info => TaskInfo(
        type: 'white_dragon',
        title: '新手养成',
        description: '',
        group: '活动',
        sub: '新手福利',
        routes: _routes,
        // 每日那 8 条的 `rewardId` → `Reward.subType` 事前算得出来（2026-11-18 日志：
        // 声明 deferred → 包满照发 → 「道具背包空间不足」整任务中止）。
        bagRewards: BagRewards.itemsOf(whiteDragonItemIds),
        // 可执行后缀（`有 N 条可领`）、已完成后缀（`今日已领`）、
        // 不可执行原因（`新手活动已结束`）、结构化详情都由门槛/详情规则给（见 rules/activity.dart）。
        statusCopy: TaskStatusCopy(done: '今日已领', blocked: '新手活动已结束'),
        // 每日任务做完就变成「可领」，后台等到就领一次（候领，不循环）。
        background: TaskBackgroundMode.waitClaim,
        params: <TaskParam>[],
        isFinished: whiteDragonFinished,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    if (daily == null) return const TaskResult.fail('缺存档上下文');

    // 只认每日那一批（`taskClass==84 && resetType==1`）；认不出 → 不发包（不猜）。
    final dailyIds = whiteDragonDailyQuestIds(ctx.tables?.call('WhiteDragonTask'));
    if (dailyIds == null || dailyIds.isEmpty) {
      return const TaskResult.fail('缺 WhiteDragonTask 配置，无法确定每日任务');
    }

    // 逐条领可领（`status==2`）的**每日**任务。
    final ids = <int>[
      for (final q in questsOfClass(daily.questMap, kWhiteDragonTaskClass))
        if (q.status == 2 && dailyIds.contains(q.id)) q.id,
    ];
    if (ids.isEmpty) return const TaskResult.ok('今日没有可领的新手任务');

    ctx.quietGains = true;
    final tally = ClaimTally();
    for (final id in ids) {
      tally.add(
        await call(ctx, kWhiteDragonCommitRoute, <String, Object?>{'qId': id}),
      );
    }
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    // 200 却一条奖励都没回 = 领取没生效（服务端认为已领 / 状态没同步）。
    if (tally.allSilent) {
      return TaskResult.fail(
        ctx.failures.isEmpty
            ? '领取 ${tally.sent} 条新手任务未生效（回包没有奖励）'
            : '${ctx.summarize()}$tail',
      );
    }
    final head = tally.partlySilent
        ? '领取 ${tally.sent} 条新手任务（${tally.gave} 条回奖）'
        : '领取 ${tally.sent} 条新手任务';
    return (ctx.failures.isEmpty && !ctx.aborted)
        ? TaskResult.ok('$head$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 今天每日任务全领完了吗（后台续跑判据，见 `TaskInfo.isFinished`）。
///
/// * 新手活动已结束 → `true`（今天不用再跑，条目出队）；
/// * 每日那批全 `status==3` → `true`；
/// * 还有「进行中」的（等你打完副本才变可领）→ `false`：后台留着，
///   算不出时刻就等信号，你那边一结算它立刻来领；
/// * 认不出每日那批 → `null`，不猜。
bool? whiteDragonFinished(DailyContext ctx, Map<String, Object?> params) {
  if (whiteDragonExpired(ctx.whiteDragon, ctx.serverTime) == true) return true;
  final qs = whiteDragonDailyQuests(ctx);
  if (qs.isEmpty) return null;
  return qs.every((q) => q.status == 3);
}

/// 每日任务的 **id 集合**：`WhiteDragonTask` 里 `taskClass==84 && resetType==1`/// （官方 `resetType` 1 = 每日重置，与 `tabLabel==0` 一致；一次性任务全是 0）。
///
/// ⚠️ **取的是「表键」，不是行内 `id` 字段** —— 存档 `info.quest` 里的任务 id 与
/// **配置表键**一致（`8440001..8440008`），而行内 `id` 是 `4219969..`，**两套编号不同**。
/// 第三方可用实现就是这么做的：`ref/zm5-assistant/new_player_daily.py:6`
/// `DAILY_IDS = range(8440001, 8440009)`，并用 `remaining(8440004, 3)` 去
/// `scene.questHandler.getQuestList` 的 `quest[].id` 里查（2026-10-16 靠它定位到
/// 「每日集合恒为空 → 既领不到、也没详情、职业名也看不到」的 bug）。
/// 表 / 形状缺 → null（认不出，不猜）。
Set<int>? whiteDragonDailyQuestIds(Object? table) {
  if (table is! Map) return null;
  final out = <int>{};
  for (final e in table.entries) {
    final v = e.value;
    if (v is! Map) continue;
    if (asInt(v['taskClass'], orElse: -1) != kWhiteDragonTaskClass) continue;
    if (asInt(v['resetType'], orElse: -1) != 1) continue;
    final id = int.tryParse('${e.key}'); // 表键 = 存档里的任务 id
    if (id != null && id > 0) out.add(id);
  }
  return out;
}

/// `WhiteDragonHelper` 里 `activityId == [activityId]` 的那行 —— **按活动 id 值匹配，
/// 不按行序号 / 键序号**（如「九尾圣狐」那行是 1858 不是 8）。表 / 行缺 → null（不猜）。
Map? whiteDragonHelperRow(Object? table, int activityId) {
  if (table is! Map || activityId <= 0) return null;
  for (final v in table.values) {
    if (v is Map && asInt(v['activityId'], orElse: -1) == activityId) return v;
  }
  return null;
}

/// `info.whiteDragon.activityId`（活动显示名取 `Activity[id].name`）；拿不到 → null。
int? whiteDragonActivityId(Object? whiteDragon) {
  if (whiteDragon is! Map) return null;
  final v = asInt(whiteDragon['activityId'], orElse: -1);
  return v <= 0 ? null : v;
}

/// 活动结束时间（`info.whiteDragon.expiredTime`，**毫秒**）；拿不到 → null。
int? whiteDragonExpiredMs(Object? whiteDragon) {
  if (whiteDragon is! Map) return null;
  final v = asInt(whiteDragon['expiredTime'], orElse: -1);
  return v <= 0 ? null : v;
}

/// 活动是否已结束（`serverTime > expiredTime`）。拿不到 `expiredTime` → null（**不猜**）。
bool? whiteDragonExpired(Object? whiteDragon, DateTime serverTime) {
  final ms = whiteDragonExpiredMs(whiteDragon);
  if (ms == null) return null;
  return serverTime.millisecondsSinceEpoch > ms;
}

/// 每日那一批里、**存档有记录**的任务（带 `status`）；认不出每日那批（缺表）→ 空（不表态）。
List<SavedQuest> whiteDragonDailyQuests(DailyContext ctx) {
  final ids = whiteDragonDailyQuestIds(ctx.tables?.call('WhiteDragonTask'));
  if (ids == null || ids.isEmpty) return const <SavedQuest>[];
  return <SavedQuest>[
    for (final q in questsOfClass(ctx.questMap, kWhiteDragonTaskClass))
      if (ids.contains(q.id)) q,
  ];
}

/// 这一步会发的道具（9 位 `subType`），给 `BagRewards.itemsOf` 用。
///
/// 数据链：每日那 8 条里 `status==2`（这一刻真会领）的行 →
/// `WhiteDragonTask[].rewardId` → `Reward[rewardId]`。
/// 缺表 / 缺奖励行 → 空（判不了不拦，交服务端裁决）。
List<String> whiteDragonItemIds(DailyContext ctx) {
  final tables = ctx.tables;
  final table = tables?.call('WhiteDragonTask');
  final reward = tables?.call('Reward');
  if (table is! Map || reward is! Map) return const <String>[];
  final ids = whiteDragonDailyQuestIds(table);
  if (ids == null || ids.isEmpty) return const <String>[];
  final claimable = <int>{
    for (final q in questsOfClass(ctx.questMap, kWhiteDragonTaskClass))
      if (q.status == 2 && ids.contains(q.id)) q.id,
  };
  if (claimable.isEmpty) return const <String>[];
  final out = <String>[];
  for (final e in table.entries) {
    final v = e.value;
    if (v is! Map) continue;
    final id = int.tryParse('${e.key}');
    if (id == null || !claimable.contains(id)) continue;
    final itemIds = rewardItemIdsByRewardId(reward, v['rewardId']);
    if (itemIds == null) return const <String>[];
    for (final item in itemIds) {
      if (!out.contains(item)) out.add(item);
    }
  }
  return out;
}

/// 下一次值得检查的**服务器时刻**（后台只按它排时间，不轮询服务器）：
///
/// * 活动已结束 → null（玩法不存在了）；
/// * 每日任务有 `status==2`（可领）→ **现在**（`serverTime`），后台立刻去领一次；
/// * 只剩 `status==1`（还没做完）→ null：做完是游戏内行为，等任务结算 / 存档变化的
///   信号叫醒（`WhiteDragonTrigger.wakeOn`），不猜时间；
/// * 今天全领完（没有 `status==1/2`）→ null：`waitClaim` 已完成，后台队列会移除；
///   要每天自动领，由方案定时重新运行（任务不是常驻候领）；
/// * 认不出每日那一批（缺 `WhiteDragonTask` 表）→ null（**不猜**）。
DateTime? whiteDragonNextCheckAt(DailyContext ctx) {
  if (whiteDragonExpired(ctx.whiteDragon, ctx.serverTime) == true) return null;
  final qs = whiteDragonDailyQuests(ctx);
  if (qs.isEmpty) return null;
  if (qs.any((q) => q.status == 2)) return ctx.serverTime;
  return null;
}

/// 新手养成的**触发声明**（契约见 `tasks/trigger.dart`）。
///
/// 时间交给 [whiteDragonNextCheckAt]；信号 = 「每日任务可能刚做完 / 刚重置」的四种：
/// 任务结算、存档变化、活动配置刷新、登录。**不新增网络轮询** —— 进度全在存档里。
class WhiteDragonTrigger implements TaskTrigger {
  const WhiteDragonTrigger();

  @override
  DateTime? nextAt(DailyContext ctx) => whiteDragonNextCheckAt(ctx);

  @override
  Set<TriggerSignal> wakeOn(DailyContext ctx) => const <TriggerSignal>{
    TriggerSignal.taskSettled,
    TriggerSignal.saveChanged,
    TriggerSignal.activityChanged,
    TriggerSignal.loginChanged,
  };
}

import '../core/util.dart';
import 'reward_text.dart';
import 'task.dart';

/// 成长祝福（官方 `growthChallenge` 模块 · 每日祝福）。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/growthChallenge/view/GCBuffMediator.as:25-26`）：
/// 点「领取」→ `proxy.commit({qId: GrowthManager.helpVo.buffTaskId})` ——
/// `helpVo = Unify.vo(1,"GrowthHelper")`（`com/ywxgame/models/manager/GrowthManager.as:47-54`），
/// 即 qId 取随包表 `GrowthHelper["1"].buffTaskId`（实测 `839001`）。
/// 任务本体在 `GrowthChallengeTask[839001]`：name「在线（领取每日祝福）」、
/// describe「登录领祝福」、`resetType=1`（**每日可领**）；奖励 `Reward[12601]`
/// （type=buff，subType 含 `102051`「成长祝福灵魂加成」= 成长祝福本体）。
///
/// **我们的做法（P0 对齐）**：发 `scene.questHandler.commitQuest {qId}`（回包 `give` 给 buff）。
/// **今天领没领由服务端说了算** —— 看 `info.quest` 里该 qId 的状态（2 可领 / 3 已领）。
/// **不再用 `info.gift` + 时间戳去猜**：那是**通天祝福** `scene.giftHandler.getTongTianBuff`
/// 的口径（一次性），与这个每日祝福不是一回事 —— 旧实现就是因此永远回「buff已领取」。
///
/// **不猜**：读不到 `GrowthHelper` 行 → 不表态、不发包。
const String kGrowthBlessingRoute = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[kGrowthBlessingRoute];

class GrowthBlessingTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
    type: 'growth_blessing',
    title: '成长祝福',
    description: '',
    group: '每日',
    sub: 'Buff祝福',
    routes: _routes,
    // 领到什么是领取回包说了算（`give`）。
    bagRewards: BagRewards.deferred(),
    // 「可执行 · 今日可领」/「已完成 · 今日已领」；拿不到表时不表态（规则返回 null）。
    statusCopy: TaskStatusCopy(ready: '今日可领', done: '今日已领'),
    params: <TaskParam>[],
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    if (daily != null && growthBlessingExpired(daily, ctx.tables) == true) {
      return const TaskResult.fail('成长祝福活动已结束');
    }
    final qId = growthBlessingBuffTaskId(ctx.tables?.call('GrowthHelper'));
    if (qId == null) {
      return const TaskResult.fail('缺 GrowthHelper 配置，无法确定成长祝福任务');
    }
    ctx.quietGains = true; // 单包装励，只在收尾汇总一行。
    final resp = await call(ctx, kGrowthBlessingRoute, <String, Object?>{
      'qId': qId,
    });
    final got = growthBlessingGiveText(resp, ctx) ?? ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return (ctx.failures.isEmpty && !ctx.aborted)
        ? TaskResult.ok('已领取成长祝福$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 官方 GrowthManager.overTime_1（:405-409）：建档后指定天数的当日日末。
/// DateModelManager.changeTimeToDayEnd（:116-123）保留毫秒；未知建档时间不猜已过期。
bool? growthBlessingExpired(
  DailyContext ctx,
  Object? Function(String)? tables,
) {
  final createdAt = ctx.recordCreatedAt;
  if (createdAt == null || createdAt.millisecondsSinceEpoch <= 0) return null;
  final helper = tables?.call('GrowthHelper');
  if (helper is! Map) return null;
  final row = helper['1'] ?? helper[1];
  if (row is! Map) return null;
  final days = asInt(row['growthBuffContinueTime'], orElse: -1);
  if (days <= 0 || isNoLimit(days)) return null;
  final lastDay = DateTime.fromMillisecondsSinceEpoch(
    createdAt.millisecondsSinceEpoch + days * Duration.millisecondsPerDay,
  );
  final end = DateTime(
    lastDay.year,
    lastDay.month,
    lastDay.day,
    23,
    59,
    59,
    lastDay.millisecond,
  );
  return ctx.serverTime.isAfter(end);
}

/// 成长祝福每日任务的 qId：读随包表 `GrowthHelper["1"].buffTaskId`；读不到 → null（不猜）。
int? growthBlessingBuffTaskId(Object? growthHelper) {
  if (growthHelper is! Map) return null;
  final row = growthHelper['1'] ?? growthHelper[1];
  if (row is! Map) return null;
  final v = asInt(row['buffTaskId'], orElse: -1);
  return v > 0 ? v : null;
}

/// 成长祝福今天是否已领：`info.quest[qId].status == 3`（**服务端说了算**）。
/// 读不到 qId（缺表）/ 存档没有该任务 → false（不表态、不拦）。
bool growthBlessingClaimed(DailyContext ctx, Object? Function(String)? tables) {
  final qId = growthBlessingBuffTaskId(tables?.call('GrowthHelper'));
  if (qId == null) return false;
  final q = ctx.questMap[qId];
  if (q is! Map) return false;
  return asInt(q['status']) == 3;
}

/// 领取回包 `give` → 一句人话（buff 名从 `BuffScene` 解析，如「成长祝福灵魂加成」）；
/// 解析不出任何一项 → null（不编）。用 `reward_text` 的**唯一解析**（与详情同源）。
String? growthBlessingGiveText(Object? resp, TaskContext ctx) {
  if (resp is! Map) return null;
  final give = resp['give'];
  if (give is! List) return null;
  final out = <String>[];
  for (final e in give) {
    final text = rewardText(e, itemName: ctx.itemName, tables: ctx.tables);
    if (text != null) out.add(text);
  }
  return out.isEmpty ? null : out.join('、');
}

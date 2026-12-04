import '../domain/reward_items.dart';
import '../domain/seasonal_claims.dart';
import '../domain/spend_decl.dart' show SpendSpec;
import 'seasonal_claim_guard.dart';
import 'service/gate.dart';
import 'task.dart';

const relicTaskListRoute = 'scene.questHandler.getQuestList';
const relicTaskCommitRoute = 'scene.questHandler.commitQuest';

GateOutcome relicTaskClaimState(DailyContext ctx) {
  final activity = relicClaimActivity(ctx.tables);
  if (activity == null) return GateOutcome.unknown('活动配置加载失败');
  final closed = activity.blockReason(ctx.serverTime);
  if (closed != null) return GateOutcome.block(closed);
  final unlock = seasonalClaimUnlockProblem(
    ctx.tables,
    ctx.rawInfo,
    'relicTreasure',
    activity.id,
  );
  if (unlock != null) {
    return unlock.startsWith('数据未就绪：')
        ? GateOutcome.unknown(unlock.substring('数据未就绪：'.length))
        : GateOutcome.block(unlock);
  }
  final rows = relicClaimRows(ctx.tables?.call('RelicTask'), activity.id);
  if (rows == null) return GateOutcome.unknown('遗迹任务配置不完整');
  var done = 0, claimable = 0;
  for (final row in rows) {
    final status = _status(ctx.questMap[int.parse('${row['id']}')]);
    if (status == 3) done++;
    if (status == 2) claimable++;
  }
  if (done == rows.length) return GateOutcome.done(suffix: '今日已领');
  if (claimable > 0) return GateOutcome.pass(suffix: '可领 $claimable 条');
  return GateOutcome.pending('前置任务未完成');
}

int? _status(Object? row) =>
    row is Map ? int.tryParse('${row['status']}') : null;

/// 只预检本期status2任务的Prop物品；其他奖励袋由服务端拒绝时停止。
List<String> relicTaskRewardItemIds(DailyContext ctx) {
  if (relicTaskClaimState(ctx).verdict != Verdict.pass) return const <String>[];
  final activity = relicClaimActivity(ctx.tables);
  final reward = ctx.tables?.call('Reward');
  if (activity == null || reward is! Map) return const <String>[];
  final tasks = relicClaimRows(ctx.tables?.call('RelicTask'), activity.id);
  if (tasks == null) return const <String>[];
  final items = <String>{};
  for (final row in tasks) {
    final id = int.parse('${row['id']}');
    if (_status(ctx.questMap[id]) != 2) continue;
    final ids = rewardItemIdsByRewardId(reward, row['rewardId']);
    if (ids == null) return const <String>[];
    items.addAll(ids);
  }
  return items.toList();
}

Future<Map<int, Map>> _query(TaskContext ctx) async {
  final response = await checkedSeasonalClaimRequest(ctx, relicTaskListRoute);
  final raw = response['quest'];
  if (raw is! List) throw StateError('任务列表缺失，未继续领奖');
  final result = <int, Map>{};
  for (final row in raw) {
    if (row is! Map) throw StateError('任务列表格式异常');
    final id = int.tryParse('${row['id']}');
    if (id == null || result.containsKey(id)) throw StateError('任务身份异常');
    result[id] = row;
  }
  return result;
}

class RelicTaskRewardTask implements Task {
  const RelicTaskRewardTask();
  @override
  TaskInfo get info => TaskInfo(
    type: 'relic_task_reward',
    title: '遗迹每日任务领奖',
    description: '',
    group: '活动',
    sub: '活动福利',
    functionOpenName: 'relicTreasure',
    routes: const [
      seasonalClaimWalletRoute,
      relicTaskListRoute,
      relicTaskCommitRoute,
    ],
    bagRewards: BagRewards.itemsOf(relicTaskRewardItemIds),
    spends: const SpendSpec.none(),
    statusCopy: const TaskStatusCopy(
      ready: '今日可领',
      done: '今日已领',
      blocked: '活动未开放',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    try {
      final daily = ctx.daily;
      if (daily == null) return const TaskResult.fail('缺存档上下文');
      final state = relicTaskClaimState(daily);
      if (state.verdict == Verdict.done) return const TaskResult.ok('今日已领');
      if (state.verdict != Verdict.pass) {
        return state.verdict == Verdict.pending
            ? const TaskResult.ok('前置任务未完成，未领奖')
            : TaskResult.fail(state.reason ?? '遗迹任务状态未就绪');
      }
      final activity = relicClaimActivity(ctx.tables)!;
      final tasks = relicClaimRows(ctx.tables?.call('RelicTask'), activity.id)!;
      final before = await seasonalClaimWallet(ctx);
      var count = 0, pending = 0;
      for (final task in tasks) {
        final id = int.parse('${task['id']}');
        final status = _status((await _query(ctx))[id]);
        if (status == 3) continue;
        if (status != 2) {
          pending++;
          continue;
        }
        final current = relicClaimActivity(ctx.tables);
        if (current == null ||
            current.id != activity.id ||
            current.blockReason(daily.serverTime) != null) {
          throw StateError('活动期次或开放时间变化，停止领奖');
        }
        if (await seasonalClaimWallet(ctx) != before) {
          throw StateError('余额变化，已停止后续提交');
        }
        final response = await checkedSeasonalClaimRequest(
          ctx,
          relicTaskCommitRoute,
          {'qId': id},
        );
        checkSeasonalClaimConsume(response);
        if (await seasonalClaimWallet(ctx) != before) {
          throw StateError('余额变化，已停止后续提交');
        }
        if (_status((await _query(ctx))[id]) != 3) {
          throw StateError('遗迹领奖标志未确认，未重复提交');
        }
        count++;
      }
      final gains = ctx.gainedSummary;
      return TaskResult.ok(
        '领取 $count 条遗迹任务${pending == 0 ? '' : '，$pending 条前置未完成'}${gains == null ? '' : '：$gains'}',
      );
    } on Object catch (error) {
      final gains = ctx.gainedSummary;
      return TaskResult.fail(
        '遗迹领奖停止：$error${gains == null ? '' : '；已获得 $gains'}',
      );
    }
  }
}

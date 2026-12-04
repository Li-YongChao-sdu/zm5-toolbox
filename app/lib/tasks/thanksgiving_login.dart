import '../domain/reward_items.dart';
import '../domain/seasonal_claims.dart';
import '../domain/spend_decl.dart' show SpendSpec;
import 'seasonal_claim_guard.dart';
import 'service/gate.dart';
import 'task.dart';

const thanksgivingLoginClaimRoute =
    'scene.activityHandler.getLandingRewardOther';

typedef ThanksgivingClaimState = ({GateOutcome outcome, int? nextDay});

ThanksgivingClaimState thanksgivingClaimState(DailyContext ctx) {
  ThanksgivingClaimState result(GateOutcome value, [int? next]) =>
      (outcome: value, nextDay: next);
  final activity = seasonalClaimActivity(
    ctx.tables,
    'landingRewardOther',
    '感恩节-5天登录',
  );
  if (activity == null) return result(GateOutcome.unknown('活动配置加载失败'));
  final closed = activity.blockReason(ctx.serverTime);
  if (closed != null) return result(GateOutcome.block(closed));
  final unlock = seasonalClaimUnlockProblem(
    ctx.tables,
    ctx.rawInfo,
    'thank_day',
    activity.id,
  );
  if (unlock != null) return result(_problem(unlock));
  if (!thanksgivingClaimRowsValid(
    ctx.tables?.call('LandingRewardOther'),
    activity.id,
  )) {
    return result(GateOutcome.unknown('登录奖励配置不完整'));
  }
  final info = ctx.rawInfo;
  final progress = info is Map ? info['landingRewardOther'] : null;
  if (progress is! Map) return result(GateOutcome.unknown('登录奖励进度缺失'));
  final day = int.tryParse('${progress['day'] ?? 0}');
  final last = int.tryParse('${progress['lastGetTime'] ?? 0}');
  if (day == null ||
      day < 0 ||
      day > 5 ||
      last == null ||
      last < 0 ||
      last > ctx.serverTime.millisecondsSinceEpoch) {
    return result(GateOutcome.unknown('登录奖励进度异常'));
  }
  if (day == 5) return result(GateOutcome.done(suffix: '奖励已领完'));
  if (last > 0 && sameBeijingClaimDay(last, ctx.serverTime)) {
    return result(GateOutcome.done(suffix: '今日已领'));
  }
  return result(GateOutcome.pass(suffix: '可领第${day + 1}天'), day + 1);
}

GateOutcome _problem(String reason) => reason.startsWith('数据未就绪：')
    ? GateOutcome.unknown(reason.substring('数据未就绪：'.length))
    : GateOutcome.block(reason);

/// 本日可领档位的道具奖励；货币、宠物和羽毛不属于Prop物品袋。
List<String> thanksgivingClaimItemIds(DailyContext ctx) {
  final state = thanksgivingClaimState(ctx);
  if (state.outcome.verdict != Verdict.pass || state.nextDay == null) {
    return const <String>[];
  }
  final activity = seasonalClaimActivity(
    ctx.tables,
    'landingRewardOther',
    '感恩节-5天登录',
  );
  final table = ctx.tables?.call('LandingRewardOther');
  if (activity == null || table is! Map) return const <String>[];
  for (final row in table.values) {
    if (row is Map &&
        int.tryParse('${row['activityId']}') == activity.id &&
        int.tryParse('${row['id']}') == state.nextDay) {
      return rewardItemIdsOfRow(row);
    }
  }
  return const <String>[];
}

class ThanksgivingLoginTask implements Task {
  const ThanksgivingLoginTask();
  @override
  TaskInfo get info => TaskInfo(
    type: 'thanksgiving_login',
    title: '感恩节每日登录',
    description: '',
    group: '活动',
    sub: '活动福利',
    functionOpenName: 'thank_day',
    routes: const [seasonalClaimWalletRoute, thanksgivingLoginClaimRoute],
    bagRewards: BagRewards.itemsOf(thanksgivingClaimItemIds),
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
      final state = thanksgivingClaimState(daily);
      if (state.outcome.verdict == Verdict.done) {
        return TaskResult.ok(state.outcome.suffix ?? '今日已领');
      }
      if (state.outcome.verdict != Verdict.pass || state.nextDay == null) {
        return TaskResult.fail(state.outcome.reason ?? '登录奖励状态未就绪');
      }
      final before = await seasonalClaimWallet(ctx);
      // The empty request is today's free button; no prior-day or paid option is submitted.
      final reply = await checkedSeasonalClaimRequest(
        ctx,
        thanksgivingLoginClaimRoute,
      );
      checkSeasonalClaimConsume(reply);
      if (await seasonalClaimWallet(ctx) != before) {
        throw StateError('余额变化，已停止后续提交');
      }
      final progress = reply['landingReward'];
      if (progress is! Map ||
          int.tryParse('${progress['day']}') != state.nextDay) {
        throw StateError('登录奖励标志未确认，未重复提交');
      }
      final gains = ctx.gainedSummary;
      return TaskResult.ok(
        '已领取第${state.nextDay}天奖励${gains == null ? '' : '：$gains'}',
      );
    } on Object catch (error) {
      final gains = ctx.gainedSummary;
      return TaskResult.fail(
        '感恩节领奖停止：$error${gains == null ? '' : '；已获得 $gains'}',
      );
    }
  }
}

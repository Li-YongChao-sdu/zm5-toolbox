import '../core/util.dart';
import 'gain_log.dart';
import 'growth_reward.dart';
import 'task.dart';

/// 成长挑战（官方 `growthChallenge` 页签 5「成长挑战」）。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/growthChallenge/`）：
/// * **任务页**（`HW2View`）= `GrowthChallengeTask` 里 `tabLabel==1` 的行，
///   `status==2` 时 `commitQuest {qId}`（`HW2Mediator.as:25-45`）；
/// * **等级奖励页**（`HW1View`）= `GrowthChallengeReward` 表：
///   `id = levelType*1000 + level`（1 免费 / 2 付费），`level` 取 id 去掉首位；
///   可领 = `level <= currLevel` 且 `lv >= levelType` 且 `rewards` 没该 id
///   （`GetRewardCommand.setData:53-84` + `GrowthManager.getHasMoreWelfare`）；
/// * 领等级奖励 = `scene.activityHandler.getGrowthChallenge {id}`
///   （`GrowthChallengeProxy.getReward:33-43`）；
/// * 等级 = `growthChallenge.exp` 按 `GrowthHelper.oneGrowthMoney` 折算、封顶
///   `levelMax`（`GrowthManager.updateLevel:97-106`）；**付费档没解锁就不领、也绝不买**
///   （购买走 `buyGrowthChallenge`，我们不发）。
///
/// **顺序（照盛典「一键把能领的都领了」）**：先领所有 `status==2` 的挑战任务
/// （任务会给 `coin/growthExp`，等级当场涨）→ 再按最新等级逐档领等级奖励。
/// 回包 `growthChallenge` 由会话镜像整块合并（`core.dart`），所以本轮就能看到新等级。
///
/// **不猜**：缺 `GrowthHelper` / `GrowthChallengeReward` / 存档 `growthChallenge` → 不发包。
const String kGrowthChallengeRewardRoute =
    'scene.activityHandler.getGrowthChallenge';
const String kGrowthChallengeCommitRoute = 'scene.questHandler.commitQuest';
const List<String> _routes = <String>[
  kGrowthChallengeRewardRoute,
  kGrowthChallengeCommitRoute,
];

class GrowthChallengeTask implements Task {
  const GrowthChallengeTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'growth_challenge',
    title: '成长挑战',
    description: '',
    group: '活动',
    sub: '新手福利',
    routes: _routes,
    bagRewards: BagRewards.deferred(),
    statusCopy: TaskStatusCopy(ready: '可领成长奖励', done: '今日已领', blocked: '活动已结束'),
    params: <TaskParam>[],
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    if (daily == null) return const TaskResult.fail('缺存档上下文');
    final snap0 = growthChallengeSnapshot(daily);
    if (snap0 == null) {
      return const TaskResult.fail('缺成长挑战配置或存档，无法确定可领的奖励');
    }
    final rewardTable = ctx.tables?.call('GrowthChallengeReward');
    if (rewardTable is! Map) {
      return const TaskResult.fail('缺 GrowthChallengeReward 配置表');
    }

    ctx.quietGains = true;
    final taskIds = growthChallengeTaskClaimIds(daily);

    // ① 领挑战任务（status==2）。任务奖励里的 `coin/growthExp` 会当场涨等级：
    //   回包带了 `growthChallenge`（镜像已合并）就以它为准，否则按 `give` 本地累加
    //   （官方 `GiveItemCmd.as:56` 也是这么加 `GrowthManager.addMoney`）。
    var exp = _liveGrowthExp(ctx) ?? snap0.exp;
    final tasks = ClaimTally();
    for (final id in taskIds) {
      final before = _liveGrowthExp(ctx);
      final resp = await call(ctx, kGrowthChallengeCommitRoute, <String, Object?>{
        'qId': id,
      });
      tasks.add(resp);
      final after = _liveGrowthExp(ctx);
      if (after != null && (before == null || after != before)) {
        exp = after;
      } else {
        exp += _growthExpFromGive(resp);
      }
    }

    // ② 按最新等级算可领的等级奖励（付费档未解锁的不在里面），逐档领。
    final snap = snap0.withExp(exp);
    final levelIds = <int>[
      for (final r in growthChallengeClaimable(rewardTable, snap)) r.id,
    ];
    final levels = ClaimTally();
    for (final id in levelIds) {
      levels.add(await call(ctx, kGrowthChallengeRewardRoute, <String, Object?>{
        'id': id,
      }));
    }

    if (taskIds.isEmpty && levelIds.isEmpty) {
      return const TaskResult.ok('没有可领的成长挑战奖励');
    }

    // 200 却一条奖励都没回 = 领取没生效（抢跑 / 服务端认为已领）。
    final silent = <String>[
      if (tasks.allSilent) '${tasks.sent} 条挑战任务',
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

    final head = '领 ${taskIds.length} 条挑战任务、${levelIds.length} 档等级奖励';
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return (ctx.failures.isEmpty && !ctx.aborted)
        ? TaskResult.ok('$head$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// 实时镜像里的成长值（回包合并后 `SaveState.info` 的新值）；读不到 → null。
int? _liveGrowthExp(TaskContext ctx) {
  final info = ctx.saveInfo?.call();
  if (info is! Map) return null;
  final gc = info['growthChallenge'];
  if (gc is! Map || !gc.containsKey('exp')) return null;
  return asInt(gc['exp']);
}

/// 回包 `give` 里的 `coin/growthExp` 合计（官方 `GiveItemCmd.as:53-56` 的本地加账）。
int _growthExpFromGive(Object? resp) {
  if (resp is! Map) return 0;
  final give = resp['give'];
  if (give is! List) return 0;
  var sum = 0;
  for (final e in give) {
    if (e is! Map) continue;
    if ('${e['type']}' != 'coin') continue;
    if ('${e['subType']}' != 'growthExp') continue;
    sum += asInt(e['count']);
  }
  return sum;
}

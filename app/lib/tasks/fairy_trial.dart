import 'dart:math' as math;

import '../domain/fairy_trial.dart';
import '../domain/mirror.dart' show successBodyOf;
import 'gain_log.dart';
import 'task.dart';

/// 「幻兽试炼」（官方名「幻兽派遣」）。
///
/// 策略（2026-10-27 用户拍板，数学见 `docs/mech/activity.md` 与 `tools/fairy_trial_dp.py`）：
/// **先派再刷、边等边领、次数不剩过夜**。一趟跑三件事 ——
/// 1. **先领**：所有到点的槽先领掉（免费，而且**领完会换一条新任务** = 白送一次单片重抽）；
/// 2. **再派**：只派「幻兽凑得齐」的任务（凑不齐的当没有，S 也一样），派哪条 / 要不要先刷
///    由 `domain/fairy_trial.dart` 的 DP 按当前剩余次数 + 用户偏好现算；
/// 3. **然后等**：后台开着就派一单就收手，等领奖时再回来定第二单（这样才吃得到免费重抽）；
///    后台关掉就这一趟把两次派遣一起派掉。
///
/// 刷新只在**全槽空闲**时用：刷新只重摇空闲槽，带一个在跑的槽刷只能刷到 2 条，纯亏。
const List<String> fairyTrialTaskRoutes = fairyTrialRoutes;

/// 后台还没结束 = 今天还有次数 / 还有在跑 / 还有能领的；关掉后台则这一趟跑完就出队。
bool? fairyTrialFinished(DailyContext ctx, Map<String, Object?> params) {
  if (params['background'] == false) return true;
  final raw = ctx.rawInfo;
  final now = ctx.serverTime.millisecondsSinceEpoch;
  final slots = fairyTrialSlots(raw);
  if (slots.any((s) => s.claimable(now))) return false;
  if (slots.any((s) => s.running(now))) return false;
  final counts = fairyTrialCounts(raw, ctx.tables?.call('FairySendHelp'));
  return counts.sendUsedUp;
}

class FairyTrialTask implements Task {
  const FairyTrialTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'fairy_trial',
    title: '幻兽试炼',
    description: '先派再刷：派一单等它跑完领奖，领完会换一条新任务，再定第二单',
    // 归「福利 / 日常福利」（用户 2026-10-27 二次调整）：每天点一下拿材料的
    // 常驻福利，和幻兽喂养、聚灵、月卡同一格；不是副本、也不靠宠物打架。
    group: '每日',
    sub: '每日玩法',
    routes: fairyTrialTaskRoutes,
    // 领到的是什么由服务端回包决定（`give`），跑之前算不出来。
    bagRewards: BagRewards.deferred(),
    params: <TaskParam>[],
    paramsFor: fairyTrialParams,
    isActivity: true,
    activityId: kFairyTrialActivityId,
    statusCopy: TaskStatusCopy(
      ready: '可派遣',
      done: '今日已派完',
      blocked: '今日次数已用尽',
    ),
    // 循环型：领完还能再派，一天里会来回好几次（停不停由 isFinished 说）。
    background: TaskBackgroundMode.cycle,
    isFinished: fairyTrialFinished,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runFairyTrial(ctx);
}

/// 参数：只有两个（「最长等待」2026-10-27 用户砍掉）。
List<TaskParam> fairyTrialParams(DailyContext ctx) {
  return <TaskParam>[
    TaskParam(
      key: 'rewardPref',
      label: '奖励偏好',
      shortLabel: '偏好',
      kind: TaskParamKind.custom,
      editor: 'fairyTrial',
      def: <String, Object?>{'order': List<String>.of(kFairyTrialDefaultOrder)},
      validator: (values) => fairyTrialParamError(values, ctx),
      hint: '从上到下越靠前越想要；不要的取消勾选。派哪单、要不要刷新由它自动算',
    ),
    const TaskParam(
      key: 'background',
      label: '后台运行',
      shortLabel: '后台',
      shortOff: '跑一次',
      kind: TaskParamKind.bool,
      def: true,
      hint: '开：派一单 → 等它跑完领奖（换一条新任务）→ 再派第二单；关：这一趟就把两次派遣一起用掉',
    ),
  ];
}

/// 参数弹窗点确定时的校验：至少要留一个想要的道具。
String? fairyTrialParamError(Map<String, Object?> values, DailyContext ctx) {
  final cfg = values['rewardPref'];
  final order = cfg is Map ? cfg['order'] : null;
  if (order is List && order.isEmpty) return '至少要留一个奖励';
  return null;
}

/// 一条候选（这一位上的任务，幻兽已配好）。
class _Cand {
  const _Cand({
    required this.pos,
    required this.score,
    required this.task,
    required this.pair,
    required this.label,
  });

  final int pos;
  final int score;
  final FairyTrialTaskDef task;
  final List<String> pair;

  /// 人话名：`S-一级宝石盒`（日志与结果都直接用它）。
  final String label;
}

/// 序号的圈码（3 个槽，够用）。
const List<String> _slotIndex = <String>['①', '②', '③'];

/// 槽位的短记号：`①`（超出 3 个槽才退回「第 N 位」）。
String _slotIdx(int pos) =>
    pos < _slotIndex.length ? _slotIndex[pos] : '第 ${pos + 1} 位';

/// 一条任务的人话名：`S-一级宝石盒`。
///
/// 等级取 `FairySend.level`（S/A/B/C），名字取**它给得最好的那件奖励**
/// （和打分的口径一致，副道具如速通水晶不参与）。
String _slotLabel(
  FairyTrialSlot slot, {
  required Object? taskTable,
  required Object? rewardTable,
  required List<String> order,
}) {
  var prop = '';
  var best = 0;
  for (final it in slot.items) {
    final s = fairyTrialScoreOfProp(it.propId, order);
    if (s > best) {
      best = s;
      prop = it.propId;
    }
  }
  if (prop.isEmpty && slot.items.isNotEmpty) prop = slot.items.first.propId;
  final name = prop.isEmpty ? '无奖励' : (kFairyTrialPropNames[prop] ?? prop);
  final grade = fairyTrialTaskOf(taskTable, slot.taskId)?.grade ??
      fairyTrialGradeOfProp(prop, taskTable: taskTable, rewardTable: rewardTable);
  return grade.isEmpty ? name : '$grade-$name';
}

/// 盘面一行：`①S-一级宝石盒 ②在跑 12 分 ③空`（棋盘变了才打，免得刷屏）。
String _boardLine(
  List<FairyTrialSlot> slots,
  int nowMs,
  String Function(FairyTrialSlot) label,
) {
  final parts = <String>[];
  for (final s in slots) {
    final idx = _slotIdx(s.pos);
    if (s.claimable(nowMs)) {
      parts.add('$idx待领');
    } else if (s.running(nowMs)) {
      parts.add('$idx在跑${s.remainMinutes(nowMs)}分');
    } else if (!s.hasTask) {
      parts.add('$idx空');
    } else {
      parts.add('$idx${label(s)}');
    }
  }
  return parts.join(' ');
}

/// 两只幻兽的人话：`金莲圣子3阶 + 大力萌牛2阶`（存档没带名字时退化成阶数）。
String _fairyText(List<String> ids, List<FairyTrialFairy> pool) {
  final byId = <String, FairyTrialFairy>{
    for (final f in pool) f.entityId: f,
  };
  final parts = <String>[];
  for (final id in ids) {
    final f = byId[id];
    if (f == null) {
      parts.add('幻兽');
    } else if (f.name.isEmpty) {
      parts.add('${f.step}阶幻兽');
    } else {
      parts.add('${f.name}${f.step}阶');
    }
  }
  return parts.join(' + ');
}

/// 执行入口（导出给单测）。
Future<TaskResult> runFairyTrial(TaskContext ctx) async {
  final daily = ctx.daily;
  final raw = daily?.rawInfo;
  final serverTime = daily?.serverTime ?? DateTime.now();
  final nowMs = serverTime.millisecondsSinceEpoch;
  final taskTable = ctx.tables?.call('FairySend');
  final helpTable = ctx.tables?.call('FairySendHelp');
  final rewardTable = ctx.tables?.call('Reward');
  final allowWait = ctx.params['background'] != false;
  final order = fairyTrialOrderOf(ctx.params['rewardPref']);

  if (raw is! Map) return TaskResult.fail('还没进档');
  if (taskTable is! Map || taskTable.isEmpty) {
    return TaskResult.fail('派遣任务配置没加载出来');
  }

  Object? state = raw['fairyCollectData'];
  final counts0 = fairyTrialCounts(raw, helpTable);
  var slots = fairyTrialSlots(<String, Object?>{'fairyCollectData': state});
  String labelOf(FairyTrialSlot s) => _slotLabel(
    s,
    taskTable: taskTable,
    rewardTable: rewardTable,
    order: order,
  );

  ctx.log.info(
    'task',
    '幻兽试炼：可派 ${counts0.send} 次、可刷 ${counts0.refresh} 次',
  );

  // ① 先领：到点未领的槽（免费，而且**领完会换一条新任务** = 白送一次单片重抽）。
  var claimed = 0;
  final claims = ClaimTally();
  for (final slot in slots) {
    if (!slot.claimable(nowMs)) continue;
    final before = labelOf(slot);
    final resp = await call(ctx, kFairyTrialClaimRoute, <String, Object?>{
      'pos': slot.pos,
    });
    final body = successBodyOf(resp);
    if (body == null) {
      ctx.log.warn(
        'task',
        '幻兽试炼：第 ${slot.pos + 1} 位领取失败：${serverError(resp) ?? '无有效回包'}',
      );
      continue;
    }
    claimed++;
    claims.add(resp);
    final incoming = body['fairyCollectData'];
    if (incoming is Map) {
      state = fairyTrialApplyCollectData(state, incoming);
    }
    slots = fairyTrialSlots(<String, Object?>{'fairyCollectData': state});
    final after = slots.firstWhere(
      (s) => s.pos == slot.pos,
      orElse: () => slot,
    );
    ctx.log.info(
      'task',
      '幻兽试炼：领取 ${_slotIdx(slot.pos)}$before → '
      '${after.hasTask ? labelOf(after) : '空'}',
    );
  }

  // ② 派 / 刷：串行（后台开）一趟最多派一单，并行（后台关）就把剩下的空槽一起派满。
  var dispatched = 0;
  var refreshed = 0;
  var stopped = '';
  var lastWhy = '';
  var lastBoard = '';
  final sent = <String>[];
  for (var guard = 0; guard < 6; guard++) {
    final counts = fairyTrialCounts(raw, helpTable);
    final sendsLeft = math.min(counts.send, counts0.send - dispatched);
    final refreshLeft = math.min(counts.refresh, counts0.refresh - refreshed);
    if (sendsLeft <= 0) {
      stopped = '今日次数已用尽';
      break;
    }
    slots = fairyTrialSlots(<String, Object?>{'fairyCollectData': state});
    final pool = fairyTrialPool(raw, collectData: state);
    // 下一次刷新/领奖重抽能抽到什么（只算**这只号接得住、又要**的任务行）。
    final draw = fairyTrialDraw(
      taskTable: taskTable,
      rewardTable: rewardTable,
      helpTable: helpTable,
      pool: pool,
      order: order,
    );

    // 开局 / 每次刷新后报一次盘面（同一个盘不重复刷屏）。
    final board = _boardLine(slots, nowMs, labelOf);
    if (board != lastBoard) {
      ctx.log.info('task', '幻兽试炼：任务 $board');
      lastBoard = board;
    }

    final runningSlots = slots.where((s) => s.running(nowMs)).toList();
    // 串行路线：已经有单在跑就收手 —— 等它到点领奖（白拿一次换新任务）再定下一单。
    // 并行路线（后台关）不等，剩下的空槽照派。
    if (runningSlots.isNotEmpty && allowWait) {
      final r = runningSlots.first;
      ctx.log.info(
        'task',
        '幻兽试炼：${_slotIdx(r.pos)}在跑（剩 ${r.remainMinutes(nowMs)} 分）',
      );
      break;
    }

    final cands = <_Cand>[];
    final why = <String>[];
    for (final slot in slots) {
      if (slot.dispatched || !slot.hasTask) continue;
      final idx = _slotIdx(slot.pos);
      final label = labelOf(slot);
      final task = fairyTrialTaskOf(taskTable, slot.taskId);
      if (task == null) {
        why.add('$idx$label：无配置');
        continue;
      }
      final score = fairyTrialScoreOf(slot.items, order);
      if (score <= 0) {
        why.add('$idx$label：不要');
        continue;
      }
      final pair = fairyTrialPair(task, pool);
      // 幻兽凑不齐 → 这条任务当没有（哪怕是 S）。
      if (pair == null) {
        why.add(
          task.requirement.isEmpty
              ? '$idx$label：缺幻兽'
              : '$idx$label：缺幻兽（${task.requirement}）',
        );
        continue;
      }
      // 时钟护栏：今日结算（0 点）前领不到的，不派。
      if (!fairyTrialEnoughTime(serverTime, task.durationMs)) {
        why.add('$idx$label：跑不完（${task.cdMinutes} 分）');
        continue;
      }
      cands.add(
        _Cand(
          pos: slot.pos,
          score: score,
          task: task,
          pair: pair,
          label: label,
        ),
      );
    }
    if (cands.isEmpty) {
      // 最多列两条，其余折成「等 N 项」：5 个槽位 × 每个任务各一句，全拼出来
      // 一行 100+ 字，用户看不出重点（2026-10-31：日志要精简）。
      if (why.isNotEmpty) {
        lastWhy = why.length <= 2
            ? why.join('；')
            : '${why.take(2).join('；')} 等 ${why.length} 项';
      }
      final whyText = why.isEmpty ? '全空' : lastWhy;
      // 池子根本接不住任何任务（例如这只号只有 1 只幻兽）→ 刷多少次都是这个结果，
      // 别把两次免费刷新白白烧掉（真实案例：瑶瑶号仅 1 只青莲子，刷 2 次仍然 0 派遣）。
      if (draw.isEmpty) {
        ctx.log.info(
          'task',
          '可用幻兽 ${pool.length} 只，配不出任务，不刷新',
        );
        stopped = '${pool.length} 只幻兽配不出任务（$whyText）';
        break;
      }
      if (refreshLeft > 0 &&
          await _refresh(ctx, state, onState: (s) => state = s)) {
        refreshed++;
        ctx.log.info(
          'task',
          '无可派（$whyText），刷新（剩 ${math.max(0, counts0.refresh - refreshed)} 次）',
        );
        lastBoard = '';
        continue;
      }
      stopped = whyText;
      break;
    }
    cands.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.task.cdMinutes.compareTo(b.task.cdMinutes);
    });

    // 能不能吃到「领奖换新任务」这条免费重抽：要等，且后面确实还有第二单要派。
    final canWait =
        allowWait &&
        sendsLeft > 1 &&
        fairyTrialEnoughTime(serverTime, cands.first.task.durationMs);
    final plan = fairyTrialPlanOf(
      board: <int>[for (final c in cands) c.score],
      draw: draw,
      sends: sendsLeft,
      refreshes: refreshLeft,
      freeReroll: canWait,
    );
    if (plan.refresh &&
        await _refresh(ctx, state, onState: (s) => state = s)) {
      refreshed++;
      ctx.log.info(
        'task',
        '幻兽试炼：最优 ${cands.first.label} → 刷新'
        '（剩 ${math.max(0, counts0.refresh - refreshed)} 次）',
      );
      lastBoard = '';
      continue;
    }
    // 刷新失败 / DP 说「别动」时：仍然把手上最好的一条派掉（次数不许剩过夜）。
    final pick = plan.shouldDispatch
        ? cands.firstWhere(
            (c) => c.score == plan.score,
            orElse: () => cands.first,
          )
        : cands.first;
    final resp = await call(ctx, kFairyTrialCollectRoute, <String, Object?>{
      'pos': pick.pos,
      'ids': pick.pair,
    });
    final body = successBodyOf(resp);
    if (body == null) {
      ctx.log.warn(
        'task',
        '幻兽试炼：第 ${pick.pos + 1} 位派遣失败：${serverError(resp) ?? '无有效回包'}',
      );
      stopped = '派遣失败';
      break;
    }
    dispatched++;
    sent.add(pick.label);
    final incoming = body['fairyCollectData'];
    if (incoming is Map) {
      state = fairyTrialApplyCollectData(state, incoming);
    }
    ctx.log.info(
      'task',
      '幻兽试炼：派遣 ${_slotIdx(pick.pos)}${pick.label}'
      '（${_fairyText(pick.pair, pool)}，${pick.task.cdMinutes} 分）',
    );
    // 串行：这一单派出去就收手，等它到点领奖（免费的换新任务）再回来派第二单。
    if (canWait) {
      stopped = '';
      break;
    }
  }

  slots = fairyTrialSlots(<String, Object?>{'fairyCollectData': state});
  final running = slots.where((s) => s.running(nowMs)).length;
  final parts = <String>[
    if (claimed > 0) '领取 $claimed 单',
    if (refreshed > 0) '刷新 $refreshed 次',
    if (dispatched > 0) '派遣 $dispatched 单（${sent.join('、')}）',
    if (running > 0) '$running 单进行中',
  ];
  final got = ctx.gainedSummary;
  final tail = got == null ? '' : '：$got';
  // 一单没派、也没领到东西、还没单在跑 → 这趟等于白跑，必须把**原因**说清楚
  // （别只报「刷新 2 次」✅）；有单在跑只是「等它」，不算失败。
  if (dispatched == 0 && claimed == 0 && running == 0) {
    if (ctx.failures.isNotEmpty) return TaskResult.fail('${ctx.summarize()}$tail');
    if (refreshed > 0) {
      return TaskResult.fail(
        lastWhy.isEmpty ? '刷新 $refreshed 次无可派任务' : '刷新 $refreshed 次无可派：$lastWhy',
      );
    }
    return TaskResult.fail(stopped.isEmpty ? '没有可派遣的任务' : stopped);
  }
  if (claims.allSilent && claimed > 0 && dispatched == 0 && running == 0) {
    return TaskResult.fail('领取 $claimed 单奖励未生效（回包没有奖励）');
  }
  return TaskResult.ok('${parts.join('，')}$tail');
}

/// 免费刷新（`refreshCollectTask {type:0}`；`type:1` 才花点券，不发）。
Future<bool> _refresh(
  TaskContext ctx,
  Object? state, {
  required void Function(Object?) onState,
}) async {
  final resp = await call(ctx, kFairyTrialRefreshRoute, <String, Object?>{
    'type': 0,
  });
  final body = successBodyOf(resp);
  if (body == null) {
    ctx.log.warn('task', '幻兽试炼：刷新失败：${serverError(resp) ?? '无有效回包'}');
    return false;
  }
  final incoming = body['fairyCollectData'];
  if (incoming is Map) onState(fairyTrialApplyCollectData(state, incoming));
  return true;
}

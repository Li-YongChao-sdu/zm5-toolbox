import 'dart:math';

import '../core/util.dart';
import 'dungeon_run_params.dart';
import 'fight_preset.dart';
import 'service/fight_time.dart';
import 'task.dart';

/// 重阳节活动「**登高采菊**」（`Activity id=2066` / `FunctionOpen name=gameHighJump`，
/// 2026 年档期 2026/10/9 ~ 11/1，10 级解锁）。
///
/// **官方怎么跑**（`swf/decompiled/scripts/modules/gameHighJump/`）：
/// * `GameHighJumpMediator.onSendMessage` → 免费就 `BMProxy.start({})`
///   → `scene.activityHandler.beginClimbHigh`（**空参数**）；
///   免费次数用完才走 `beginClimbHighWithTicket`（**花 100 点券，我们不发**）；
/// * 客户端小游戏每越过一层云 `score += floor(jumpHigh / perScore[0] * perScore[1])`
///   （本档 = 1 分/层），踩到飞鸟再 +5；掉下去即结束 →
///   `BMProxy.gameOver(score)` → `scene.activityHandler.endClimbHigh {score}`；
/// * 每日免费次数 = `ClimbHigh.freeNum`，剩余 = 上限 − `everyDaySetting.climbFreeNum`
///   （`beginClimbHigh` 的回包会带回最新计数，官方 `EveryDaySetting.initData` 就是这么更新���。
///
/// **我们的做法（P0 对齐）**：客户端本地那个小游戏我们没有，按**同一张配置表**算出分数后
/// 上报同一条路由 —— 客户端真机也是把本地算出的 score 发给服务端，只是它由 Flash 算出。
/// **分数 = 每轮随机 110±5（105~115）**（用户 2026-10-15：分数上限不是 100，100 只是奖励上限；
/// 报 >100 的随机值可避开过于规整的形态，见 [climbHighRollScore]）。
/// 次数严格取「免费剩余」，**绝不碰点券那条**。
///
/// **一局的时序**（2026-10-14 修正）：`begin` →（等「单局时长」）→ `end`；两轮之间再隔
/// 官方开局按钮那 **3 秒冷却**。单局时长 = **开局到结算之间**的时长，**不是**
/// 轮与轮之间的空等（原来当轮间间隔用，是错的）；取值来自**本任务的参数**
/// 「单局时长 ± 时间抖动」（默认 60±10，2026-10-17 起从设置页挪回任务弹窗，
/// 每个方案各存一份；见 [kClimbHighFightSec]）。
///
/// **✅ 真服已验证**（2026-10-13，`tool/probe_climb_high.dart --play --rounds 1
/// --score 100`）：`beginClimbHigh` → `code 200` + `everyDaySetting.climbFreeNum` 0→1；
/// `endClimbHigh {score:100}` → `code 200` + `give: 黄菊(101022013) ×10`，与 `perItem`
/// 阶梯（100 分 = 10 朵）一致，服务端**无任何校验拦截**。
///
/// 注：配置里的 `ClimbHigh.itemId=50511037` 是客户端**预留背包格子**用的
/// （`getHasEmptyBag`），真正发下来的道具 `subType` 是 **101022013**（黄菊）。
const String _routeBegin = 'scene.activityHandler.beginClimbHigh';
const String _routeEnd = 'scene.activityHandler.endClimbHigh';
const List<String> _routes = <String>[_routeBegin, _routeEnd];

/// 两轮开局之间的**点击冷却**：官方开局按钮走 `Unify.hasCdTime("cdtime",3)`
/// （`modules/gameHighJump/GameHighJumpMediator.as:27`，3 秒）。
const Duration _kRoundCooldown = Duration(seconds: 3);

/// 会**发到背包**的奖励 id（真服实测 `give item/101022013 ×10`）。
///
/// 官方开局前查的是配置里的 `itemId=50511037`
/// （`GameHighJumpMediator.as:31` —— 客户端**预留格子**用的那个 id），
/// 但 `Prop` 表的 key 与存档 `info.bag.item` 的 key 都是 **9 位 subType**
/// （真服实测：背包 67 个 id 全部命中），用 50511037 会「查不到 → 判不了」。
/// 任务与上层状态规则都从这里取，**单一来源**。
const List<String> kClimbHighRewardIds = <String>['101022013'];

/// 登高采菊「单局时长 / 时间抖动」的**默认值**（任务参数默认值与执行层缺键回退
/// **同一处给**，防两处漂移）。
const int kClimbHighFightSec = 60;
const int kClimbHighFightJitter = 10;

class ClimbHighTask implements Task {
  @override
  TaskInfo get info => TaskInfo(
        type: 'climb_high',
        title: '登高采菊',
        description: '每轮分数在设定区间内随机',
        group: '活动',
        sub: '活动玩法',
        routes: _routes,
        // 门控：活动期（以 FunctionOpen.gameHighJump 的当期 activityId 为准，
        // 2066 只是 catalog 认不出 FunctionOpen 时的兜底）+ 10 级。
        isActivity: true,
        activityId: 2066,
        functionOpenName: 'gameHighJump',
        // 会发到背包的奖励（真服实测 `give item/101022013 ×10`）→ 上层开局前判背包。
        bagRewards: BagRewards.items(kClimbHighRewardIds),
        // 可执行后缀（`今日剩余 N/M 次`）、不可执行原因（`今日免费次数已用完`）
        // 都由门槛规则给（climbHighFree）；这里三段皆空。
        statusCopy: TaskStatusCopy.plain,
        params: const <TaskParam>[],
        paramsFor: climbHighParams,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final cfg = climbHighConfig(ctx.tables?.call('ClimbHigh'));
    if (cfg == null) return const TaskResult.fail('缺 ClimbHigh 配置表');

    final p = ctx.params;
    // 获得物**并进每轮的结算行**（下面 `gainsOfResponse`），别让 `request` 的单点
    // 「获得：…」跑在「第 N 轮结算」那行**之前** —— 那样读起来像「开局就拿到了道具」，
    // 而实际是**这一轮结算完**才发下来的。
    ctx.quietGains = true;
    // 分数**不再固定 100**：每轮随机 110±5（105~115）。用户 2026-10-15 拍板 ——
    // 这个活动的**分数上限不是 100**，100 只是**奖励上限**（`perItem` 阶梯到 100 分封顶
    // 10 朵）；报一个 >100 的随机值，可避开「每轮都恰好 100」这种过于规整的形态。
    final rng = ctx.rng;
    var lastScore = 0;
    final want = asInt(p['times'], orElse: cfg.freeNum).clamp(1, 99);

    var used = asInt(ctx.daily?.everyDay['climbFreeNum']);
    final planned = climbHighRounds(
      freeNum: cfg.freeNum,
      used: used,
      want: want,
    );
    if (planned <= 0) {
      return TaskResult.ok('今日免费次数已用完（上限 ${cfg.freeNum} 次）');
    }

    // **背包判定不在这里**：引擎逐步执行的**运行期检查**（`engine/pipeline.dart`
    // `_bagSkipReason`）在跑本步**之前**就判（判据 `battle/bag.dart` 的 `bagRoomFor`，
    // 官方 `getHasEmptyByItemIds` 同构；奖励来自 `info().bagRewards`）——
    // 放不下就跳过，一次都不消耗。真没拦住时（判不了 / 判定漏了），下面
    // 「结算失败就停手」+ `TaskContext` 公共漏斗保证**最多只烧 1 次**。
    var done = 0;
    var failed = 0;
    for (var i = 0; i < planned; i++) {
      // **停止的唯一检查点**：上一轮（开局→结算）跑完，下一轮不再开。
      if (ctx.stopBeforeNextRound('登高采菊', done: done, total: planned)) break;
      final begin = await safeRequest(ctx, _routeBegin, <String, Object?>{});
      if (begin == null || serverError(begin) != null) {
        // 服务端不认（次数用完 / 活动结束）→ 不再空转后续轮次，直接收尾。
        failed++;
        ctx.log.warn('task', '登高采菊 第 ${i + 1}/$planned 轮 开局被拒，停止');
        break;
      }
      // 官方同款：begin 的回包带最新已用次数（缺字段就不动）。
      final ed = begin is Map ? begin['everyDaySetting'] : null;
      final now = ed is Map ? asInt(ed['climbFreeNum'], orElse: -1) : -1;
      if (now >= 0) used = now;

      // **一局的「时长」= 开局 → 结算之间**（用户 2026-10-14 拍板：原来错把它当成
      // 两轮之间的空等）。官方这局是玩家边爬边掉、掉落即结束（`HJGameView.onLoop`），
      // 协议里**没有时长字段**、服务端也不校验 —— 等待只为让「开局→结算」的间隔
      // 像真打过一局；**不是**在轮间空等。
      //
      // 实际时长 = **本任务的「单局时长 ± 抖动」参数**（每轮**各抽一次**）——
      // 每个方案各存一份；缺键 → 默认档（见 [kClimbHighFightSec]）。
      final fSec = asInt(p['clearSec'], orElse: kClimbHighFightSec);
      final fJit = asInt(p['jitterSec'], orElse: kClimbHighFightJitter);
      final roundSec = fightSleepSeconds(fSec, fJit, rng.nextDouble());
      final play = Duration(seconds: roundSec);
      // 每轮开局只进 debug；本轮成绩由下面那条「结算」行给用户看。
      ctx.log.debug(
        'task',
        '登高采菊 第 ${i + 1}/$planned 轮 开始（单局 ${roundSec}s）',
      );
      // 等待按 **1 秒小步**走（用户 2026-10-15；2026-10-20 收口到公共实现
      // [TaskContext.waitWithProgress]）—— 每片刷新一次，给出 `已用/单局时长`，
      // 能看出"在动"、秒在跳，又**不引入后台定时器**。
      await ctx.waitWithProgress(
        label: '登高采菊',
        duration: play,
        done: i + 1,
        rounds: planned,
        phase: '打图中',
      );

      // 本轮必须结算完（begin 成功了就得 end），再判断还剩不剩免费次数。
      // 分数 = **本轮随机 110±5**（105~115）——真机上也只是"这一局打出来的分"。
      final score = climbHighRollScore(rng);
      lastScore = score;
      final over = await safeRequest(
        ctx,
        _routeEnd,
        <String, Object?>{'score': score},
      );
      final overOk = over != null && serverError(over) == null;
      if (overOk) {
        done++;
      } else {
        failed++;
      }
      // 本轮分数写进阶段词（结果行汇总）；掉落由结果行统一报。
      ctx.progress(
        label: '登高采菊',
        done: i + 1,
        total: planned,
        phase: overOk ? '结算 $score 分' : '结算失败',
        fraction: planned > 0 ? (i + 1) / planned : null,
      );

      // **结算失败 = 这一轮的次数已经白扣了**（服务端在 begin 就扣），再开下一轮
      // 只是再扣一次 —— 所以**任何**结算失败都停手（不止背包满：别的拒绝理由
      // 公共层可能认不出来，也不能继续烧）。
      if (!overOk) {
        ctx.log.debug(
          'task',
          '登高采菊：第 ${i + 1} 轮结算失败，停止后续轮次',
        );
        break;
      }

      if (i >= planned - 1) break;
      // 免费次数用完 → 不再开新一轮（**绝不自动转点券那条**）。
      if (climbHighFreeLeft(freeNum: cfg.freeNum, used: used) <= 0) break;
      // 官方开局按钮的 3 秒点击冷却（`Unify.hasCdTime("cdtime",3)`）：两轮开局之间再隔 3 秒。
      await ctx.wait(_kRoundCooldown);
    }

    // 收尾：删掉瞬时行（结果由引擎写的那一条统一报）。
    ctx.finishProgress();

    final per = climbHighItemCount(cfg.perItem, lastScore);
    final name = cfg.itemId == null
        ? '道具'
        : (ctx.itemName?.call('${cfg.itemId}') ?? '${cfg.itemId}');
    // 实领（`endClimbHigh` 回包的 `give`，`ctx.gainedSummary` 累加得到）优先于
    // 按配置表估的「每轮约 N 个」—— 认不出就退回估算文案，**不编**。
    final got = ctx.gainedSummary;
    final tail = got != null
        ? '：$got'
        : (cfg.perItem.isEmpty ? '' : '（每轮约 $name×$per）');
    if (failed > 0) {
      ctx.log.debug('task', '登高采菊：$done 轮成功、$failed 轮未成（免费次数用完即停）');
    }
    // 公共层中止（环境不满足，如背包满）：把「还剩几次没用」说清楚，别写成普通失败。
    if (ctx.aborted) {
      final left = climbHighFreeLeft(freeNum: cfg.freeNum, used: used);
      return TaskResult.fail(
        '已中止（${ctx.abortReason}）：$done 轮，剩 $left 次',
      );
    }
    // 结尾这行**不报分数**（用户 2026-10-15：每轮的分数已在各轮「结算」行里说过，
    // 结尾只留「跑了几轮 + 领到什么」）—— `lastScore` 仍用于估算 `per`。
    return ctx.failures.isEmpty
        ? TaskResult.ok('登高采菊 $done/$planned 轮$tail')
        : TaskResult.fail('${ctx.summarize()}（$done/$planned 轮）$tail');
  }
}

/// 登高采菊的参数：「次数」+「单局时长」+「时间抖动」。
///
/// 「次数」默认 = `min(免费上限 freeNum, 今日剩余)`（用户 2026-10-18：默认把今天还剩的
/// 免费次数打满）；实际执行再按 `min(此值, 剩余免费)` 兜底。
List<TaskParam> climbHighParams(DailyContext ctx) {
  final table = ctx.tables?.call('ClimbHigh');
  final st = climbHighFreeState(table, ctx.everyDay);
  final timesDef = timesParamDefault(st?.total ?? 0, st?.left);
  return <TaskParam>[
    TaskParam(
      key: 'times',
      label: '次数',
      kind: TaskParamKind.int,
      def: timesDef,
      min: 1,
      max: 10,
      hint: '最多打几次（默认 = 今日剩余免费次数）；实际跑 min(此值, 剩余免费)',
    ),
    // 单局时长 / 抖动是**本任务的参数**（2026-10-17 起：从设置页挪回任务弹窗，
    // 与刷图一致，**每个方案各存一份**）。
    TaskParam(
      key: 'clearSec',
      label: '单局时长',
      def: presetSecOf(ctx.preset, kClimbHighFightSec),
      min: kFightSecMin,
      max: kFightSecMax,
      hint: '一局「开局 → 结算」之间在关卡里耗的秒数；每轮各抽一次抖动',
    ),
    TaskParam(
      key: 'jitterSec',
      label: '时间抖动',
      def: presetJitterOf(ctx.preset, kClimbHighFightJitter),
      min: 0,
      max: kJitterSecMax,
      hint: '实际用时在「单局时长 ±N 秒」之间随机（0 = 每次一样长）',
    ),
  ];
}

/// `ClimbHigh` 表 id=1（`ItemVoManager.getConfigVoById(1, "ClimbHigh")`，官方同款）。
class ClimbHighConfig {
  const ClimbHighConfig({
    required this.freeNum,
    required this.perItem,
    this.itemId,
  });

  /// 每日免费次数（`freeNum`）。
  final int freeNum;

  /// 分数 → 道具的阶梯串（`perItem`）。
  final String perItem;

  /// 奖励道具 id（`itemId`，即黄菊 50511037）。
  final int? itemId;
}

/// 读 `ClimbHigh` 配置；**表缺失 / `freeNum` 不合法** → null（调用方失败，不猜）。
///
/// [perItem]（分数→道具阶梯）只影响日志里的预计值，**缺了也能跑** —— 不要让
/// 「状态标签算不出剩余次数」被一个只影响文案的字段连累。
ClimbHighConfig? climbHighConfig(Object? table) {
  if (table is! Map) return null;
  for (final v in table.values) {
    if (v is! Map) continue;
    final free = asInt(v['freeNum'], orElse: -1);
    if (free < 0) continue;
    final per = v['perItem'];
    return ClimbHighConfig(
      freeNum: free,
      perItem: per is String ? per : '',
      itemId: asInt(v['itemId']),
    );
  }
  return null;
}

/// 免费剩余次数 = `freeNum` − 存档已用；不为负。
int climbHighFreeLeft({required int freeNum, required int used}) {
  final left = freeNum - used;
  return left < 0 ? 0 : left;
}

/// 今日免费「剩余 / 上限」（**任务与状态规则共用这一处算法**）。
///
/// [table] = `ClimbHigh` 表，[everyDay] = `everyDaySetting`；表缺失 → null（不猜）。
({int left, int total})? climbHighFreeState(
  Object? table,
  Map<String, Object?> everyDay,
) {
  final cfg = climbHighConfig(table);
  if (cfg == null) return null;
  final used = asInt(everyDay['climbFreeNum']);
  return (
    left: climbHighFreeLeft(freeNum: cfg.freeNum, used: used),
    total: cfg.freeNum,
  );
}

/// 实际轮数 = `min(设定次数, 免费剩余)`，不为负 —— **只跑免费，绝不碰点券**。
int climbHighRounds({required int freeNum, required int used, required int want}) {
  final left = climbHighFreeLeft(freeNum: freeNum, used: used);
  return want < left ? (want < 0 ? 0 : want) : left;
}

/// 本轮上报的分数下限 / 上限（含端点）—— **每轮独立随机**。
///
/// 用户 2026-10-15 拍板：这个活动的**分数上限不是 100** —— 100 只是**奖励上限**
/// （`perItem` 阶梯到 100 分就封顶 10 朵）。报一个 >100 的随机值，可避开
/// 「每轮都恰好 100」这种过于规整的形态。服务端不校验分数（真服实测 100 分也照给）。
/// 任务提示文案也用这两个常量拼（防文案与行为漂移）。
const int kClimbHighScoreMin = 105;
const int kClimbHighScoreMax = 115;

int climbHighRollScore(Random r) =>
    kClimbHighScoreMin + r.nextInt(kClimbHighScoreMax - kClimbHighScoreMin + 1);

/// 分数 → 道具数量，**复刻官方 `Unify.perItem`**（`modules/utils/Unify.as:1133`）：
/// 逐对 `"阈值,数量"`，只要 `分数 >= 阈值` 就覆盖，最后一对说了算。
int climbHighItemCount(Object? perItem, int score) {
  if (perItem is! String || perItem.isEmpty) return 0;
  var out = 0;
  for (final pair in perItem.split(';')) {
    final kv = pair.split(',');
    if (kv.length < 2) continue;
    final at = int.tryParse(kv[0].trim());
    final num = int.tryParse(kv[1].trim());
    if (at == null || num == null) continue;
    if (score >= at) out = num;
  }
  return out;
}

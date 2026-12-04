import '../battle/consumption.dart';
import '../battle/item_use.dart' show kFreeResurrectRoute;
import '../core/util.dart';
import '../domain/challenge_target.dart';
import '../domain/stock.dart' show StockScope;
import 'dungeon_run_params.dart';
import 'dungeon_run_sim.dart';
import 'fight_preset.dart';
import 'gain_log.dart';
import 'service/fight_time.dart';
import 'task.dart';
import 'time_energy_buy.dart';

/// 「藏宝洞」—— 挑战**推荐图**（官方模块 `cardHouse` / `cardFightRank`）。
///
/// 官方链路（2026-10-18 反编译源码 + test 号真服探针实测）：
/// * **推荐三张图** = `scene.cardHandler.getRecommend {}`（`CardFightRankProxy.as:21-31`）。
///   客户端**写死 70 秒缓存**（`CardFightRankProxy.as:18` 的 `countdown = 70`）：70 秒内
///   复用上次回包、**不重发**；到点再发。抢发会被服务端回 `500 请勿频繁刷新`。
///   回包 `recommend[]`，每项 `entityId`（图实例 id，**字符串**）+ `rid` +
///   `userdata{name 图名, defensiveLevel 星级, defensive 守备强度, landformId}`。
/// * **开打** = `scene.cardHandler.beginBattle {entityId}`（`CreateBattleServerCmd.as:166-175`；
///   `type==1` 免费次数的包走 `beginBattle`，`type==2`（免费次数用完）才走
///   `beginBattleWithTicket` —— 我们**只打免费的、不花点券买次数**）。
/// * **结算** = `scene.cardHandler.endBattle {entityId, win}`（`MissonCompleteCmd.as:150-163`）。
/// * **每日免费次数** = `Common.cardChallengeMaxNum`(5) −
///   `info.everyDaySetting.landformChallengeCnt`（`CardFightView.as:29` 同一算法）。
///
/// **用户口径（2026-10-18）**：参数 = 次数（默认 5）+ 刷图时间 + 时间抖动；
/// **同一张图可以反复打**；70 秒限流按客户端来。
class CardHouseTask implements Task {
  const CardHouseTask();

  static const String routeRecommend = 'scene.cardHandler.getRecommend';
  static const String routePublish = 'scene.cardHandler.getPublishLandform';
  static const String routeBegin = 'scene.cardHandler.beginBattle';
  static const String routeEnd = 'scene.cardHandler.endBattle';
  // 关卡内「道具消耗」两条路由（与刷图同一套，`battle/item_use.dart`）：
  // 回元露走 `useItem`、还魂丹走 `resurrect`。
  static const String routeUseItem = 'scene.itemHandler.useItem';
  static const String routeResurrect = 'scene.copyHandler.resurrect';

  @override
  TaskInfo get info => TaskInfo(
    type: 'card_house',
    title: '藏宝洞',
    // 用户 2026-10-18：不要问号提示。
    description: '',
    group: '副本',
    sub: '其他',
    routes: cardHouseRoutes,
    // 功能解锁（`FunctionOpen` 行 `cardHouse`：1 级 + 需完成「开启藏宝洞」）。
    functionOpenName: 'cardHouse',
    // 奖励在 `endBattle` 回包的 `give` 里，事前不可知 → deferred。
    bagRewards: BagRewards.deferred(),
    params: <TaskParam>[],
    paramsFor: cardHouseParams,
    // 推荐图是运行时取的，配置阶段没有单张图可判 —— mid = 0（判不了）。
    dungeonConfigFor: (_) =>
        DungeonConfigSpec(midOf: (_) => 0, targetMids: (_) => const <int>[]),
    // 可执行后缀（`剩余 N 次`）、已完成文案由门槛规则（cardHouse）给。
    statusCopy: TaskStatusCopy(done: '今日次数已用尽'),
    spendScope: StockScope.bag,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runCardHouse(ctx);
}

/// 这个任务会用到的路由。
const List<String> cardHouseRoutes = <String>[
  CardHouseTask.routeRecommend,
  CardHouseTask.routePublish,
  CardHouseTask.routeBegin,
  CardHouseTask.routeEnd,
  CardHouseTask.routeUseItem,
  CardHouseTask.routeResurrect,
  kFreeResurrectRoute,
  // 「时光能量换次数」：免费次数用完后用时光能量接着换。
  kBuyLandformChallengeCntRoute,
];

/// 藏宝洞「单场时长 / 时间抖动」的**默认值**（任务参数默认值与执行层缺键回退**同一处给**，
/// 防两处漂移）—— 与登高采菊 / 福禄寿的默认档同口径（藏宝洞没有星级概念，时长只为
/// 让「进图 → 结算」的间隔像真打过一场）。
const int kCardHouseFightSec = 60;
const int kCardHouseFightJitter = 10;

/// 官方客户端**写死 70 秒**推荐图缓存（`CardFightRankProxy.as:18`）。
const Duration kCardHouseRecommendTtl = Duration(seconds: 70);

/// 最近一次 `getRecommend` 回包 + 取到的墙上时刻（**70 秒内复用、不重发**）。
///
/// 缓存**不分账号**：推荐的是**别人发布的地图**，与当前登录账号无关；
/// 客户端也是这么一份全局缓存（`CardFightRankProxy` 的静态 `recommendData`）。
Object? _recommendResp;
DateTime? _recommendAt;

/// 清掉推荐图缓存（单测用；生产不需要）。
void resetCardHouseRecommendCache() {
  _recommendResp = null;
  _recommendAt = null;
}

// ---------------------------------------------------------------------------
// 配置读取（**不硬编码上限**）
// ---------------------------------------------------------------------------

/// 藏宝洞**每日免费挑战上限**（`Common.cardChallengeMaxNum`；官方 `CardFightView.as:29`）。
/// 读不到 → 0（调用方据此**不表态、不硬发**）。
int cardHouseDailyMax(Object? Function(String)? tables) {
  final common = tables?.call('Common');
  final row = common is Map ? common['1'] : null;
  final v = row is Map ? asInt(row['cardChallengeMaxNum']) : 0;
  return v > 0 ? v : 0;
}

/// 今日**还剩几次免费挑战**（上限 − `info.everyDaySetting.landformChallengeCnt`）。
///
/// `null` = 判不了（`Common` 缺行）；存档没那个键 = 今天还没打过（官方默认 0）。
/// 今日**还剩几次免费挑战**（上限 − `info.everyDaySetting.landformChallengeCnt`）。
///
/// [info] 传**实时镜像**（`ctx.saveInfo?.call()`）就是执行层口径；传进档快照
/// 就是界面口径。`info == null`（没进档）→ null = 判不了，不据此砍轮数。
int? cardHouseFreeRemainOf(Object? info, Object? Function(String)? tables) {
  if (info is! Map) return null;
  final max = cardHouseDailyMax(tables);
  if (max <= 0) return null;
  final ed = info['everyDaySetting'];
  final used = ed is Map ? ed['landformChallengeCnt'] : null;
  if (used == null) return max;
  return (max - asInt(used)).clamp(0, max);
}

int? cardHouseFreeRemain(
  DailyContext? daily,
  Object? Function(String)? tables,
) {
  final max = cardHouseDailyMax(tables);
  if (max <= 0) return null;
  final used = daily?.everyDay['landformChallengeCnt'];
  if (used == null) return max;
  return (max - asInt(used)).clamp(0, max);
}

/// 从 `getRecommend` 回包里挑一张：**星级（`userdata.defensiveLevel`）最高**的
/// （并列取先出现的那张）。认不出 → null（不猜）。
Map<Object?, Object?>? cardHousePickRecommend(Object? resp) {
  if (resp is! Map) return null;
  final list = resp['recommend'];
  if (list is! List) return null;
  Map<Object?, Object?>? best;
  var bestStar = -1;
  for (final it in list) {
    if (it is! Map) continue;
    final ud = it['userdata'];
    final star = ud is Map ? asInt(ud['defensiveLevel']) : 0;
    if (best == null || star > bestStar) {
      best = it.cast<Object?, Object?>();
      bestStar = star;
    }
  }
  return best;
}

/// 推荐图的**星级**（`userdata.defensiveLevel`；认不出 → 0）。
int cardHouseStar(Map<Object?, Object?> rec) {
  final ud = rec['userdata'];
  return ud is Map ? asInt(ud['defensiveLevel']) : 0;
}

/// 推荐图的**名字**（`userdata.name`；认不出 → `推荐图`，**不编**）。
String cardHouseMapName(Map<Object?, Object?>? rec) {
  final ud = rec?['userdata'];
  final name = ud is Map ? '${ud['name'] ?? ''}' : '';
  return name.isEmpty ? '推荐图' : name;
}

// ---------------------------------------------------------------------------
// 参数
// ---------------------------------------------------------------------------

/// 藏宝洞的参数：次数（默认 = `min(每日免费上限, 今日剩余)`）+ 刷图时间 + 时间抖动。
List<TaskParam> cardHouseParams(DailyContext ctx) {
  final max = cardHouseDailyMax(ctx.tables);
  final remain = cardHouseFreeRemain(ctx, ctx.tables);
  final hasExchange = timeEnergyRowForType(ctx.tables, 1) != null;
  return <TaskParam>[
    const TaskParam(
      key: 'opponent',
      label: '挑战目标',
      kind: TaskParamKind.choice,
      def: 'recommend',
      options: ['推荐图', '默认藏宝洞'],
      optionValues: ['recommend', 'default'],
      hint: '固定藏宝洞在开战前核对发布信息，与推荐图共享挑战次数',
    ),
    TaskParam(
      key: 'times',
      label: '次数',
      kind: TaskParamKind.int,
      def: timesParamDefault(max, remain),
      min: 1,
      max: 99,
      // 换满时次数由每日上限决定，这一项不生效。
      disabledReason: (v) =>
          v['opponent'] != 'default' && v[kExchangeFullKey] == true
          ? '已开启「换满」：按每日上限跑'
          : '',
      hint: '最多打几次（默认 = 今日剩余免费次数；受每日免费次数限制，取两者较小值）',
    ),
    if (hasExchange)
      // 与「刷图设置」同一套兑换设置（用户 2026-11-12）：一行「次数 + 换满」。
      TaskParam(
        key: kExchangeTimesKey,
        label: '时光能量兑换次数',
        kind: TaskParamKind.exchange,
        visibleWhen: (v) => v['opponent'] != 'default',
        def: 0,
        min: 0,
        max: 99,
        hint:
            '免费次数跑完后，再用时光能量多换几次：填几就换几次，0 = 不换；'
            '开右边「换满」= 直接换到今日上限（不看次数）',
      ),
    if (hasExchange)
      // 「换满」由兑换行右侧的简洁开关写入，不再单独占一行（用户 2026-11-12）。
      TaskParam(
        key: kExchangeFullKey,
        label: '换满',
        kind: TaskParamKind.bool,
        def: false,
        visibleWhen: (_) => false,
      ),
    TaskParam(
      key: 'clearSec',
      label: '刷图时间',
      kind: TaskParamKind.int,
      def: presetSecOf(ctx.preset, kCardHouseFightSec),
      min: 1,
      max: 3600,
      hint: '单场从进图到结算的总时长（秒）',
    ),
    TaskParam(
      key: 'jitterSec',
      label: '时间抖动',
      kind: TaskParamKind.int,
      def: presetJitterOf(ctx.preset, kCardHouseFightJitter),
      min: 0,
      max: 600,
      advanced: true,
      hint: '每场总时长上下浮动 ±N 秒（0 = 每次一样长）',
    ),
    fightIntervalParam(ctx.preset),
    TaskParam(
      key: 'consumptions',
      label: '道具消耗',
      kind: TaskParamKind.consumptions,
      advanced: true,
      consumableOptions: dungeonConsumableOptions(ctx, 0),
      consumptionTargets: const <ConsumptionTarget>[
        ConsumptionTarget('1', '本关'),
      ],
      hint:
          '到点在关卡内自动用道具：道具 = 用哪个，数量 = 用几个；'
          '时间% = 本关的百分之几时用，时间抖动 = 该时点上下浮动多少，'
          '数量抖动 = 数量上下浮动多少。'
          '回元露是道具栏药（只有本关有道具栏时才用得上），还魂丹是死亡复活药（哪关都能用）',
    ),
  ];
}

// ---------------------------------------------------------------------------
// 执行
// ---------------------------------------------------------------------------

/// 取推荐图（**按客户端 70 秒缓存**：期内复用上次回包、不重发）。
Future<Object?> cardHouseRecommend(TaskContext ctx) async {
  final now = DateTime.now();
  final at = _recommendAt;
  if (_recommendResp != null &&
      at != null &&
      now.difference(at) < kCardHouseRecommendTtl) {
    ctx.log.debug(
      'task',
      '藏宝洞 推荐图：${now.difference(at).inSeconds} 秒前取过 → 复用缓存不重发',
    );
    return _recommendResp;
  }
  final resp = await ctx.request(
    CardHouseTask.routeRecommend,
    const <String, Object?>{},
  );
  if (serverError(resp) == null) {
    _recommendResp = resp;
    _recommendAt = now;
  }
  return resp;
}

/// 跑藏宝洞：取一次推荐图 → 挑星级最高那张 → `begin → 等 → end` 重复到次数用完。
Future<TaskResult> runCardHouse(TaskContext ctx) async {
  const label = '藏宝洞';
  final String targetMode;
  try {
    targetMode = challengeTargetMode(ctx.params['opponent'], cave: true);
  } on FormatException catch (e) {
    return TaskResult.fail(e.message);
  }
  final fixedTarget = targetMode == 'default';
  if (fixedTarget && ctx.daily == null) {
    return TaskResult.fail('存档数据未就绪，已停止');
  }
  // 时光能量换次数（用户 2026-11-11 / 11-12）：换几次或换满才换，免费次数用完再换。
  final exchangeRow = !fixedTarget && exchangeEnabledOf(ctx.params)
      ? timeEnergyRowForType(ctx.tables, 1)
      : null;
  final exchangeTimes = exchangeTimesOf(ctx.params);
  final remain = cardHouseFreeRemain(ctx.daily, ctx.tables);
  if (remain == null) {
    return TaskResult.fail('$label：拿不到每日次数（`Common` 表缺行）');
  }
  if (remain <= 0 && exchangeRow == null) {
    return TaskResult.ok('$label：今日次数已用尽');
  }
  var times = asInt(ctx.params['times'], orElse: remain).clamp(1, 99);
  final dailyCap = cardHouseDailyMax(ctx.tables);
  if (exchangeRow == null) {
    times = times.clamp(0, remain);
  } else if (exchangeFullOf(ctx.params)) {
    // 换满：不看刷图次数，直接把今日次数换 / 跑到上限。
    if (dailyCap > 0) times = dailyCap.clamp(1, 99);
  } else {
    // 换几次：免费剩余 + 换几次，不超过每日上限（与刷图设置同一口径）。
    times = remain + exchangeTimes;
    if (dailyCap > 0 && times > dailyCap) times = dailyCap;
    times = times.clamp(1, 99);
  }
  if (times <= 0) return TaskResult.ok('$label：今日免费次数已用尽');
  final attempt = exchangeRow == null
      ? null
      : TimeEnergyAttemptSource(
          ctx: ctx,
          row: exchangeRow,
          // 每轮现算实时镜像里的免费剩余（结算回包会改 `landformChallengeCnt`）。
          freeRuns: () =>
              cardHouseFreeRemainOf(ctx.saveInfo?.call(), ctx.tables),
          mid: null,
          label: label,
          // 换满 = 不设上限；换几次 = 只换这么多次。
          maxBuys: exchangeFullOf(ctx.params) ? null : exchangeTimes,
        );

  final rec = fixedTarget
      ? await safeRequest(
          ctx,
          CardHouseTask.routePublish,
          const <String, Object?>{'id': kDefaultCaveCode},
        )
      : await cardHouseRecommend(ctx);
  final recErr = serverError(rec);
  if (rec == null || recErr != null) {
    return TaskResult.fail('$label：读取挑战目标失败');
  }
  final best = fixedTarget
      ? verifiedChallengeCave(rec)
      : cardHousePickRecommend(rec);
  if (best == null) {
    return TaskResult.fail('$label：没有可挑战的目标或发布信息不符');
  }
  final entityId = '${best['entityId']}';
  if (entityId.isEmpty || entityId == 'null') {
    return TaskResult.fail('$label：推荐图缺少 entityId（认不出这张图）');
  }
  final star = cardHouseStar(best);
  final mapName = cardHouseMapName(best);

  // 逐件落袋由这里汇总（关掉「每个回包补一行」）。
  ctx.quietGains = true;
  final rng = ctx.rng;
  final gained = <String, int>{};
  final clearSec = asInt(
    ctx.params['clearSec'],
    orElse: kCardHouseFightSec,
  ).clamp(1, 3600);
  final jitterSec = asInt(
    ctx.params['jitterSec'],
    orElse: kCardHouseFightJitter,
  ).clamp(0, kJitterSecMax);
  final intervalSec = asInt(
    ctx.params['intervalSec'],
    orElse: 1,
  ).clamp(0, 3600);

  var done = 0;
  String? lastErr;
  var exchangeStop = false;
  for (var i = 0; i < times; i++) {
    if (ctx.aborted) break;
    // **停止的唯一检查点**：这一场打完（一次进图→结算），下一场不再开。
    if (ctx.stopBeforeNextRound(label, done: done, total: times)) break;
    final liveInfo = ctx.saveInfo?.call();
    if (ctx.saveInfo != null) {
      final liveRemain = cardHouseFreeRemainOf(liveInfo, ctx.tables);
      if (liveRemain == null) {
        lastErr = '挑战次数未就绪';
        break;
      }
      if (liveRemain <= 0 && attempt == null) break;
    }
    if (fixedTarget && i > 0) {
      final latest = await safeRequest(
        ctx,
        CardHouseTask.routePublish,
        const <String, Object?>{'id': kDefaultCaveCode},
      );
      final checked = verifiedChallengeCave(latest);
      if (checked == null ||
          !sameChallengeCaveLayout(best['userdata'], checked['userdata'])) {
        lastErr = '藏宝洞布局已变化或无法核对';
        break;
      }
    }
    // 免费次数用完了？开着兑换就换一次再进图（买不到 → 停下并给原因）。
    if (attempt != null) {
      final can = await attempt.ensure();
      if (!can) {
        lastErr = attempt.stopReason;
        exchangeStop = true;
        break;
      }
    }
    // 「刷图间隔」：第一场不等，之后每场开打前等一下（模拟真人节奏、避开频繁请求）。
    if (i > 0 && intervalSec > 0) {
      await ctx.wait(Duration(seconds: intervalSec));
    }
    final beg = await safeRequest(
      ctx,
      CardHouseTask.routeBegin,
      <String, Object?>{'entityId': entityId},
    );
    if (beg == null || serverError(beg) != null) {
      lastErr = serverError(beg) ?? '进图被拒';
      ctx.log.debug('task', '$label 第 ${i + 1}/$times 场 进图被拒（$lastErr），停止');
      break;
    }
    if (fixedTarget &&
        (!challengeSucceeded(beg) || challengeHasConsumption(beg))) {
      lastErr = '开局未确认成功或消耗异常';
      break;
    }
    final sec = fightSleepSeconds(clearSec, jitterSec, rng.nextDouble());
    // 这一场「打图中」的等待 + 道具消耗：按时间线在关卡内到点用药、再等完剩下的
    // （同刷图语义，见 `dungeon_run_sim.dart::runConsumptionsDuring`；
    // 推荐图没有稳定的关卡 id → mid 传 0，本关道具栏判不了就不拦）。
    // 等待走公共分片等待器 → 条按时间推进、秒在跳（用户 2026-10-20）。
    await runConsumptionsDuring(
      ctx,
      consumptionsForTarget(consumptionsOf(ctx.params['consumptions']), '1'),
      sec,
      rng,
      mid: 0,
      label: label,
      done: done,
      rounds: times,
      phase: '打图中',
    );
    final end = await safeRequest(
      ctx,
      CardHouseTask.routeEnd,
      <String, Object?>{'entityId': entityId, 'win': 1},
    );
    final ok =
        end != null &&
        serverError(end) == null &&
        (!fixedTarget ||
            (challengeSucceeded(end) && !challengeHasConsumption(end)));
    if (ok) {
      done++;
      for (final e in gainsOfResponseEntries(end).entries) {
        gained[e.key] = (gained[e.key] ?? 0) + e.value;
      }
    } else {
      lastErr = serverError(end) ?? '结算失败';
    }
    // 每场只刷瞬时行（获得由结果行统一报）。
    ctx.progress(
      label: label,
      done: done,
      total: times,
      phase: ok ? '完成 $star 星' : '失败',
      fraction: times > 0 ? done / times : null,
    );
    // 进图已扣次数 → 结算失败就**停手**，不再动剩余次数（P1：不重试）。
    if (!ok) {
      ctx.log.debug('task', '$label：第 ${i + 1} 场结算失败（$lastErr），停止后续');
      break;
    }
  }

  // 收尾：删掉瞬时行（结果由引擎写的那一条统一报）。
  ctx.finishProgress();
  // 「获得」只在**结果行**报一次（引擎的 ✅ 行）—— 不再单独补一条 info 行。
  final gainedText = formatGains(gained, itemName: ctx.itemName);
  if (ctx.aborted) {
    return TaskResult.fail('已中止（${ctx.abortReason}）：$done/$times 场');
  }
  if (done == 0) {
    // 一次都没打成、但原因只是「换不到次数」→ 这是保护，不是失败。
    if (exchangeStop && lastErr != null) {
      return TaskResult.ok('$label：$lastErr');
    }
    return TaskResult.fail('$label 失败${lastErr == null ? '' : '：$lastErr'}');
  }
  final tail = done < times ? '（有未完成的场次）' : '';
  final gain = gainedText == null ? '' : ' · 领取 $gainedText';
  final bought = attempt != null && attempt.bought > 0
      ? ' · 兑换次数 ${attempt.bought} 次'
      : '';
  if (fixedTarget && lastErr != null) {
    return TaskResult.fail('$done/$times 场 · $lastErr$gain');
  }
  return TaskResult.ok(
    '$label $mapName（$star 星）$done/$times 场$tail$gain$bought',
  );
}

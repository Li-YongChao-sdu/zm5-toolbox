import 'dart:math' show min;

import '../battle/battle_sim.dart';
import '../battle/consumption.dart';
import '../battle/dungeon_route.dart';
import '../battle/item_use.dart' show kFreeResurrectRoute;
import '../battle/material_deal.dart';
import '../core/util.dart';
import '../domain/bag.dart' show bagClassOf;
import '../domain/dungeon_bag.dart';
import '../domain/exchange_index.dart' show PropExchangeIndex;
import '../domain/spend_plan.dart' show ItemNeed;
import '../domain/stock.dart' show StockScope;
import 'bag_warehouse_helper.dart';
import 'bag_watch.dart';
import 'dungeon_defaults.dart';
import 'dungeon_material_plan.dart';
import 'dungeon_modes.dart'
    show dungeonEntryItemNeedsOf, dungeonFreeRunsLive, dungeonFreeRunsOf;
import 'dungeon_run_params.dart';
import 'dungeon_run_plan.dart';
import 'dungeon_run_sim.dart';
import 'dungeon_run_sweep.dart';
import 'gain_log.dart';
import 'task.dart';

export 'dungeon_run_params.dart'
    show
        kDungeonConsumables,
        kRecoverConsumables,
        kReviveItemId,
        dungeonItemBarUsable,
        dungeonConsumableOptions,
        dungeonBossCardUsable,
        dungeonMagicWeaponUsable,
        dungeonTowerCountdown,
        dungeonDailyCap,
        dungeonDailyRemain,
        dungeonDailyRemainOf,
        dungeonRunSummary,
        dungeonRunParams,
        dungeonStageParam,
        tierNameOf,
        dungeonHiddenParam,
        dungeonStageDisabledReason;
export 'dungeon_run_plan.dart'
    show
        dungeonFightDefaults,
        dungeonCombatDefaults,
        dungeonCombatDefaultsFor,
        normalizeMagicWeaponCounts,
        hpFracFor,
        bossShareOf,
        planRoundTime,
        jitteredRoundSeconds,
        clearSplitFor;

/// 刷图（**模拟通关单人副本，不真打**）。
///
/// 官方依据（`docs/archive/DUNGEON-PLAN.md`）：
/// * `scene.copyHandler.createSinglePlayerCopy {mid, costGem, rnd}`（`CreateBattleServerCmd.as:151`）
/// * `scene.copyHandler.finishSingleCopy {win, rnd, star, starInfo, ...}`（`ExitBattleServerCmd.as:72`）
/// * 关卡消耗品用 `scene.itemHandler.useItem {index, count, id}`（`UseItemCmd.as:137`）
///
/// **"进哪几关"由流程表说了算**（`assets/gameinfo/DungeonRoute.json` → [dungeonRuns]）：
/// 主线关地图常常只有一扇门通向它的 BOSS 关，打完 BOSS 关才算本关通关；
/// 九宫塔各层还要先进**随机房间**（每轮重抽）再上结算层。
/// 所以一环 = **按序进一串关卡（每关领掉落），只结算最后一关**（见 `docs/MAP-REF.md §4.2`）。
///
/// 底层：`lib/battle/battle_sim.dart`（进本→结算）+ `timeline.dart`（时间线）；
/// 本任务只是**薄壳**。
///
/// 2026-11-03：单关执行收成 [runDungeonLevel]，日常页的「刷图项」
/// （`dungeon_item_task.dart`）复用它 —— 一个项连着跑好几关，逐关的跑法完全一致。
const List<String> _routes = <String>[
  'scene.copyHandler.createSinglePlayerCopy',
  // 神兽森林专属：进本后补发一次换怪（`LoadBattleAssetCmd.as:171-174`）
  'scene.copyHandler.getSelectMonster',
  'scene.copyHandler.syncDropInfo',
  'scene.copyHandler.getDungeonTreasureDrop',
  'scene.copyHandler.getDungeonTreasureReward',
  'scene.copyHandler.finishSingleCopy',
  'scene.copyHandler.getCard',
  // 翻牌第二步：`getCard` 只给牌面，`turnCard` 才把第一张（免费）翻到手。
  kTurnCardRoute,
  'scene.itemHandler.useItem',
  // 还魂丹（死亡复活）—— 不是 `useItem`，是这条（`RevivePlayerCmd.as:46-47`）。
  'scene.copyHandler.resurrect',
  // 免费复活（优先于还魂丹；`RevivePlayerCmd.as:66`，body {num:1}）。
  kFreeResurrectRoute,
  // 扫荡（官方 `scene.copyHandler.sweep {mid, passNum, type:0}`）。
  'scene.copyHandler.sweep',
];

/// **单关**执行所需的全部参数（已解析好，不再读设置 / 存档）。
class DungeonRoundOpts {
  const DungeonRoundOpts({
    required this.clearSec,
    required this.jitterSec,
    required this.hpPct,
    required this.hpJitterPct,
    required this.intervalSec,
    required this.maxCombo,
    required this.maxComboJitter,
    required this.magicBase,
    required this.magicJitter,
    required this.bossBase,
    required this.bossJitter,
    required this.bossPct,
    this.consumptions = const <Consumption>[],
    this.sweep = false,
    this.hidden = false,
    this.skipTreasure = false,
    this.nightmareDynamicCards,
    this.materialDeal = 'keep',
    this.exchangeStage = 1,
    this.material,
    this.label = '刷图',
    this.progressScope,
    this.afterRound,
    this.ensureAttempt,
  });

  final int clearSec;
  final int jitterSec;
  final int hpPct;
  final int hpJitterPct;
  final int intervalSec;
  final int maxCombo;
  final int maxComboJitter;
  final int magicBase;
  final int magicJitter;
  final int bossBase;
  final int bossJitter;
  final int bossPct;
  final List<Consumption> consumptions;

  /// 这一轮走扫荡（完全不走战斗模拟）。
  final bool sweep;

  /// 这一轮只走隐藏关 / 支线。
  final bool hidden;

  /// 噩梦「一键通关」：不领共享宝箱（通关照样结算，每日次数不被消耗）。
  final bool skipTreasure;

  /// 当前关卡的模板开关；未配置时兼容旧调用方的顶层参数，二者都无则关闭。
  final bool? nightmareDynamicCards;

  /// 旧口径的材料处理（`dungeon_run` 的老方案用）：keep / sell / exchange。
  final String materialDeal;

  /// 旧口径的兑换目标阶段（仅 `materialDeal == exchange`）。
  final int exchangeStage;

  /// 新口径：按阶段的材料处理（刷图项用；非空时优先于 [materialDeal]）。
  final MaterialPlan? material;

  /// 进度行里的名字（刷图项传**地图名**）+ 更大一圈的进度（`第 2/5 关`）。
  final String label;
  final String? progressScope;

  /// 每成功跑完一轮后调用一次（刷饰品用它自动清包），返回腾出的件数。
  ///
  /// 放在背包检查之前：卖掉的格子立刻算进"下一轮还放得下吗"。
  final Future<int> Function()? afterRound;

  /// 每轮**开打前**问一句「这一轮还有次数吗」：`null` = 开跑，非空 = 停下并给原因。
  ///
  /// 开了「时光能量换次数」时由任务注入（`TimeEnergyAttemptSource.ensure`）：
  /// 免费次数用完就用时光能量换一次。注入后本函数**不再按今日免费剩余砍轮数**。
  final Future<String?> Function()? ensureAttempt;
}

/// 一关跑完的结果（供刷图项跨关汇总）。
class DungeonRunOutcome {
  const DungeonRunOutcome({
    this.ok = 0,
    this.planned = 0,
    this.direct,
    this.gained = const <String, int>{},
    this.claimed = 0,
    this.rejected = 0,
    this.sold = 0,
    this.sellFailed = 0,
    this.exchanged = 0,
    this.exchangeFailed = 0,
    this.error,
    this.stopped = false,
    this.aborted = false,
    this.bagPaused = 0,
    this.exited = false,
    this.failedRounds = 0,
    this.freeLimited = false,
  });

  /// 成功跑完的轮数。
  final int ok;

  /// 计划轮数（已被今日剩余收口后的）。
  final int planned;

  /// **直接返回这个结果**（预检跳过 / 扫荡分支已经自己收好尾，例如「跳过：背包不够」）。
  final TaskResult? direct;

  final Map<String, int> gained;
  final int claimed;

  /// 掉落领取被拒的件数（任务级累计）。
  final int rejected;

  final int sold;
  final int sellFailed;
  final int exchanged;
  final int exchangeFailed;

  final String? error;
  final bool stopped;
  final bool aborted;

  /// 因背包满挂起而没跑的轮数。
  final int bagPaused;
  final bool exited;

  /// 抛异常 / 被中止的轮数（结果行汇总说一句，不再逐轮刷 WARN）。
  final int failedRounds;

  /// 今日免费次数比设定少（结果行说明为什么没跑满）。
  final bool freeLimited;

  bool get anyOk => ok > 0;
}

class DungeonRunTask implements Task {
  @override
  TaskInfo get info => TaskInfo(
    type: 'dungeon_run',
    title: '刷图',
    description: '',
    group: '副本',
    routes: _routes,
    // 掉落来自打关回包，事前不知道要发什么 → 靠公共漏斗兜底。
    bagRewards: const BagRewards.deferred(),
    // 参数由 `paramsFor`（要读存档+配置表）动态给。
    params: const <TaskParam>[],
    paramsFor: dungeonRunParams,
    // 打图配置：选图键 = mid；切图时把没被用户改过的刷图时间/抖动换成新关默认值。
    dungeonConfigFor: (ctx) => DungeonConfigSpec(
      selectionKey: 'mid',
      midOf: (v) => asInt(v['mid']),
      targetMids: (v) => <int>[asInt(v['mid'])],
      defaultsFor: (mid) {
        final d = dungeonLevelDefaults(ctx.tables, mid);
        return (sec: d.clearSec, jitterSec: d.jitterSec);
      },
      // 法宝 / 妖王卡次数：换图时也按新关的默认档同步（同一份 `dungeonLevelDefaults`）。
      combatDefaultsFor: (mid) {
        final d = dungeonLevelDefaults(ctx.tables, mid);
        return (
          magicBase: d.magicBase,
          magicJitter: d.magicJitter,
          bossBase: d.bossBase,
          bossJitter: d.bossJitter,
        );
      },
    ),
    // 摘要 chip 只挑「次数 / 扫荡 / 隐藏关」三类（参数太多，通用渲染太长）。
    summarize: dungeonRunSummary,
    // 副本里打不开背包：喝药只能用身上带的（用户 2026-11-06 拍板）。
    spendScope: StockScope.bag,
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final p = ctx.params;
    final mid = asInt(p['mid'], orElse: 0);
    if (mid <= 0) return TaskResult.fail('未选择关卡');
    final wantTimes = asInt(p['times'], orElse: 1).clamp(1, 999);
    // 刷图时间 / 抖动 / 剩余生命 / 战绩：**老方案没存 / 用户没填** → 用
    // [dungeonLevelDefaults] 按**所选关卡**回退（与弹窗 `def`、关卡行 `defaults`
    // **同一份**，三处不可能漂移 —— 2026-10-25 重构）。
    final def = dungeonLevelDefaults(ctx.tables, mid);
    final o = dungeonRoundOptsOf(p, def);
    final r = await runDungeonLevel(ctx, mid, wantTimes: wantTimes, opts: o);
    // 收尾：删掉瞬时行（结果由引擎写的那一条统一报）。
    ctx.finishProgress();
    final direct = r.direct;
    if (direct != null) return direct;

    final times = r.planned;
    final gainedText = formatGains(r.gained, itemName: ctx.itemName);
    if (r.ok == 0) {
      // 普通关中途被停止：这一轮没结算（也没烧次数）—— **不是失败**，如实说清。
      if (r.stopped && r.exited) {
        return TaskResult.ok(
          '刷图 0/$times 轮 · 中途退出地图（未结算）'
          '${gainedText == null ? '' : ' · 已领 ${r.claimed} 件：$gainedText'}',
        );
      }
      // 背包满导致的**环境中止**不是「刷图失败」：本轮 `create` 已扣次数却没结算，
      // 如实说清，别让用户以为是自己刷图出错。
      if (r.aborted) {
        return TaskResult.fail('已中止（${ctx.abortReason}）：0/$times 轮');
      }
      return TaskResult.fail('刷图失败${r.error == null ? '' : '：${r.error}'}');
    }
    final stop = r.bagPaused > 0
        ? '（背包已满，剩 ${r.bagPaused} 轮未跑）'
        : (r.aborted ? '（背包满中止）' : '');
    final limitText = r.freeLimited ? ' · 今日免费只剩 $times 次' : '';
    final failText = r.failedRounds > 0 ? ' · ${r.failedRounds} 轮失败' : '';
    final sellText = r.sold > 0
        ? ' · 出售材料 ${r.sold} 个${r.sellFailed > 0 ? '（${r.sellFailed} 种失败）' : ''}'
        : (r.sellFailed > 0 ? ' · 材料出售失败 ${r.sellFailed} 种' : '');
    final exchangeText = r.exchanged > 0
        ? ' · 兑换材料 ${r.exchanged} 个（阶段${o.exchangeStage}）${r.exchangeFailed > 0 ? '（${r.exchangeFailed} 种失败）' : ''}'
        : (r.exchangeFailed > 0 ? ' · 材料兑换失败 ${r.exchangeFailed} 种' : '');
    final gain = gainedText == null
        ? ''
        : ' · 领 ${r.claimed} 件${r.rejected > 0 ? '（被拒 ${r.rejected} 件）' : ''}：$gainedText';
    return TaskResult.ok(
      '刷图 ${r.ok}/$times 轮$limitText$failText$stop$sellText$exchangeText$gain',
    );
  }
}

/// 从一份参数 Map（方案步骤，或「刷图设置」的取值）解析出单关执行参数。
///
/// 缺键一律按 [def] 回退 —— 与旧 `DungeonRunTask.run` 的回退口径**逐项一致**。
DungeonRoundOpts dungeonRoundOptsOf(
  Map<String, Object?> p,
  DungeonLevelDefaults def, {
  MaterialPlan? material,
  bool? sweep,
  bool? hidden,
  bool skipTreasure = false,
  String label = '刷图',
  String? progressScope,
  Future<int> Function()? afterRound,
  Future<String?> Function()? ensureAttempt,
}) {
  final clearSec = asInt(p['clearSec'], orElse: def.clearSec).clamp(1, 3600);
  // 2026-10-23 之前的老方案可能存着历史 bug 默认值 `10±10`；这个组合按产品
  // 口径**不允许出现**，执行时归一化到当前关卡的文档默认值。
  final fixed = normalizeMagicWeaponCounts(
    magicBase: asInt(
      p['useMagicWeaponCnt'],
      orElse: def.magicBase,
    ).clamp(0, 1000000),
    magicJitter: asInt(
      p['useMagicWeaponCntJitter'],
      orElse: def.magicJitter,
    ).clamp(0, 1000000),
    clearSec: clearSec,
  );
  return DungeonRoundOpts(
    clearSec: clearSec,
    jitterSec: asInt(p['jitterSec'], orElse: def.jitterSec).clamp(0, 600),
    hpPct: asInt(p['hpPct'], orElse: def.hpPct).clamp(0, 100),
    hpJitterPct: asInt(p['hpJitterPct'], orElse: def.hpJitterPct).clamp(0, 100),
    intervalSec: asInt(p['intervalSec'], orElse: 1).clamp(0, 3600),
    maxCombo: asInt(p['maxCombo'], orElse: def.comboBase).clamp(0, 1000000),
    maxComboJitter: asInt(
      p['maxComboJitter'],
      orElse: def.comboJitter,
    ).clamp(0, 1000000),
    magicBase: fixed.magicBase,
    magicJitter: fixed.magicJitter,
    bossBase: asInt(
      p['useBossCardCnt'],
      orElse: def.bossBase,
    ).clamp(0, 1000000),
    bossJitter: asInt(
      p['useBossCardCntJitter'],
      orElse: def.bossJitter,
    ).clamp(0, 1000000),
    bossPct: asInt(p['bossPct'], orElse: 70).clamp(10, 90),
    consumptions: consumptionsOf(p['consumptions']),
    sweep: sweep ?? (p['sweep'] == true),
    hidden: hidden ?? (p['hidden'] == true),
    skipTreasure: skipTreasure,
    nightmareDynamicCards: p.containsKey('nightmareDynamicCards')
        ? p['nightmareDynamicCards'] == true
        : null,
    materialDeal: '${p['materialDeal'] ?? 'keep'}',
    exchangeStage: asInt(p['exchangeStage'], orElse: 1),
    material: material,
    label: label,
    progressScope: progressScope,
    afterRound: afterRound,
    ensureAttempt: ensureAttempt,
  );
}

/// 腾位时**不许搬进仓库**的道具（`makeRoom` 白名单，2026-11-09）。
///
/// 三类都是**副本运行要用**的：进本道具、参数里配的关内消耗品（回元露等，
/// 走 `useItem`）、还魂丹（走死亡复活）。全量存把它们搬走，下一轮就会
/// 「该用药时背包里没有」——所以腾位只腾掉落占的格子，这三类原地不动。
/// 刷图（[runDungeonLevel]）与活动BOSS 共用这一份。
List<ItemNeed> dungeonKeepNeeds({
  List<Consumption> consumptions = const <Consumption>[],
  List<ItemNeed> entryNeeds = const <ItemNeed>[],
}) => <ItemNeed>[
  ...entryNeeds,
  for (final c in consumptions) (alternatives: <String>[c.itemId], count: 1),
  (alternatives: <String>[kReviveItemId], count: 1),
];

/// **跑一关 N 轮**（刷图的最小执行单元）。
///
/// 负责：今日剩余收口 → 背包预检 → 扫荡分支 → 战斗模拟逐轮 → 材料处理 →
/// 轮后背包检查 / 挂起 → 进度行。跨关卡的事（选哪些关、跑完这关跑哪关）由调用方做。
Future<DungeonRunOutcome> runDungeonLevel(
  TaskContext ctx,
  int mid, {
  required int wantTimes,
  required DungeonRoundOpts opts,
}) async {
  // **今日剩余免费次数收口**（用户 2026-10-25 报的 bug：精英只剩 1 次，方案里配着 2 次
  // → 第 2 轮进本时服务端替我们"买次数"花掉点券）。服务端回包不会拦这件事，
  // 只能在**发之前**按「今天还能免费跑几次」砍到自己能打的轮数。
  //
  // 判据 = [dungeonFreeRunsOf] 的三道闸取最小（逐关 / 共享组 / 共享宝箱池），
  // **读的是实时镜像**：同一次任务里前面的关可能已经跑掉几轮、换过次数、
  // 扫荡过，用任务开始那份快照会多跑（多出来的轮次服务端直接收钱）。
  //
  // **例外：不领宝箱**（噩梦一键通关 `opts.skipTreasure`）—— 宝箱池根本不会被消耗，
  // 它限的是「今天还能开几个箱」，不是「能进几次本」。按它砍轮数会让已经开过
  // 2 箱的号一关都不跑（而且砍出来的提示「今日次数已用完」也是错的）。
  // 例外二：开了「时光能量换次数」—— 免费次数用完可以兑换，不在这里砍轮数，
  // 由每轮开打前的 [DungeonRoundOpts.ensureAttempt] 决定买还是停。
  int? left() {
    if (opts.skipTreasure || opts.ensureAttempt != null) return null;
    final info = ctx.saveInfo?.call();
    final live = dungeonFreeRunsLive(ctx.tables, info, mid);
    if (live != null || info != null) return live;
    // 没有实时镜像（单测 / 探针）→ 退回进档快照。
    return dungeonFreeRunsOf(
      ctx.tables,
      ctx.daily?.dungeonDaily,
      ctx.daily?.dungeonTreasure,
      mid,
    );
  }

  final freeLeft = left();
  final times = freeLeft == null ? wantTimes : min(wantTimes, freeLeft);
  if (times <= 0) {
    return DungeonRunOutcome(
      planned: 0,
      direct: TaskResult.ok(
        opts.ensureAttempt != null
            ? '今日次数已用完（0 次可跑）'
            : '今日次数已用完（0 次可跑）：$mid 今天已打满，不会花点券买次数',
      ),
    );
  }
  // 免费次数比设定少时不再单独刷一行，结果行里说明（用户 2026-11-12）。
  // **进本道具**（`Dungeon.consume_type=="item"`，全表只有 4 关）：进本前可以从仓库补
  // —— 此刻还在主界面，副本里就没有背包入口了（用户 2026-11-06 拍板「要搬」）。
  // 开关关闭 / 读不到 → `ensureItemNeeds` 不干预，交给服务端裁决（P0：不伪造状态）。
  final entryNeeds = dungeonEntryItemNeedsOf(ctx.tables, mid);
  // 凑不齐就交给服务端裁决；真进不去会体现在结果行，不单独刷一行（用户 2026-11-12）。
  if (entryNeeds.isNotEmpty) await ctx.ensureItemNeeds(entryNeeds);
  // **跑前背包闸**（`docs/mech/dungeon.md §6`）：
  // * 配了 `Dungeon.bagLimit` 的关 → 官方 `getHasEnoughBag` 原样（精确）；
  // * 其余按 `Drop` 表估最坏占格 × 轮数；
  // * 判不了 → 放行，交给每轮后的实测检查；
  // * 判不够 → **先腾位再重判**（背包-仓库算法，2026-11-09：开着开关还报
  //   「材料背包剩 4 格，需 5 格」就是漏了这一步），腾不出来才跳过。
  // **路径后面那几关的掉落也要算进跑前闸**：`levelRoundCellsOf(mid)` 只看入口关
  // 自己的 `dropId`，隐藏 BOSS 之类完全不计 —— 凤麟洲隐藏 `59→1073` 的 BOSS 每轮
  // 固定掉 2 件装备（`Drop` 1096/1097），600 轮光这一项就 1200 格，跑前却当 0 格
  // 放行，只能跑到一半停下（用户 2026-11-15）。
  // 只补「固定路径」（主路或勾选后的支线）；随机房间每轮重抽，不给上界。
  // **这里只算一轮**：由 [dungeonBagPrecheck] 按轮数放大，装备是否随轮数涨
  // 取决于「每轮会不会清装备」（同一份规则只写一处）。
  DropCells? tailRoundCells() {
    final route = dungeonRouteOf(ctx.tables, mid);
    final tail = opts.hidden && route.hasExtra ? route.extra : route.main;
    if (tail.isEmpty) return null;
    DropCells? cells;
    for (final id in tail) {
      final c = levelRoundCellsOf(
        ctx.tables,
        id,
        classOf: (item) => bagClassOf(ctx.tables?.call('Prop'), item),
      );
      if (c == null) continue;
      cells = cells == null ? c : cells + c;
    }
    return cells;
  }

  String? precheckOf() => dungeonBagPrecheck(
    ctx.tables,
    ctx.bagFree?.call(),
    mid,
    classOf: (id) => bagClassOf(ctx.tables?.call('Prop'), id),
    rounds: times,
    extraCells: tailRoundCells(),
    // 每轮跑完会清装备（`opts.afterRound` 非空）：装备不会跨轮累积，别把
    // 300 轮 ×2 件算成 600 格（用户 2026-11-15：背包里没装备却「需 600 格」）。
    equipmentClearedEachRound: opts.afterRound != null,
  );
  var bagStop = precheckOf();
  if (bagStop != null) {
    if (ctx.bagWarehouseEnabled) {
      final out = await ctx.makeRoom(
        needs: dungeonKeepNeeds(
          consumptions: opts.consumptions,
          entryNeeds: entryNeeds,
        ),
      );
      bagStop = precheckOf();
      if (bagStop != null) {
        final why = out.stored > 0 ? '腾了 ${out.stored} 条仍不够' : '腾不出格子';
        return DungeonRunOutcome(
          planned: times,
          direct: TaskResult.ok('跳过：$bagStop（$why）'),
        );
      }
    } else {
      // 一句话说完（跳过本来就是"什么都没干"，用户 2026-10-31：日志要精简）。
      return DungeonRunOutcome(
        planned: times,
        direct: TaskResult.ok('跳过：$bagStop'),
      );
    }
  }

  // 材料处理（按阶段）用的兑换索引：从配置表构建，一次复用。
  final exchangeIndex = PropExchangeIndex.fromTables(ctx.tables);

  // **扫荡**：走 `scene.copyHandler.sweep`，完全不走战斗模拟 / 关卡链。
  if (opts.sweep) {
    final r = await dungeonRunSweep(
      ctx,
      mid,
      times,
      intervalSec: opts.intervalSec,
      ensureAttempt: opts.ensureAttempt,
    );
    return DungeonRunOutcome(planned: times, direct: r);
  }

  final rng = ctx.rng;
  // **普通关**（`Dungeon.difficult == 0`）不烧每日次数 → 用户点停止就**立刻收手**
  // （不再等剩余时长、不结算，发 `win:0` 退出地图）。
  // 判不了难度 → 按「有惩罚」处理（跑完本轮，不猜）。
  final immediateStop = dungeonDifficultOf(ctx.tables, mid) == 0;
  final sim = BattleSim(
    request: (route, body) => ctx.request(route, body),
    // **结算 / 退本 / 翻牌**走单独通道：背包满被中止时也要发得出去，
    // 否则「次数扣了、奖励没结算、人还在副本里」（W-04，见 `TaskContext.requestEssential`）。
    essentialRequest: (route, body) => ctx.requestEssential(route, body),
    rand: rng.nextDouble,
    // 领取并发来自设置（默认 256）：见 `SettingsRepo.dropClaimConcurrency`。
    claimConcurrency: ctx.dropClaimConcurrency,
    // 等待走 `ctx.sleep` 接缝（生产为 null = 真延时；测试注入假实现 → 不真等）。
    sleep: ctx.sleep,
    // 时间线与「整轮超支扣减」都读这条单调时钟（与 `ctx.sleep` 同一套接缝口径）。
    clock: ctx.clock,
    // 只有普通关给中断检查；精英/噩梦等要跑完这一轮（它们的停止点在轮边界）。
    shouldAbort: immediateStop ? () => ctx.stopRequested : null,
  );

  // 进度条 = **这张图打到哪了**（`BattleSim` 按 进本→打图→领奖→结算 上报 0..1）；
  // 中间不报掉落（回包太多会刷屏），只在最后汇总一行总账。
  ctx.quietGains = true;

  var ok = 0;
  var failedRounds = 0;
  // **轮后背包实测**：第一轮之后的真实消耗比任何配置估算都准
  // （镇妖塔随机掉落 / 装备部位随机 / 活动额外掉落都算不出来）。
  final bagWatch = BagWatch(ctx.bagFree)..start();
  var bagPausedTimes = 0;
  var claimedTotal = 0;
  var soldTotal = 0; // 累计出售的材料个数
  var sellFailedKinds = 0; // 出售失败的材料种类
  var exchangedTotal = 0; // 累计兑换的材料个数
  var exchangeFailedKinds = 0; // 兑换失败的材料种类
  final gained = <String, int>{};
  String? lastErr;
  var stoppedByExit = false;
  void merge(Map<String, int> g) {
    for (final e in g.entries) {
      gained[e.key] = (gained[e.key] ?? 0) + e.value;
    }
  }

  for (var i = 0; i < times; i++) {
    if (ctx.aborted) {
      // 结果行会说明「已中止（原因）：0/N 轮」，这里不重复（用户 2026-10-31）。
      ctx.log.debug('task', '刷图：环境不满足（${ctx.abortReason}），不再开下一轮');
      break;
    }
    // **停止的唯一检查点**：每轮开始前问一句 —— 上一轮已经跑完，这一轮不再开。
    if (ctx.stopBeforeNextRound(opts.label, done: ok, total: times)) break;
    // 这一轮还有次数吗？开了时光能量兑换就是「免费用完 → 换一次」的检查点。
    if (opts.ensureAttempt != null) {
      final why = await opts.ensureAttempt!();
      if (why != null) {
        lastErr = why;
        break;
      }
    }
    // 本轮实际路径：**随机房间**每轮重新抽（客户端每次进本都会洗牌）。
    final runs = dungeonRuns(ctx.tables, mid, withExtra: opts.hidden, rng: rng);
    // 战绩**每轮各抽一次**（走注入的 rng → 测试可复现）；抽在进本之前，本轮内共用。
    final combo = jitteredStat(
      opts.maxCombo,
      opts.maxComboJitter,
      rng.nextDouble(),
    );
    final magic = jitteredStat(
      opts.magicBase,
      opts.magicJitter,
      rng.nextDouble(),
    );
    final boss = jitteredStat(opts.bossBase, opts.bossJitter, rng.nextDouble());
    try {
      final sw = Stopwatch()..start();
      final r = await dungeonRunPath(
        ctx,
        sim,
        rng,
        runs.first,
        clearSec: opts.clearSec,
        jitterSec: opts.jitterSec,
        bossPct: opts.bossPct,
        hpPct: opts.hpPct,
        hpJitterPct: opts.hpJitterPct,
        consumptions: opts.consumptions,
        skipTreasureClaim: opts.skipTreasure,
        nightmareDynamicCards: opts.nightmareDynamicCards,
        round: i + 1,
        rounds: times,
        tag: opts.label,
        scope: opts.progressScope,
        sceneBuffScore: 0,
        maxCombo: combo,
        useMagicWeaponCnt: magic,
        useBossCardCnt: boss,
      );
      // 普通关中途退出地图：这一轮**不算完成**（没结算、没翻牌），也不再开下一轮。
      if (r.exited) {
        claimedTotal += r.drops;
        merge(r.gained);
        ctx.markStopped(opts.label, done: ok, total: times, exited: true);
        stoppedByExit = true;
        if (!r.exitOk) {
          ctx.log.warn('task', '刷图：退出地图未被服务端确认（仍按已停止收尾）');
        }
        break;
      }
      claimedTotal += r.drops;
      // 材料处理：新口径（按阶段）优先；老方案按 materialDeal。
      final plan = opts.material;
      if (plan != null && !plan.isEmpty) {
        final mr = await applyMaterialPlan(
          (route, body) => ctx.request(route, body),
          r.gained,
          plan,
          exchangeIndex,
        );
        soldTotal += mr.soldCount;
        sellFailedKinds += mr.sellFailed;
        exchangedTotal += mr.exchangedCount;
        exchangeFailedKinds += mr.exchangeFailed;
      } else if (opts.materialDeal == 'sell') {
        final mats = upgradeMaterialsFromGained(r.gained);
        if (mats.isNotEmpty) {
          final sr = await sellUpgradeMaterials(
            (route, body) => ctx.request(route, body),
            mats,
          );
          soldTotal += sr.soldCount;
          sellFailedKinds += sr.failedKinds;
          for (final sub in mats.keys) {
            r.gained.remove('item|$sub');
          }
        }
      } else if (opts.materialDeal == 'exchange') {
        final mats = upgradeMaterialsFromGained(r.gained);
        if (mats.isNotEmpty) {
          final er = await exchangeUpgradeMaterials(
            (route, body) => ctx.request(route, body),
            mats,
            exchangeIndex,
            opts.exchangeStage,
          );
          exchangedTotal += er.exchangedCount;
          exchangeFailedKinds += er.failedKinds;
          for (final x in er.exchanged) {
            r.gained.remove('item|${x.sSub}');
            final gk = 'item|${x.tSub}';
            r.gained[gk] = (r.gained[gk] ?? 0) + x.count;
          }
        }
      }
      merge(r.gained);
      ok++;
      // 每轮后的清理（刷饰品自动卖弱饰品）：放在背包检查之前，
      // 腾出的格子立刻算进「下一轮还放得下吗」。
      if (opts.afterRound != null) await opts.afterRound!();
      // **翻牌被背包卡住**：副本已经 `finish` 成功（次数已扣）、宝箱也领了，
      // 只有最后那张免费牌没到手 —— 本轮**算完成**。
      //
      // 但不能就这么收手：2026-10-31 莎莎号打噩梦，用户只看到「❌」和「次数白扔了」，
      // 根本不知道去清包。所以这里**复用背包挂起**（`TaskContext.pauseForBag` →
      // 顶部常驻横幅）：横幅写明去「背包」卖材料，清完点「继续」，剩下的轮次接着跑；
      // 点「放弃」才停下（已扣的次数不退，如实报）。
      //
      // 例外：**打不开背包的关**（镇妖塔 `countdownMode>0`、活动 BOSS 普通档）
      // 不能挂起 —— 那种关用户进去也清不了包，等于死等，只能如实停下。
      var turnCardPaused = false;
      if (sim.bagFullOnTurn) {
        final more = times - ok;
        if (more > 0 && canOpenBagIn(ctx.tables, mid)) {
          // **先腾位再挂起**（背包-仓库算法，2026-11-09）：能开背包的关仓库
          // 路由也走得通（官方玩家就是开背包清仓的）；腾出来了不打扰用户。
          var freed = false;
          if (ctx.bagWarehouseEnabled) {
            final out = await ctx.makeRoom(
              needs: dungeonKeepNeeds(
                consumptions: opts.consumptions,
                entryNeeds: entryNeeds,
              ),
            );
            freed = out.stored > 0;
          }
          if (freed) {
            bagWatch.start();
            turnCardPaused = true;
          } else {
            final go = await ctx.pauseForBag(
              what: opts.label,
              detail: _turnCardBagDetail(
                reason: sim.bagFullOnTurnReason,
                materialFree: ctx.bagFree?.call()?.material,
                more: more,
              ),
            );
            if (!go) {
              bagPausedTimes = more;
              break;
            }
            // 用户刚卖过材料：旧基线（卖之前的剩余格数）已经没意义，重记一次。
            bagWatch.start();
            turnCardPaused = true;
          }
        } else {
          bagPausedTimes = more;
          // 打不开背包的关（或已经是最后一轮）：只能停下（结果行报「剩 N 轮未跑」）。
          break;
        }
      }
      // **本轮跑完 → 看下一轮还放得下吗**（`tasks/bag_watch.dart`）。
      if (!turnCardPaused) {
        var stopForBag = bagWatch.afterRound(
          rejectedClaims: sim.claimsRejected,
        );
        if (stopForBag != null && i + 1 < times) {
          if (canOpenBagIn(ctx.tables, mid)) {
            // **先腾位再挂起**（背包-仓库算法，2026-11-09）：腾出来了直接接着
            // 跑（第二次 afterRound 用历史最坏消耗对新基线重判），腾不动才等人。
            if (ctx.bagWarehouseEnabled) {
              await ctx.makeRoom(
                needs: dungeonKeepNeeds(
                  consumptions: opts.consumptions,
                  entryNeeds: entryNeeds,
                ),
              );
              stopForBag = bagWatch.afterRound();
            }
            if (stopForBag != null) {
              final go = await ctx.pauseForBag(
                what: opts.label,
                detail: stopForBag,
              );
              if (!go) {
                bagPausedTimes = times - ok;
                break;
              }
              // 用户清完了：重记基线，接着跑（**不重算次数** —— 已经扣的是上一轮）。
              bagWatch.start();
            }
          } else {
            bagPausedTimes = times - ok;
            break;
          }
        }
      }
      // 每轮明细只进 debug（含关卡 id）；结尾那一行总账才是给用户看的。
      ctx.log.debug(
        'task',
        '刷图第 ${i + 1}/$times 轮 ${runs.first.join('→')}：'
            '用时 ${_sec(sw.elapsedMilliseconds)}（设定 ${opts.clearSec}s），领 ${r.drops} 件',
      );
    } on Object catch (e) {
      lastErr = '$e';
      failedRounds++;
      ctx.log.debug('task', '刷图第 ${i + 1}/$times 轮失败（$e）');
      // 失败也只**刷那条瞬时行**（跑完由引擎统一删掉）。
      ctx.progress(
        label: opts.label,
        scope: opts.progressScope,
        done: ok,
        total: times,
        phase: '第 ${i + 1} 轮失败',
        fraction: times > 0 ? ok / times : null,
      );
      break;
    }
    // 本轮"干了什么"只进 debug；瞬时行只报**这一张图**的进度（不掺掉落）。
    ctx.progress(
      label: opts.label,
      scope: opts.progressScope,
      done: ok,
      total: times,
      phase: '完成',
      fraction: times > 0 ? ok / times : null,
    );
    if (i < times - 1 && opts.intervalSec > 0) {
      await Future<void>.delayed(Duration(seconds: opts.intervalSec));
    }
  }

  // 用 **任务级累计**（跨轮 / 跨关，`sim` 复用）：只读 `sim.claimsRejected` 是
  // 「最后一关」的数，中途关卡的失败会被漏报（用户以为全领到了）。
  final rejected = sim.totalClaimsRejected;

  return DungeonRunOutcome(
    ok: ok,
    planned: times,
    gained: gained,
    claimed: claimedTotal,
    rejected: rejected,
    sold: soldTotal,
    sellFailed: sellFailedKinds,
    exchanged: exchangedTotal,
    exchangeFailed: exchangeFailedKinds,
    error: lastErr,
    stopped: ctx.stopped,
    aborted: ctx.aborted,
    bagPaused: bagPausedTimes,
    exited: stoppedByExit,
    failedRounds: failedRounds,
    freeLimited: freeLeft != null && times < wantTimes,
  );
}

/// 毫秒 → `"5.6s"`（日志用）。
String _sec(int ms) => '${(ms / 1000).toStringAsFixed(1)}s';

/// 「翻牌时背包满了」的横幅说明（顶部常驻横幅的 `detail`，**要给用户下一步动作**）。
///
/// 三个信息按重要性排：① 哪个包满了（优先读实测格数，读不到才用服务端原话）；
/// ② 这轮其实已经打通、次数已用（别让用户以为白打）；③ 怎么继续（去背包卖材料）。
String _turnCardBagDetail({
  required String reason,
  int? materialFree,
  required int more,
}) {
  final head = materialFree != null
      ? '材料背包剩 $materialFree 格'
      : (reason.isEmpty ? '材料背包满了' : reason);
  // 一句话到底：原因 → 本轮状态（已打通，别误读成失败）→ 用户下一步。
  return '翻牌时背包满（$head）：本关已打通、次数已用，免费牌没拿到。'
      '去「背包」卖材料后点「继续」，剩 $more 轮';
}

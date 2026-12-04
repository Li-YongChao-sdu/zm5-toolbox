/// 刷图的**逐关 / 逐路径模拟**（经 `BattleSim`）—— 从 `dungeon_run.dart` 拆出（只搬不改）。
///
/// 覆盖：跑一条路径（一串关卡，只结算最后一关）、跑一关（星级 / 掉落 / 翻牌方式）、
/// 进度的「进行中」行、关卡内到点用道具。
library;

import 'dart:math';

import '../battle/battle_sim.dart';
import '../battle/consumption.dart';
import '../battle/drops.dart';
import '../battle/dungeon_route.dart';
import '../battle/item_use.dart';
import '../battle/stars.dart';
import '../battle/timeline.dart';
import '../core/util.dart';
import 'dungeon_modes.dart';
import 'dungeon_run_params.dart';
import 'dungeon_run_plan.dart';
import 'revive.dart';
import 'task.dart';

/// 跑**一条路径**（一串关卡）：每关 `create` + 领掉落，**只有最后一关结算**。
///
/// 返回领到的掉落总件数 + 这一路的"获得物"汇总 + 是否**中途退出地图**
/// （用户点了停止、普通关立刻收手；见 `battle_sim.dart::BattleSim.shouldAbort`）。
Future<({int drops, Map<String, int> gained, bool exited, bool exitOk})>
dungeonRunPath(
  TaskContext ctx,
  BattleSim sim,
  Random rng,
  List<int> path, {
  required int clearSec,
  required int jitterSec,
  required int bossPct,
  required int hpPct,
  required int hpJitterPct,
  required List<Consumption> consumptions,
  required int round,
  required int rounds,
  String? tag,
  String? scope,
  int sceneBuffScore = 0,
  int maxCombo = 0,
  int useMagicWeaponCnt = 0,
  int useBossCardCnt = 0,
  bool precheckFirst = false,

  /// 噩梦「一键通关」：不领共享宝箱（见 `BattleSim.run` 的同名参数）。
  bool skipTreasureClaim = false,
  bool? nightmareDynamicCards,
}) async {
  var drops = 0;
  final gained = <String, int>{};
  // **整张图只抽一次抖动**，再按链上每关的身份摊（跨关 B / 关内 A / 平均）。
  final plan = planRoundTime(
    clearSec: clearSec,
    jitterSec: jitterSec,
    bossShare: bossShareOf(bossPct),
    sides: <LevelSide>[for (final m in path) levelSideOf(ctx.tables, m)],
    rand01: rng.nextDouble,
  );
  final perLevel = plan.perLevelSec;
  if (plan.byChain) {
    ctx.log.debug(
      'task',
      '刷图时间：整图 ${plan.totalSec}s，按 boss $bossPct% 跨关划分 → 各关 $perLevel 秒',
    );
  }
  // 这一轮的秒表：**进本/结算/领取的网络往返也属于这一轮**，所以把"已经超支"的秒数
  // 从后面几关里扣掉。否则链有几关就超几倍（实测 5s 设定跑成 12.5s）。
  // 用户要的是"大致精确"—— 这部分开销就是靠这里被吸收的。
  final roundSw = Stopwatch()..start();
  // 走 `ctx.clock` 接缝（与 `BattleSim.clock` 同源）：注入虚拟时钟时，「超支扣减」算的是
  // **逻辑时间**（测试可完全确定）；生产为真秒表（`ctx.clock == null`），行为一字不改。
  final now = ctx.clock ?? () => roundSw.elapsedMicroseconds / 1e6;
  var declared = 0;
  // 链上各关的**击杀怪物数**（不含 boss）逐关累加：客户端同源算法从每关进本回包的
  // `drops` 实算（`drops.dart::killCountOfDrops`），只由**最后一关结算**时上报。
  var kills = 0;
  for (var i = 0; i < path.length; i++) {
    final overspend = now() - declared;
    final budget = perLevel[i] - overspend;
    final sec = (i == path.length - 1 ? budget.ceil() : budget.floor()).clamp(
      1,
      3600,
    );
    declared += sec;
    final last = i == path.length - 1;
    // 道具按“使用位置 = 第几关”过滤；这一关只拿自己的配置。
    final stageConsumptions = consumptionsForTarget(consumptions, '${i + 1}');
    final r = await dungeonSimulateLevel(
      ctx,
      sim,
      rng,
      path[i],
      finish: last,
      clearSec: sec,
      bossPct: bossPct,
      hpPct: hpPct,
      hpJitterPct: hpJitterPct,
      consumptions: stageConsumptions,
      round: round,
      rounds: rounds,
      tag: tag,
      scope: scope,
      sceneBuffScore: sceneBuffScore,
      maxCombo: maxCombo,
      killMonsterCntBase: kills,
      useMagicWeaponCnt: useMagicWeaponCnt,
      useBossCardCnt: useBossCardCnt,
      // **活动 boss** 那一族官方进本前要发 `canEnterCopy`（`ModelManager.getCanIn`），
      // 只对路径**第一关**发一次（`ActivityAloneMediator.as:61-83`）。默认关。
      precheck: precheckFirst && i == 0,
      skipTreasureClaim: skipTreasureClaim,
      nightmareDynamicCards: nightmareDynamicCards,
    );
    kills += r.killMonsterCnt;
    drops += r.dropsClaimed;
    for (final e in r.gained.entries) {
      gained[e.key] = (gained[e.key] ?? 0) + e.value;
    }
    // 用户停止 → 这一关已经退出地图：**不再进后面的关卡**（链上的门本来也不发包，
    // 语义一致），把「已退出」原样往上抛给任务。
    if (r.exited) {
      return (drops: drops, gained: gained, exited: true, exitOk: r.exitOk);
    }
  }
  return (drops: drops, gained: gained, exited: false, exitOk: true);
}

/// 跑**一关**（自己的星级/掉落/翻牌方式）；[finish] = 是否结算这一关。
Future<BattleRunResult> dungeonSimulateLevel(
  TaskContext ctx,
  BattleSim sim,
  Random rng,
  int m, {
  required bool finish,
  required int clearSec,
  required int bossPct,
  required int hpPct,
  required int hpJitterPct,
  required List<Consumption> consumptions,
  required int round,
  required int rounds,
  String? tag,
  String? scope,
  int sceneBuffScore = 0,
  int maxCombo = 0,
  int killMonsterCntBase = 0,
  int useMagicWeaponCnt = 0,
  int useBossCardCnt = 0,
  bool precheck = false,

  /// 噩梦「一键通关」：不领共享宝箱（见 `BattleSim.run` 的同名参数）。
  bool skipTreasureClaim = false,
  bool? nightmareDynamicCards,
}) async {
  final grade = _gradeRow(ctx.tables, m);
  if (grade == null) {
    ctx.log.debug('task', '刷图：$m 无 DungeonGrade，只报完成星');
  }
  // 本轮残血比：`hpPct ± hpJitterPct`（对称抖动）后 /100，夹在 0..1。
  // 只结算那一关会真的用它（中间关不结算，`starInfo` 也不会发出去）。
  final hpFrac = hpFracFor(hpPct, hpJitterPct, rng.nextDouble());
  if (finish) {
    ctx.log.debug('task', '刷图：$m 本轮剩余生命 ${(hpFrac * 100).round()}%');
  }
  final during = <TimelineEntry<Future<void> Function()>>[
    for (final c in consumptions)
      TimelineEntry<Future<void> Function()>(
        () => dungeonConsume(ctx, c, rng, mid: m),
        c.atPct.toDouble(),
        jitterPct: c.atJitterPct.toDouble(),
      ),
  ];
  // 混合房：`bossPct` 10..90 → boss 段占比 0.1..0.9。
  // 纯房即使给了值也切不动（`wavePctsWithBossSplit` 会返回 null）。
  final bossShare = bossShareOf(bossPct);
  final claimRoute = dungeonClaimRouteOf(ctx, m);
  final dungeonTable = ctx.tables?.call('Dungeon');
  final dungeonRow = dungeonTable is Map ? dungeonTable['$m'] : null;
  final dynamicCards =
      (nightmareDynamicCards ??
          (ctx.params['nightmareDynamicCards'] == true)) &&
      dungeonRow is Map &&
      asInt(dungeonRow['difficult']) == 2;
  final result = await sim.run(
    mid: m,
    clearTime: Duration(seconds: clearSec),
    // 抖动已经在 `dungeonRunPath` 按**整张图**抽过一次并摊进 `clearSec` 了，
    // 所以这里恒为 0 —— 不要在这里再抽一次。
    clearJitter: Duration.zero,
    // 星级**本地逐位算**（照 `EnterGatewayCmd.as:111-163`）：时间星用**这一关本地耗的秒数**，
    // 血量星用上面抽到的残血比（连击星我们不打 → 不置位）。
    starInfo: starInfoForGrade(grade, clearSec: clearSec, hpFrac: hpFrac),
    sceneBuffScore: sceneBuffScore,
    maxCombo: maxCombo,
    killMonsterCntBase: killMonsterCntBase,
    useMagicWeaponCnt: useMagicWeaponCnt,
    useBossCardCnt: useBossCardCnt,
    bossShare: bossShare,
    bossMonsters: bossMonsterIdsOf(ctx.tables),
    dropClaim: dungeonDropClaimOf(ctx, m),
    // 噩梦「一键通关」：宝箱一包不发（保住每日共享次数），但通关照样结算。
    skipTreasureClaim: skipTreasureClaim,
    // 神兽森林（`mapURL` 以 `beast_` 开头）：进本后官方要补发一次
    // `getSelectMonster`（`LoadBattleAssetCmd.as:171-186`；判据见
    // `dungeon_modes.dart::isPetForestLevel`），**并且只领它选中的那只怪的掉落**
    // —— 领别人的回 `500 怪物数据异常` 并被踢下线（2026-10-28 事故）。
    // 其它玩法既不发这一包，掉落也不分怪。
    petForest: isPetForestLevel(ctx.tables, m),
    finish: finish,
    // **活动 boss**（`ModelManager.getCanIn` → `Scene.copyHandler.canEnterCopy`）：
    // 官方进本前先问一次服务端准入；被拒（战力不足 / 活动已结束）就直接返回，
    // 不发 `create`（`ActivityAloneMediator.as:52-83`）。默认关。
    precheck: precheck,
    // `closeType==1`：先 `getCard` 拿牌面，再 `turnCard` 翻第一张（免费）——
    // 少了后一步，牌面只是展示，奖励不会进背包（`TurnCardCmd.as:18-37`）。
    claimRoute: claimRoute,
    turnCardRoute: claimRoute == null ? null : kTurnCardRoute,
    dynamicCards: dynamicCards,
    cardKeyBalance: dynamicCards
        ? () => ctx.bagCount?.call('101006501') ?? 0
        : null,
    // 地图内临时道具（回血/回蓝的萝卜/蟠桃/蓝瓶/蓝壶）官方是**本地吃掉、不发请求**的，
    // 所以不领 —— 否则服务端会把它们塞进背包（真实游戏里不会）。
    claimable: (raw) => !isMapTempDrop(raw),
    onProgress: dungeonProgressLogger(
      ctx,
      round: round,
      rounds: rounds,
      tag: tag,
      scope: scope,
    ),
    during: during,
  );
  // 神兽森林：没拿到本轮选中怪时**本关一件掉落都不领**（主动放弃，防「怪物数据异常」踢号）。
  // 是「不领」不是「失败」，所以在日志里明说，别让人以为掉率崩了。
  final skipped = sim.claimSkipReason;
  if (skipped != null) {
    ctx.log.debug('task', '刷图：神兽森林 $m $skipped');
  }
  return result;
}

/// 报进度的闭包：**唯一通道 = 那一条"进行中"行**（`ctx.progress`，同一 id
/// 原地刷新）。`BattleSim` 现在每 ≤1 秒报一次（切片等待），所以这里只做**轻节流**：
/// 换阶段立刻刷；同一阶段内**每 ≥0.5 秒**才刷一次（够平滑、又不把 UI 刷爆）。
///
/// 一行只报**当前进度**：`{地图名} 3/10 · 打图中 0:12/0:30 ▰▰▰▰▱▱`
/// （多图任务再带 `第 2/5 关`）。掉落不写进这一行 —— 跑完由结果行统一报。
///
/// [tag] = 地图名（不传就写「刷图」）；[scope] = 更大一圈的进度（`第 2/5 关`）。
void Function(double, double, double?, String) dungeonProgressLogger(
  TaskContext ctx, {
  required int round,
  required int rounds,
  String? tag,
  String? scope,
}) {
  var lastKind = '';
  var lastSec = double.nan;
  return (f, elapsedSec, totalSec, phase) {
    final kind = phase.split(' ').first;
    if (kind == lastKind && (elapsedSec - lastSec).abs() < 0.5) return;
    lastKind = kind;
    lastSec = elapsedSec;
    final elapsed = Duration(milliseconds: (elapsedSec * 1000).round());
    final totalTime = totalSec == null
        ? null
        : Duration(milliseconds: (totalSec * 1000).round());
    ctx.progress(
      label: tag ?? '刷图',
      scope: scope,
      done: round,
      total: rounds,
      phase: phase,
      elapsed: elapsed,
      totalTime: totalTime,
      fraction: f,
    );
  };
}

/// 该关的难度（`Dungeon.difficult`）；查不到 → `null`（**不猜**）。
///
/// 判「普通关」用它，**不用「有没有次数上限」**：噩梦 `2` / 万象古树 `41` 也不限次，
/// 但它们消耗宝箱 / 共享次数，停下就是真亏 —— 只有 `difficult == 0` 才能「立刻退地图」。
int? dungeonDifficultOf(Object? Function(String)? tables, int mid) {
  final v = _dungeonRow(tables, mid)?['difficult'];
  if (v == null) return null;
  final n = asInt(v, orElse: -1);
  return n < 0 ? null : n;
}

/// 该关通关后是否补 `getCard` 翻牌（`closeType==1` 才有）。
String? dungeonClaimRouteOf(TaskContext ctx, int m) =>
    asInt(_dungeonRow(ctx.tables, m)?['closeType']) == 1
    ? 'scene.copyHandler.getCard'
    : null;

/// 掉落领取方式：**共享宝箱** → treasure；其余 → `syncDropInfo`。
///
/// 共享宝箱那两族（`PickUpDropItemCmd.as:123-131/171-178` 把 `difficult==41` 与
/// `difficult==2` 归到同一个 `requestTeamThreeSync` 分支）：
/// * 噩梦 `difficult==2`（`40010…`）；
/// * **万象古树 `difficult==41`**（`300113 丹熏山`；`E8998.as:79-86` 也是这么分流的，
///   先 `getDungeonTreasureDrop {}` 再逐件 `getDungeonTreasureReward {i}`）。
DropClaimMode dungeonDropClaimOf(TaskContext ctx, int m) {
  final difficult = asInt(_dungeonRow(ctx.tables, m)?['difficult']);
  return (difficult == 2 || difficult == 41)
      ? DropClaimMode.treasure
      : DropClaimMode.sync;
}

/// 在 [totalSec] 秒的"战斗中"按**时间线**把 [consumptions] 逐个用掉，再等完剩下的。
///
/// 给**不走 `BattleSim` 的**打图任务用（福禄寿 / 镇妖塔 / 藏宝洞 / 灵宠试炼 这类
/// 自己 `await ctx.wait(...)` 等一局的）—— 让它们的「道具消耗」跟刷图**同一套语义**
/// （在整局的百分之几用、带时间抖动），而不是各写一套。
///
/// **等待一律走 [TaskContext.waitWithProgress]**（用户 2026-10-20）：传了 [label]
/// 就按整秒切片刷新「进行中」行（条按整局时间比例推进、秒在跳）；不传就退回原来的
/// 一次睡完（老调用方 / 单测零改动）。[done]/[rounds]/[phase] 与任务自己那行一致。
Future<void> runConsumptionsDuring(
  TaskContext ctx,
  List<Consumption> list,
  int totalSec,
  Random rng, {
  required int mid,
  String? label,
  String? scope,
  int? done,
  int? rounds,
  String? phase,
}) async {
  if (totalSec <= 0) return;
  final total = Duration(seconds: totalSec);
  // [label] 为空 = 该调用方不显示进度行 → 保持"一次睡完"（不画一行没有标签的进度）。
  Future<void> sleep(int elapsedSec, Duration d) async {
    if (label == null || d <= Duration.zero) {
      await ctx.wait(d);
      return;
    }
    await ctx.waitWithProgress(
      label: label,
      scope: scope,
      duration: d,
      done: done,
      rounds: rounds,
      phase: phase,
      baseElapsed: Duration(seconds: elapsedSec),
      totalTime: total,
    );
  }

  if (list.isEmpty) {
    await sleep(0, total);
    return;
  }
  final events = buildTimeline<Consumption>(
    [
      for (final c in list)
        TimelineEntry<Consumption>(
          c,
          c.atPct.toDouble(),
          jitterPct: c.atJitterPct.toDouble(),
        ),
    ],
    totalSec.toDouble(),
    rand: rng.nextDouble,
  );
  var elapsed = 0.0;
  for (final e in events) {
    final waitSec = e.atSec - elapsed;
    if (waitSec > 0) {
      await sleep(
        elapsed.floor(),
        Duration(milliseconds: (waitSec * 1000).round()),
      );
    }
    elapsed = e.atSec;
    await dungeonConsume(ctx, e.value, rng, mid: mid);
  }
  final rest = totalSec - elapsed;
  if (rest > 0) {
    await sleep(elapsed.floor(), Duration(milliseconds: (rest * 1000).round()));
  }
}

/// 到点用一次道具（**独立功能**）—— **按道具类型分两条路由**：
/// * **回元露**（道具栏药，`Prop.propType=1009`）→ `scene.itemHandler.useItem {index,count,id}`；
///   且**本关要有"道具栏"**（[dungeonItemBarUsable]）—— 没有那格药就是灰的（官方
///   `RoleSkillView.as:742-777` 那串判据），我们**跳过不发**。
/// * **还魂丹**（[kReviveItemId]，死亡复活）→ 统一走 `reviveFor`：**先免费复活、
///   后还魂丹**（用户 2026-10-19），**服务端自己扣丹**；它**不看道具栏**，任何关都能用。
///
/// 背包没有就跳过（不算失败）。
Future<void> dungeonConsume(
  TaskContext ctx,
  Consumption c,
  Random rng, {
  required int mid,
}) async {
  final n = c.actualCount(rng.nextDouble());
  if (n <= 0) return;
  // 还魂丹：复活那条线（先免费、后还魂丹；每次复活发一次路由）。
  if (c.itemId == kReviveItemId) {
    if (!reviveAvailable(ctx.daily, ctx.bagCount)) {
      ctx.noteUnused(c.itemId, '没有免费次数也没丹');
      return;
    }
    final freeBefore = freeResurrectRemaining(ctx.daily) ?? 0;
    final done = await reviveFor(ctx, n);
    final freeUsed = done < freeBefore ? done : freeBefore;
    ctx.noteUsed(kReviveItemId, done - freeUsed);
    return;
  }
  final have = ctx.bagCount?.call(c.itemId);
  if (have != null && have <= 0) {
    ctx.noteUnused(c.itemId, '背包没有');
    return;
  }
  // 回元露：本关没有"道具栏" → 官方那格药是灰的，不发。
  if (!dungeonItemBarUsable(ctx.tables, mid)) {
    ctx.noteUnused(c.itemId, '本关无道具栏');
    return;
  }
  try {
    final resp = await useItem(ctx.onRequest, c.itemId, n);
    if (resp is Map && resp['code'] != null && asInt(resp['code']) != 200) {
      ctx.log.debug(
        'task',
        '关卡内用药 ${c.itemId} 被拒：${resp['error'] ?? resp['code']}',
      );
    } else {
      ctx.noteUsed(c.itemId, n);
    }
  } on Object catch (e) {
    ctx.log.debug('task', '关卡内用药 ${c.itemId} 失败（忽略）：$e');
  }
}

/// 取 `DungeonGrade` 里 `id == mid` 的行（表可能是 Map 或 List）；查不到 → null
/// （= 这一关**没有星级分表**，客户端在那条路上也算不了星，见 `stars.dart`）。
Map<Object?, Object?>? _gradeRow(Object? Function(String)? tables, int mid) {
  final g = tables?.call('DungeonGrade');
  final rows = switch (g) {
    Map() => g.values,
    List() => g,
    _ => const <Object?>[],
  };
  for (final v in rows) {
    if (v is Map && asInt(v['id']) == mid) return v.cast<Object?, Object?>();
  }
  return null;
}

/// 取 `Dungeon` 里 `id == mid` 的行（表可能是 Map 或 List）。
Map<Object?, Object?>? _dungeonRow(Object? Function(String)? tables, int mid) {
  final g = tables?.call('Dungeon');
  final rows = switch (g) {
    Map() => g.values,
    List() => g,
    _ => const <Object?>[],
  };
  for (final v in rows) {
    if (v is Map && asInt(v['id']) == mid) return v.cast<Object?, Object?>();
  }
  return null;
}

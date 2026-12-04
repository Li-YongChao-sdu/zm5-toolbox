import 'dart:math';

import '../battle/consumption.dart';
import '../battle/item_use.dart' show kFreeResurrectRoute;
import '../core/util.dart';
import 'dungeon_run_params.dart';
import 'dungeon_run_sim.dart';
import 'dungeon_run_sweep.dart' show sweepPassNumOf;
import 'fight_preset.dart';
import 'service/fight_time.dart';
import 'service/rate_limit.dart';
import 'task.dart';

/// 福禄寿（福 / 禄 / 寿 三关，`difficult==3` 的活动副本）。
///
/// **三关 mid 从配置读**：`Common` 表字段 `fulushou = "200101;200201;200301"`
/// （官方 `FuLuShouModule.render` 用 `CommonConfig.fulushou` 填 3 个格子），
/// **不硬编码**。
///
/// **免费次数上限**（权威公式 `modules/fuLuShou/FuLuShouModule.as:139`）：
/// `总量 = Dungeon[mid].dailyCountMax + VipModelManager.getCountByLevel(Dungeon[mid].vipCountMax)`
/// —— 三关 `dailyCountMax=1`、`vipCountMax="0;0;0;1;1;1;1;1;1"`（下标 = VIP0..8）
/// → **VIP0/1/2 共 1 次、VIP3+ 共 2 次**（`VipModelManager.getCountByLevel` 就是
/// `Number(串.split(";")[vipLevel])`）。已用 = 存档 `info.dungeon[mid].dailyCount`。
/// **绝不碰点券那条**（`FuLuShouModule.onClick` 里 `againSure` 花
/// `configVo.consume_count` 点券再挑战/扫荡那条**不发**）。
///
/// **速通（扫荡）**：`scene.copyHandler.sweepBuffCopy`，body **`{mid, passNum}`**
/// （`modules/fuLuShou/model/FuLuShouProxy.as:17-25` 用 `LevelModelManager` 的
/// `recordVo.passNum` 填 `passNum`）。回包含 `dungeon{id,dailyCount,passNum}`、
/// `buffs`、`buffId`。前置：**`VIP[等级].flsSweep > 0`**（VIP0-2 为 0 → 官方连
/// 扫荡按钮都不显示，`FuLuShouModule.as:134` 的 `hideShows(["btnSweep"], …)`）。
///
/// **挑战（未解锁速通时）**：`scene.copyHandler.createSinglePlayerCopy
/// {mid, costGem, rnd}` —— 官方 `CreateBattleServerCmd.as:152-156` 同时带
/// `costGem=_levelParam.CostGem`；这些免费副本无进场宝石费 → `costGem: 0`
/// → `scene.copyHandler.finishSingleCopy {win:1, rnd: ServerRand^MyRand, star:3,
/// sceneBuffScore: 报告分, maxCombo:0, killMonsterCnt:0, useMagicWeaponCnt:0,
/// useBossCardCnt:0}`（`controllers/ExitBattleServerCmd.as:72-83`）。
/// `sceneBuffScore` 是「客户端本地算出来的战斗分」：官方 = `levelInfo.score +
/// ceil(score * VIP[level].flsIntegral)`；我们无战斗过程 → **本地不配置战斗分**，每轮用
/// [fuLuShouRollScore] 内置随机 **110~130（=120±10）** 上报（**≥100 分**即解锁扫荡，
/// 随机区间稳过门槛、又避开整百分值的呆板形态；门槛来自游戏内提示，客户端配置查不到）。
/// `maxCombo/killMonsterCnt/…` 一律 **0**（没有战斗过程就不伪造非零战绩，
/// `docs/GAME-REF.md §0 偏差 #7`）。
///
/// **两段式任务的白扣保护**：`create` 一成功，本轮 `dailyCount` 就已被服务端扣掉
/// （`docs/GAME-REF.md §6`），所以**任何一轮结算失败 → 立即停止后续轮次**，
/// 并把「已白扣几次」写进结果（同登高采菊）。
const String _routeSweep = 'scene.copyHandler.sweepBuffCopy';
const String _routeCreate = 'scene.copyHandler.createSinglePlayerCopy';
const String _routeFinish = 'scene.copyHandler.finishSingleCopy';
// 关卡内「道具消耗」两条路由（与刷图同一套，`battle/item_use.dart`）：
// 回元露走 `useItem`、还魂丹走 `resurrect`。
const String _routeUseItem = 'scene.itemHandler.useItem';
const String _routeResurrect = 'scene.copyHandler.resurrect';
const List<String> _routes = <String>[
  _routeSweep,
  _routeCreate,
  _routeFinish,
  _routeUseItem,
  _routeResurrect,
  kFreeResurrectRoute,
];

/// 福禄寿「进图时长 / 时间抖动」的**默认值**（任务参数默认值与执行层缺键回退
/// **同一处给**，防两处漂移）。
const int kFuLuShouFightSec = 45;
const int kFuLuShouFightJitter = 15;

/// 本轮上报战斗分的**下限 / 上限**（含端点）——**每轮独立随机**（120±10）。
///
/// **解锁扫荡的真实门槛是 100 分**：游戏内提示「达到 100 分即可解锁扫荡」，且 100 分拿满奖励
/// （客户端源码 / 配置查不到该阈值：AS3 无常量、`Dungeon`/`VIP`/`Sweep` 表都没有，
/// 提示是 SWF 面板贴图文字）。报 **110~130** 稳过门槛，且避开整百分值的呆板形态。
/// 与登高采菊 `kClimbHighScoreMin/Max + climbHighRollScore` 同一套写法。
const int kFuLuShouScoreMin = 110;
const int kFuLuShouScoreMax = 130;

/// 本轮上报的战斗分：`[kFuLuShouScoreMin, kFuLuShouScoreMax]` 闭区间随机（每轮各取一次）。
int fuLuShouRollScore(Random r) =>
    kFuLuShouScoreMin + r.nextInt(kFuLuShouScoreMax - kFuLuShouScoreMin + 1);

/// 三个福禄寿任务的 key（顺序 = `Common.fulushou` 串里的关序：福 → 禄 → 寿）。
///
/// 2026-10-17 用户要求「三个活动分开」：由原来的**一个任务跑三关**拆成**三关各一个任务**，
/// 每关独立开关 / 独立参数 / 独立四态。
const List<String> kFuLuShouTypes = <String>[
  'fu_lu_shou_fu',
  'fu_lu_shou_lu',
  'fu_lu_shou_shou',
];

/// 三关的官方名（`Dungeon[mid].name`，2026-10-17 从配置表实测：福星 / 禄星 / 寿星）。
const List<String> kFuLuShouTitles = <String>[
  '福禄寿—福星',
  '福禄寿—禄星',
  '福禄寿—寿星',
];

/// 福禄寿的**一关**（福 / 禄 / 寿）。
class FuLuShouTask implements Task {
  const FuLuShouTask(this.levelIndex);

  /// 本任务对应 `Common.fulushou` 串里的第几关：0 = 福星 / 1 = 禄星 / 2 = 寿星。
  final int levelIndex;

  @override
  TaskInfo get info => TaskInfo(
        type: kFuLuShouTypes[levelIndex],
        title: kFuLuShouTitles[levelIndex],
        // 任务提示（标题右侧问号）：讲清「分数」这件事 —— 用户 2026-10-18 要求。
        // 分数不再由用户配置（原「战斗分」已删），改为本地自动随机上报。
        description: '每轮分数自动随机；达到 100 分且 VIP 已开速通时可扫荡',
        group: '每日',
        sub: 'Buff祝福',
        routes: _routes,
        // 功能解锁（`FunctionOpen` 行 `btn_fls`，7 级解锁）。
        functionOpenName: 'btn_fls',
        // 服务端发的是 buff + 未知掉落，事前不可知 → 靠公共漏斗兜底；
        // 真正的保护在「结算失败即停手」（见 run）。
        bagRewards: const BagRewards.deferred(),
        // 可执行后缀（`剩余免费 N/M 次`）、已完成文案（`今日免费已用满`）由门槛规则给。
        statusCopy: const TaskStatusCopy(done: '今日次数已用尽'),
        params: const <TaskParam>[],
        paramsFor: (ctx) => fuLuShouParams(ctx, levelIndex),
        // 不挂「打图配置」：本关是固定关卡、没有选图键，执行细节（时长/抖动/道具…）
        // 统一走「高级 → 刷图设置」，弹窗里再放一套就是重复（用户 2026-11-05）。
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final p = ctx.params;
    // 战斗分**不再从参数读**：每轮各自内置随机 110~130（见 [fuLuShouRollScore]）。
    // 「优先速通」是任务参数（用户明确要求，不是设置项）：默认开。
    final sweepFirst = p['sweepFirst'] != false;

    final allMids = fuLuShouMids(ctx.tables?.call('Common'));
    if (allMids == null) return const TaskResult.fail('缺 Common.fulushou 配置（读不到三关 mid）');
    if (levelIndex < 0 || levelIndex >= allMids.length) {
      return TaskResult.fail('福禄寿：配置里没有第 ${levelIndex + 1} 关');
    }
    // 本任务**只跑自己那一关**：下面沿用「多关循环」的写法，这里退化成单关。
    final mids = <int>[allMids[levelIndex]];
    final dun = ctx.tables?.call('Dungeon');
    if (dun is! Map) return const TaskResult.fail('缺 Dungeon 配置表');

    ctx.quietGains = true; // 每轮结算行自带本轮的获得物
    final vipLevel = ctx.daily?.vipLevel ?? 0;
    final vipSweep = fuLuShouVipSweep(ctx.tables?.call('VIP'), vipLevel);
    final rng = ctx.rng;
    final intervalSec = asInt(p['intervalSec'], orElse: 1).clamp(0, 3600);

    // **先算总量**（进度条分母）：每关 `上限 − 已用`，再按「刷图次数」参数收上限
    // （用户 2026-10-18：默认 = 今天还剩的免费次数，参数把它作为可调上限）。
    final wantTimes = asInt(p['times'], orElse: 0);
    var plannedTotal = 0;
    final roundsOf = <int, int>{};
    for (final mid in mids) {
      final row = fuLuShouDungeonRow(dun, mid);
      final free = row == null ? 0 : fuLuShouFreeMax(row, vipLevel);
      final used = ctx.daily?.dungeonDaily?[mid] ?? 0;
      var rounds = free - used;
      if (rounds < 0) rounds = 0;
      if (wantTimes > 0 && wantTimes < rounds) rounds = wantTimes;
      roundsOf[mid] = rounds;
      plannedTotal += rounds;
    }
    if (plannedTotal <= 0) {
      return const TaskResult.ok('今日免费次数已用完，无可执行轮次');
    }

    var done = 0;
    var failed = 0;
    var whiteLoss = 0; // create 成功但 finish 失败 = 次数已白扣
    var stopAll = false;

    for (final mid in mids) {
      if (stopAll) break;
      if (ctx.aborted) break;
      final rounds = roundsOf[mid] ?? 0;
      if (rounds <= 0) continue;
      final row = fuLuShouDungeonRow(dun, mid);
      if (row == null) continue;
      final name = '${row['name'] ?? mid}';
      // 速通开关：VIP 有速通权限 + 优先速通参数；被服务端拒一次就转挑战、不再扫荡。
      var sweepMode = sweepFirst && vipSweep > 0;
      // 本关 `passNum`：第一次取存档，之后每成功一次用回包里的新值（见 [sweepPassNumOf]）。
      var passNum = ctx.daily?.passedLevels?[mid] ?? 0;

      for (var i = 0; i < rounds; i++) {
        if (ctx.aborted) {
          ctx.log.debug('task', '福禄寿：环境不满足（${ctx.abortReason}），停止后续');
          break;
        }
        // **停止的唯一检查点**：这一关的这一轮跑完，下一轮不再开。
        if (ctx.stopBeforeNextRound('福禄寿·$name', done: i, total: rounds)) break;
        // 「刷图间隔」：第一轮不等，之后每轮开打前等一下（模拟真人节奏、避开频繁请求）。
        // 速通（扫荡）不进图，两轮紧挨着发 → 用**扫荡下限**；挑战分支仍用原间隔。
        if (i > 0) {
          final gapSec =
              sweepMode ? effectiveIntervalSec(intervalSec, sweep: true) : intervalSec;
          if (gapSec > 0) await ctx.wait(Duration(seconds: gapSec));
        }
        // ① 速通
        if (sweepMode) {
          // 「进行中」行：同一 id **原地刷新**（唯一进度通道，见 `core/progress_bar.dart`）。
          _tick(ctx, done, plannedTotal, '速通中');
          // **跨任务的扫荡节奏**：福星扫完马上发禄星第一发 = 零间隔 → 被服务端当重复请求。
          // 只有本关**第一轮**需要补；第 2 轮起上面已按 `effectiveIntervalSec(…, sweep: true)`
          // 等过 ≥ 3 秒（与 [kSweepGap] 同值），再补就是白等。
          if (i == 0) await sweepPacer.wait(ctx);
          final swp = await requestWithBusyRetry(
            ctx,
            _routeSweep,
            <String, Object?>{'mid': mid, 'passNum': passNum},
          );
          // 包已经出去了 → 记时刻，下一发（包括下一个任务）从这里起算。
          sweepPacer.markSent(sweepPacer.now());
          final swErr = swp == null ? '无回包' : serverError(swp);
          if (swErr == null) {
            passNum = sweepPassNumOf(swp, passNum + 1);
            done++;
            // 本轮只刷瞬时行（获得由结果行统一报）。
            _done(ctx, done, plannedTotal, phase: '速通完成');
            continue;
          }
          // **按错误性质分流**（bug#2）：限流 = 环境条件，**不代表没解锁速通** ——
          // 不能因为它把速通永久降级成挑战（挑战要等 45±15 秒、还真实扣次数）。
          // 退避重试已经在 [requestWithBusyRetry] 里做过 3 次，这一轮就按「未完成」放过，
          // 下一轮重新试速通。
          if (isThrottled(swp)) {
            ctx.log.debug('task', '$name 速通被限流（$swErr）→ 等一下重试（本轮跳过，不转挑战）');
            continue;
          }
          // 非限流错误（「无法速通」「未解锁」「未通关」…）= 本周真没解锁：
          // **被拒如实记日志，不瞎循环**。服务端在速通被拒时**不扣次数**，
          // 所以改成挑战（create+finish）去解锁本周，而不是停手。
          ctx.log.warn('task', '$name 速通被拒（$swErr）→ 改走挑战（本周可能未解锁速通）');
          sweepMode = false;
        }
        // ② 挑战
        _tick(ctx, done, plannedTotal, '挑战中');
        final myRand = (rng.nextDouble() * 10000).ceil();
        final created = await safeRequest(
          ctx,
          _routeCreate,
          // `costGem` 与官方 CreateBattleServerCmd.as:152-156 同构（免费副本 → 0）。
          <String, Object?>{'mid': mid, 'costGem': 0, 'rnd': myRand},
        );
        final crErr = created == null ? '无回包' : serverError(created);
        if (crErr != null) {
          // 进本就被拒 = 一次都没消耗，停本关后续轮次（不白扣）。
          failed++;
          ctx.log.debug('task', '$name 第 ${i + 1}/$rounds 轮 进本被拒（$crErr），停止本关后续');
          _done(ctx, done, plannedTotal, phase: '进本被拒');
          break;
        }
        final serverRnd = created is Map ? asInt(created['rnd'], orElse: 0) : 0;
        // **进图（挑战）才有这一等**：从进本到结算耗「进图时长 ± 抖动」，每轮抽一次
        // （**本任务的参数，每个方案各存一份**；缺键 → 默认档，见 [kFuLuShouFightSec]）。
        // 速通（扫荡）不进图 → 那个分支不等待。
        final fSec = asInt(p['clearSec'], orElse: kFuLuShouFightSec);
        final fJit = asInt(p['jitterSec'], orElse: kFuLuShouFightJitter);
        final fightSec = fightSleepSeconds(fSec, fJit, rng.nextDouble());
        // 这一局的「道具消耗」：按时间线在关卡内到点用药、再等完剩下的
        // （与刷图**同一套语义**，见 `dungeon_run_sim.dart::runConsumptionsDuring`）。
        if (fightSec > 0) {
          await runConsumptionsDuring(
            ctx,
            consumptionsForTarget(consumptionsOf(p['consumptions']), '1'),
            fightSec,
            rng,
            mid: mid,
            label: kFuLuShouTitles[levelIndex],
            done: done,
            rounds: plannedTotal,
            phase: '挑战中',
          );
        }
        // 战斗分**每轮独立取一次**（本地不配置）：110~130 随机，稳过 100 分解锁门槛。
        final sceneBuffScore = fuLuShouRollScore(rng);
        final fin = await safeRequest(ctx, _routeFinish, <String, Object?>{
          'win': 1,
          'rnd': serverRnd ^ myRand,
          // 星级口径：**不算星** —— 星级是服务端在通关后下发的，我们只报固定的 `star: 3`、
          // 不带 `starInfo`（真服口径见 `ref/zm5-assistant/main_farm.py:110-113`）。
          'star': 3,
          'sceneBuffScore': sceneBuffScore,
          // 最高连击：结算包九字段里有，且是**客户端本地计数** → 由用户配（默认 100±50）。
          'maxCombo': jitteredStat(
            asInt(p['maxCombo'], orElse: kDungeonMaxCombo),
            asInt(p['maxComboJitter'], orElse: kDungeonMaxComboJitter),
            rng.nextDouble(),
          ),
          'killMonsterCnt': 0,
          'useMagicWeaponCnt': 0,
          // Boss卡（妖王卡）：与回元露同占道具栏那两格，**两道闸**都过才报。
          // 福禄寿三关 `canTakeMonsterCard=0` → 恒 0（用户 2026-10-18 实测用不了妖王帖）。
          'useBossCardCnt': dungeonBossCardUsable(ctx.tables, mid)
              ? jitteredStat(
                  asInt(p['useBossCardCnt'], orElse: kDungeonBossCardCnt),
                  asInt(p['useBossCardCntJitter'],
                      orElse: kDungeonBossCardCntJitter),
                  rng.nextDouble(),
                )
              : 0,
        });
        final finErr = fin == null ? '无回包' : serverError(fin);
        if (finErr == null) {
          // 挑战成功同样让 `passNum` +1；回包带了新值就以回包为准。
          passNum = sweepPassNumOf(fin, passNum + 1);
          done++;
          // 本轮只刷瞬时行（获得由结果行统一报）。
          _done(ctx, done, plannedTotal, phase: '挑战完成');
          // 挑战成功 = 本周已打满 → 若还开着优先速通，后续轮可以扫荡了。
          if (sweepFirst && vipSweep > 0) sweepMode = true;
        } else {
          // **这一轮的次数已在 create 时白扣** —— 再开下一轮只是再白扣，立即停手。
          whiteLoss++;
          ctx.log.debug('task',
              '$name 第 ${i + 1} 轮结算失败（$finErr），本轮次数已用，停止后续');
          _done(ctx, done, plannedTotal, phase: '结算失败');
          stopAll = true;
          break;
        }
      }
    }

    // **整趟只收尾这一次**：删掉瞬时行，结果由引擎那一条结果行统一报。
    ctx.finishProgress();
    // 「获得」只在**结果行**报一次（引擎的 ✅ / ❌ 行）；瞬时行收尾时直接删掉。
    final got = ctx.gainedSummary;
    final gainTail = got == null ? '' : ' · 领取 $got';

    if (ctx.aborted) {
      return TaskResult.fail(
          '已中止（${ctx.abortReason}）：$done/$plannedTotal 轮，$whiteLoss 次未结算');
    }
    // **结果按自己的计数判**：速通被拒是「本周未解锁」的正常探测（会落进 `ctx.failures`），
    // 只要改走挑战成功了，就不该把整个任务报成失败。
    if (whiteLoss == 0 && failed == 0) {
      return TaskResult.ok('福禄寿 $done/$plannedTotal 轮$gainTail');
    }
    if (whiteLoss > 0) {
      return TaskResult.fail(
          '福禄寿 $done/$plannedTotal 轮，$whiteLoss 次未结算$gainTail');
    }
    return TaskResult.fail('福禄寿 成功 $done/$plannedTotal 轮，进本被拒 $failed 次$gainTail');
  }

  /// 刷新「进行中」那一行（**唯一进度通道**：同一 id 原地刷新，不新起条）。
  ///
  /// 与 `climb_high.dart` 同构：条的比例 = `已完成 / 总量`，阶段词说明**正在干什么**。
  void _tick(TaskContext ctx, int done, int total, String phase) {
    ctx.progress(
      label: kFuLuShouTitles[levelIndex],
      done: done,
      total: total,
      phase: phase,
      fraction: total > 0 ? done / total : null,
    );
  }

  /// 本轮**只刷那条瞬时行**（不进历史、不占行）—— 阶段词说明本轮干成了什么。
  ///
  /// 整趟只在 `run()` 结束时删掉瞬时行，结果由引擎那一条结果行统一报。
  void _done(TaskContext ctx, int done, int total, {String? phase}) {
    ctx.progress(
      label: kFuLuShouTitles[levelIndex],
      done: done,
      total: total,
      phase: phase,
      fraction: total > 0 ? done / total : null,
    );
  }
}

// ---------------------------------------------------------------------------
// 配置读取（**不硬编码 mid / 上限**）
// ---------------------------------------------------------------------------

/// 三关 mid，从 `Common` 表的 `fulushou` 字段读（`"200101;200201;200301"`）。
///
/// `Common` 是**单行表**（键 `1`）→ 扫行取带 `fulushou` 的那一行。读不到 → null。
List<int>? fuLuShouMids(Object? common) {
  if (common is! Map) return null;
  Object? raw;
  for (final v in common.values) {
    if (v is Map && v['fulushou'] != null) {
      raw = v['fulushou'];
      break;
    }
  }
  if (raw == null) return null;
  final out = <int>[];
  for (final part in '$raw'.split(';')) {
    final id = int.tryParse(part.trim());
    if (id != null && id > 0) out.add(id);
  }
  return out.isEmpty ? null : out;
}

/// 取 `Dungeon` 里 `id == mid` 的行（表可能是 Map 或 List）；找不到 → null。
Map<Object?, Object?>? fuLuShouDungeonRow(Object? dungeon, int mid) {
  if (dungeon is! Map) return null;
  for (final v in dungeon.values) {
    if (v is Map && asInt(v['id']) == mid) return v.cast<Object?, Object?>();
  }
  return null;
}

/// `Dungeon[mid].vipCountMax`（VIP0..8 的**下标串**）→ 第 [vipLevel] 档的值。
///
/// 复刻官方 `VipModelManager.getCountByLevel`：`Number(param1.split(";")[vipLevel])`；
/// `"-1"`（无该项）或越界 → 0。
int fuLuShouVipCountByLevel(Object? raw, int vipLevel) {
  if (raw is! String) return 0;
  if (raw == '-1') return 0;
  final parts = raw.split(';');
  if (vipLevel < 0 || vipLevel >= parts.length) return 0;
  final v = parts[vipLevel].trim();
  return int.tryParse(v) ?? 0;
}

/// 单关今日免费次数上限 = `dailyCountMax + vipCountMax[vipLevel]`（官方公式）。
int fuLuShouFreeMax(Map<Object?, Object?> row, int vipLevel) =>
    asInt(row['dailyCountMax']) +
    fuLuShouVipCountByLevel(row['vipCountMax'], vipLevel);

/// `VIP[等级].flsSweep`（>0 才有速通入口，`FuLuShouModule.as:134`）。读不到 → 0。
int fuLuShouVipSweep(Object? vipTable, int vipLevel) {
  if (vipTable is! Map) return 0;
  final row = vipTable['$vipLevel'] ?? vipTable[vipLevel];
  return row is Map ? asInt(row['flsSweep']) : 0;
}

/// 速通回包里 `buffs`/`buffId` 的 buff 件数（日志用）；认不出 → 0。
int fuLuShouBuffCount(Object? resp) {
  if (resp is! Map) return 0;
  final buffs = resp['buffs'];
  if (buffs is List) return buffs.length;
  if (buffs is Map) return buffs.length;
  return 0;
}

/// **单关**今日免费剩余 / 上限（任务与状态规则共用这一处算法，`ctx.daily` 缺 → null）。
///
/// [levelIndex] = 该关在 `Common.fulushou` 串里的下标（0=福 / 1=禄 / 2=寿）。
/// 关行读不到 / 下标越界 → null（**不猜**，规则就不表态）。
({int remaining, int total, int used})? fuLuShouLevelState(
  DailyContext ctx,
  int levelIndex,
) {
  final mids = fuLuShouMids(ctx.tables?.call('Common'));
  if (mids == null || levelIndex < 0 || levelIndex >= mids.length) return null;
  final dun = ctx.tables?.call('Dungeon');
  if (dun is! Map) return null;
  final mid = mids[levelIndex];
  final row = fuLuShouDungeonRow(dun, mid);
  if (row == null) return null;
  final total = fuLuShouFreeMax(row, ctx.vipLevel);
  final used = ctx.dungeonDaily?[mid] ?? 0;
  final remaining = total - used;
  return (remaining: remaining < 0 ? 0 : remaining, total: total, used: used);
}

/// 福禄寿**单关**的参数：刷图次数（默认 = `min(免费上限, 今日剩余)`）+ 优先速通 + 进图时长 / 抖动。
///
/// 「刷图次数」是任务参数（用户 2026-10-18）：默认把今天还剩的免费次数打满，可调小。
List<TaskParam> fuLuShouParams(DailyContext ctx, int levelIndex) {
  final st = fuLuShouLevelState(ctx, levelIndex);
  final timesDef = timesParamDefault(st?.total ?? 0, st?.remaining);
  // Boss 卡可不可用按**本关 mid** 判（拿不到 → 0 = 不显示）。
  final mids = fuLuShouMids(ctx.tables?.call('Common'));
  final mid = (mids != null && levelIndex >= 0 && levelIndex < mids.length)
      ? mids[levelIndex]
      : 0;
  return <TaskParam>[
    TaskParam(
      key: 'times',
      label: '次数',
      kind: TaskParamKind.int,
      def: timesDef,
      min: 1,
      max: 99,
      hint: '最多打几次（默认 = 今日剩余免费次数；受每日免费次数限制，取较小值）',
    ),
    const TaskParam(
      key: 'sweepFirst',
      label: '速通',
      shortLabel: '速通',
      shortOff: '手动速刷',
      kind: TaskParamKind.bool,
      // 只留开关（文案「速通」在框里），不再单占一列标签（用户 2026-11-12）。
      toggleOnly: true,
      def: true,
      hint: '开：本周已解锁速通就直接速通拿满；关：一律走挑战（create+finish）',
    ),
    // 战斗分**不再是参数**：本地不配置，每轮内置随机 110~130（见 [fuLuShouRollScore]）。
    // 进图时长 / 抖动是**本任务的参数**（2026-10-17 起：从设置页挪回任务弹窗，
    // 与刷图一致，**每个方案各存一份**）。仅「挑战」分支（create+finish）用得到；
    // 速通（扫荡）不进图，不等待。
    TaskParam(
      key: 'clearSec',
      label: '刷图时间',
      def: presetSecOf(ctx.preset, kFuLuShouFightSec),
      min: kFightSecMin,
      max: kFightSecMax,
      hint: '挑战时「进本 → 结算」之间在关卡里耗的秒数（速通不进图、不等待）',
    ),
    TaskParam(
      key: 'jitterSec',
      label: '时间抖动',
      def: presetJitterOf(ctx.preset, kFuLuShouFightJitter),
      min: 0,
      max: kJitterSecMax,
      advanced: true,
      hint: '实际用时在「刷图时间 ±N 秒」之间随机（0 = 每次一样长）',
    ),
    fightIntervalParam(ctx.preset),
    // 战绩（用户 2026-10-18 拍板）：福禄寿·挑战走 `finishSingleCopy` 九字段那颗，
    // 「最高连击」是客户端本地计数 → 给。**法宝不给**：这三关 `closeMagicWeapon=1`。
    const TaskParam(
      key: 'maxCombo',
      label: '最高连击',
      kind: TaskParamKind.int,
      def: kDungeonMaxCombo,
      min: 0,
      max: 1000000,
      advanced: true,
      hint: '上报的最高连击数（默认 100）',
    ),
    const TaskParam(
      key: 'maxComboJitter',
      label: '连击抖动',
      kind: TaskParamKind.int,
      def: kDungeonMaxComboJitter,
      min: 0,
      max: 1000000,
      advanced: true,
      hint: '每轮在「最高连击 ±N」内随机（0 = 固定；默认 50）',
    ),
    // Boss卡（妖王卡）：只有该关**两道闸都过**才显示（用户 2026-10-18：福禄寿实测
    // 用不了妖王帖 —— 三关 `canTakeMonsterCard=0`，所以这里实际一直不显示）。
    TaskParam(
      key: 'useBossCardCnt',
      label: 'Boss卡次数',
      kind: TaskParamKind.int,
      def: kDungeonBossCardCnt,
      min: 0,
      max: 1000000,
      advanced: true,
      visibleWhen: (v) => dungeonBossCardUsable(ctx.tables, mid),
      hint: '上报的 Boss 卡（妖王卡）使用次数（默认 2）',
    ),
    TaskParam(
      key: 'useBossCardCntJitter',
      label: 'Boss卡抖动',
      kind: TaskParamKind.int,
      def: kDungeonBossCardCntJitter,
      min: 0,
      max: 1000000,
      advanced: true,
      visibleWhen: (v) => dungeonBossCardUsable(ctx.tables, mid),
      hint: '每轮在「Boss 卡次数 ±N」内随机（0 = 固定；默认 2）',
    ),
  ];
}

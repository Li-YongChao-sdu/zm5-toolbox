import '../battle/consumption.dart';
import '../battle/drops.dart' show dropListOf;
import '../battle/item_use.dart' show kFreeResurrectRoute;
import '../core/util.dart';
import '../domain/bag.dart' show bagClassOf, sellBody;
import '../domain/dungeon_bag.dart';
import '../domain/mirror.dart';
import '../domain/rune_keep.dart' show runeCleanupPlan;
import '../domain/stock.dart' show StockScope;
import 'dungeon_modes.dart';
import 'dungeon_run_params.dart';
import 'dungeon_run_sim.dart';
import 'fight_preset.dart';
import 'gain_log.dart';
import 'revive.dart';
import 'service/fight_time.dart';
import 'task.dart';
import 'time_energy_buy.dart';

/// 镇妖塔三条路由（官方 `ServerConst.as`：`DT_TO_LAYER` / `DT_TO_BUY_COUNT` 等；
/// 这三条出自 `DTProxy.as:18-27` / `CreateBattleServerCmd.as:76-100` /
/// `CountDownProgress.as:187-208`）。
const String demonTowerSwitchRoute = 'scene.demonTowerHandler.switchToLayer';
const String demonTowerBeginRoute = 'scene.demonTowerHandler.beginChallenge';
const String demonTowerEndRoute = 'scene.demonTowerHandler.endChallenge';

/// 塔内掉落**逐件领取**：`scene.demonTowerHandler.getReward {index}`。
///
/// `endChallenge` 回包的 `give` 只是「这局在地图里掉出了什么」，**还没进背包**；
/// 官方的倒计时副本（含镇妖塔）走 `PickUpDropItemCmd.as:151-162`：
/// `countdownMode > 0` → `requestRuneSync {index: dropIndex}` →
/// `SyncRuneDropCmd.as:42-47` 发 `scene.demonTowerHandler.getReward`，
/// 这个回包里的 `give` 才是真正到手的东西。不发 = 一件也拿不到。
const String demonTowerRewardRoute = 'scene.demonTowerHandler.getReward';

/// 关卡内「道具消耗」两条路由（与刷图同一套，`battle/item_use.dart`）：
/// 回元露走 `useItem`、还魂丹走 `resurrect`。
const String demonTowerUseItemRoute = 'scene.itemHandler.useItem';
const String demonTowerResurrectRoute = 'scene.copyHandler.resurrect';

/// `DungeonTower.mode` 的八种：**打死目标才算赢**的四类各配一项时长，
/// **倒计时走完才算赢**的四类也各配一项（默认 = 该模式在表里的最长倒计时）。
const String kDemonTowerSurvivalMode = '生存战';
const String kDemonTowerLimitedMode = '限时战';
const String kDemonTowerBossMode = '妖王战';
const String kDemonTowerChaseMode = '追击战';
const String kDemonTowerMirrorMode = '镜像战';
const String kDemonTowerMechanismMode = '机关战';
const String kDemonTowerGuardMode = '守卫战';
const String kDemonTowerEnvMode = '环境战';

/// 四类「打死目标才算赢」的房间的默认用时（秒）。
///
/// 用户 2026-10-20 拍板：限时 / 追击 / 镜像各 10 秒，最终 boss（妖王战）20 秒；
/// **不设「0 = 用房间倒计时」的哨兵值** —— 这几项就是实际等待时长。
const int kDemonTowerLimitedSec = 10;
const int kDemonTowerChaseSec = 10;
const int kDemonTowerMirrorSec = 10;
const int kDemonTowerFinalBossSec = 20;

/// 「机关 / 生存 / 守卫 / 环境战」这类**倒计时走完才算赢**的房间，默认等多久：
/// 每一类取自己在 `DungeonTower.countdown` 里的**最大**值
/// （[demonTowerCountdownMaxOfMode]）—— 取最大 = 不会早于房间时钟报赢。
/// 读不到表时才用这个兜底值。
const int kDemonTowerCountdownFallback = 60;

/// **镇妖塔**（模块 `demonTower`，官方名见 `CreateGmCmd.as` 第 64 项）。
///
/// 官方机制（2026-10-18 从反编译源码 + test 号真服探针挖出）：
/// * 打开面板先问本层：`scene.demonTowerHandler.switchToLayer {layer}` →
///   回包 `demonTower = {count, cur: {layer, index, towerIds}}`
///   （`DTProxy.as:18-27` 的 `getInfo`；`DTManager.initData` 解析，`DTManager.as:42-75`）。
/// * **一层 = 5 座塔**（4 座从 `DemonTowerChallenge[layer].towerId_0` 随机 + 1 座固定
///   `towerId_4`，`TowerModelManager.as:111-132`）—— 服务端在 `switchToLayer` 回包里
///   直接给出这 5 个 `towerIds`（**每次打开重新随机**，真服探针两次回包不同）。
///   所以「随机到哪个用哪个」是**服务端定**的，我们照它给的顺序打。
/// * 每座塔有自己的配置：`DungeonTower[towerId] = {dungeonID, countdown, mode, ...}`
///   （`DungeonTowerConfigVO`；`DungeonTowerProxy.getConfigById`）。**`countdown` 就是
///   这座塔的关卡倒计时（秒）** → 我们把它当**默认刷图时间**（用户要求：
///   每关专门配置、随机到哪个采用哪个）。
/// * 战斗链：`scene.demonTowerHandler.beginChallenge {type: 0}`（`CreateBattleServerCmd.as:76-100`，
///   `type` = 面板 tab 下标，日常=0）→ 打完 → `scene.demonTowerHandler.endChallenge
///   {win, maxCombo, killMonsterCnt, useMagicWeaponCnt}`（`CountDownProgress.as:187-208`
///   倒计时归零即 `win:1`）。**不是**单人副本链。
/// * **结算后还要逐件领掉落**：`endChallenge.give` 是地图里掉出来的清单，必须再按
///   `dropIndex` 发 `scene.demonTowerHandler.getReward {index}` 才真正到手
///   （`PickUpDropItemCmd.as:151-162`）。少这一步 = 通关了但背包里什么也没有。
/// * 次数：`info.demonTower.count` = **剩余挑战轮数**（一轮 = 一局 = 5 张图；
///   上限 `Common.demonTowerChallengeNumMax`=5、每日 `demonTowerChallengeNumDaily`=1，
///   见 `docs/mech/system.md`）。**5 张图是一个完整关卡**：游戏里显示的
///   `151~155 层`就是我们叫的「第 16 层」（`DTManager.as:54-66`：
///   `(layer-1)*10 + index + 1`，`index` 0~4 = 本局打到第几座塔）；
///   5 座全打完才算通关这一层，才会解锁下一层（用户 2026-11-08 机制说明）。
/// * **不能跳层**（2026-11-08 真服实测更正 11-07 的旧结论）：`switchToLayer {layer}`
///   的 `layer` 大于「历史最高层」时，服务端直接回
///   `500 无法切换到该层,大于历史最高层`，**一次都不扣**（日志
///   `tmp/zm5_log_20261108_175724.txt` 17:00 / 17:54 / 17:57 三次复现）。
///   「历史最高层」的**官方口径 = `bestRecord.layer`**：`DTManager.as:63`
///   `maxId = bestRecord.layer`（无 `bestRecord` 时 `maxId` 默认 1，`:14`），
///   `DTMoveView.as:112` 用 `maxId == currId` 控制「前往下一层」按钮能不能点。
///   `cur.layer` 只是当前所在层（恒 ≤ 上限），取两者较大同样安全。
///   ⇒ **起始层**只能取「战力够 ∩ 已解锁」里的最高层；**只看战力必被拒**。
/// * **一趟之内自动往上爬**（用户 2026-11-08 拍板，无开关）：每完整打完一局
///   = 通关一层 = 解锁下一层，所以第 N 轮的层 = `min(战力可达最高层, 起始层 + 已完成局数)`。
///   爬到战力天花板就一直刷那一层 —— 更高层奖励更好，唯一目标是刷能刷的最高层。
/// * 战力门槛：`DemonTowerChallenge[layer].needPower` —— 客户端本地判
///   （`DemonTowerModule.as:117-120` 的 `hasFight`：`当前战力 > needPower`）；
///   ⚠️ 真服探针实测**服务端也卡**（test 号 41525 战力 → `beginChallenge` 回
///   `500 战力不足,无法挑战`，且**不扣次数**）。
///
/// **一轮 = 固定 5 张图**（前 4 随机 + 第 5 张固定 boss）。`count` 是**剩余轮数**，
/// 第 1 张 `beginChallenge` 扣 1 次，后面 4 张不再扣；下一轮重新取新的 5 张。
///
/// 时间：八种模式各有一项独立配置。**打死目标才算赢**的四类：限时战（中间 boss）/
/// 追击战（中间 boss）/ 镜像战 / 妖王战（最终 boss）；**倒计时走完才算赢**的四类：
/// 机关战 / 生存战 / 守卫战 / 环境战 —— 这四项的默认值 = 该模式在表里的最长
/// `DungeonTower.countdown`，老方案没有这些键时仍按各图自己的倒计时走。
/// 法宝是独立配置（`endChallenge.useMagicWeaponCnt`），不是道具。
class DemonTowerTask implements Task {
  const DemonTowerTask();

  @override
  TaskInfo get info => TaskInfo(
        type: 'demon_tower',
        title: '镇妖塔',
        // 用户 2026-10-18：不要问号提示。
        description: '',
        group: '副本',
        sub: '其他',
        routes: const <String>[
          demonTowerSwitchRoute,
          demonTowerBeginRoute,
          demonTowerEndRoute,
          demonTowerRewardRoute,
          demonTowerUseItemRoute,
          demonTowerResurrectRoute,
          kFreeResurrectRoute,
          // 「出售弱符魂」开关：每轮跑完清一次符魂包。
          'scene.itemHandler.sellObject',
          // 「时光能量换次数」：免费轮数用完后用时光能量接着换。
          kBuyDemonTowerCntRoute,
        ],
        // 掉落 = `endChallenge.give` 再逐件 `getReward`。**"事前不可知"是错的**
        // （2026-10-31 核正）：`DemonTowerChallenge[layer].towerDropId` 就是这一层
        // 5 座塔各自的掉落组（分号分 5 段），查 `Drop` 表就能算最坏占格
        // （`domain/dungeon_bag.dart::towerRoundCellsOf`）。这里仍是 `deferred`
        // 因为**发什么**由服务端抽、我们只算得出**上界**；背包判定另走前置闸。
        bagRewards: BagRewards.deferred(),
        // 功能解锁（`FunctionOpen` 行 `demonTower`：1 级 + 需通关「紫微宫」）。
        functionOpenName: 'demonTower',
        params: const <TaskParam>[],
        paramsFor: demonTowerParams,
        // 镇妖塔的关卡是运行时随机抽的，配置阶段没有单张图可判 —— mid = 0（判不了）。
        dungeonConfigFor: (_) => DungeonConfigSpec(
          midOf: (_) => 0,
          targetMids: (_) => const <int>[],
        ),
        statusCopy: TaskStatusCopy(),
        spendScope: StockScope.bag,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final daily = ctx.daily;
    final count0 = daily?.demonTowerCount ?? 0;
    if (count0 <= 0) return const TaskResult.ok('镇妖塔：今日次数已用尽');

    final power = daily?.power ?? 0;
    // **起始层** = 「战力够 ∩ 已解锁」里的最高层（用户 2026-11-07 取消层数选择；
    // 2026-11-08 补回「历史最高层」封顶 —— 服务端不让跳层）。
    // 一趟之内每完整打完一局（5 座塔）= 通关一层 = 解锁下一层，下一轮自动往上爬，
    // 到战力天花板就一直刷那一层。第 N 轮的层由 [demonTowerLayerForRound] 统一算。
    // 不再读 `params['layer']` —— 旧方案里残留的这个键直接忽略，不参与任何判定。
    final startLayer =
        demonTowerTargetLayer(ctx.tables, power, daily?.demonTower);
    if (startLayer <= 0) {
      final need = demonTowerLowestNeedPower(ctx.tables);
      return TaskResult.fail(need > 0
          ? '镇妖塔：战力不足（需 ${compactWan(need)}）'
          : '镇妖塔：拿不到可挑战的层');
    }

    final want = asInt(ctx.params['times'], orElse: 0);
    // 时光能量换次数（用户 2026-11-11 / 11-12）：换几次或换满才换 ——
    // 免费轮数用完后用时光能量换一轮接着跑。
    final exchangeRow = exchangeEnabledOf(ctx.params)
        ? timeEnergyRowForType(ctx.tables, 2)
        : null;
    final exchangeTimes = exchangeTimesOf(ctx.params);
    final dailyCap = demonTowerChallengeNumMax(ctx.tables);
    var rounds = count0;
    if (exchangeRow != null) {
      if (exchangeFullOf(ctx.params)) {
        // 换满：不看挑战轮数，直接换 / 跑到每日上限。
        if (dailyCap > 0) rounds = dailyCap;
      } else {
        // 换几次：免费剩余 + 换几次，不超过每日上限（与刷图设置同一口径）。
        rounds = count0 + exchangeTimes;
        if (dailyCap > 0 && rounds > dailyCap) rounds = dailyCap;
      }
    } else if (want > 0 && want < rounds) {
      rounds = want;
    }
    if (rounds <= 0) return const TaskResult.ok('镇妖塔：今日次数已用尽');
    final attempt = exchangeRow == null
        ? null
        : TimeEnergyAttemptSource(
            ctx: ctx,
            row: exchangeRow,
            // 每轮现算实时镜像里的剩余轮数（兑换 / 结算回包都会改 `demonTower.count`）。
            freeRuns: () =>
                demonTowerFreeRemainOf(ctx.saveInfo?.call(), ctx.tables),
            mid: null,
            label: '镇妖塔',
            // 换满 = 不设上限；换几次 = 只换这么多轮。
            maxBuys: exchangeFullOf(ctx.params) ? null : exchangeTimes,
          );

    // 具体流程（轮 / 座 / 收尾）在 [_DemonTowerRun] 里：这里只做
    // 「今天能跑几轮、从第几层开始」的准备。
    return _DemonTowerRun(
      ctx: ctx,
      rounds: rounds,
      power: power,
      startLayer: startLayer,
      attempt: attempt,
    ).execute();
  }
}

/// 一轮的结局：`stop` = 外层不再继续；`direct` = 直接回给用户的结果。
typedef _RoundOutcome = ({bool stop, TaskResult? direct});

/// 一趟镇妖塔：轮 → 5 座塔 → 每轮清包，最后汇总结果。
///
/// 拆出来的原因：原 `run()` 有 350 行，准备 / 循环 / 收尾混在一起。
/// 状态留在字段里，每个方法只管一段，执行顺序与原来完全一致。
class _DemonTowerRun {
  _DemonTowerRun({
    required this.ctx,
    required this.rounds,
    required this.power,
    required this.startLayer,
    required this.attempt,
  });

  final TaskContext ctx;
  final int rounds;
  final int power;
  final int startLayer;
  final TimeEnergyAttemptSource? attempt;

  /// 每轮（5 座）跑完后清一次符魂包：卖掉比**法宝背包里**同类已镶嵌更弱的
  /// （用户 2026-11-10 / 基准口径 2026-11-18）。
  late final bool sellLowRunes = asBool(ctx.params['sellLowRunes']);

  /// 可传承给更高一档同类符魂的低阶符魂不卖（默认开，用户 2026-11-18）。
  late final bool keepInheritableRunes =
      ctx.params['keepInheritableRunes'] != false;
  late final int intervalSec =
      asInt(ctx.params['intervalSec'], orElse: 1).clamp(0, 3600);
  late final allConsumptions = consumptionsOf(ctx.params['consumptions']);
  late final rng = ctx.rng;
  late final int totalMaps = rounds * 5;

  /// 运行期层数上限：真遇到「切下一层被拒」就下调，之后一直刷这一层，
  /// 不把剩下的次数空耗掉。
  late int layerCap = demonTowerPowerCapLayer(ctx.tables, power);
  late int lastLayer = startLayer;

  var doneMaps = 0;
  var doneRounds = 0;
  var runesSold = 0;
  var runeSellFailed = 0;
  final gained = <String, int>{};
  String? lastErr;

  /// 跑完整趟并给出结果行。外层循环只在「停止 / 中止 / 服务端说不」时结束，
  /// 轮内停止点只有「一轮 5 座跑完」这一个（见 [_round]）。
  Future<TaskResult> execute() async {
    // 结算回包的 `give` **不是到手的东西**（只是地图掉落清单），所以关掉
    // 「每个回包补一行获得」—— 否则日志会先报一遍没领的，再报一遍真正领到的。
    // 整趟只在结果行报一次实领（与刷图同一口径）。
    ctx.quietGains = true;

    // **跑前背包闸**（`docs/mech/dungeon.md §6`）——镇妖塔这一条是**必须的**：
    // 塔的 152 个关卡全部 `countdownMode > 0`，官方 `getCanOpenBag()` 直接为假
    // （按钮灰化 + `ShortKey` 把快捷键也锁死），所以**里面打不开背包**，
    // 挂起等人清根本行不通，只能开打前拦。
    //
    // 预算来源（**不是拍脑袋的格数**）：`DemonTowerChallenge[layer].towerDropId`
    // 是「分号分 5 段 = 这一轮 5 座塔各自的掉落组」，查 `Drop` 表算最坏占格
    // （`towerRoundCellsOf`）。**按「一轮」而不是「总共几轮」**：一轮 = 5 座塔
    // 是**不可分割**的（第 1 座 `beginChallenge` 就把次数扣掉了，中途停 = 次数白烧、
    // 剩下几座作废、下次打开重新随机），所以只能在**轮与轮之间**判。
    // 每轮的层会变（通关一层解锁下一层），掉落占格预算按**本轮的层**算。
    for (var r = 0; r < rounds; r++) {
      if (ctx.aborted) break;
      final outcome = await _round(r);
      if (outcome.direct != null) return outcome.direct!;
      if (outcome.stop) break;
    }
    return _result();
  }

  /// 一轮：定层 → 轮边界检查（停止 / 背包 / 兑换）→ 切层 → 5 座塔。
  Future<_RoundOutcome> _round(int r) async {
    // 第 N 轮的层：起始层 + 已完整打完的局数，封顶在战力天花板。
    final layer = demonTowerLayerForRound(
      ctx.tables,
      power,
      ctx.daily?.demonTower,
      doneRounds,
      cap: layerCap,
    );
    final perRound = towerRoundCellsOf(
      ctx.tables,
      layer,
      classOf: (id) => bagClassOf(ctx.tables?.call('Prop'), id),
    );
    // **停止的唯一检查点：一轮 = 5 座塔全跑完**（用户 2026-10-30 拍板）。
    // 内层那座循环**不检查** —— 刷到一半停下会留下半轮进度，官方那边不认；
    // 5 座跑完才算这一轮结束。
    if (ctx.stopBeforeNextRound('镇妖塔', done: doneRounds, total: rounds)) {
      return (stop: true, direct: null);
    }
    // **轮边界背包闸**：塔里打不开背包，满了只能在这里停（不挂起、不空等）。
    if (perRound != null) {
      var cells = ctx.bagFree?.call();
      var blocked = cells == null ? null : dropCellsBlockReason(cells, perRound);
      // 弱符魂积在包里把入口卡死时，先清一次再判：塔里打不开背包，进了本
      // 就没法卖；开打前不卖，整轮次数就白留着（2026-11-18 实战 9 格 / 需 10 格）。
      if (blocked != null && sellLowRunes) {
        await _sellLowRunes();
        cells = ctx.bagFree?.call();
        blocked = cells == null ? null : dropCellsBlockReason(cells, perRound);
      }
      if (blocked != null) {
        final left = rounds - doneRounds;
        if (doneRounds == 0) {
          return (
            stop: true,
            direct: TaskResult.ok(
                '跳过：$blocked；镇妖塔里打不开背包，先清包再来（一次都没进本，'
                '次数与道具都没动）'),
          );
        }
        ctx.log.warn('task', '$blocked；本轮 5 座已打完，剩 $left 轮不再开');
        lastErr = '背包已满（剩 $left 轮未跑）';
        return (stop: true, direct: null);
      }
    }
    // 免费次数用完了？开着兑换就换一轮再开打（买不到 → 停下并给原因）。
    if (attempt != null) {
      final ok = await attempt!.ensure();
      if (!ok) {
        lastErr = attempt!.stopReason;
        return (stop: true, direct: null);
      }
    }
    // 每轮都重新取一次：一轮的 5 张图是独立的，不沿用上一轮。
    final sw = await _switchTo(layer);
    if (sw.error != null) {
      lastErr = sw.error;
      return (stop: true, direct: null);
    }
    lastLayer = sw.layer;
    final body = successBodyOf(sw.raw);
    final dt = body?['demonTower'];
    if (dt is! Map) {
      lastErr = '拿不到本层塔（${_errOf(body)}）';
      return (stop: true, direct: null);
    }
    final count = asInt(dt['count'], orElse: rounds);
    if (count <= 0) {
      if (doneRounds == 0) {
        return (
          stop: true,
          direct: const TaskResult.ok('镇妖塔：今日次数已用尽'),
        );
      }
      return (stop: true, direct: null);
    }
    final cur = dt['cur'];
    final towerIds = idListOf(cur is Map ? cur['towerIds'] : null);
    if (towerIds.length != 5) {
      lastErr = '本轮不是 5 张图（${towerIds.length} 张）';
      return (stop: true, direct: null);
    }
    ctx.log.debug('task',
        '镇妖塔：第 ${r + 1}/$rounds 轮，目标第 ${sw.layer} 层，塔 $towerIds');

    for (var s = 0; s < 5; s++) {
      if (!await _stage(r, s, towerIds[s])) {
        return (stop: true, direct: null);
      }
    }
    doneRounds++;
    if (sellLowRunes) await _sellLowRunes();
    return (stop: false, direct: null);
  }

  /// 切到本轮目标层。服务端拒绝「本该解锁的这一层」时，钉死上限、退回上一层
  /// 继续刷（拒绝不扣次数，真服已实测），不把剩下的次数空耗掉。
  Future<({int layer, Object? raw, String? error})> _switchTo(
      int wanted) async {
    var tryLayer = wanted;
    var raw = await ctx.request(
      demonTowerSwitchRoute,
      <String, Object?>{'layer': tryLayer},
    );
    // **先认服务端的失败包**：`successBodyOf` 对 `code != 200` 一律返回 null，
    // 直接拿它去解会丢掉服务端原话，只剩一句没信息量的「回包认不出」。
    var err = serverError(raw);
    if (err != null && tryLayer > startLayer) {
      // 上一局按机制本该解锁了这一层；真没解锁也别空耗次数：
      // 钉死上限、退回上一层继续刷（拒绝不扣次数，真服已实测）。
      layerCap = tryLayer - 1;
      ctx.log.warn('task', '第 $tryLayer 层：$err；退回第 $layerCap 层继续刷');
      tryLayer = layerCap;
      raw = await ctx.request(
        demonTowerSwitchRoute,
        <String, Object?>{'layer': tryLayer},
      );
      err = serverError(raw);
    }
    return (
      layer: tryLayer,
      raw: raw,
      error: err == null ? null : '第 $tryLayer 层：$err',
    );
  }

  /// 一座塔：等间隔 → 开打 → 倒计时内消耗 → 结算 → 逐件领掉落。
  ///
  /// 返回 false = 这一轮不再继续（原因写在 [lastErr]）。
  Future<bool> _stage(int r, int s, int tid) async {
    if (ctx.aborted) return false;
    if (s > 0 && intervalSec > 0) {
      await ctx.wait(Duration(seconds: intervalSec));
    }
    final mode = demonTowerModeOf(ctx.tables, tid);
    final did = demonTowerDungeonIdOf(ctx.tables, tid);
    // 进度行要写清**这一座是哪张图**（地图名 + 模式），不只看轮次/座号。
    final stage = demonTowerStageLabel(ctx.tables, tid);
    final sec = demonTowerStageSeconds(
      ctx.params,
      tables: ctx.tables,
      towerId: tid,
      mode: mode,
    );
    if (sec <= 0) {
      lastErr = '塔 $tid 没有倒计时配置';
      return false;
    }
    final began = await ctx.request(
      demonTowerBeginRoute,
      const <String, Object?>{'type': 0},
    );
    final bErr = serverError(began);
    if (bErr != null) {
      lastErr = bErr;
      return false;
    }
    // 按本层可能出现的具体塔过滤：只有这张塔真被抽到才执行。
    // 每张图传实际 dungeonID：倒计时关的回元露会被正确跳过；
    // 还魂丹走 resurrect，不受道具栏影响。
    await runConsumptionsDuring(
      ctx,
      consumptionsForTarget(allConsumptions, '$tid'),
      sec,
      rng,
      mid: did,
      label: '镇妖塔',
      done: doneMaps,
      rounds: totalMaps,
      phase: demonTowerStagePhase(
        roundIndex: r,
        stageIndex: s,
        stage: stage,
      ),
    );
    final magic = dungeonMagicWeaponUsable(ctx.tables, did)
        ? jitteredStat(
            asInt(ctx.params['useMagicWeaponCnt'], orElse: 1),
            asInt(ctx.params['useMagicWeaponCntJitter'], orElse: 0),
            rng.nextDouble(),
          )
        : 0;
    // 结算走**义务通道**：背包满被中止时也要发得出去，否则这一座塔
    // 次数扣了、不结算、人留在里面（W-04，同 `BattleSim` 的 `finish`）。
    final ended = await ctx.requestEssential(
      demonTowerEndRoute,
      <String, Object?>{
        'win': 1,
        // 最高连击 / 法宝次数都是客户端本地计数，随结算上报。
        'maxCombo': jitteredStat(
          asInt(ctx.params['maxCombo'], orElse: kDungeonMaxCombo),
          asInt(ctx.params['maxComboJitter'],
              orElse: kDungeonMaxComboJitter),
          rng.nextDouble(),
        ),
        'killMonsterCnt': 0,
        'useMagicWeaponCnt': magic,
      },
    );
    final eErr = serverError(ended);
    if (eErr != null) {
      lastErr = eErr;
      return false;
    }
    doneMaps++;
    // **逐件领掉落**：`endChallenge.give` 只是地图掉落清单，必须按 `dropIndex`
    // 发 `getReward` 才会真正进背包（见 [demonTowerRewardRoute]）。
    // `dropIndex` 缺省 = 数组下标（`LevelDropVo.as:54-62`），由 [dropListOf] 兜住。
    final drops = dropListOf(ended, key: 'give');
    for (final d in drops) {
      // 领奖同样走义务通道：包满时服务端会拒（`201`），但**要不要发**不该由
      // 我们的中止标记决定 —— 少发一件就是白丢一件。
      final picked = await ctx.requestEssential(
        demonTowerRewardRoute,
        <String, Object?>{'index': d.dropIndex},
      );
      final pErr = serverError(picked);
      if (pErr != null) {
        lastErr = '领取掉落失败（$pErr）';
        return false;
      }
      // 汇总**实领回包**里的 `give`（不是结算回包里那份清单）。
      for (final e in gainsOfResponseEntries(picked).entries) {
        gained[e.key] = (gained[e.key] ?? 0) + e.value;
      }
    }
    // 每座只**刷瞬时行**（整趟只在结束时定稿一次 —— 用户 2026-10-20：
    // 原来每座定稿一条，5 座 × 轮数会刷出十几行）。
    ctx.progress(
      label: '镇妖塔',
      done: doneMaps,
      total: totalMaps,
      phase: demonTowerStagePhase(
        roundIndex: r,
        stageIndex: s,
        stage: stage,
        done: true,
      ),
      fraction: totalMaps > 0 ? doneMaps / totalMaps : null,
    );
    return true;
  }

  /// 每轮跑完才算一次「清包」：符文掉落已经领进镜像，这里据此判。
  Future<void> _sellLowRunes() async {
    final plan = runeCleanupPlan(
      ctx.saveInfo?.call(),
      ctx.tables,
      keepInheritable: keepInheritableRunes,
    );
    for (final eid in plan.sellEntityIds) {
      final resp = await ctx.request(
        'scene.itemHandler.sellObject',
        sellBody('rune', <String, Object?>{'entityId': eid}, 1),
      );
      if (serverError(resp) == null) {
        runesSold++;
      } else {
        runeSellFailed++;
      }
    }
  }

  /// 整趟只收尾这一次：删掉瞬时行，结果由引擎那一条结果行统一报。
  TaskResult _result() {
    ctx.finishProgress();
    // 「获得」只在**结果行**报一次（引擎的 ✅ 行）—— 不再单独补一条 info 行。
    final gainedText = formatGains(gained, itemName: ctx.itemName);
    if (ctx.aborted) {
      return TaskResult.fail(
          '已中止（${ctx.abortReason}）：$doneRounds/$rounds 轮');
    }
    if (doneRounds == 0) {
      // 引擎的结果行本来就带「镇妖塔 · 失败：」前缀，这里只补**原因**，
      // 不再把「镇妖塔 失败」重复拼一遍。
      return TaskResult.fail(lastErr ?? '一轮都没跑完');
    }
    final tail = doneRounds < rounds ? '（有未完成的轮次）' : '';
    final gain = gainedText == null ? '' : ' · 领取 $gainedText';
    final runeText = <String>[
      if (runesSold > 0) '清理符魂 $runesSold 个',
      if (runeSellFailed > 0) '符魂出售失败 $runeSellFailed 个',
    ].join(' · ');
    final layerText = startLayer == lastLayer
        ? '第 $startLayer 层'
        : '第 $startLayer~$lastLayer 层';
    final boughtText =
        (attempt != null && attempt!.bought > 0) ? ' · 兑换次数 ${attempt!.bought} 次' : '';
    return TaskResult.ok(
        '镇妖塔 $layerText $doneRounds/$rounds 轮（$doneMaps 张）$tail$gain'
        '${runeText.isEmpty ? '' : ' · $runeText'}$boughtText');
  }
}


String _errOf(Object? sw) =>
    (sw is Map && sw['error'] != null) ? '${sw['error']}' : '回包认不出';

/// 当前层：`info.demonTower.cur.layer`；读不到 → 0（= 让服务端回当前层，
/// 官方 `DTProxy.getInfo` 在 `towerIds == null` 时就是这么发的，`DemonTowerMediator.as:37-41`）。
int demonTowerLayerOf(Object? demonTower) {
  if (demonTower is! Map) return 0;
  final cur = demonTower['cur'];
  return (cur is Map) ? asInt(cur['layer']) : 0;
}

/// 某一层的战力门槛（`DemonTowerChallenge[layer].needPower`）；读不到 → 0（不要求）。
int demonTowerNeedPower(Object? Function(String)? tables, int layer) {
  final row = _towerChallengeRow(tables, layer);
  return row == null ? 0 : asInt(row['needPower']);
}

/// 一座塔的倒计时（秒）= `DungeonTower[tid].countdown`；读不到 → 0。
int demonTowerCountdownOf(Object? Function(String)? tables, int tid) {
  final row = _towerRowOf(tables, tid);
  return row == null ? 0 : asInt(row['countdown']);
}

/// `towerId_0` / `towerId_4` 是**逗号 + 分号**混排的 id 串（也可能是 List）。
List<int> _towerIdsOf(Object? v) {
  final raw = switch (v) {
    List() => v,
    null => const <Object?>[],
    _ => <Object?>[v],
  };
  final out = <int>[];
  for (final e in raw) {
    for (final p in '$e'.split(RegExp(r'[;,]'))) {
      final n = int.tryParse(p.trim());
      if (n != null && n > 0 && !out.contains(n)) out.add(n);
    }
  }
  return out;
}

/// 某一层**可能出现的全部塔 id**（随机池 + 固定 boss）；用于配置阶段的候选。
List<int> demonTowerPossibleTowerIds(
    Object? Function(String)? tables, int layer) {
  final row = _towerChallengeRow(tables, layer);
  if (row == null) return const <int>[];
  final out = <int>[
    ..._towerIdsOf(row['towerId_0']),
    ..._towerIdsOf(row['towerId_4']),
  ];
  return out;
}

/// 某一层可能出现的塔对应的实际 `DungeonTower.dungeonID`。
List<int> demonTowerPossibleDungeonIds(
    Object? Function(String)? tables, int layer) {
  final out = <int>[];
  for (final tid in demonTowerPossibleTowerIds(tables, layer)) {
    final did = demonTowerDungeonIdOf(tables, tid);
    if (did > 0 && !out.contains(did)) out.add(did);
  }
  return out;
}

/// 一座塔的模式（`DungeonTower.mode`）；读不到 → 空串。
String demonTowerModeOf(Object? Function(String)? tables, int tid) =>
    '${_towerRowOf(tables, tid)?['mode'] ?? ''}'.trim();

/// 一座塔的实际关卡 id（`DungeonTower.dungeonID`）；读不到 → 0。
int demonTowerDungeonIdOf(Object? Function(String)? tables, int tid) =>
    asInt(_towerRowOf(tables, tid)?['dungeonID']);

/// 一座塔在进度行里怎么称呼：`地图名 模式`（如 `雷-机关-40 机关战`）。
///
/// 为什么要它：刷图行原来只有「第 1 轮 · 第 2/5 座」，看不出**这一座是哪张图**
/// （用户 2026-10-21）。名字都从表里取，不编：
/// * 地图名 = `Dungeon[DungeonTower[tid].dungeonID].name`；
/// * 模式 = `DungeonTower[tid].mode`（`DungeonTowerConfigVO`，见本文件头 61-63 行）。
///
/// 地图名查不到（表里没这行）→ 退回 `塔 <tid>`（与 [ConsumptionTarget] 的标签同口径），
/// 宁可露出 id 也不编一个假名字。
String demonTowerStageLabel(Object? Function(String)? tables, int tid) {
  final name = _dungeonNameOf(tables, demonTowerDungeonIdOf(tables, tid));
  final mode = demonTowerModeOf(tables, tid);
  return <String>[
    name.isNotEmpty ? name : '塔 $tid',
    if (mode.isNotEmpty) mode,
  ].join(' ');
}

/// 进度行的阶段词：`第 1 轮 · 第 2/5 座 · 雷-机关-40 机关战`（[done] 时尾部加 ` · 完成`）。
///
/// 一座塔固定 5 张图（见类注释），所以分母就是 5；索引由任务自己给（从 0 起）。
String demonTowerStagePhase({
  required int roundIndex,
  required int stageIndex,
  required String stage,
  bool done = false,
}) {
  final parts = <String>[
    '第 ${roundIndex + 1} 轮',
    '第 ${stageIndex + 1}/5 座',
    if (stage.isNotEmpty) stage,
  ];
  return '${parts.join(' · ')}${done ? ' · 完成' : ''}';
}

/// 本层固定 boss 的塔 id（`towerId_4` 的第一个）；读不到 → 0。
int demonTowerFixedBossId(Object? Function(String)? tables, int layer) {
  final row = _towerChallengeRow(tables, layer);
  final ids = _towerIdsOf(row?['towerId_4']);
  return ids.isEmpty ? 0 : ids.first;
}

/// 镇妖塔「使用关卡」候选 = 本层能抽到的全部塔（随机池 + 固定 boss）。
///
/// 前 4 张每轮随机；配置时选的是**本层可能出现的具体塔**，运行时只有该塔
/// 真被抽到才执行。标签带 `DungeonTower.mode` / `des` 和地图名，方便辨认。
List<ConsumptionTarget> demonTowerConsumptionTargets(
  Object? Function(String)? tables,
  int layer,
) {
  if (layer <= 0) return const <ConsumptionTarget>[];
  final fixed = demonTowerFixedBossId(tables, layer);
  return <ConsumptionTarget>[
    for (final tid in demonTowerPossibleTowerIds(tables, layer))
      ConsumptionTarget('$tid', _towerTargetLabel(tables, tid, fixed == tid)),
  ];
}

/// 多层合并的「使用关卡」候选：一趟会逐层往上爬，候选必须覆盖**全部**可能层。
/// 按塔 id 去重（多数层共用同一个塔池，不去重会把下拉菜单刷出十几条重复项）。
List<ConsumptionTarget> demonTowerConsumptionTargetsForLayers(
  Object? Function(String)? tables,
  List<int> layers,
) {
  final out = <String, ConsumptionTarget>{};
  for (final layer in layers) {
    for (final t in demonTowerConsumptionTargets(tables, layer)) {
      out.putIfAbsent(t.key, () => t);
    }
  }
  return out.values.toList();
}

String _towerTargetLabel(
  Object? Function(String)? tables,
  int tid,
  bool fixedBoss,
) {
  final row = _towerRowOf(tables, tid);
  final mode = '${row?['mode'] ?? ''}'.trim();
  final des = '${row?['des'] ?? ''}'.trim();
  final did = asInt(row?['dungeonID']);
  final name = _dungeonNameOf(tables, did);
  final parts = <String>[
    if (name.isNotEmpty) name else '塔 $tid',
    if (mode.isNotEmpty) mode,
    if (des.isNotEmpty) des,
    fixedBoss ? '固定BOSS' : '随机',
  ];
  return parts.join(' · ');
}

String _dungeonNameOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return '';
  final raw = tables?.call('Dungeon');
  final src = switch (raw) {
    Map() => raw.values,
    List() => raw,
    _ => const <Object?>[],
  };
  for (final row in src) {
    if (row is Map && asInt(row['id']) == mid) return '${row['name'] ?? ''}';
  }
  return '';
}

/// **镇妖塔「地图里有 boss」的塔 id 集合**（生成物 `DemonTowerBoss.json`）。
///
/// 判据是 TMX 刷怪点的 `manCreater.isBoss=true`，**不是**只有
/// `Dungeon.monsterID` 里的 `Monster.boss` —— 有些塔图的 boss 在
/// `Dungeon.preloadMonsterRes` 里（如 `200001` 的 `1800201`），只看 monsterID 会漏。
///
/// ⚠️ 它**不是房间类型**：生存战 80 张也全部命中（图里刷了 boss，但赢法是
/// 撑到倒计时结束）。判定时长一律按 `DungeonTower.mode`，不要用这个集合。
Set<int> demonTowerBossIds(Object? Function(String)? tables) {
  final raw = tables?.call('DemonTowerBoss');
  final v = raw is Map ? raw['towerIds'] : raw;
  return _towerIdsOf(v).toSet();
}

/// **历史最高层**：存档 `info.demonTower` 的 `cur.layer` / `bestRecord.layer` 取大；
/// 两个都读不到 → 1（新号只能打第 1 层）。
///
/// **官方口径**（`DTManager.as:42-67`，2026-11-08 核正，替代之前的抓包推断）：
/// `maxId = bestRecord.layer`（无 `bestRecord` 时 `maxId` 默认 1，`:14`），
/// `DTMoveView.as:112` 用 `maxId == currId` 判断「前往下一层」按钮能不能点。
/// `bestRecord.index` 是本局打到第几座塔（0~4；`index=4` = 5 座打完 = 通关），
/// 游戏内显示层号 = `(layer-1)*10 + index + 1`（第 16 层 = 151~155 层）。
/// `cur.layer` 只是当前所在层、恒 ≤ 上限，所以取两者较大不会越界。
///
/// 真服实测：`switchToLayer` 层号大于它 → `code=500
/// 无法切换到该层,大于历史最高层`，一次都不扣。
int demonTowerMaxUnlockedLayer(Object? demonTower) {
  var maxLayer = 0;
  if (demonTower is Map) {
    final best = demonTower['bestRecord'];
    if (best is Map) maxLayer = asInt(best['layer']);
    final cur = demonTower['cur'];
    if (cur is Map) {
      final curLayer = asInt(cur['layer']);
      if (curLayer > maxLayer) maxLayer = curLayer;
    }
  }
  return maxLayer > 0 ? maxLayer : 1;
}

/// **战力天花板**：只看 `DemonTowerChallenge[layer].needPower` 能打到的最高层，
/// **不看存档解锁进度**。爬层爬到这里就钉住（再往上服务端回 `500 战力不足`）。
int demonTowerPowerCapLayer(
  Object? Function(String)? tables,
  int power,
) {
  var cap = 0;
  for (final row in demonTowerChallengeRows(tables)) {
    final layer = asInt(row['id']);
    if (layer <= 0) continue;
    final need = asInt(row['needPower']);
    if (need > 0 && need < 268435455 && power < need) continue;
    if (layer > cap) cap = layer;
  }
  return cap;
}

/// 当前战力能打、且**存档已解锁**的全部层，层号升序。
///
/// 两道闸：**战力**（`DemonTowerChallenge[layer].needPower`，服务端也卡
/// `500 战力不足`）+ **历史最高层**（[demonTowerMaxUnlockedLayer]，服务端卡
/// `500 无法切换到该层,大于历史最高层`）。少任何一道都会在真服上被拒。
List<int> demonTowerAllowedLayers(
  Object? Function(String)? tables,
  int power,
  Object? demonTower,
) {
  final rows = demonTowerChallengeRows(tables);
  if (rows.isEmpty) return const <int>[];
  final maxUnlocked = demonTowerMaxUnlockedLayer(demonTower);
  final out = <int>[];
  for (final row in rows) {
    final layer = asInt(row['id']);
    if (layer <= 0 || layer > maxUnlocked) continue;
    final need = asInt(row['needPower']);
    if (need > 0 && need < 268435455 && power < need) continue;
    out.add(layer);
  }
  return out;
}

/// **起始层**：「战力够 ∩ 已解锁」里的最高层；一层都打不了 → 0。
///
/// 2026-11-07 用户拍板：**取消层数选择**，层数由程序自动定；
/// 2026-11-08 更正：自动定层必须把「历史最高层」算进去（服务端不让跳层）。
/// 判定规则 / 执行 / 参数 / 道具候选**全用这一个函数**，不会再各算各的。
int demonTowerTargetLayer(
  Object? Function(String)? tables,
  int power,
  Object? demonTower,
) {
  final allowed = demonTowerAllowedLayers(tables, power, demonTower);
  return allowed.isEmpty ? 0 : allowed.last;
}

/// **第 N 轮该打哪层**（`doneRounds` = 这一趟已经**完整打完**的局数）。
///
/// 机制（用户 2026-11-08）：**一局 = 5 座塔 = 一个完整关卡**，5 座全打完才算
/// 通关这一层、才解锁下一层。所以每完成一局就往上 +1；到 [demonTowerPowerCapLayer]
/// 钉住，之后一直刷那一层 —— 更高层奖励更好，唯一目标就是刷能刷的最高层。
/// 例：战力只够第 2 层、从没打过塔、剩 5 次 → `1, 2, 2, 2, 2`。
///
/// `cap` 是运行期上限：切下一层被服务端拒时下调，退回已解锁层继续刷，不空耗次数。
int demonTowerLayerForRound(
  Object? Function(String)? tables,
  int power,
  Object? demonTower,
  int doneRounds, {
  int? cap,
}) {
  final start = demonTowerTargetLayer(tables, power, demonTower);
  if (start <= 0) return 0;
  final ceiling = cap ?? demonTowerPowerCapLayer(tables, power);
  if (ceiling <= start) return start;
  final next = start + (doneRounds < 0 ? 0 : doneRounds);
  return next < ceiling ? next : ceiling;
}

/// 这一趟可能打到的**所有层**（起始层 → 战力天花板），给道具 / 关卡候选预生成。
/// 不按剩余次数收窄：多列几层没有副作用，少列才会漏掉爬层之后才出现的塔。
List<int> demonTowerPlannedLayers(
  Object? Function(String)? tables,
  int power,
  Object? demonTower,
) {
  final start = demonTowerTargetLayer(tables, power, demonTower);
  if (start <= 0) return const <int>[];
  final cap = demonTowerPowerCapLayer(tables, power);
  if (cap < start) return <int>[start];
  return <int>[for (var l = start; l <= cap; l++) l];
}

/// 最低层的战力门槛（给「战力不足」文案用）；读不到 → 0。
int demonTowerLowestNeedPower(Object? Function(String)? tables) {
  final rows = demonTowerChallengeRows(tables);
  if (rows.isEmpty) return 0;
  return asInt(rows.first['needPower']);
}

/// 某一类倒计时房间（[mode] = 机关战 / 生存战 / 守卫战 / 环境战）在表里
/// **最长的倒计时**（秒）。
///
/// 这四类各有一项时长配置，默认值就取各自的最大值：胜利条件就是**倒计时走完**，
/// 取最大 = 永远不早于房间时钟报赢（取全局最大会让 30 秒的环境战白等 25 秒）。
/// 这一类在表里没有行 → [kDemonTowerCountdownFallback]。
int demonTowerCountdownMaxOfMode(
  Object? Function(String)? tables,
  String mode,
) {
  final raw = tables?.call('DungeonTower');
  final src = switch (raw) {
    Map() => raw.values,
    List() => raw,
    _ => const <Object?>[],
  };
  var max = 0;
  for (final v in src) {
    if (v is! Map) continue;
    if ('${v['mode'] ?? ''}' != mode) continue;
    final cd = asInt(v['countdown']);
    if (cd > max) max = cd;
  }
  return max > 0 ? max : kDemonTowerCountdownFallback;
}

/// 每张图的实际等待秒数。
///
/// * **打死目标才算赢**的四类各用一项独立配置：
///   限时战（中间 boss）→ `limitedSec`、追击战（中间 boss）→ `chaseSec`、
///   镜像战 → `mirrorSec`、妖王战（最终 boss）→ `finalBossSec`；
///   缺失或历史遗留的 0 → 用各自的默认值（10 / 10 / 10 / 20 秒），
///   **不会**回落到房间倒计时。
/// * **倒计时走完才算赢**的四类也各用一项独立配置：
///   机关战 → `mechanismSec`、生存战 → `survivalSec`、守卫战 → `guardSec`、
///   环境战 → `envSec`；缺失或 0 → 用该图 `DungeonTower.countdown`
///   （房间本身的时钟，配短就等于没打满；老方案没有这些键，行为不变）。
int demonTowerStageSeconds(
  Map<String, Object?> params, {
  required Object? Function(String)? tables,
  required int towerId,
  required String mode,
}) {
  final int sec;
  switch (mode) {
    case kDemonTowerLimitedMode:
      sec = _positiveOr(asInt(params['limitedSec']), kDemonTowerLimitedSec);
    case kDemonTowerChaseMode:
      sec = _positiveOr(asInt(params['chaseSec']), kDemonTowerChaseSec);
    case kDemonTowerMirrorMode:
      sec = _positiveOr(asInt(params['mirrorSec']), kDemonTowerMirrorSec);
    case kDemonTowerBossMode:
      sec = _positiveOr(asInt(params['finalBossSec']), kDemonTowerFinalBossSec);
    case kDemonTowerMechanismMode:
      return _countdownRoomSec(params['mechanismSec'], tables, towerId);
    case kDemonTowerSurvivalMode:
      return _countdownRoomSec(params['survivalSec'], tables, towerId);
    case kDemonTowerGuardMode:
      return _countdownRoomSec(params['guardSec'], tables, towerId);
    case kDemonTowerEnvMode:
      return _countdownRoomSec(params['envSec'], tables, towerId);
    default:
      // 表里出现新模式：仍跟这座塔的 countdown 走（不会凭空报赢）。
      return demonTowerCountdownOf(tables, towerId).clamp(0, 3600);
  }
  return sec.clamp(1, 3600);
}

/// 倒计时房间的等待秒数：配了就用配的，没配（老方案 / 手填 0）就跟塔的倒计时。
int _countdownRoomSec(
  Object? configured,
  Object? Function(String)? tables,
  int towerId,
) {
  final v = asInt(configured);
  if (v > 0) return v.clamp(1, 3600);
  return demonTowerCountdownOf(tables, towerId).clamp(0, 3600);
}

/// 配置值 <= 0（旧方案里的 0 哨兵 / 手填 0）→ 用新的默认秒数。
int _positiveOr(int v, int fallback) => v > 0 ? v : fallback;

/// 配置阶段可用的道具候选：按目标层**可能出现的所有塔图**取并集。
///
/// 镇妖塔所有塔图当前都是倒计时关 → 回元露不出现；如果未来某个图
/// `countdown=0` 且道具栏可用，它会自动进入候选。
///
/// **还魂丹始终单独补齐**：它走死亡复活线、不经过道具栏，镇妖塔几乎每张图
/// 都允许复活；不能因为图池/目标层暂时算不出来就连它一起没有。
List<String> demonTowerConsumableOptions(DailyContext ctx) {
  final ids = <String>{};
  // 还魂丹走 `resurrect` 复活线，**不看道具栏**；镇妖塔几乎每张图都允许复活。
  // 即使目标层暂时算不出来（战力/存档未就绪），也把它作为候选，不能因为
  // “图池算不出”把唯一通用的复活药一起藏掉。
  // 可用性 = 背包丹 + 免费复活剩余；判不了（背包/免费次数未知）→ 显示。
  if (reviveCandidateVisible(ctx)) {
    ids.add(kReviveItemId);
  }
  // 一趟之内会逐层往上爬，候选覆盖「起始层 → 战力天花板」的全部层，
  // 否则爬到新层之后那几座塔没有可配置的道具。
  for (final layer in demonTowerPlannedLayers(
    ctx.tables,
    ctx.power,
    ctx.demonTower,
  )) {
    for (final did in demonTowerPossibleDungeonIds(ctx.tables, layer)) {
      ids.addAll(dungeonConsumableOptions(ctx, did));
    }
  }
  return <String>[
    for (final id in kDungeonConsumables)
      if (ids.contains(id)) id,
  ];
}

/// 镇妖塔的运行参数。
///
/// 一轮 = 5 张图；`times` 是**挑战轮数**，不是塔数。
///
/// **没有「挑战层数」参数、也没有「要不要爬层」开关**（2026-11-07 / 11-08 用户
/// 两次拍板）：从「战力够 ∩ 已解锁」的最高层起步，每通关一局自动爬下一层，
/// 到战力天花板就一直刷那一层。少一个可配置项 = 少一处「配置与执行不一致」。
List<TaskParam> demonTowerParams(DailyContext ctx) {
  final cap = demonTowerChallengeNumMax(ctx.tables);
  final timesDef = timesParamDefault(cap, ctx.demonTowerCount);
  final hasExchange = timeEnergyRowForType(ctx.tables, 2) != null;
  return <TaskParam>[
    TaskParam(
      key: 'times',
      label: '次数',
      kind: TaskParamKind.int,
      def: timesDef,
      min: 1,
      max: 99,
      // 换满时轮数由每日上限决定，这一项不生效。
      disabledReason: (v) =>
          v[kExchangeFullKey] == true ? '已开启「换满」：按每日上限跑' : '',
      // 提示文案只讲规则、不拼账号数据（能打第几层在「可执行」后缀里看）。
      hint: '每轮固定 5 张图（4 张随机 + 1 张固定 boss）；默认 = 今日剩余挑战次数。'
          '固定打当前能挑战的最高层',
    ),
    TaskParam(
      key: 'limitedSec',
      label: '限时战时间',
      kind: TaskParamKind.int,
      def: presetSecOf(ctx.preset, kDemonTowerLimitedSec),
      min: 1,
      max: 3600,
      hint: '在限定时间内击败 boss 的图',
    ),
    TaskParam(
      key: 'chaseSec',
      label: '追击战时间',
      kind: TaskParamKind.int,
      def: presetSecOf(ctx.preset, kDemonTowerChaseSec),
      min: 1,
      max: 3600,
      hint: '追击并击败目标的图',
    ),
    TaskParam(
      key: 'mirrorSec',
      label: '镜像战时间',
      kind: TaskParamKind.int,
      def: presetSecOf(ctx.preset, kDemonTowerMirrorSec),
      min: 1,
      max: 3600,
      hint: '与自己的镜像对打的图',
    ),
    TaskParam(
      key: 'finalBossSec',
      label: '妖王战时间',
      kind: TaskParamKind.int,
      def: presetSecOf(ctx.preset, kDemonTowerFinalBossSec),
      min: 1,
      max: 3600,
      hint: '每层最后的妖王 boss 图',
    ),
    TaskParam(
      key: 'mechanismSec',
      label: '机关战时间',
      kind: TaskParamKind.int,
      def: presetSecOf(
        ctx.preset,
        demonTowerCountdownMaxOfMode(ctx.tables, kDemonTowerMechanismMode),
      ),
      min: 1,
      max: 3600,
      hint: '躲机关、倒计时走完才算赢的图（默认 = 机关战最长的倒计时）',
    ),
    TaskParam(
      key: 'survivalSec',
      label: '生存战时间',
      kind: TaskParamKind.int,
      def: presetSecOf(
        ctx.preset,
        demonTowerCountdownMaxOfMode(ctx.tables, kDemonTowerSurvivalMode),
      ),
      min: 1,
      max: 3600,
      hint: '活到倒计时结束才算赢的图（默认 = 生存战最长的倒计时）',
    ),
    TaskParam(
      key: 'guardSec',
      label: '守卫战时间',
      kind: TaskParamKind.int,
      def: presetSecOf(
        ctx.preset,
        demonTowerCountdownMaxOfMode(ctx.tables, kDemonTowerGuardMode),
      ),
      min: 1,
      max: 3600,
      hint: '守住目标、倒计时走完才算赢的图（默认 = 守卫战最长的倒计时）',
    ),
    TaskParam(
      key: 'envSec',
      label: '环境战时间',
      kind: TaskParamKind.int,
      def: presetSecOf(
        ctx.preset,
        demonTowerCountdownMaxOfMode(ctx.tables, kDemonTowerEnvMode),
      ),
      min: 1,
      max: 3600,
      hint: '受环境影响、倒计时走完才算赢的图（默认 = 环境战最长的倒计时）',
    ),
    fightIntervalParam(ctx.preset),
    // 战绩：镇妖塔 `endChallenge` 有 `maxCombo` / `useMagicWeaponCnt` 字段，
    // 都是客户端本地计数；法宝不是道具，独立配置。
    TaskParam(
      key: 'maxCombo',
      label: '最高连击',
      kind: TaskParamKind.int,
      def: kDungeonMaxCombo,
      min: 0,
      max: 1000000,
      advanced: true,
      hint: '上报的最高连击数（默认 100）',
    ),
    TaskParam(
      key: 'maxComboJitter',
      label: '连击抖动',
      kind: TaskParamKind.int,
      def: kDungeonMaxComboJitter,
      min: 0,
      max: 1000000,
      advanced: true,
      hint: '每座塔在「最高连击 ±N」内随机（0 = 固定；默认 50）',
    ),
    TaskParam(
      key: 'useMagicWeaponCnt',
      label: '法宝使用次数',
      kind: TaskParamKind.int,
      def: 1,
      min: 0,
      max: 1000000,
      advanced: true,
      hint: '上报的法宝使用次数（默认 1）；法宝不是道具，不受道具栏影响',
    ),
    TaskParam(
      key: 'useMagicWeaponCntJitter',
      label: '法宝抖动',
      kind: TaskParamKind.int,
      def: 0,
      min: 0,
      max: 1000000,
      advanced: true,
      hint: '每座塔在「法宝使用次数 ±N」内随机（0 = 固定；默认 0）',
    ),
    TaskParam(
      key: 'sellLowRunes',
      label: '出售弱符魂',
      kind: TaskParamKind.bool,
      def: false,
      hint: '每轮结束后卖掉符魂包里比法宝背包同类已镶嵌更弱的符魂（不比品质；'
          '锁定的、已镶嵌的不动）',
    ),
    // 只在「出售弱符魂」开启时出现（用户 2026-11-18）。
    TaskParam(
      key: 'keepInheritableRunes',
      label: '保留可传承符魂',
      kind: TaskParamKind.bool,
      def: true,
      visibleWhen: (v) => v['sellLowRunes'] == true,
      hint: '可传承给更高一档同类符魂的低阶符魂不卖（按配置表判定，'
          '例如亡灵符可传承给少阴符）',
    ),
    if (hasExchange)
      // 与「刷图设置」同一套兑换设置（用户 2026-11-12）：一行「次数 + 换满」。
      TaskParam(
        key: kExchangeTimesKey,
        label: '时光能量兑换次数',
        kind: TaskParamKind.exchange,
        def: 0,
        min: 0,
        max: 99,
        hint: '免费挑战轮数跑完后，再用时光能量多换几轮：填几就换几轮，0 = 不换；'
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
    // 道具消耗固定放最后（与刷图/活动 boss/藏宝洞/福禄寿同一口径）：
    // 它整行铺满，放中间会把后面的战绩项挤到下面。
    TaskParam(
      key: 'consumptions',
      label: '道具消耗',
      kind: TaskParamKind.consumptions,
      advanced: true,
      consumableOptionsFor: (_) => demonTowerConsumableOptions(ctx),
      // 使用关卡覆盖这一趟可能打到的全部层（会逐层往上爬），按塔 id 去重。
      consumptionTargetsFor: (_) => demonTowerConsumptionTargetsForLayers(
        ctx.tables,
        demonTowerPlannedLayers(ctx.tables, ctx.power, ctx.demonTower),
      ),
      hint: '到点在关卡内自动用道具：先选本层能抽到的具体塔，道具 = 用哪个，数量 = 用几个；'
          '时间% = 选中那张塔图自己的百分之几时用，时间抖动 = 该时点上下浮动多少，'
          '数量抖动 = 数量上下浮动多少。'
          '选中的塔只有这一轮真被抽到时才会执行。'
          '回元露是道具栏药（只有本关有道具栏时才用得上），还魂丹是死亡复活药（哪关都能用）',
    ),
  ];
}

/// 每日挑战次数上限（`Common.demonTowerChallengeNumMax`，实测 5）；读不到 → 0（判不了）。
int demonTowerChallengeNumMax(Object? Function(String)? tables) {
  final common = tables?.call('Common');
  final row = common is Map ? common['1'] : null;
  final v = row is Map ? asInt(row['demonTowerChallengeNumMax']) : 0;
  return v > 0 ? v : 0;
}

/// **实时镜像**里镇妖塔还剩几轮（`info.demonTower.count`，`DTManager.initData` 同源）。
///
/// `info == null`（没进档）/ 没有 `demonTower` 行 → null = 判不了，不据此砍轮数。
int? demonTowerFreeRemainOf(Object? info, Object? Function(String)? tables) {
  if (info is! Map) return null;
  final dt = info['demonTower'];
  if (dt is! Map || dt['count'] == null) return null;
  final count = asInt(dt['count']);
  final max = demonTowerChallengeNumMax(tables);
  if (count < 0) return 0;
  return max > 0 && count > max ? max : count;
}

/// 全部 `DemonTowerChallenge` 行，按层号升序。
List<Map<Object?, Object?>> demonTowerChallengeRows(
    Object? Function(String)? tables) {
  final t = tables?.call('DemonTowerChallenge');
  final src = switch (t) {
    Map() => t.values,
    List() => t,
    _ => const <Object?>[],
  };
  final out = <Map<Object?, Object?>>[
    for (final v in src)
      if (v is Map) v.cast<Object?, Object?>(),
  ];
  out.sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
  return out;
}

Map<Object?, Object?>? _towerChallengeRow(
    Object? Function(String)? tables, int layer) {
  if (layer <= 0) return null;
  for (final row in demonTowerChallengeRows(tables)) {
    if (asInt(row['id']) == layer) return row;
  }
  return null;
}

/// `DungeonTower[id]` 行（表可能是 Map 或 List）。
Map<Object?, Object?>? _towerRowOf(
    Object? Function(String)? tables, int tid) {
  if (tid <= 0) return null;
  final t = tables?.call('DungeonTower');
  final src = switch (t) {
    Map() => t.values,
    List() => t,
    _ => const <Object?>[],
  };
  for (final v in src) {
    if (v is Map && asInt(v['id']) == tid) {
      return v.cast<Object?, Object?>();
    }
  }
  return null;
}

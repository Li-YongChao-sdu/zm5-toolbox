import '../battle/consumption.dart' show consumptionsForTarget, consumptionsOf;
import '../battle/drops.dart' show dropListOf;
import '../battle/item_use.dart' show kResurrectRoute, kUseItemRoute;
import '../core/util.dart';
import '../domain/mirror.dart' show successBodyOf;
import '../domain/stock.dart' show StockScope;
import 'dungeon_run_params.dart'
    show dungeonConsumableOptions, jitteredStat;
import 'dungeon_run_sim.dart' show runConsumptionsDuring;
import 'fight_preset.dart';
import 'gain_log.dart';
import 'service/fight_time.dart' show fightIntervalParam;
import 'task.dart';

/// 噩梦天树王四条路由（都在 `docs/gen/ROUTES.md` 里，无需新登记）。
///
/// * 读状态 `getDungeonWingId {}` → `{code, cnt, dungeonId}`
///   （`modules/treeKing/model/TreeKingProxy.as:15-18`；面板 `TKDifficultyView.as:96-104`）；
/// * 进本 `beginDungeonWing {}` —— **空 body，不带 mid**（打哪张由服务端定）；
/// * 逐件领奖 `getDungeonWingReward {index}`；
/// * 结算 `endDungeonWing {win, maxCombo, killMonsterCnt, useMagicWeaponCnt, useBossCardCnt}`。
const String skyTreeStatusRoute = 'scene.copyHandler.getDungeonWingId';
const String skyTreeBeginRoute = 'scene.copyHandler.beginDungeonWing';
const String skyTreeRewardRoute = 'scene.copyHandler.getDungeonWingReward';
const String skyTreeEndRoute = 'scene.copyHandler.endDungeonWing';

/// 三张周轮换图 —— 判据是 `Dungeon.type == 12`（`LevelConfigVO.isNewSkyTree()`，
/// `swf/decompiled/scripts/com/wdcgame/engine/model/LevelConfigVO.as:766-769`），
/// **不是** `difficult == 2` 的噩梦 27 关族。
const List<int> kSkyTreeMids = <int>[700601, 700602, 700603];

/// 前置关：三张图 `Dungeon[7006xx].prevId == "700301"`（`天树王·金翅大鹏雕`），须已通关。
const int kSkyTreePrevMid = 700301;

/// 每周上限 2 次（`DungeonWingHelper[1].challengeNumMax = 2`；
/// 同表 `initChallengeNum=2`、`challengeNumWeek=2`）。
///
/// **为什么是常量而不是读表**：`DungeonWingHelper` **没随包**
/// （`app/assets/gameinfo/` 里没有这张表），客户端只在 C++ 侧取 `Unify.vo(1,"DungeonWingHelper")`
/// （`TKDifficultyMediator.as:36`）→ 本地读不到。次数真正以 `getDungeonWingId.cnt` 为准，
/// 这个常量只用来校验回包是否落在 0..2（超出说明服务端口径变了，不能瞎发）。
const int kSkyTreeWeeklyLimit = 2;

/// 单局的默认时长 30 秒 ± 5（用户 2026-10-22 拍板：单局就是一张图 3 个 boss，
/// 真机几十秒打完，120 太磨；不再沿用地表分组默认档 120±20）。
/// **现作参数默认值**（`skyTreeParams` 的 `stageSec` / `stageJitterSec`）。
const int kSkyTreeStageSec = 30;
const int kSkyTreeStageJitterSec = 5;

/// 「最高连击」的小基准 / 抖动：客户端本地计数（`ExitBattleServerCmd.as:100` 读
/// `_loc2_.hitComboMax`），我们没真打，给一个小值而不是死 0（每局不一样才像真人）。
const int kSkyTreeMaxCombo = 30;
const int kSkyTreeMaxComboJitter = 10;

/// 法宝 / Boss 卡次数的默认基准 / 抖动：同样是客户端本地计数
/// （`ExitBattleServerCmd.as:95-105` 的 `useMagicWeaponCnt` / `useBossCardCnt`）。
/// 默认档按**本局时长 30 秒**取（用户 2026-10-23 统一口径，与刷图 30 秒档一致）：
/// 法宝 1±0、妖王卡 0±1。
const int kSkyTreeMagicWeaponCnt = 1;
const int kSkyTreeMagicWeaponCntJitter = 0;
const int kSkyTreeBossCardCnt = 0;
const int kSkyTreeBossCardCntJitter = 1;

/// 每周免费次数上限（见 [kSkyTreeWeeklyLimit] 的出处）。
int skyTreeLimit() => kSkyTreeWeeklyLimit;

/// 这张图应有的击杀小怪数（不含宝箱怪 `8998`）。
///
/// 来源 = 参考实现的真服实测值（`ref/zm5-assistant/nightmare_sky.py:67-69` 的
/// `{700601: 3, 700602: 2, 700603: 3}`），与 `Dungeon.monsterID` 去掉宝箱怪后的只数一致
/// （700601 = `906401;906403;906404;8998` → 3；700602 = `906401;906402;8998` → 2；
/// 700603 = `906402;906403;906404;8998` → 3）。认不出的图 → 0（不编）。
int skyTreeKillCountOf(int mid) => switch (mid) {
      700601 => 3,
      700602 => 2,
      700603 => 3,
      _ => 0,
    };

/// 一局的等待秒数：`stageSec ± stageJitterSec` 内均匀抽一次（[r] ∈ [0,1)，
/// 由调用方喂 `ctx.rng`）。走现成的 [jitteredStat]，不自己写随机 ——
/// 测试给固定 [r] 就完全确定。默认档 = [kSkyTreeStageSec] ± [kSkyTreeStageJitterSec]。
int skyTreeStageSeconds(int stageSec, int jitterSec, double r) =>
    jitteredStat(stageSec, jitterSec, r).clamp(1, 3600);

/// 三张图共同的战力门槛（客户端读 `levelVo.powerMin2`，
/// `modules/treeKing/view/TKDifficultyView.as:117-122`：`passNum > 0 && 战力 >= powerMin2`
/// 才点亮「挑战」）。
///
/// 返回 0 = 表里读不到 / 全是哨兵 `268435455`（= 不要求）→ 调用方**不拦**。
/// 三张图取最大值：轮换到哪张都要打得动。
int skyTreeNeedPower(Object? Function(String)? tables) {
  var need = 0;
  for (final mid in kSkyTreeMids) {
    final row = _dungeonRowOf(tables, mid);
    if (row == null) continue;
    final v = asInt(row['powerMin2']);
    if (v <= 0 || v >= 268435455) continue;
    if (v > need) need = v;
  }
  return need;
}

/// 回包里的周次数：**必须**是 0..2 的整数；缺失 / 越界 / 认不出 → null。
///
/// 为什么卡这么死：次数是**每周**的（一周只有 2 次），发一次 `beginDungeonWing`
/// 就会扣掉一次机会。读不到确切数字时宁可停手，也不能拿玩家的次数去赌
/// （参考实现同口径：`nightmare_sky.py:14-16`「本周次数无法确认或超出免费上限，停止」）。
int? skyTreeWeeklyCntOf(Object? v) {
  final n = switch (v) {
    num() => v.toInt(),
    String() => int.tryParse(v.trim()),
    _ => null,
  };
  if (n == null || n < 0 || n > kSkyTreeWeeklyLimit) return null;
  return n;
}

/// 噩梦天树王的运行参数（用户 2026-10-22 拍板的默认值；机制照镇妖塔
/// `demon_tower.dart::demonTowerParams` 的同名字段写法）。
///
/// * 道具消耗的**使用关卡固定「本局」**：打哪张图由服务端每周抽定
///   （`beginDungeonWing` 空 body），配置阶段没有图可选 → 不提供使用关卡下拉，
///   配一次每局都生效（运行时按局铺时间线）。
/// * 道具候选照镇妖塔同一套 `dungeonConsumableOptions`；mid 传 0 =
///   三张周轮换图都可能被抽中，按「判不了就显示」的口径放行（回元露是否真能用
///   运行时按服务端实际下发的图再判，`dungeon_run_sim.dart::dungeonConsume`）。
List<TaskParam> skyTreeParams(DailyContext ctx) => <TaskParam>[
  const TaskParam(
    key: 'times',
    label: '次数',
    kind: TaskParamKind.int,
    // 每周就 2 次（`kSkyTreeWeeklyLimit`），添加时默认给满（用户 2026-11-03 三轮）。
    def: 2,
    min: 1,
    max: 2,
    hint: '打几局；每局开始前重读本周剩余次数，用尽即停',
  ),
      TaskParam(
        key: 'stageSec',
        label: '单局时长',
        kind: TaskParamKind.int,
        def: presetSecOf(ctx.preset, kSkyTreeStageSec),
        min: 1,
        max: 3600,
        hint: '一局（一张图 3 个 boss）在关卡里耗的秒数',
      ),
      TaskParam(
        key: 'stageJitterSec',
        label: '时长抖动',
        kind: TaskParamKind.int,
        def: presetJitterOf(ctx.preset, kSkyTreeStageJitterSec),
        min: 0,
        max: 600,
        hint: '每局在「单局时长 ±N」内随机（0 = 固定）',
      ),
      fightIntervalParam(ctx.preset),
      // 战绩（高级区）：镇妖塔同名字段的同款写法 —— 都是客户端本地计数，
      // 随结算上报；每局各抽一次，不每局发同一个死值。
      TaskParam(
        key: 'maxCombo',
        label: '最高连击',
        kind: TaskParamKind.int,
        def: kSkyTreeMaxCombo,
        min: 0,
        max: 1000000,
        advanced: true,
        hint: '上报的最高连击数（默认 30）',
      ),
      TaskParam(
        key: 'maxComboJitter',
        label: '连击抖动',
        kind: TaskParamKind.int,
        def: kSkyTreeMaxComboJitter,
        min: 0,
        max: 1000000,
        advanced: true,
        hint: '每局在「最高连击 ±N」内随机（0 = 固定；默认 10）',
      ),
      TaskParam(
        key: 'useMagicWeaponCnt',
        label: '法宝使用次数',
        kind: TaskParamKind.int,
        def: kSkyTreeMagicWeaponCnt,
        min: 0,
        max: 1000000,
        advanced: true,
        hint: '上报的法宝使用次数（默认 1，本局 30 秒档取 1±0）；法宝不是道具，不受道具栏影响',
      ),
      TaskParam(
        key: 'useMagicWeaponCntJitter',
        label: '法宝抖动',
        kind: TaskParamKind.int,
        def: kSkyTreeMagicWeaponCntJitter,
        min: 0,
        max: 1000000,
        advanced: true,
        hint: '每局在「法宝使用次数 ±N」内随机（0 = 固定；默认 0）',
      ),
      TaskParam(
        key: 'useBossCardCnt',
        label: 'Boss卡次数',
        kind: TaskParamKind.int,
        def: kSkyTreeBossCardCnt,
        min: 0,
        max: 1000000,
        advanced: true,
        hint: '上报的 Boss 卡使用次数（默认 0，本局 30 秒档取 0±1）；卡片与回元露同占道具栏那两格',
      ),
      TaskParam(
        key: 'useBossCardCntJitter',
        label: 'Boss卡抖动',
        kind: TaskParamKind.int,
        def: kSkyTreeBossCardCntJitter,
        min: 0,
        max: 1000000,
        advanced: true,
        hint: '每局在「Boss 卡次数 ±N」内随机（0 = 固定；默认 1）',
      ),
      TaskParam(
        key: 'killMonsterCnt',
        label: '小怪数量',
        kind: TaskParamKind.int,
        def: 0,
        min: 0,
        max: 1000000,
        advanced: true,
        hint: '上报的击杀小怪数；0 = 按本局地图自动给'
            '（噩梦盘云根 3 / 噩梦擎天茎 2 / 噩梦覆日梢 3）',
      ),
      // 道具消耗固定放最后（与刷图/镇妖塔同一口径）：整行铺满，放中间会把
      // 后面的战绩项挤到下面。使用关卡固定「本局」→ 不给使用关卡下拉。
      TaskParam(
        key: 'consumptions',
        label: '道具消耗',
        kind: TaskParamKind.consumptions,
        advanced: true,
        consumableOptionsFor: (_) => dungeonConsumableOptions(ctx, 0),
        hint: '到点在本局关卡内自动用道具：道具 = 用哪个，数量 = 用几个，'
            '时间% = 本局的百分之几时用，时间抖动 = 该时点上下浮动多少，'
            '数量抖动 = 数量上下浮动多少。'
            '使用关卡固定就是「本局」（每周打哪张由服务端定），配一次每局都生效；'
            '回元露是道具栏药（只有本关有道具栏时才用得上），还魂丹是死亡复活药（哪关都能用）',
      ),
    ];

/// **噩梦天树王**（天树王面板 tab1 `difficultyPanel`）。
///
/// 机制（反编译源码 + 参考实现交叉核对，2026-10-22）：
/// * 它不是噩梦 27 关族，而是 `Dungeon.type == 12`（`LevelConfigVO.isNewSkyTree()`）的
///   **3 张周轮换图** `700601 噩梦盘云根 / 700602 噩梦擎天茎 / 700603 噩梦覆日梢`；
///   周表 `DungeonWingHelper[1].weekDungeonId = "700602;700603;700601"`。
/// * **每周 2 次**，**打哪张由服务端定**（`beginDungeonWing` 不带 mid），`canRetry=0`。
/// * 链路：`getDungeonWingId` 读「本周剩余 + 本周关卡」→ `beginDungeonWing {}`
///   （`CreateBattleServerCmd.as:102-111`：回包 `drop` 就是这一局的掉落清单）→ 打一局 →
///   逐件 `getDungeonWingReward {index}`（`PickUpDropItemCmd.as:163-170`：`index = dropIndex`，
///   回包 `give` 才是**到手**）→ `endDungeonWing`（`ExitBattleServerCmd.as:95-105`）。
/// * **顺序不能换**：宝箱怪 `8998` 被打死那一刻服务端才把 `drop` 摊成地图掉落
///   （`EntityDeadCmd.as:331-337`：`isNewSkyTree()` 分支 `toDrop(levelInfo.drops …)`），
///   先 `end` 再领 = 抢跑。
/// * **没有翻牌**（`closeType=3`）、不走共享宝箱（`treasureShareId` 为空）、不支持扫荡；
///   三张图各只有一扇 `bId=0` 的结算门（`swf/tmx/`）⇒ 一局 = 一张图。
/// * 门槛：战力 `powerMin2 = 500000` + 前置关 `prevId = 700301`（须已通关），
///   功能解锁 = `FunctionOpen` 行 `treeKing`。
///
/// 与刷图**刻意不共用** `BattleSim` / `dungeonRunPath`：进本 body、结算字段、掉落键、
/// 领取时机全都不一样，硬套只会把两套口径搅在一起。
class SkyTreeTask implements Task {
  const SkyTreeTask();

  @override
  TaskInfo get info => TaskInfo(
        type: 'sky_tree',
        title: '噩梦天树王',
        // 用户 2026-10-18 起的口径：四态芯片说得清就不挂问号。
        description: '',
        group: '副本',
        // 放进「天树王」档位 tab（副本组的小片 = 刷图档位名 + 静态子组；
        // `dungeon_modes.dart:81` type 4 的档名就是「天树王」）。
        sub: '天树王',
        routes: const <String>[
          skyTreeStatusRoute,
          skyTreeBeginRoute,
          skyTreeRewardRoute,
          skyTreeEndRoute,
          // 道具消耗（战斗内用药）两条路由，与刷图同一套（`battle/item_use.dart`）。
          kUseItemRoute,
          kResurrectRoute,
        ],
        // 掉什么只有 `beginDungeonWing.drop` / `getDungeonWingReward.give` 才知道 → deferred。
        bagRewards: BagRewards.deferred(),
        functionOpenName: 'treeKing',
        // 参数照镇妖塔的机制给（`paramsFor` 按上下文现算；`demon_tower.dart:112` 同款）。
        params: const <TaskParam>[],
        paramsFor: skyTreeParams,
        statusCopy: const TaskStatusCopy(done: '本周次数已用尽'),
        spendScope: StockScope.bag,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    // 结算 / 领奖回包的 `give` 由本任务自己汇总成一行（`formatGains`），
    // 关掉「每个回包补一行获得」（与刷图 / 镇妖塔同一口径，STYLE §9）。
    ctx.quietGains = true;

    // 参数收口（缺键回默认值；与 `skyTreeParams` 的 def 同源防两处漂移）。
    final times =
        asInt(ctx.params['times'], orElse: 1).clamp(1, kSkyTreeWeeklyLimit);
    final stageSec = asInt(ctx.params['stageSec'], orElse: kSkyTreeStageSec);
    final stageJitter =
        asInt(ctx.params['stageJitterSec'], orElse: kSkyTreeStageJitterSec);
    final intervalSec =
        asInt(ctx.params['intervalSec'], orElse: 1).clamp(0, 3600);
    final killParam = asInt(ctx.params['killMonsterCnt'], orElse: 0);
    // 道具消耗：使用关卡固定「本局」（target 存空串 —— 配置端不给使用关卡下拉，
    // 见 [skyTreeParams]），每局同一份时间线。
    final consumptions =
        consumptionsForTarget(consumptionsOf(ctx.params['consumptions']), '');

    final rng = ctx.rng;
    final gained = <String, int>{};
    final stageNames = <String>[];
    var doneRounds = 0;
    var ranOut = false;

    // 前置步骤被拒（还没扣次数 / 或已扣但停手）→ 带上已完成局数一起报。
    TaskResult failWith(String msg) => TaskResult.fail(doneRounds == 0
        ? '噩梦天树王：$msg'
        : '噩梦天树王：$msg（已完成 $doneRounds/$times 局）');

    for (var i = 1; i <= times; i++) {
      if (ctx.aborted) break;
      // **停止的唯一检查点**：上一局（一次开打→结算）跑完，下一局不再开。
      if (ctx.stopBeforeNextRound('噩梦天树王',
          done: doneRounds, total: times)) {
        break;
      }
      // **每局都实读** `getDungeonWingId`：局与局之间剩余次数 / 本周关卡都可能变
      // （参考实现 `nightmare_sky.py` 的循环体同款）→ 校验三重照旧。
      final st = successBodyOf(
        await ctx.request(skyTreeStatusRoute, const <String, Object?>{}),
      );
      if (st == null) {
        return failWith('读不到本周次数');
      }
      final cnt = skyTreeWeeklyCntOf(st['cnt']);
      if (cnt == null) {
        // 次数读不准就**一个包都不发** —— 这里发 `begin` 有可能白扣一次周次数。
        return failWith('无法确认周次数，停止（避免浪费次数）');
      }
      if (cnt <= 0) {
        if (doneRounds == 0) {
          return const TaskResult.ok('噩梦天树王：本周次数已用尽');
        }
        // 还有局没打但次数没了 → 提前收尾（不算失败），结果里注明。
        ranOut = true;
        break;
      }
      final mid = asInt(st['dungeonId'], orElse: 0);
      if (!kSkyTreeMids.contains(mid)) {
        // 服务端说打哪张就打哪张；认不出就不猜（info 里不吐裸 id，细节走 debug）。
        ctx.log.debug('task', '噩梦天树王：未知关卡 id=$mid');
        return failWith('服务器下发的关卡认不出，已停手');
      }

      final began = successBodyOf(
        await ctx.request(skyTreeBeginRoute, const <String, Object?>{}),
      );
      if (began == null) {
        return failWith('进本被拒（本次没有开始）');
      }
      // 官方客户端不读 `beginDungeonWing` 回包的 `cnt`（`CreateBattleServerCmd.as:102-111`
      // 只看 code / drop）；这里比一次是**本地保险**：次数没按预期递减 = 这一次机会
      // 很可能已经扣掉了，再往下打只会多冒一次白扣风险（参考实现同判据，
      // `nightmare_sky.py:52-54`）。
      if (skyTreeWeeklyCntOf(began['cnt']) != cnt - 1) {
        return failWith('本周次数没有递减，本次机会可能已用掉，已停手');
      }
      // 回包 `cnt` 是**扣后**的权威值 → 就地写回进档补拉快照（同神秘商店写回
      // `mysteryShop` 的口径）：跑完芯片立刻变「剩 N 次 / 本周次数已用尽」，
      // 不用重进档。
      ctx.daily?.panel?.dungeonWing = began;

      final name = _skyTreeLevelName(ctx.tables, mid);
      final stage = name.isEmpty ? '本周关卡' : name;
      final sec = skyTreeStageSeconds(stageSec, stageJitter, rng.nextDouble());
      ctx.log.debug(
          'task', '噩梦天树王：第 $i/$times 局，本周关卡 id=$mid，打 $sec 秒');
      // 一局 = 一张图；等待期间按**道具消耗时间线**用药（没配道具就纯等待），
      // 进度行写清「第几局 · 在打哪张图」（`Dungeon.name`）。
      await runConsumptionsDuring(
        ctx,
        consumptions,
        sec,
        rng,
        mid: mid,
        label: '噩梦天树王',
        done: i - 1,
        rounds: times,
        phase: '第 $i/$times 局 · $stage',
      );

      final drops = dropListOf(began, key: 'drop');
      for (var d = 0; d < drops.length; d++) {
        // 件与件之间留 ~1 秒：官方是一捡一包（`PickUpDropItemCmd.as:163-170`），
        // 参考实现也在每件之间 sleep 1 秒（`nightmare_sky.py:59-66`）。
        if (d > 0) await ctx.wait(const Duration(seconds: 1));
        final picked = await ctx.request(
          skyTreeRewardRoute,
          <String, Object?>{'index': drops[d].dropIndex},
        );
        final err = serverError(picked);
        if (err != null) {
          return failWith('领取宝箱奖励失败（$err），本次机会可能已用掉');
        }
        _addGains(gained, picked);
      }

      final ended = await ctx.request(skyTreeEndRoute, <String, Object?>{
        // ⚠️ `win` 发 **0**，这是官方**打赢时**的载荷，不是退出路径的。
        //
        // 2026-10-22 二次核查（用户质疑「天树王既能退出也能打赢，win 是不是区分两者」）：
        // 全客户端 `endDungeonWing` **只有一个发送方** `ExitBattleServerCmd.as:95-105`，
        // `isNewSkyTree()` 分支把 `win` **硬编码 0**，而两条用户动作都汇进它：
        // * **打赢**：`MissonCompleteCmd`（结算通知，`result.win=true`）→
        //   `CommandModelManager.finishBattle(result)`（`CommandModelManager.as:903-909`）
        //   → `ExitBattleServerCmd` → 翼链分支 → win=0；
        //   胜利界面随后还会发 `getDungeonWingId` 读 `res.cnt` 显示本周剩余
        //   （`GameOverView.as:2422-2433`）—— 证明打赢走的就是这条 win=0 的链。
        // * **中途退出**：`BattleMapBase.onBackClick` →
        //   `finishBattle(new LevelResultParam(false,…))`（`BattleMapBase.as:1020`）
        //   → 同一个 `ExitBattleServerCmd` → 同一个翼链分支 → win=0。
        // ⇒ 官方**没有**任何发 `win:1` 的路径；`win` 在翼链不承载胜负语义
        //   （镇妖塔不同：它有 `CountDownProgress.as:177-208` 这个单独的胜利发送方，发 1）。
        //   参考实现 `ref/zm5-assistant/nightmare_sky.py:67-69` 发 1 是它自己的偏离
        //   （服务端接受，但不代表官方口径），且它从未核对过通关记录。
        // ⇒ 按 P0「客户端发什么我们发什么」→ 发 0。
        //   若首次实测发现 `info.dungeon[700601].passNum` 没变，再考虑改 1 并登记偏差。
        'win': 0,
        // 连击 / 法宝 / Boss 卡都是客户端本地计数，随结算上报，每局各抽一次。
        'maxCombo': jitteredStat(
          asInt(ctx.params['maxCombo'], orElse: kSkyTreeMaxCombo),
          asInt(ctx.params['maxComboJitter'], orElse: kSkyTreeMaxComboJitter),
          rng.nextDouble(),
        ),
        // 击杀数：配了就用配置值；缺省（0）按服务端下发的这张图给
        // （`Dungeon.monsterID` 去掉宝箱怪 8998 的只数）。
        'killMonsterCnt': killParam > 0 ? killParam : skyTreeKillCountOf(mid),
        'useMagicWeaponCnt': jitteredStat(
          asInt(ctx.params['useMagicWeaponCnt'], orElse: kSkyTreeMagicWeaponCnt),
          asInt(ctx.params['useMagicWeaponCntJitter'],
              orElse: kSkyTreeMagicWeaponCntJitter),
          rng.nextDouble(),
        ),
        'useBossCardCnt': jitteredStat(
          asInt(ctx.params['useBossCardCnt'], orElse: kSkyTreeBossCardCnt),
          asInt(ctx.params['useBossCardCntJitter'],
              orElse: kSkyTreeBossCardCntJitter),
          rng.nextDouble(),
        ),
      });
      final endErr = serverError(ended);
      if (endErr != null) {
        return failWith('结算被拒（$endErr），本次机会可能已用掉');
      }
      _addGains(gained, ended);

      doneRounds++;
      stageNames.add(stage);
      // 非最后一局 → 等一个间隔（节奏像真人，也躲开「请勿频繁请求」）。
      if (i < times && intervalSec > 0) {
        await ctx.wait(Duration(seconds: intervalSec));
      }
    }

    // **整趟只收尾这一次**：删掉瞬时行，结果由引擎那一条结果行统一报。
    ctx.finishProgress();
    if (ctx.aborted) {
      return TaskResult.fail(
          '已中止（${ctx.abortReason}）：$doneRounds/$times 局');
    }
    // 「获得」只在结果行报一次；认不出就不说（不编）。
    final gainsText = formatGains(gained, itemName: ctx.itemName);
    final tail = gainsText == null ? '' : ' · 领取 $gainsText';
    final ranOutNote = ranOut ? '（本周次数已用尽）' : '';
    return TaskResult.ok(
      '噩梦天树王 完成 $doneRounds/$times 局（${stageNames.join('、')}）$ranOutNote$tail',
    );
  }
}

/// 把回包里**真正到手**的 `give` 累进 [gained]。
///
/// **不认** `drop`（那是"这一局会掉什么"的清单，`STYLE.md` §9）——
/// 这也是 `begin` 回包的 `drop` 不能直接汇总的原因。
void _addGains(Map<String, int> gained, Object? resp) {
  for (final e in gainsOfResponseEntries(resp).entries) {
    gained[e.key] = (gained[e.key] ?? 0) + e.value;
  }
}

/// `Dungeon[mid].name`；查不到 / 空串 → 空串（**不编名字**，也不吐裸 id）。
String _skyTreeLevelName(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  final name = row == null ? '' : '${row['name'] ?? ''}'.trim();
  return name == 'null' ? '' : name;
}

Map<Object?, Object?>? _dungeonRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  final raw = tables?.call('Dungeon');
  final src = switch (raw) {
    Map() => raw.values,
    List() => raw,
    _ => const <Object?>[],
  };
  for (final v in src) {
    if (v is Map && asInt(v['id']) == mid) return v.cast<Object?, Object?>();
  }
  return null;
}

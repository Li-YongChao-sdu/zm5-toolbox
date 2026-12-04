import '../core/util.dart';
import 'dungeon_run_params.dart' show jitteredStat;
import 'fight_preset.dart';
import 'service/fight_time.dart' show fightIntervalParam;
import 'star_maze_priority.dart';
import 'star_maze_route.dart';
import 'task.dart';

/// 星斗幻境（官方模块 `xingdou.MazeDungeonManager` / `modules.starMaze`）。
///
/// **官方怎么跑**（反编译源码 + 2026-10-25 真服探针，见 `docs/GAME-REF.md`）：
/// * 进图先 `scene.mazeHandler.getMapData` 拿整章：
///   `{map, event, chapter, chapterPassed, pos, mazeItem, mazeBuff, posHistory,
///    createTime, serverTime, career}`；
/// * 走格 `goto {x, y}`（x = 行、y = 列；每格扣 5 体力，
///   `MazeDeploy.deleteProp = "101,5"`），回包带 `event/param/pos/give/consume`：
///   - `101` 问号 → `selectOption {index: 1..textNum}`；
///   - `201/202/203` 小怪/精英/妖王 → `enterDungeon {}` → 打一场 →
///     `finishDungeon {win, time}`；
///   - `301` 商店 → `getShopData {}` → `buy {index}`；
///   - `401` 温泉 → **没有额外请求**（`goto` 的 `give` 已加体力）；
///   - `500/501` 宝箱 → `getRewardList {}` → `chooseReward {index}`；
/// * **战斗结算之后也要 `getRewardList`**（`EnterGatewayCmd.as:206`
///   `onCompleteMazeDun`）：战斗掉落走「选一件」的界面，不是直接进包；
/// * 三章（16 / 11 / 11 行），每章最后一行是妖王；妖王通关回包带
///   `chapterPassed`，再 `nextChapter {}` 进下一章（回包 = 整章新地图）；
/// * 每周免费领奖 `getFinishRewardFree {type: 0, rewardId}`，
///   次数 = `MazeDeploy.RewardMax(3) - everyWeekSetting.rewardMazeCnt`，
///   且不超过 `mazeCnt`；最高档 = `mazeReward` 的最后一档 `5270`；
/// * **换周不自动换图**：客户端没有任何周重置逻辑，服务端在跨周后可能仍保留
///   上周的旧地图，玩家只能靠 `reset`（免费，`MazeDeploy.resetTime` = 180 秒冷却）
///   拿到本周新图（`MazeDungeonManager.as:1004-1016,1204-1213`）。
///
/// **我们的做法**（用户 2026-10-25 拍板，2026-10-31 再修订）：
/// * **一次性全局规划**（[starMazePlanRoute]），不逐格贪心、不预读奖励；
/// * 一切以服务端周计数为准（服务端省略零值，**缺字段按 0**，见
///   `GAME-REF.md` 通用坑）：已领满 3 次 → 直接成功；先领已解锁未领的；
///   额度没满才打图——图已打完（三章 chapterPassed）才 `reset` 换新图，
///   其它情况（含跨周半途、本周中途）一律按 `chapter / pos / chapterPassed`
///   **接管续跑**，不 reset；
/// * 脚下格没结算（`pos != null && status == 0`）→ 重走这一格，不跳过；
/// * 只领最高档、只走免费接口；任何异常（战斗失败 / 走不通 / 回包错 /
///   断线 / 背包满）**一次都不领**；
/// * 道具选择按内嵌优先级表（[starMazePriority]），商店按分数高低自动买；
/// * 战斗本地模拟胜利，上报 `finishDungeon {win: true, time: 20±5}` 并**真实等待**
///   同样时长（用户：点执行后等若干时间自动领完）。
///
/// **绝不发**：`getFinishRewardWithTicket`（点券档）、`resurrect`（复活）。
const String kStarMazeMapRoute = 'scene.mazeHandler.getMapData';
const String kStarMazeGotoRoute = 'scene.mazeHandler.goto';
const String kStarMazeEnterRoute = 'scene.mazeHandler.enterDungeon';
const String kStarMazeFinishRoute = 'scene.mazeHandler.finishDungeon';
const String kStarMazeRewardListRoute = 'scene.mazeHandler.getRewardList';
const String kStarMazeChooseRoute = 'scene.mazeHandler.chooseReward';
const String kStarMazeOptionRoute = 'scene.mazeHandler.selectOption';
const String kStarMazeShopRoute = 'scene.mazeHandler.getShopData';
const String kStarMazeBuyRoute = 'scene.mazeHandler.buy';
const String kStarMazeNextChapterRoute = 'scene.mazeHandler.nextChapter';
const String kStarMazeResetRoute = 'scene.mazeHandler.reset';
const String kStarMazeWeekRewardRoute = 'scene.mazeHandler.getFinishRewardFree';

/// 本任务用到的全部路由（不含 `resurrect` / `WithTicket`）。
const List<String> starMazeRoutes = <String>[
  kStarMazeMapRoute,
  kStarMazeGotoRoute,
  kStarMazeEnterRoute,
  kStarMazeFinishRoute,
  kStarMazeRewardListRoute,
  kStarMazeChooseRoute,
  kStarMazeOptionRoute,
  kStarMazeShopRoute,
  kStarMazeBuyRoute,
  kStarMazeNextChapterRoute,
  kStarMazeResetRoute,
  kStarMazeWeekRewardRoute,
];

/// 三大层（`MazeGenerate.chapter = 1..3`）。
const int kStarMazeChapters = 3;

/// 单场战斗默认时长 20 秒 ± 5（用户 2026-10-25 拍板）。
const int kStarMazeBattleSec = 20;
const int kStarMazeBattleJitterSec = 5;

/// 走格上限（防死循环）：三章 38 步 + 余量。
const int kStarMazeMaxMoves = 90;

/// `MazeDeploy` 里本任务要用的字段（唯一一行 `id = 1` 与各章 `roleLevel`）。
class StarMazeDeploy {
  const StarMazeDeploy({
    required this.rewardMax,
    required this.rewardIds,
    required this.stepCost,
    required this.initialize,
    required this.roleLevels,
    required this.resetCd,
  });

  /// 每周免费领奖上限（`RewardMax`）。
  final int rewardMax;

  /// `reset` 的冷却秒数（`MazeDeploy.resetTime` = 180）。
  final int resetCd;

  /// 三档周奖励 id（`mazeReward = "5094;5137;5270"`，最后一档最高）。
  final List<int> rewardIds;

  /// 走一格扣多少体力（`deleteProp = "101,5"`）。
  final int stepCost;

  /// 进图初始资源（`initialize = "100,100;101,100"`）—— 只用来校验回包，
  /// 真正以 `mazeItem` 为准。
  final Map<int, int> initialize;

  /// 各章**星斗大阵固定属性等级**（`roleLevel`：50 / 60 / 70）。
  ///
  /// **不是入场门槛**：官方只把它写进战斗用的 `level`
  /// （`MazeDungeonManager.as:289,1117`；`StarMazeBagView.as:83` 的提示是
  /// 「基础属性锁定为 N 级的属性」），模块开放只由 `FunctionOpen.starMaze` 决定。
  final List<int> roleLevels;

  /// 最高档奖励 id（`5270`）。
  int get topRewardId => rewardIds.isEmpty ? 0 : rewardIds.last;
}

/// 舞台配置读取：`MazeDeploy` 缺失 / 字段不合法 → null（调用方失败，不猜）。
StarMazeDeploy? starMazeDeployOf(Object? Function(String)? tables) {
  final table = tables?.call('MazeDeploy');
  if (table == null) return null;
  final rows = <int, Map<Object?, Object?>>{};
  for (var i = 1; i <= kStarMazeChapters; i++) {
    final row = starMazeRowOf(table, i);
    if (row != null) rows[i] = row;
  }
  final base = rows[1] ?? (rows.isEmpty ? null : rows.values.first);
  if (base == null) return null;
  final rewardMax = asInt(base['RewardMax']);
  final rewardIds = <int>[
    for (final s in '${base['mazeReward'] ?? ''}'.split(';'))
      if (int.tryParse(s.trim()) != null) int.parse(s.trim()),
  ];
  if (rewardMax <= 0 || rewardIds.isEmpty) return null;
  return StarMazeDeploy(
    rewardMax: rewardMax,
    rewardIds: rewardIds,
    stepCost: starMazeStepCost(base['deleteProp']),
    initialize: starMazeInitialize(base['initialize']),
    resetCd: asInt(base['resetTime']),
    roleLevels: <int>[
      for (var i = 1; i <= kStarMazeChapters; i++)
        asInt(rows[i]?['roleLevel']),
    ],
  );
}

/// 本周免费领奖额度（`everyWeekSetting` 的 `mazeCnt / rewardMazeCnt / mazeReward`）。
class StarMazeWeekly {
  const StarMazeWeekly({
    required this.mazeCnt,
    required this.rewardMazeCnt,
    required this.remaining,
    required this.stock,
  });

  /// 本周已通关的章数（`mazeCnt`）。
  final int mazeCnt;

  /// 本周已免费领取的次数（`rewardMazeCnt`）。
  final int rewardMazeCnt;

  /// 还能免费领几次 = `min(RewardMax, mazeCnt) - rewardMazeCnt`（不为负）。
  final int remaining;

  /// 最高档奖励的剩余库存（`mazeReward["5270"]`）；`null` = 回包没给。
  final int? stock;
}

/// 读周额度。服务端会整条省略 0/空值（`GAME-REF.md` 通用坑），
/// 所以**缺字段一律按 0**，不返回 null；认不出的非数字值同样按 0（asInt 容错）。
StarMazeWeekly starMazeWeeklyOf(
  Map<String, dynamic>? weekly,
  StarMazeDeploy cfg,
) {
  final w = weekly ?? const <String, dynamic>{};
  final mazeCnt = asInt(w['mazeCnt']);
  final claimed = asInt(w['rewardMazeCnt']);
  final cap = cfg.rewardMax < mazeCnt ? cfg.rewardMax : mazeCnt;
  var remaining = cap - claimed;
  if (remaining < 0) remaining = 0;
  int? stock;
  final stockRaw = w['mazeReward'];
  if (stockRaw is Map && cfg.topRewardId > 0) {
    final v = stockRaw['${cfg.topRewardId}'];
    if (v != null) stock = asInt(v);
  }
  return StarMazeWeekly(
    mazeCnt: mazeCnt,
    rewardMazeCnt: claimed,
    remaining: remaining,
    stock: stock,
  );
}

/// 单场打多久：`base ± jitter` 内均匀抽一次（走注入的 [TaskContext.rng]）。
int starMazeBattleSeconds(int base, int jitter, double r) =>
    jitteredStat(base, jitter, r).clamp(1, 3600).toInt();

/// **星斗幻境** —— 三章全通 + 领最高档周奖励（每周最多 3 次）。
class StarMazeTask implements Task {
  const StarMazeTask();

  @override
  TaskInfo get info => TaskInfo(
        type: 'star_maze',
        title: '星斗幻境',
        description: '',
        group: '副本',
        sub: '其他',
        routes: starMazeRoutes,
        // 秘宝 / 掉落全由服务端回包给（事前不可知）。
        bagRewards: BagRewards.deferred(),
        statusCopy: const TaskStatusCopy(
          ready: '三章全通领灵玉',
          done: '本周已领',
        ),
        paramsFor: starMazeParams,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => runStarMaze(ctx);
}

/// 星斗幻境的参数：单场时长 / 抖动 + 间隔。
///
/// 时长默认值走内置模板档位（[presetSecOf]）：稳如老狗 20±5、快的一批 6±3、开了 1±0。
List<TaskParam> starMazeParams(DailyContext ctx) => <TaskParam>[
  TaskParam(
    key: 'battleSec',
    label: '单场时长',
    kind: TaskParamKind.int,
    def: presetSecOf(ctx.preset, kStarMazeBattleSec),
    min: 1,
    max: 600,
    hint: '每场模拟战斗上报的秒数（本地也真实等这么久）',
  ),
  TaskParam(
    key: 'battleJitterSec',
    label: '时长抖动',
    kind: TaskParamKind.int,
    def: presetJitterOf(ctx.preset, kStarMazeBattleJitterSec),
    min: 0,
    max: 600,
    hint: '每场在「单场时长 ±N」内随机（0 = 固定）',
  ),
  fightIntervalParam(ctx.preset),
];

// ---------------------------------------------------------------------------
// 执行
// ---------------------------------------------------------------------------

/// 一次运行的本地状态（体力 / 星币 / 本趟已拿到的秘宝）。
class _StarMazeState {
  Map<int, int> owned = <int, int>{};
  int stamina = 0;
  int coins = 0;
  int career = 0;
  int chapter = 1;
  bool chapterPassed = false;
  int createTime = 0;
  int serverTime = 0;

  /// 读到 [serverTime] 时的本地时刻（epoch ms）—— 算重置冷却时补上「读到现在的耗时」。
  int mapReadWallMs = 0;
  int status = 0;
  StarMazeNode? pos;

  /// 本趟**所有** `give` 的累计（含星币/体力）—— 收尾时用它拼人话摘要。
  final Map<int, int> gains = <int, int>{};
  List<List<List<int>>> map = <List<List<int>>>[];
  List<List<List<int>>> events = <List<List<int>>>[];
  Map<String, dynamic> weekly = <String, dynamic>{};
}

/// 执行本体。
Future<TaskResult> runStarMaze(TaskContext ctx) async {
  ctx.quietGains = true;
  final cfg = starMazeDeployOf(ctx.tables);
  if (cfg == null) {
    return const TaskResult.fail('星斗幻境：缺 MazeDeploy 配置表');
  }
  final propTable = ctx.tables?.call('MazeProp');
  final eventTable = ctx.tables?.call('MazeEvent');
  final rewardTable = ctx.tables?.call('MazeReward');
  final goodsTable = ctx.tables?.call('MazeGoods');

  final st = _StarMazeState();
  st.weekly = Map<String, dynamic>.from(ctx.daily?.everyWeek ?? const {});

  final first = await ctx.request(kStarMazeMapRoute, const <String, Object?>{});
  final firstErr = serverError(first);
  if (firstErr != null) {
    return TaskResult.fail('星斗幻境：拉地图失败（$firstErr）');
  }
  if (!_readMap(first, st)) {
    return const TaskResult.fail('星斗幻境：地图回包认不出');
  }
  _applyGains(first, st);

  String? got;

  // 第一步：本周 3 次已领满 → 直接成功，不打图、不重复领奖。
  var quota = starMazeWeeklyOf(st.weekly, cfg);
  if (quota.rewardMazeCnt >= cfg.rewardMax) {
    ctx.finishProgress();
    return const TaskResult.ok('星斗幻境：本周已领完');
  }

  // 第二步：能领最高档（有已解锁未领的次数）→ 直接领，不打图。
  var preClaimed = 0;
  if (quota.remaining > 0) {
    preClaimed = await _claimWeekly(ctx, st, cfg);
    if (ctx.failures.isNotEmpty) {
      return TaskResult.fail('星斗幻境：领奖被拒（${ctx.summarize()}），停止');
    }
    quota = starMazeWeeklyOf(st.weekly, cfg);
    if (quota.rewardMazeCnt >= cfg.rewardMax) {
      got = _gainsText(propTable, st);
      ctx.finishProgress();
      return TaskResult.ok(
        '星斗幻境：领最高档 ×$preClaimed${got == null ? '' : '：$got'}',
      );
    }
  }

  // 第三步：没可领的了 → 打图。图已三章打完没有可走节点 → 直接 reset；
  // 否则先接管续跑，接管失败再 reset 从头打。
  String? playErr;
  if (st.chapterPassed && st.chapter >= kStarMazeChapters) {
    final resetErr = await _resetFinished(ctx, st, cfg);
    if (resetErr != null) {
      return TaskResult.fail('星斗幻境：重置失败（$resetErr），不发任何领奖');
    }
    playErr = await _playLoop(
      ctx, st, cfg,
      propTable: propTable,
      eventTable: eventTable,
      rewardTable: rewardTable,
      goodsTable: goodsTable,
    );
  } else {
    // 先接管（含跨周半途、本周中途）。
    playErr = await _playLoop(
      ctx, st, cfg,
      propTable: propTable,
      eventTable: eventTable,
      rewardTable: rewardTable,
      goodsTable: goodsTable,
    );
    // 接管失败且不是用户主动停止 → reset 从头打一次。
    if (playErr != null && !ctx.aborted) {
      ctx.log.info('task', '星斗幻境：接管失败（$playErr），重置后从头打');
      final resetErr = await _resetFinished(ctx, st, cfg);
      if (resetErr != null) playErr = '$playErr；重置也失败（$resetErr）';
      // 旧失败已被 reset 方案接管，从清单撤掉，避免新跑成功却被汇总判失败。
      ctx.failures.clear();
      if (resetErr == null) {
        playErr = await _playLoop(
          ctx, st, cfg,
          propTable: propTable,
          eventTable: eventTable,
          rewardTable: rewardTable,
          goodsTable: goodsTable,
        );
      }
    }
  }

  got = _gainsText(propTable, st);
  if (playErr != null) {
    ctx.finishProgress();
    return TaskResult.fail(
      '已中止（${ctx.aborted ? ctx.abortReason : playErr}）：'
      '不发任何领奖${got == null ? '' : '；已得：$got'}',
    );
  }

  // 三章全通 → 只领最高档（rewardId 恒为最高档，绝不发两个低级档）。
  final postClaimed = await _claimWeekly(ctx, st, cfg);
  final totalClaimed = preClaimed + postClaimed;
  got = _gainsText(propTable, st);
  final q = starMazeWeeklyOf(st.weekly, cfg);
  ctx.finishProgress();
  final head = q.rewardMazeCnt >= cfg.rewardMax
      ? '星斗幻境：三章全通，领最高档 ×$totalClaimed'
      : '星斗幻境：领最高档 ×$totalClaimed（额度未领满）';
  final tail = got == null ? '' : '：$got';
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('$head$tail（${ctx.summarize()}）');
  }
  return TaskResult.ok('$head$tail');
}

/// 打图循环：从当前地图状态续跑到三章全通；返回 null = 成功，
/// 非空 = 中止原因（用户主动停止时调用方看 [TaskContext.aborted]）。
Future<String?> _playLoop(
  TaskContext ctx,
  _StarMazeState st,
  StarMazeDeploy cfg, {
  required Object? propTable,
  required Object? eventTable,
  required Object? rewardTable,
  required Object? goodsTable,
}) async {
  var moves = 0;
  while (true) {
    if (moves >= kStarMazeMaxMoves) return '步数超过上限（防死循环）';
    if (st.chapterPassed) {
      if (st.chapter >= kStarMazeChapters) return null;
      final next = await _gotoNextChapter(ctx, st, cfg);
      if (next == null) return '进第 ${st.chapter + 1} 章失败';
      if (!_readMap(next, st)) return '第 ${st.chapter + 1} 章地图认不出';
      _applyGains(next, st);
      continue;
    }

    // 脚下格没结算（status==0）→ 重走这一格，不能从下一行规划。
    final revisit = st.pos != null && st.status == 0;
    final plan = starMazePlanRoute(
      map: st.map,
      events: st.events,
      from: st.pos,
      stamina: st.stamina,
      chapter: st.chapter,
      stepCost: cfg.stepCost,
      revisit: revisit,
    );
    if (plan == null) return '第 ${st.chapter} 章找不到通往妖王的路线';
    if (plan.isEmpty) return '第 ${st.chapter} 章当前位置无法继续';
    if (plan.staminaShort) {
      return '第 ${st.chapter} 章体力不足'
          '（${st.stamina} 点，需 ${cfg.stepCost * plan.steps} 点）';
    }
    ctx.log.debug(
      'task',
      '星斗幻境 第 ${st.chapter} 章：规划 ${plan.steps} 步 /'
          '温泉 ${plan.hotSprings} / 战斗 ${plan.battles}',
    );

    for (final node in plan.path) {
      if (moves >= kStarMazeMaxMoves) break;
      moves++;
      ctx.progress(
        label: '星斗幻境',
        phase: '第${st.chapter}章 · 第${node.row + 1}行',
        done: st.chapter,
        total: kStarMazeChapters,
      );
      final err = await _walkNode(
        ctx,
        st,
        cfg,
        node,
        propTable: propTable,
        eventTable: eventTable,
        rewardTable: rewardTable,
        goodsTable: goodsTable,
      );
      if (err != null) return err;
      if (ctx.aborted) return ctx.abortReason;
    }

    if (!st.chapterPassed) {
      // 少数回包不带 chapterPassed：重拉一次地图确认（同一条已登记读路由）。
      final confirm = await ctx.request(kStarMazeMapRoute, const <String, Object?>{});
      if (serverError(confirm) == null && _readMap(confirm, st)) {
        _applyGains(confirm, st);
      }
      if (!st.chapterPassed) return '第 ${st.chapter} 章未确认通关';
    }
  }
}

/// 走一格并按回包的 `event` 处理节点；返回 `null` = 成功，非空 = 中止原因。
Future<String?> _walkNode(
  TaskContext ctx,
  _StarMazeState st,
  StarMazeDeploy cfg,
  StarMazeNode node, {
  required Object? propTable,
  required Object? eventTable,
  required Object? rewardTable,
  required Object? goodsTable,
}) async {
  final stepsLeft = st.map.isEmpty ? 0 : st.map.length - node.row;
  final resp = await ctx.request(
    kStarMazeGotoRoute,
    <String, Object?>{'x': node.row, 'y': node.col},
  );
  final err = serverError(resp);
  if (err != null) return '走格失败（${node.row},${node.col}）：$err';
  final touched = _applyGains(resp, st);
  if (!touched.stamina) st.stamina -= cfg.stepCost;
  st.pos = node;

  // 以回包为准（服务器会把 type 0 的格子换成真实事件）。
  var type = starMazeTypeAt(st.events, node.row, node.col);
  var param = starMazeParamAt(st.events, node.row, node.col);
  if (resp is Map) {
    if (resp.containsKey('event')) type = asInt(resp['event'], orElse: type);
    if (resp.containsKey('param')) param = asInt(resp['param'], orElse: param);
  }

  switch (type) {
    case kMazeNodeMonster:
    case kMazeNodeElite:
    case kMazeNodeBoss:
      return _battle(
        ctx,
        st,
        propTable: propTable,
        eventTable: eventTable,
        rewardTable: rewardTable,
      );
    case kMazeNodeQuiz:
      return _chooseEventOption(
        ctx,
        st,
        param,
        eventTable: eventTable,
        rewardTable: rewardTable,
        propTable: propTable,
        stepsLeft: stepsLeft,
      );
    case kMazeNodeBoxA:
    case kMazeNodeBoxB:
      return _pickReward(
        ctx,
        st,
        propTable: propTable,
        stepsLeft: stepsLeft,
      );
    case kMazeNodeShop:
      return _shop(
        ctx,
        st,
        goodsTable: goodsTable,
        propTable: propTable,
        stepsLeft: stepsLeft,
      );
    case kMazeNodeHotSpring:
      // `goto` 的 `give` 已经把体力加进来了（`MazeReward 40101 = 101,25`）。
      return null;
    default:
      return null;
  }
}

/// 战斗：`enterDungeon` → 真实等 `sec` 秒 → `finishDungeon{win,time}` →
/// `getRewardList` → `chooseReward`。
Future<String?> _battle(
  TaskContext ctx,
  _StarMazeState st, {
  required Object? propTable,
  required Object? eventTable,
  required Object? rewardTable,
}) async {
  final enter = await ctx.request(kStarMazeEnterRoute, const <String, Object?>{});
  final enterErr = serverError(enter);
  if (enterErr != null) return '进战斗失败：$enterErr';
  _applyGains(enter, st);

  final sec = starMazeBattleSeconds(
    asInt(ctx.params['battleSec'], orElse: kStarMazeBattleSec),
    asInt(ctx.params['battleJitterSec'], orElse: kStarMazeBattleJitterSec),
    ctx.rng.nextDouble(),
  );
  await ctx.waitWithProgress(
    label: '星斗幻境',
    phase: '第${st.chapter}章 · 战斗中',
    duration: Duration(seconds: sec),
    done: st.chapter,
    rounds: kStarMazeChapters,
  );

  final fin = await ctx.request(
    kStarMazeFinishRoute,
    <String, Object?>{'win': true, 'time': sec},
  );
  final finErr = serverError(fin);
  if (finErr != null) return '战斗结算失败：$finErr';
  _applyGains(fin, st);
  if (fin is Map) {
    final passed = fin['chapterPassed'];
    if (passed == true || asInt(passed) == 1) st.chapterPassed = true;
  }

  // 官方 `EnterGatewayCmd.onCompleteMazeDun`：结算后一定再拉一次奖励列表。
  await ctx.wait(Duration(seconds: _intervalSec(ctx)));
  return _pickReward(
    ctx,
    st,
    propTable: propTable,
    stepsLeft: st.map.isEmpty ? 0 : st.map.length - (st.pos?.row ?? 0),
  );
}

/// `getRewardList` → 按优先级选一件 → `chooseReward`。
Future<String?> _pickReward(
  TaskContext ctx,
  _StarMazeState st, {
  required Object? propTable,
  required int stepsLeft,
}) async {
  final list = await ctx.request(kStarMazeRewardListRoute, const <String, Object?>{});
  final listErr = serverError(list);
  if (listErr != null) return '拉奖励列表失败：$listErr';
  final items = list is Map ? list['rewardList'] : null;
  if (items is! List || items.isEmpty) return null;

  final subTypes = <int>[
    for (final it in items) if (it is Map) asInt(it['subType']),
  ];
  final index = starMazeBestIndex(
    subTypes,
    propTable: propTable,
    owned: st.owned,
    stamina: st.stamina,
    stepsLeft: stepsLeft,
  );
  final chosen = await ctx.request(
    kStarMazeChooseRoute,
    <String, Object?>{'index': index},
  );
  final chooseErr = serverError(chosen);
  if (chooseErr != null) return '选奖励失败：$chooseErr';
  _applyGains(chosen, st);
  return null;
}

/// 问号节点：按 `MazeEvent` 的选项奖励挑一件「加伤害最多」的，再 `selectOption`。
Future<String?> _chooseEventOption(
  TaskContext ctx,
  _StarMazeState st,
  int eventId, {
  required Object? eventTable,
  required Object? rewardTable,
  required Object? propTable,
  required int stepsLeft,
}) async {
  final index = _bestEventOption(
    eventId,
    eventTable: eventTable,
    rewardTable: rewardTable,
    propTable: propTable,
    career: st.career,
    owned: st.owned,
    stamina: st.stamina,
    stepsLeft: stepsLeft,
  );
  final resp = await ctx.request(
    kStarMazeOptionRoute,
    <String, Object?>{'index': index},
  );
  final err = serverError(resp);
  if (err != null) return '事件选择失败：$err';
  _applyGains(resp, st);
  return null;
}

/// 商店：拉 6 格 → 按优先级从高到低、买得起就买（每格一次）。
Future<String?> _shop(
  TaskContext ctx,
  _StarMazeState st, {
  required Object? goodsTable,
  required Object? propTable,
  required int stepsLeft,
}) async {
  final resp = await ctx.request(kStarMazeShopRoute, const <String, Object?>{});
  final err = serverError(resp);
  if (err != null) return '拉商店失败：$err';
  final shop = resp is Map ? resp['shop'] : null;
  if (shop is! List) return null;

  final picks = <({int index, int price, int score})>[];
  for (var i = 0; i < shop.length; i++) {
    final it = shop[i];
    if (it is! Map) continue;
    final id = asInt(it['id']);
    final count = asInt(it['count']);
    if (id <= 0) continue;
    final goods = starMazeRowOf(goodsTable, id);
    if (goods == null) continue;
    final price = asInt(goods['price']);
    final max = goods.containsKey('max') ? asInt(goods['max']) : -1;
    if (max == 0) continue; // 售罄（官方 `buttonIsGray`）
    if (max > 0 && count >= max) continue;
    if (price <= 0) continue;
    final score = starMazePickScore(
      subType: id,
      propTable: propTable,
      owned: st.owned,
      stamina: st.stamina,
      stepsLeft: stepsLeft,
    );
    if (score <= kStarMazeScoreE) continue; // 永不选（E）
    picks.add((index: i, price: price, score: score));
  }
  picks.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.index.compareTo(b.index);
  });

  for (final p in picks) {
    if (p.price > st.coins) continue; // 星币不够（官方也会失败，先本地挡）
    final buy = await ctx.request(
      kStarMazeBuyRoute,
      <String, Object?>{'index': p.index},
    );
    final buyErr = serverError(buy);
    if (buyErr != null) {
      ctx.log.debug('task', '星斗幻境 商店第 ${p.index} 格没买成：$buyErr');
      continue;
    }
    final touched = _applyGains(buy, st);
    if (!touched.coins) st.coins -= p.price;
  }
  return null;
}

/// 进下一章：官方客户端 `GotoNextChapter` 直接发（`MazeDungeonManager.as:1026`），
/// 但服务端的 `nextChapter` 与 `reset` 共用「地图创建后 `resetTime` 秒」的冷却
/// （`MazeDungeonManager.as:1204-1213`，冷却未到回「重置CD中」）。
/// 自动跑通常几十秒就过一章，会撞上冷却 → 先按 `createTime` 等到点再发；
/// 仍留 15 秒重试兜底（服务端时钟误差）。
Future<Object?> _gotoNextChapter(
  TaskContext ctx,
  _StarMazeState st,
  StarMazeDeploy cfg,
) async {
  final waitSec = _mapResetRemainSec(st, cfg);
  if (waitSec > 0) {
    final done = await ctx.waitWithProgress(
      label: '星斗幻境',
      phase: '第${st.chapter + 1}章 · 地图冷却 ${waitSec}s',
      duration: Duration(seconds: waitSec),
      done: st.chapter,
      rounds: kStarMazeChapters,
    );
    if (!done) return null; // 用户停止：不再发 nextChapter
  }
  for (var attempt = 0; attempt < 16; attempt++) {
    final before = ctx.failures.length;
    final resp = await ctx.request(
      kStarMazeNextChapterRoute,
      const <String, Object?>{},
    );
    final err = serverError(resp);
    if (err == null) {
      await ctx.wait(Duration(seconds: _intervalSec(ctx)));
      return resp;
    }
    if (!_isCooldownError(err)) {
      ctx.log.debug('task', '星斗幻境 nextChapter 失败：$err');
      return null;
    }
    // 冷却会被重试处理 → 撤掉这条失败，避免成功后汇总仍判失败。
    if (ctx.failures.length > before) ctx.failures.removeLast();
    final retried = await ctx.waitWithProgress(
      label: '星斗幻境',
      phase: '第${st.chapter + 1}章 · 冷却中',
      duration: const Duration(seconds: 15),
      done: st.chapter,
      rounds: kStarMazeChapters,
    );
    if (!retried) return null;
  }
  return null;
}

/// 图打完后重置换新图：`reset` 免费、冷却 = `resetCd×1000 + createTime`
/// （`MazeDungeonManager.as:1204-1213`）。打完的图冷却通常早已结束；
/// 服务端真报 CD 时每 15 秒重试，最多 16 次 ≈ 4 分钟；返回 null = 成功。
Future<String?> _resetFinished(
  TaskContext ctx,
  _StarMazeState st,
  StarMazeDeploy cfg,
) async {
  final waitSec = _mapResetRemainSec(st, cfg);
  if (waitSec > 0) {
    final done = await ctx.waitWithProgress(
      label: '星斗幻境',
      phase: '旧图重置冷却中',
      duration: Duration(seconds: waitSec),
      done: 0,
      rounds: kStarMazeChapters,
    );
    if (!done) return '用户已停止';
  }
  for (var attempt = 0; attempt < 16; attempt++) {
    final before = ctx.failures.length;
    final resp = await ctx.request(kStarMazeResetRoute, const <String, Object?>{});
    final err = serverError(resp);
    if (err == null) {
      // 官方 onRestBack 直接走 onGetMapData，回包与 getMapData 同形。
      if (!_readMap(resp, st)) return '重置后地图认不出';
      _applyGains(resp, st);
      return null;
    }
    if (!_isCooldownError(err)) {
      ctx.log.debug('task', '星斗幻境 reset 失败：$err');
      return err;
    }
    // 冷却会被重试处理 → 撤掉这条失败，避免成功后汇总仍判失败。
    if (ctx.failures.length > before) ctx.failures.removeLast();
    final retried = await ctx.waitWithProgress(
      label: '星斗幻境',
      phase: '旧图重置冷却中',
      duration: const Duration(seconds: 15),
      done: 0,
      rounds: kStarMazeChapters,
    );
    if (!retried) return '用户已停止';
  }
  return '重置冷却等待超时';
}

/// 领周奖励：只用免费接口、只领最高档，不超过剩余免费次数与库存。
Future<int> _claimWeekly(
  TaskContext ctx,
  _StarMazeState st,
  StarMazeDeploy cfg,
) async {
  final rid = cfg.topRewardId;
  if (rid <= 0) return 0;
  final quota = starMazeWeeklyOf(st.weekly, cfg);
  var left = quota.remaining;
  final stock = quota.stock;
  if (stock != null && stock < left) left = stock;
  if (left <= 0) {
    ctx.log.debug('task', '星斗幻境 本周免费次数已用完（或库存为 0），跳过领奖');
    return 0;
  }

  var claimed = 0;
  for (var i = 0; i < left; i++) {
    final resp = await ctx.request(
      kStarMazeWeekRewardRoute,
      <String, Object?>{'type': 0, 'rewardId': rid},
    );
    final err = serverError(resp);
    if (err != null) {
      ctx.log.debug('task', '星斗幻境 第 ${i + 1} 次领奖被拒（$err），停止（不切点券接口）');
      break;
    }
    claimed++;
    _applyGains(resp, st);
    if (starMazeWeeklyOf(st.weekly, cfg).remaining <= 0) break;
    await ctx.wait(Duration(seconds: _intervalSec(ctx)));
  }
  return claimed;
}

// ---------------------------------------------------------------------------
// 回包解析 / 资源记账
// ---------------------------------------------------------------------------

bool _isOk(Object? resp) =>
    resp is Map && asInt(resp['code'], orElse: -1) == 200;

/// 距服务端允许 `reset` / `nextChapter` 还要等几秒；0 = 已到点或读不到时间。
///
/// 冷却从**地图创建时刻**算：`resetTime×1000 + createTime`
/// （`MazeDungeonManager.as:1204-1213`）。`serverTime` 是读地图那一刻的快照，
/// 必须补上「读到现在的本地耗时」，否则会拿旧时间多等一截。
int _mapResetRemainSec(_StarMazeState st, StarMazeDeploy cfg) {
  if (st.createTime <= 0 || st.serverTime <= 0 || st.mapReadWallMs <= 0) {
    return 0;
  }
  final elapsedMs = DateTime.now().millisecondsSinceEpoch - st.mapReadWallMs;
  final remainMs = st.createTime + cfg.resetCd * 1000 - st.serverTime - elapsedMs;
  return remainMs <= 0 ? 0 : (remainMs / 1000).ceil();
}

/// 把 `getMapData` / `nextChapter` 的回包读进 [st]。
bool _readMap(Object? resp, _StarMazeState st) {
  if (!_isOk(resp) || resp is! Map) return false;
  final data = resp['data'];
  if (data is! Map) return false;
  final map = starMazeGrid(data['map']);
  final events = starMazeGrid(data['event']);
  if (map == null || events == null) return false;
  st.map = map;
  st.events = events;
  st.chapter = asInt(data['chapter'], orElse: st.chapter);
  final passed = data['chapterPassed'];
  st.chapterPassed = passed == true || asInt(passed) == 1;
  st.createTime = asInt(data['createTime'], orElse: st.createTime);
  st.serverTime = asInt(data['serverTime'], orElse: st.serverTime);
  st.mapReadWallMs = DateTime.now().millisecondsSinceEpoch;
  st.status = asInt(data['status'], orElse: st.status);
  st.career = asInt(data['career'], orElse: st.career);
  final pos = data['pos'];
  if (pos is Map && pos.containsKey('x') && pos.containsKey('y')) {
    st.pos = StarMazeNode(asInt(pos['x']), asInt(pos['y']));
  } else {
    st.pos = null;
  }
  final items = data['mazeItem'];
  if (items is Map) {
    st.stamina = _mazeItemCount(items, 101);
    st.coins = _mazeItemCount(items, 100);
  }
  return true;
}

int _mazeItemCount(Map items, int id) {
  final v = items['$id'];
  return v is Map ? asInt(v['count']) : 0;
}

/// 把回包里的 `give` / `consume` 记到本地（体力 / 星币 / 本趟秘宝），
/// 并合并 `everyWeekSetting`。返回「这次回包动没动过」的两项。
({bool stamina, bool coins}) _applyGains(Object? resp, _StarMazeState st) {
  var stamina = false;
  var coins = false;
  if (resp is! Map) return (stamina: stamina, coins: coins);

  final weekly = resp['everyWeekSetting'];
  if (weekly is Map) {
    st.weekly = <String, dynamic>{
      ...st.weekly,
      for (final e in weekly.entries) '${e.key}': e.value,
    };
  }

  for (final e in _entries(resp, 'give')) {
    final id = asInt(e['subType']);
    final n = asInt(e['count']);
    if (n <= 0) continue;
    if (id == 101) {
      st.stamina += n;
      stamina = true;
    } else if (id == 100) {
      st.coins += n;
      coins = true;
    } else if (id > 0) {
      st.owned[id] = (st.owned[id] ?? 0) + n;
    }
    // 100/101 是图内资源（星币/体力），会在图里花掉，不是带出图的获得物，不计入摘要。
    if (id > 101) st.gains[id] = (st.gains[id] ?? 0) + n;
  }
  for (final e in _entries(resp, 'consume')) {
    final id = asInt(e['subType']);
    final n = asInt(e['count']);
    if (n <= 0) continue;
    if (id == 101) {
      st.stamina -= n;
      if (st.stamina < 0) st.stamina = 0;
      stamina = true;
    } else if (id == 100) {
      st.coins -= n;
      if (st.coins < 0) st.coins = 0;
      coins = true;
    }
  }
  return (stamina: stamina, coins: coins);
}

Iterable<Map> _entries(Object? resp, String key) sync* {
  if (resp is! Map) return;
  final v = resp[key];
  if (v is! List) return;
  for (final e in v) {
    if (e is Map) yield e;
  }
}

/// 本趟获得物的人话摘要：名字取 `MazeProp`（认不出的**不列**，宁缺不报裸 id）。
///
/// 一次全通能捡 30+ 种，全列一行太长（与全仓获得物文案同一口径，见
/// `gain_log.dart`）：按数量降序最多列 [kStarMazeGainsShown] 项，
/// 其余折成「等 N 种」。
const int kStarMazeGainsShown = 4;

String? _gainsText(Object? propTable, _StarMazeState st) {
  final parts = <(String, int)>[];
  for (final e in st.gains.entries) {
    final name = '${starMazePropRow(propTable, e.key)?['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    parts.add((name, e.value));
  }
  if (parts.isEmpty) return null;
  parts.sort((a, b) => b.$2.compareTo(a.$2));
  final out = <String>[];
  if (parts.length > kStarMazeGainsShown) {
    for (final p in parts.take(kStarMazeGainsShown)) {
      out.add('${p.$1}×${p.$2}');
    }
    out.add('等 ${parts.length} 种');
  } else {
    for (final p in parts) {
      out.add('${p.$1}×${p.$2}');
    }
  }
  return out.join('、');
}

/// 表里按 id 取一行（`{ "1": {...} }` 或 `[ {...} ]` 两种形态都认）。
Map<Object?, Object?>? starMazeRowOf(Object? table, int id) {
  if (table is Map) {
    final v = table['$id'];
    if (v is Map) return v.cast<Object?, Object?>();
    for (final e in table.values) {
      if (e is Map && asInt(e['id']) == id) return e.cast<Object?, Object?>();
    }
    return null;
  }
  if (table is List) {
    for (final e in table) {
      if (e is Map && asInt(e['id']) == id) return e.cast<Object?, Object?>();
    }
  }
  return null;
}

/// 问号节点的最佳选项下标（1 基）。
int _bestEventOption(
  int eventId, {
  required Object? eventTable,
  required Object? rewardTable,
  required Object? propTable,
  required int career,
  required Map<int, int> owned,
  required int stamina,
  required int stepsLeft,
}) {
  final ev = starMazeRowOf(eventTable, eventId);
  if (ev == null) return 1;
  final n = asInt(ev['textNum']);
  if (n <= 0) return 1;
  var bestIndex = 1;
  var bestScore = -1000000;
  for (var i = 1; i <= n; i++) {
    final rid = asInt(ev['reward_$i']);
    var score = 0;
    if (rid > 0) {
      final row = starMazeRowOf(rewardTable, rid);
      if (row != null) {
        final ids = <int>[];
        _collectIds(row['public_reward'], ids);
        if (career > 0) _collectIds(row['career_$career'], ids);
        for (final id in ids) {
          final s = _candidateScore(
            id,
            propTable: propTable,
            owned: owned,
            stamina: stamina,
            stepsLeft: stepsLeft,
          );
          if (s > score) score = s;
        }
      }
    }
    if (score > bestScore) {
      bestScore = score;
      bestIndex = i;
    }
  }
  return bestIndex;
}

/// 候选奖励分：临时状态（type 4）−50，扣体力/扣星币（type 5 负数）−100。
int _candidateScore(
  int id, {
  required Object? propTable,
  required Map<int, int> owned,
  required int stamina,
  required int stepsLeft,
}) {
  final row = starMazePropRow(propTable, id);
  final type = asInt(row?['type']);
  if (type == 4) return -50;
  if (type == 5 && asInt(row?['number']) < 0) return -100;
  return starMazePickScore(
    subType: id,
    propTable: propTable,
    owned: owned,
    stamina: stamina,
    stepsLeft: stepsLeft,
  );
}

void _collectIds(Object? raw, List<int> out) {
  for (final part in '$raw'.split(RegExp(r'[;,]'))) {
    final id = int.tryParse(part.trim());
    if (id != null && id > 0) out.add(id);
  }
}

int _intervalSec(TaskContext ctx) =>
    asInt(ctx.params['intervalSec'], orElse: 1).clamp(0, 3600).toInt();

bool _isCooldownError(String err) =>
    err.contains('CD') || err.contains('冷却') || err.contains('重置');

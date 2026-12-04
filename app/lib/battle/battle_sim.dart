import 'dart:async';
import 'dart:math';

import '../core/util.dart';
import '../domain/nightmare_dynamic.dart';
import 'drops.dart';
import 'select_monster.dart';
import 'stars.dart';
import 'timeline.dart';

/// 掉落领取方式（按难度分流，见 `drops.dart`）。
enum DropClaimMode {
  /// 不领（非本族系统）。
  none,

  /// 普通/精英单人：每件 `syncDropInfo {index,key}`。
  sync,

  /// 噩梦：`getDungeonTreasureDrop` → 逐件 `getDungeonTreasureReward {i}`。
  /// **打完才取**（官方宝箱怪死亡时才发），见 [BattleSim.run]。
  treasure,
}

/// 掉落领取的**时序**。
enum DropClaimTiming {
  /// 进本后**立刻**逐件发（旧行为；诊断/对照用）。
  atOnce,

  /// **按「拨」铺在整段战斗时长里**（默认）。
  ///
  /// 回包里 `index` = 「这只怪第几次死」，同一拨怪会被同一波 AOE 一起打死 →
  /// 同一 `index` 的掉落**同时领**，各拨按击杀顺序均匀分散到整段时长
  /// （末拨约 90%，留 10% 走门/结算）。比"进本瞬间全发"接近真实战斗。
  spreadByWave,
}

/// 掉落领取的**并发度**（同时最多几个在飞）—— [BattleSim] 与设置页共用的**默认值**。
///
/// 官方是**串行**（`SyncDropCmd` 的 `LOADING`+`_list` 队列），但官方一次也只领一件、
/// 且摊在**几分钟**的真实战斗里，所以不需要并发；我们把一关压成几秒，串行发不完
/// （实测 171 件 × ~130ms ≈ 23s，而"进下一关"后服务端就不再认上一关的领取）。
///
/// * **8 已真服验证**（2026-10-13）：171 件并发发完 **0 项失败**、掉落/灵魂/经验全到手。
/// * **256 = 现在的默认**（2026-11-15 用户指定，此前为 32 / 16）：设置页可改（`SettingsRepo.dropClaimConcurrency`，
///   `data/repos.dart` 的默认值与这里同值、有测试守着）。属**有意偏差**，见 `docs/archive/DUNGEON-PLAN.md §16.0.3/§16.0.5`。
///
/// 上限越大事越快、越吃网络与服务端；1 = 严格串行（官方行为，诊断用）。
const int kDropClaimConcurrency = 256;

/// 一次模拟战斗的结果。
class BattleRunResult {
  const BattleRunResult({
    required this.myRand,
    required this.serverRnd,
    this.create,
    this.finish,
    this.dropsClaimed = 0,
    this.gained = const <String, int>{},
    this.hasReward = true,
    this.killMonsterCnt = 0,
    this.exited = false,
    this.exitOk = true,
  });

  final int myRand;
  final int serverRnd;
  final Object? create;
  final Object? finish;

  /// 领到的掉落件数。
  final int dropsClaimed;

  /// 这一轮**最终获得**了什么：键 `type|subType`（如 `item|101002004`、`coin|spirit`），值 = 数量。
  final Map<String, int> gained;

  /// 噩梦：宝箱是否有奖励（决定是否翻牌）；非噩梦恒 true。
  final bool hasReward;

  /// **这一关**（不是整条链）的击杀怪物数（不含 boss）——
  /// 从进本回包 `drops` 实算（见 `drops.dart::killCountOfDrops`）。
  /// 结算上报的是**整条链的累计**（链上各关相加），见 [run] 的 `killMonsterCntBase`。
  final int killMonsterCnt;

  /// 用户点了停止 → 这一轮**中途退出地图**（发了 `win:0` 的 `finishSingleCopy`），
  /// 既没等剩余时长、也没结算。调用方据此立刻收手（不再进下一关、不算完成一轮）。
  final bool exited;

  /// 退出包是否被服务端接受（`false` = 没确认；仍然按「已停止」收尾，由任务层记一条 warn）。
  final bool exitOk;
}

typedef RequestFn = Future<Object?> Function(String route, Object? body);

/// 服务端**拒绝**了某一步（`code != 200`）。
///
/// 官方在 `onC` 里对非 200 直接 `throw`（`ExitBattleServerCmd.as:241-244`）；
/// 我们同样**不把被拒当成功**——否则日志会骗人（如"刷图成功"其实结算 500）。
class BattleRejected implements Exception {
  const BattleRejected(this.route, this.message);
  final String route;
  final String message;

  @override
  String toString() => message;
}

/// 精英/噩梦通关后的**第二步翻牌**：`getCard` 只给牌面（`items`），
/// 真正到手的是 `turnCard` 回包的 `give`（`TurnCardCmd.as:18-37`）。
///
/// 第一张牌免费；后续再翻会消耗翡翠钥匙（`nightmare_cards.py:75-80` 的
/// `required = number-1`）。日常自动化**只翻第一张免费牌**，绝不花钥匙。
const String kTurnCardRoute = 'scene.copyHandler.turnCard';

/// 回包 `code != 200` 就抛；无 `code`（自定义/测试回包）不拦。
/// 回包是不是「背包满」导致的拒绝（服务端原文：`请预留1个材料背包格子`）。
///
/// 只认这两种字样，避免把别的业务错（次数不足 / 活动结束）也当成背包问题吞掉。
bool _isBagFullReject(Object? resp) {
  if (resp is! Map) return false;
  final code = resp['code'];
  if (code == null || asInt(code) == 200) return false;
  final err = _rejectText(resp);
  return err.contains('背包') || err.contains('预留');
}

/// 回包里的**服务端原话**（`error` 优先，其次 `msg`）；没内容返回空串。
String _rejectText(Object? resp) {
  if (resp is! Map) return '';
  return '${resp['error'] ?? resp['msg'] ?? ''}'.trim();
}

void _throwIfRejected(String route, Object? resp) {
  if (resp is! Map) return;
  final code = resp['code'];
  if (code == null) return;
  if (asInt(code) != 200) {
    final err = resp['error'] ?? resp['msg'] ?? 'code ${asInt(code)}';
    throw BattleRejected(route, '$route 被拒：$err');
  }
}

/// 模拟一次「进本 → 结算」（**不真打**）：`create → (时间线任务) → finish`。
///
/// 官方依据：
/// * `createSinglePlayerCopy {mid, costGem, rnd}`（`CreateBattleServerCmd.as:151-157`）；
/// * `finishSingleCopy {win, rnd: ServerRand^MyRand, star, starInfo, ...}`
///   （`ExitBattleServerCmd.as:72-83`）。
///
/// **可复用**：镇妖塔/天树王/战记等换 `createRoute`/`finishRoute` 即可；
/// `during` 是**通用时间线**（如"在战斗里第 80% 用道具"），本类**不关心**它做什么。
class BattleSim {
  BattleSim({
    required this.request,
    RequestFn? essentialRequest,
    this.sleep,
    this.clock,
    this.shouldAbort,
    this.createRoute = 'scene.copyHandler.createSinglePlayerCopy',
    this.finishRoute = 'scene.copyHandler.finishSingleCopy',
    this.claimConcurrency = kDropClaimConcurrency,
    double Function()? rand,
  })  : _essential = essentialRequest ?? request,
        _rand = rand ?? _defaultRand;

  final RequestFn request;

  /// **协议义务包**（结算 / 退本）的通道 —— 默认等于 [request]。
  ///
  /// 为什么要能分开：任务层在「环境不满足」（背包满 `201`）后会把**所有**请求拦住
  /// 并返回哨兵，连 `finishSingleCopy` 也发不出去 → 本关次数已扣、奖励没结算、
  /// 人还留在副本里出不来（W-04）。刷图把这条接到
  /// `TaskContext.requestEssential`（不看中止），其它调用方不传 = 行为不变。
  final RequestFn _essential;

  /// **要不要收手**（用户点了停止）。`null` = 不检查（除普通关外的所有关卡都不传）。
  ///
  /// 只有**普通关**会传：它不烧每日次数，停下不亏；精英/噩梦等要跑完这一轮，
  /// 所以它们的 `shouldAbort` 恒为 null（轮边界由任务自己查）。
  /// 命中时：[run] 跳过剩余时间线 → 排空在飞领取 → 发 `win:0` 退出地图 → 返回 `exited`。
  final bool Function()? shouldAbort;

  /// 注入以便测试（不真 sleep）；生产传 null = 用真实延时。
  final Future<void> Function(Duration)? sleep;

  /// **时钟源**：返回「本次 `run` 内」单调递增的秒数。生产传 null = 真实秒表。
  ///
  /// 为什么必须能注入：时间线是**按真实时钟推进**的（见 [run] 里 `elapsed` 的
  /// 赋值），所以每个事件花了多少真实时间，会**从后面要睡的时间里扣掉**。
  /// [sleep] 与 [rand] 早就能注入，唯独时钟漏在外面 —— 于是「同一个 5/4/1 秒」
  /// 的断言在机器闲时绿、被操作系统抢占或撞上 GC 时红（实测约 1/8 概率）。
  ///
  /// 注入后测试不再受调度与 GC 影响；生产默认仍是真实秒表，行为一字不改。
  final double Function()? clock;

  final String createRoute;
  final String finishRoute;

  /// 掉落领取的**并发度**（同时最多几个在飞）。
  ///
  /// 官方是**串行**（`SyncDropCmd` 的队列）；但官方一次也只领一件、且摊在几分钟里，
  /// 不需要并发。我们模拟通关把一关压成几秒，就得并发才发得完（见 `docs/archive/DUNGEON-PLAN.md`）。
  /// 1 = 严格串行（官方行为）；>1 = 有意的偏差（须登记）。
  final int claimConcurrency;

  final double Function() _rand;

  /// **掉落领取并发池**（FIFO）：同一时刻最多 [claimConcurrency] 件在飞，**跨"拨"也并行**。
  ///
  /// 老做法是"每拨一个 job 串在一根链上"（`_queue = _queue.then(...)`）：同一时刻只有**一拨**
  /// 在发，每拨 ~11 件要跑 2 个批次、拨与拨之间还得排队 → 实测 196 件的关光发请求就要 ~7 秒，
  /// 把 3 秒的关卡拖成 7 秒（用户真机日志 08:48:54→08:48:01）。改成共享池后并发度才是真的 8。
  ///
  /// 官方 `SyncDropCmd` 是**串行队列**（`LOADING` + `_list`）；我们用并发是**有意的偏差**
  /// （登记 `DEV.md §0` #8）：每件自带 `index/key`、互不依赖，官方串行只是"不需要快"。
  final List<Future<void> Function()> _pending = <Future<void> Function()>[];
  int _inflight = 0;

  /// 池子空且没有在飞 = 完成（`idle`；`run()` 在 `finish` 前也等它）。
  Completer<void> _idle = Completer<void>()..complete();

  /// 池子里的领取全部发完了吗（**探针 / 测试**用；`run()` 离开关卡前排空也等它）。
  Future<void> get idle => _idle.future;

  /// 队列里失败/被拒的领取（异常；或背包满 `201` 这类被服务端拒的），由调用方记日志。
  final List<String> queueErrors = <String>[];

  /// 已经**发出去**的领取件数 / 这一关总共要领多少件（进度条用）。
  int claimsSent = 0;
  int claimsTotal = 0;

  /// 被服务端**拒掉**的件数（背包满 `201` 等；件是真丢了，别算进"领到"）。
  ///
  /// **按关清零**（每个 [run] 开头重置）：只描述「本关」。跨关/跨轮的总账看
  /// [totalClaimsRejected] / [totalQueueErrors] —— 刷图一个任务里 `sim` 是复用的，
  /// 只读这里会把中途关卡的失败漏掉（收尾日志误报「全领到了」）。
  int claimsRejected = 0;

  /// 结算最后一步「翻牌」（`turnCard`）因**背包满**被服务端拒过。
  ///
  /// 这种情况**不算这一轮失败**：副本已经 `finish` 成功（次数已扣）、宝箱也领了，
  /// 只是那张免费牌没到手。2026-10-31 真号实测：莎莎号打噩梦，`turnCard` 回
  /// `500 请预留1个材料背包格子`，整轮被记成失败 → 后续轮次全没跑、界面报 ❌。
  /// 调用方看到这个标记应当：本轮算完成，然后**把「去背包卖材料」交给用户**
  /// （`TaskContext.pauseForBag`，界面是顶部常驻横幅）—— 清完点「继续」接着跑，
  /// 放弃才停下后续轮次。
  bool bagFullOnTurn = false;

  /// 翻牌被拒时**服务端原话**（实测是 `请预留1个材料背包格子`），给提示文案用。
  String bagFullOnTurnReason = '';

  /// **本次任务累计**（跨轮 / 跨关，不清零）的被拒件数。
  int totalClaimsRejected = 0;

  /// **本次任务累计**（跨轮 / 跨关，**不清零**）的**已领件数**。
  ///
  /// 与 [claimsSent] 的区别（两个别混用）：
  /// * [claimsSent] **每个 [run] 开头清零**，只描述「本关发出去几件」——
  ///   刷图一条路径有好几关，读它只拿到最后一关的数；
  /// * 这里跨关 / 跨轮一直往上加，是「这个任务一共领到多少件」——
  ///   进度行的 `累计 M 件` 与收尾对账就靠它（`sim` 一个任务只造一次）。
  ///
  /// 只有**真到手**才加（`syncDropInfo` 被拒 `201` 背包满的不算；宝箱按取回的箱内件数加）。
  int totalClaimed = 0;

  /// **本次任务累计**（跨轮 / 跨关，不清零）的队列错误文案（上限 200 条，防涨爆）。
  final List<String> totalQueueErrors = <String>[];

  /// 本关**一件掉落都没领**的原因（只有神兽森林会置位：没拿到本轮选中怪）。
  ///
  /// `null` = 正常领。调用方（刷图任务）据此在日志里说清「这关为什么没掉落」——
  /// 不领是**主动放弃**（避免领到不在场的怪被踢号），不是失败。
  String? claimSkipReason;

  /// 排队一件领取（FIFO）；有空位立刻发。
  void _enqueueClaim(Future<void> Function() job) {
    _pending.add(job);
    if (_idle.isCompleted) _idle = Completer<void>();
    _pumpClaims();
  }

  /// 派活：一手最多 [claimConcurrency] 件在飞，发完一件补一件。
  void _pumpClaims() {
    // 并发数来自持久化设置（`dropClaimConcurrency`），存档里可能是 0/负数 →
    // 夹到 ≥1，否则这里派不出活、排空循环会永远转（挂死）。
    final limit = claimConcurrency < 1 ? 1 : claimConcurrency;
    while (_inflight < limit && _pending.isNotEmpty) {
      final job = _pending.removeAt(0);
      _inflight++;
      unawaited(() async {
        try {
          await job();
        } on Object catch (e) {
          queueErrors.add('$e');
          _addTotalError('$e');
        } finally {
          _inflight--;
          if (_pending.isEmpty && _inflight == 0) {
            if (!_idle.isCompleted) _idle.complete();
          } else {
            _pumpClaims();
          }
        }
      }());
    }
  }

  /// 把一拨掉落排进池子（每件一个 job，FIFO）。返回这一拨要发的件数。
  ///
  /// 为什么可以并发：每件 `syncDropInfo` 自带 `index/key`（服务端靠它定位到具体一件），
  /// 互不依赖。`claimConcurrency == 1` 时池子退化成严格串行 = 官方行为（诊断/对照用）。
  int _claimGroup(
    List<DropEntry> group, {
    required int serverRnd,
    required int myRand,
    required bool Function(Object? raw)? claimable,
  }) {
    final entries = _claimableOf(group, claimable);
    for (final d in entries) {
      _enqueueClaim(() async {
        final r = (_rand() * 10000).ceil();
        final resp =
            await request('scene.copyHandler.syncDropInfo', <String, Object?>{
          'index': (d.dropIndex + r) ^ (serverRnd ^ myRand),
          'key': r ^ myRand,
        });
        claimsSent++;
        // 非 200 = 这件没到手（背包满 `201` 等）。别把它算成"领到了"。
        if (resp is Map && asInt(resp['code'], orElse: 200) != 200) {
          claimsRejected++;
          totalClaimsRejected++;
          final why = '${resp['error'] ?? resp['code']}';
          queueErrors.add(why);
          _addTotalError(why);
        } else {
          // 真到手了才累进**任务级**总数（跨轮不清零，见 [totalClaimed]）。
          totalClaimed++;
        }
      });
    }
    return entries.length;
  }

  /// **默认随机源**（生产用）：上面的 `rand` 不注入时就落到这里 —— 这是「注入默认值」
  /// 的正确形态（构造时 `_rand = rand ?? _defaultRand`），调用方按需注入自己的随机源。
  static double _defaultRand() => Random().nextDouble();

  /// 往**任务级**错误清单追加一条（上限 200 条；只留最近的，防一次刷图几百件把内存涨爆）。
  void _addTotalError(String msg) {
    totalQueueErrors.add(msg);
    if (totalQueueErrors.length > 200) {
      totalQueueErrors.removeRange(0, totalQueueErrors.length - 200);
    }
  }

  Future<void> _sleep(double seconds) {
    final d = Duration(microseconds: (seconds * 1e6).round());
    if (d.inMicroseconds <= 0) return Future<void>.value();
    final s = sleep;
    return s != null ? s(d) : Future<void>.delayed(d);
  }

  /// 只发 `create`、**不结算**。
  ///
  /// 用途：**隐藏关要先「人在父关副本里」才能进**（实测：单独 `create` 隐藏关回
  /// `500 非法进入关卡`，`create` 父关后再 `create` 隐藏关才 200；进隐藏关会顶掉
  /// 父关副本）。所以「刷隐藏关」= 每轮先正常刷主关，再为每个隐藏关
  /// `openOnly(主关)` → 进隐藏关结算。
  Future<Object?> openOnly(int mid) async {
    // `rnd` 与 [run] 保持**同一算法**（`ceil`，0..10000）—— 官方 `BattleLevelParam.as:85`。
    // 旧写法 `1 + floor(...)` 既是 1..10001（上界越界），又与主关那条走的不是一套基数。
    final myRand = (_rand() * 10000).ceil();
    final created = await request(createRoute, <String, Object?>{
      'mid': mid,
      'costGem': 0,
      'rnd': myRand,
    });
    _throwIfRejected(createRoute, created);
    return created;
  }

  /// **退出地图**：发一次 `win: 0` 的结算包（九字段照发、其余全 0）。
  ///
  /// 官方「退出」按钮就是这条（`BattleMapBase.as:1016` 的 `onBackClick` →
  /// `finishBattle(LevelResultParam(false, 0, …, null))` → `cmdExitBattleServer` →
  /// `ExitBattleServerCmd.as:63`（gate 空、result 非空 → 结算分支）→
  /// `scene.copyHandler.finishSingleCopy {win:0, …}`）—— 和打赢**同一条路由**，
  /// 区别只在 `win`。
  ///
  /// 只用于「用户点了停止、普通关不再等剩余时长」这一条路：不结算、不翻牌，
  /// 但必须让服务端知道这局结束、人已离场（否则后续任务会撞「副本中」）。
  ///
  /// **尽力而为**：非 200 / 网络异常 → 返回 `false`，由任务层补一条 warn，
  /// **不改变「已停止」这个事实**（也不抛异常 —— 收尾不能把整趟带崩）。
  Future<bool> _exitCopy({required int serverRnd, required int myRand}) async {
    try {
      final resp = await _essential(finishRoute, <String, Object?>{
        'win': 0,
        'rnd': serverRnd ^ myRand,
        'star': 0,
        'starInfo': 0,
        'sceneBuffScore': 0,
        'maxCombo': 0,
        'killMonsterCnt': 0,
        'useMagicWeaponCnt': 0,
        'useBossCardCnt': 0,
      });
      if (resp is! Map) return true;
      final code = resp['code'];
      return code == null || asInt(code, orElse: 200) == 200;
    } on Object {
      return false;
    }
  }

  /// 跑一轮。
  ///
  /// * [clearTime]：模拟战斗时长；[clearJitter]：时长抖动（±秒）。
  ///   刷图那条路径**不在这里抽抖动** —— 它在 `_runPath` 按「整张图」抽一次
  ///   再摊下来，所以传进来的恒为 0（见 `tasks/dungeon_run.dart::planRoundTime`）。
  /// * [dropClaim]：掉落怎么领（普通/精英 `sync`；噩梦 `treasure`；见 `drops.dart`）。
  /// * [dropTiming]：sync 模式下的**领取时序** —— 默认 [DropClaimTiming.spreadByWave]
  ///   （按「拨」铺在整段战斗时长里）；[DropClaimTiming.atOnce] = 进本即全发（旧行为）。
  /// * [claimRoute]：结算后**再补一包**（如单人副本 `closeType==1` 的
  ///   `scene.copyHandler.getCard` 拿牌面）；null = 不补。
  ///   ⚠️ `getCard` 只是牌面，还要 [turnCardRoute] 翻第一张（免费）才真正到手。
  ///   `treasure` 模式下仅当宝箱有奖励才补。
  /// * [precheck]：是否先发 `canEnterCopy`。**默认关**——官方正常副本流程不发
  ///   （只有部分活动走 `ModelManager.getCanIn`）；选择器已本地置灰。
  /// * [selectMonster]：**神兽森林**专属，`create` 之后补发一次
  ///   `getSelectMonster {}` 换怪（判据与出处见该参数自己的说明）。默认关。
  /// * [finish]：跑完是否 `finishSingleCopy` 结算。**中间关传 false**——官方走 `bId>0`
  ///   的门时**不结算当前关**（`ExitBattleServerCmd.as:56-60`：`gate 非空 && result 为空`
  ///   → 直接回 200），当前关副本被丢弃后 `create` 下一关（见 `docs/MAP-REF.md §4.2`）。
  ///   false 时也不会补 [claimRoute]（翻牌是结算流程的一部分）。
  /// * [claimable]：**这件掉落要不要领**（返回 false 就跳过不发）。用于**地图内临时道具**
  ///   （`propType==1014` 的萝卜/蟠桃/蓝瓶/蓝壶：官方本地吃掉、不进背包，见
  ///   `drops.dart` 的 [isMapTempDrop]）；null = 全都领。
  /// * [during]：战斗进行中要做的定时任务（可选；本类不关心内容）。
  Future<BattleRunResult> run({
    required int mid,
    required Duration clearTime,
    Duration clearJitter = Duration.zero,
    /// **混合房**的 boss 时间占比（0..1；`0` = 不切分，默认）。
    ///
    /// 只有「这关的拨里既有小怪拨又有 boss 拨」时才真的切（见
    /// [wavePctsWithBossSplit]）—— 纯小怪房 / 纯 boss 房切了也是 100% / 0%，
    /// 所以 UI 那边也只对混合房显示这个设置。
    double bossShare = 0,
    /// `boss == 1` 的怪 id 集合（来自 `DungeonRoute.json` 的 `bossMonsters`）。
    /// 空集 = 认不出，全当小怪（见 [isBossWave]）。
    Set<int> bossMonsters = const <int>{},
    /// **星级位**（`starInfo`）：调用方按 `DungeonGrade` 逐位算（`stars.dart::starInfoForGrade`），
    /// 缺省 `1` = 只声称「完成」（无分表时的真服实测口径）。`star` = 它的位数。
    int starInfo = 1,
    /// **战绩字段**（官方 5 项）：官方是**本地算出后随包上报**的
    /// （`ExitBattleServerCmd.as:66-83`：`sceneBuffScore` = 本地战斗分 `levelParam.score`
    /// 再乘 VIP 加成，其余取自本地 `LevelResultParam`）。按 P0「客户端本地会算出来的
    /// 结果，我们照做都算对齐」→ 这几项**可由我们自选上报**，不是伪造服务端状态。
    /// 默认 **0 = 保守默认**；刷图把其中三项做成**配置**（配置对话框「高级」区）供按需填。
    int sceneBuffScore = 0,
    int maxCombo = 0,
    /// **上一关累计**的击杀怪物数（不含 boss）——结算上报的是
    /// `killMonsterCntBase + 这一关实算的击杀数`（见 [killCountOfDrops]）。
    ///
    /// 为什么要 base：一轮 = 一串关卡，**只有最后一关结算**；链上各关的击杀要累加进去。
    /// 中间关（`finish: false`）不结算，这个值只对**结算那一关**有意义。
    int killMonsterCntBase = 0,
    int useMagicWeaponCnt = 0,
    int useBossCardCnt = 0,
    DropClaimMode dropClaim = DropClaimMode.sync,
    DropClaimTiming dropTiming = DropClaimTiming.spreadByWave,
    /// 噩梦「一键通关」用：**不领共享宝箱**（`getDungeonTreasureDrop/Reward` 一包不发），
    /// 通关照样结算 —— 这样每日宝箱次数不被消耗，可以一路往下打通
    /// （用户 2026-11-03 四轮：「一直不领宝箱通关直到下一关未解锁」）。
    bool skipTreasureClaim = false,
    bool precheck = false,

    /// **神兽森林**（`Dungeon.mapURL` 以 `beast_` 开头）的关 —— 打开两件配套行为：
    ///
    /// 1. `create` 之后发一次 `scene.copyHandler.getSelectMonster {}`（空 body）。
    ///    官方依据：`LoadBattleAssetCmd.as:171-186`（`isPetForest_Level()` 为真时先
    ///    `getSelectMonster()`，回包才 `buildMonsters(param1.selectMonster)`；判据 =
    ///    `LevelConfigVO.as:786-789`）。**被拒不拦** —— 官方 `onGetSelectMonster`
    ///    只看 `code==200` 换怪、随后照常继续。
    /// 2. **只领「本轮选中那只怪」的掉落**。这一条不是可选项：这一关的 `drops` 是
    ///    整关每只怪各一份（`Dungeon.dropId` 按 `;` 分段 ↔ `monsterID`），服务端只认
    ///    选中那只；领别人的回 `500 怪物数据异常`，而且**当场把号踢下线**
    ///    （2026-10-28 事故，见 `docs/mech/dungeon.md`）。
    ///    选不中（回包没这一关 / 结构认不出）时**一件都不领** —— 宁可少拿。
    ///
    /// **默认 false**：其它玩法（普通/精英/噩梦/九宫塔/天树王）官方既不发这一包，
    /// 掉落也不分怪。
    bool petForest = false,
    bool finish = true,
    String? claimRoute,
    /// `getCard` 之后的第二步：**第一张免费翻牌**（`scene.copyHandler.turnCard`）。
    /// null = 不翻；只有 [claimRoute] 是 `getCard` 时才需要传。
    String? turnCardRoute,
    bool dynamicCards = false,
    int Function()? cardKeyBalance,
    Object? claimBody = const <String, Object?>{},
    bool Function(Object? raw)? claimable,
    /// **这一关打到哪了**：`(本轮比例, 已用秒, 本轮总秒或 null, 阶段名)`。
    ///
    /// 只提供事实（比例 + 时间），**怎么显示由任务决定**（进度行见
    /// `core/progress_bar.dart` 的 `progressLine`）。`totalSec == null` = 这一段
    /// 给不出总时长（如"领取掉落"按件数走），调用方就别画时间进度。
    void Function(double fraction, double elapsedSec, double? totalSec, String phase)?
        onProgress,
    List<TimelineEntry<Future<void> Function()>> during =
        const <TimelineEntry<Future<void> Function()>>[],
  }) async {
    final myRand = (_rand() * 10000).ceil(); // 0..10000（官方 BattleLevelParam.as:85：ceil）

    if (precheck) {
      final pre =
          await request('scene.copyHandler.canEnterCopy', <String, Object?>{'mid': mid});
      _throwIfRejected('scene.copyHandler.canEnterCopy', pre);
    }
    final created = await request(createRoute, <String, Object?>{
      'mid': mid,
      'costGem': 0,
      'rnd': myRand,
    });
    _throwIfRejected(createRoute, created);
    // 神兽森林：进本后官方补发一次 `getSelectMonster`，回包告诉客户端**这一轮打哪只怪**
    // （见 [petForest]）。**发在打图之前**（官方是加载战斗资源时发的），
    // 而且它的回包是下面「哪些掉落能领」的唯一依据 —— 不能只看不发。
    Set<int>? selectedMonsters;
    claimSkipReason = null;
    if (petForest) {
      final picked = await request(
          'scene.copyHandler.getSelectMonster', const <String, Object?>{});
      selectedMonsters = selectedMonsterIdsOf(picked, mid);
      if (selectedMonsters == null) {
        claimSkipReason = '没拿到本轮选中怪（getSelectMonster 回包认不出）→ 本关不领掉落';
      }
    }
    final serverRnd = created is Map ? asInt(created['rnd'], orElse: 0) : 0;
    // **这一关**的击杀怪物数（不含 boss）：从进本回包的 `drops` 实算 ——
    // 客户端同源算法（`LevelDropVo.as::hasDropByMonsterId`），见 `drops.dart::killCountOfDrops`。
    // 神兽森林只打选中那一只 → 只数它的（其余怪这一局根本没上场）。
    final levelKills = killCountOfDrops(dropListOf(created), bossMonsters,
        onlyMonsters: selectedMonsters);
    // 这一关的进度：进本 → 打图（0..0.85，按战斗时长推进）→ 领奖（0.85..1，按领取数推进）。
    void report(double f, double elapsedSec, double? totalSec, String phase) =>
        onProgress?.call(f.clamp(0.0, 1.0), elapsedSec, totalSec, phase);
    report(0.01, 0, null, '进本');
    claimsSent = 0;
    claimsTotal = 0;
    // 领取池清空：上一个 run 中途异常退出时可能留残留（旧 index/key 已被新
    // `create` 作废），漂到本关会白发包；顺带清掉上一关的队列错误。
    _pending.clear();
    _inflight = 0;
    _idle = Completer<void>()..complete();
    claimsRejected = 0;
    bagFullOnTurn = false; // 按关清零：只描述「本关翻牌是不是被背包卡了」
    bagFullOnTurnReason = '';
    queueErrors.clear();

    // 「这件掉落能不能领」的**最终判据** = 调用方的 [claimable]（地图内临时道具等）
    // + 神兽森林的「只领本轮选中那只怪」白名单（见 [petForest]）。
    // 白名单一定要在这里合进去：`drops` 是**整关每只怪各一份**，领到不在场的那只
    // 服务端回 `500 怪物数据异常` 并当场踢号（2026-10-28 事故）。
    final onlyMonsters = selectedMonsters;
    bool Function(Object? raw)? claimableFilter = claimable;
    if (petForest) {
      if (onlyMonsters == null) {
        // 不知道这一轮是哪只在场 → **一件都不领**。少拿掉落是小事，被踢下线是大事。
        claimableFilter = (_) => false;
      } else {
        claimableFilter = (raw) =>
            (claimable?.call(raw) ?? true) &&
            onlyMonsters.contains(dropMonsterIdOf(raw));
      }
    }

    // 领掉落：普通/精英逐件 syncDropInfo；噩梦**等打完再取宝箱**（见下面那段）。
    // （官方在战斗中、结算前完成；顺序对 = 都在 finish 之前。）
    //
    // 普通/精英默认**按「拨」铺在战斗时长里**（见 `dropTiming`）：同一拨怪同时领、
    // 各拨按击杀顺序均匀分散。**领取请求排进后台并发池，不 await** —— 关卡/任务照自己的节奏走，
    // 请求由池子按并发度发完（见上面的 `_pending` / `_pumpClaims`）。
    var dropsClaimed = 0;
    final gained = <String, int>{};
    void tallyRaw(Iterable<Object?> entries) {
      for (final raw in entries) {
        if (raw is! Map) continue;
        final type = '${raw['type'] ?? ''}';
        final sub = '${raw['subType'] ?? ''}';
        final c = asInt(raw['count'], orElse: 0);
        if (sub.isEmpty || c <= 0) continue;
        final key = '${type.isEmpty ? 'item' : type}|$sub';
        gained[key] = (gained[key] ?? 0) + c;
      }
    }

    void tally(List<DropEntry> entries) => tallyRaw(entries.map((e) => e.raw));

    final scheduled = <TimelineEntry<Future<void> Function()>>[];
    claimsTotal = 0;
    if (dropClaim == DropClaimMode.sync) {
      final waves = groupDrops(dropListOf(created));
      if (dropTiming == DropClaimTiming.atOnce) {
        final all =
            _claimableOf(waves.expand((w) => w).toList(), claimableFilter);
        dropsClaimed += all.length;
        claimsTotal = all.length;
        tally(all);
        if (all.isNotEmpty) {
          _claimGroup(all,
              serverRnd: serverRnd, myRand: myRand, claimable: claimableFilter);
        }
      } else {
        // 混合房：小怪拨铺前半段、boss 拨铺后半段（见 `wavePctsWithBossSplit`）。
        // 纯房 / 没设占比 → 返回 null → 走老的均匀铺法。
        final wavePcts = wavePctsWithBossSplit(
          <bool>[for (final w in waves) isBossWave(w, bossMonsters)],
          bossShare,
        );
        for (var i = 0; i < waves.length; i++) {
          final wave = _claimableOf(waves[i], claimableFilter);
          if (wave.isEmpty) continue;
          dropsClaimed += wave.length;
          claimsTotal += wave.length;
          tally(wave);
          scheduled.add(TimelineEntry<Future<void> Function()>(
            () async {
              _claimGroup(waves[i],
                  serverRnd: serverRnd,
                  myRand: myRand,
                  claimable: claimableFilter);
            },
            wavePcts?[i] ?? waveAtPct(i, waves.length),
          ));
        }
      }
    }
    // `treasure`（噩梦）不在这里排 —— 宝箱要等战斗打完才取，见下面「战斗时长走完」那段。

    // 实际时长 = clearTime ± clearJitter。
    final baseSec = clearTime.inMilliseconds / 1000;
    final jitSec = clearJitter.inMilliseconds / 1000;
    final actualSec = (jitSec == 0
            ? baseSec
            : baseSec + (2 * _rand() - 1) * jitSec)
        .clamp(0.0, 3600.0);

    // 时间线：按**真实时钟**推进 —— 发请求本身花掉的时间也算进这段"战斗时长"里。
    // （否则一串串行请求会把整轮拖长：实测 169 次 sync ≈ +19s，
    //  12 秒的关会跑成 32 秒；见 docs/archive/DUNGEON-PLAN.md §16.0.2。）
    //
    // 时钟源可注入（测试喂固定值 → 完全确定）；生产用真实秒表。
    final realSw = Stopwatch()..start();
    final now = clock ?? () => realSw.elapsedMicroseconds / 1e6;
    // 睡 [seconds] 秒；**有进度消费者**（[onProgress]）时把这段等切成 ≤1 秒的片，
    // 每片报一次「打图中」—— 否则整段一次睡完，战斗期间进度条与秒数会冻住
    // （用户 2026-10-20）。没有消费者时（探针 / 单测）保持"一次睡完"，行为一字不改。
    //
    // **有中断检查时一律切片**（哪怕没有进度消费者）：否则一睡几十秒，用户点了停止
    // 要等整段跑完才响应。返回 `true` = 睡到一半发现用户点了停止。
    Future<bool> sleepWithProgress(
        double seconds, double base, double total) async {
      if (seconds <= 0) return shouldAbort?.call() ?? false;
      final mustSlice = shouldAbort != null;
      if (!mustSlice && (onProgress == null || seconds <= 1)) {
        await _sleep(seconds);
        return false;
      }
      var left = seconds;
      while (left > 0) {
        final slice = left > 1 ? 1.0 : left;
        await _sleep(slice);
        left -= slice;
        if (mustSlice && shouldAbort!()) return true;
        if (onProgress != null && total > 0) {
          final at = base + (seconds - left);
          report(0.85 * (at / total).clamp(0.0, 1.0), at, total, '打图中');
        }
      }
      return false;
    }

    var elapsed = 0.0;
    /// 用户点了停止 → 这一轮**中途收手**（不结算、改发退出地图）。
    var abortedByUser = false;
    for (final e in buildTimeline(<TimelineEntry<Future<void> Function()>>[
      ...during,
      ...scheduled,
    ], actualSec, rand: _rand)) {
      final wait = e.atSec - elapsed;
      if (await sleepWithProgress(wait, elapsed, actualSec)) {
        abortedByUser = true;
        break;
      }
      final t0 = now();
      await e.value();
      elapsed = e.atSec + (now() - t0);
      // 「打图」段：按战斗时长推进到 85%。
      if (actualSec > 0) {
        report(0.85 * (elapsed / actualSec).clamp(0.0, 1.0), elapsed, actualSec, '打图中');
      }
      // 时间线事件（用药/复活）之间也要看一眼：一关里可能几个事件连发。
      if (shouldAbort?.call() == true) {
        abortedByUser = true;
        break;
      }
    }
    if (!abortedByUser) {
      abortedByUser =
          await sleepWithProgress(actualSec - elapsed, elapsed, actualSec);
    }

    // 噩梦宝箱：**打死宝箱怪之后**才发 `getDungeonTreasureDrop`，再逐件
    // `getDungeonTreasureReward`，最后才 `finishSingleCopy` 退出结算。
    // 官方依据：`E8998.as:151-186` 的 `ToPlayDead` —— 宝箱怪死亡那一刻才取宝箱、
    // 逐件拾取，走完才结算。
    // 为什么不能进本就发：`create` 刚回来时宝箱怪还没被打死，服务端这一箱掉落
    // 还没生成；提前领等于"抢跑"，与真机节奏对不上（用户 2026-10-22 报「领取路由发太早」）。
    // **不领宝箱 = 这一关没有宝箱可翻**（噩梦一键通关 `skipTreasureClaim`）。
    // 以前这里恒 `true`，跳过了领取却照样发 `getCard` → 服务端回
    // `500 未获得宝箱,无法翻牌`，整轮被判失败（用户 2026-11-03 实测：噩梦第一关就挂，
    // 18 关一关没跑）。判「无奖励」后翻牌整段跳过，通关结算照常。
    var hasReward = !(dropClaim == DropClaimMode.treasure && skipTreasureClaim);
    if (!abortedByUser) {
      report(0.85, actualSec, actualSec, '打图中'); // 清怪段结束（没有掉落事件时也能把进度推到 85%）
      // 噩梦宝箱：**打死宝箱怪之后**才发 `getDungeonTreasureDrop`，再逐件
      // `getDungeonTreasureReward`，最后才 `finishSingleCopy` 退出结算。
      // 官方依据：`E8998.as:151-186` 的 `ToPlayDead` —— 宝箱怪死亡那一刻才取宝箱、
      // 逐件拾取，走完才结算。
      // 为什么不能进本就发：`create` 刚回来时宝箱怪还没被打死，服务端这一箱掉落
      // 还没生成；提前领等于"抢跑"，与真机节奏对不上（用户 2026-10-22 报「领取路由发太早」）。
      if (dropClaim == DropClaimMode.treasure && !skipTreasureClaim) {
        // 宝箱百分百不出地图内临时道具 → 这条链不过滤（见 `claimDropsTreasure`）。
        hasReward = await claimDropsTreasure(
          request,
          onDrop: (drops) {
            tally(drops);
            // 宝箱件数也算「领到 N 件」：原 treasure 模式下 `dropsClaimed` 恒为 0，
            // 「领到 N 件」这类收尾日志是漏报的。
            dropsClaimed += drops.length;
            // 任务级累计同理（跨轮不清零，见 [totalClaimed]）。
            totalClaimed += drops.length;
          },
          // 逐件推进度（复用 `claimsSent/claimsTotal` 这两个既有计数，不另造状态）。
          onClaim: (sent, total) {
            claimsSent = sent;
            claimsTotal = total;
            report(
              total <= 0 ? 1.0 : 0.85 + 0.15 * (sent / total).clamp(0.0, 1.0),
              actualSec,
              null, // 领取按件数走，给不出总时长
              '开宝箱 $sent/$total',
            );
          },
        );
      }
    }

    // **离开关卡前把领取排空**：服务端在"进下一关"后就不认上一关的领取了
    // （实测日志：`create(下一关)` 之后紧跟的 syncDropInfo 全回 `500 无效的领取奖励`）。
    // 并发池（`claimConcurrency` 件在飞）排空只要几秒；并发 1 时就等于"逐件发完"的耗时。
    final tail = idle;
    var drained = false;
    final drainSw = Stopwatch()..start();
    unawaited(tail.whenComplete(() => drained = true));
    while (!drained && claimsTotal > 0) {
      report(
        0.85 + 0.15 * (claimsSent / claimsTotal).clamp(0.0, 1.0),
        actualSec + drainSw.elapsedMicroseconds / 1e6,
        null, // 领取按件数走，给不出总时长 → 只报"已用"
        abortedByUser
            ? '退出地图（收尾已发的领取）'
            : (claimsSent >= claimsTotal
                ? '领取掉落（收尾）'
                : '领取掉落 $claimsSent/$claimsTotal'),
      );
      if (claimsSent >= claimsTotal) break;
      await _sleep(0.15);
    }
    await tail;

    // **用户停止 → 不发 `win:1` 结算，改发退出地图包**（`win:0`）：
    // 普通关不烧每日次数，剩下那半局不值得等；但人不能留在副本里，
    // 否则后续任务会撞「副本中」。官方「退出」按钮走的就是这一包（见 [_exitCopy]）。
    if (abortedByUser) {
      final exitOk = await _exitCopy(serverRnd: serverRnd, myRand: myRand);
      return BattleRunResult(
        myRand: myRand,
        serverRnd: serverRnd,
        create: created,
        finish: null,
        dropsClaimed: dropsClaimed,
        gained: gained,
        hasReward: false,
        killMonsterCnt: levelKills,
        exited: true,
        exitOk: exitOk,
      );
    }

    report(1.0, actualSec + drainSw.elapsedMicroseconds / 1e6, null, '结算');

    final finished = finish
        ? await _essential(finishRoute, <String, Object?>{
            'win': 1,
            'rnd': serverRnd ^ myRand,
            // 星级：**本地逐位算**（照 `EnterGatewayCmd.as:111-163`）—— `star` 是位数，
            // `starInfo` 是位掩码，**两个都要发**（官方 body 九字段，见 `ExitBattleServerCmd.as:72-83`）。
            'star': starCountOf(starInfo),
            'starInfo': starInfo,
            // 5 项战绩：官方**本地算出后上报**（`ExitBattleServerCmd.as:66-83`）→ 按 P0
            // 「客户端本地会算的结果照做都算对齐」，我们可自选。`killMonsterCnt` =
            // 上一关累计 + **这一关从进本回包实算**（不含 boss，见 [killCountOfDrops]）。
            'sceneBuffScore': sceneBuffScore,
            'maxCombo': maxCombo,
            'killMonsterCnt': killMonsterCntBase + levelKills,
            'useMagicWeaponCnt': useMagicWeaponCnt,
            'useBossCardCnt': useBossCardCnt,
          })
        : null;
    if (finish) _throwIfRejected(finishRoute, finished);
    // 翻牌：官方 `closeType==1` 且（噩梦）有奖励才发（`MissonCompleteCmd.as:397-415`）；
    // 不结算（中间关）就谈不上翻牌。
    //
    // 翻牌也是**结算的一部分**（`getCard` 给牌面、`turnCard` 把免费那张翻到手），
    // 所以同样走 [_essential]：背包满被中止时也要把它发出去，否则「次数扣了、
    // 牌也没了」。`turnCard` 仍然只翻第一张（免费），付费翻牌一律不碰。
    if (finish && claimRoute != null && hasReward) {
      final claimed = await _essential(claimRoute, claimBody);
      _throwIfRejected(claimRoute, claimed);
      // `getCard` 的 `items` 只是**牌面**；真正到手的是下一包 `turnCard.give`。
      // 只翻第一张（免费）；再翻会消耗翡翠钥匙，日常自动化不花这个材料。
      // 牌面为空 = 服务端没给可翻的牌（参考实现也在此停手，不硬发 turnCard）。
      final items = claimed is Map ? claimed['items'] : null;
      final hasCards = items is List && items.isNotEmpty;
      final hits = <bool>[];
      var keys = cardKeyBalance?.call() ?? 0;
      String cardId(Object? row) => row is Map ? '${row['subType'] ?? row['id']}' : '$row';
      final gems = items is List ? items.where((row) => cardId(row) == '101098002').length : 0;
      final fee = keys >= 6 && _rand() < .55 ? 1/3-1e-6 : 1/3+1e-6;
      if (dynamicCards && (items is! List || items.length != 4 || cardKeyBalance == null)) {
        throw BattleRejected(claimRoute, '动态翻牌数据未就绪');
      }
      while (turnCardRoute != null && hasCards &&
          (dynamicCards ? continueNightmareCards(gems, hits, keys, fee) : hits.isEmpty)) {
        final turned = await _essential(turnCardRoute, const <String, Object?>{});
        if (_isBagFullReject(turned)) {
          // 背包满导致翻不了牌：**不抛错**（抛了整轮就算失败，而本已经打通、
          // 次数也已经扣了）。只记标记 + 服务端原话，由调用方把本轮算完成，
          // 再把「去背包卖材料」这件事交给用户（`pauseForBag`）。
          bagFullOnTurn = true;
          bagFullOnTurnReason = _rejectText(turned);
          claimsRejected++;
          return BattleRunResult(
            myRand: myRand,
            serverRnd: serverRnd,
            create: created,
            finish: finished,
            dropsClaimed: dropsClaimed,
            gained: gained,
            hasReward: hasReward,
            killMonsterCnt: levelKills,
          );
        }
        _throwIfRejected(turnCardRoute, turned);
        final consume = turned is Map ? turned['consume'] : null;
        if (!dynamicCards && consume is List && consume.isNotEmpty) {
          throw BattleRejected(turnCardRoute, '$turnCardRoute 本应免费，却出现消耗：$consume');
        }
        if (dynamicCards) {
          var spent = 0;
          if (consume != null && consume is! List) throw BattleRejected(turnCardRoute, '消耗数据未知，停止翻牌');
          for (final row in consume is List ? consume : const []) {
            if (row is! Map) throw BattleRejected(turnCardRoute, '消耗数据无效');
            final count = asInt(row['count']);
            if (row['type'] == 'item' && cardId(row) == '101006501') { spent += count; }
            else if (count > 0) { throw BattleRejected(turnCardRoute, '出现非钥匙消耗，停止翻牌'); }
          }
          if (spent != hits.length || spent > keys) throw BattleRejected(turnCardRoute, '钥匙消耗与预期不符，停止翻牌');
          keys -= spent;
        }
        final give = turned is Map ? turned['give'] : null;
        if (give is List) tallyRaw(give);
        if (dynamicCards && give is! List) throw BattleRejected(turnCardRoute, '奖励未确认，停止翻牌');
        hits.add(give is List && give.any((row) => cardId(row) == '101098002'));
      }
    }
    return BattleRunResult(
      myRand: myRand,
      serverRnd: serverRnd,
      create: created,
      finish: finished,
      dropsClaimed: dropsClaimed,
      gained: gained,
      hasReward: hasReward,
      killMonsterCnt: levelKills,
    );
  }
}

/// 过滤出"要领的"条目（`claimable` 为 null = 全领）。
List<DropEntry> _claimableOf(
  List<DropEntry> entries,
  bool Function(Object? raw)? claimable,
) =>
    claimable == null
        ? entries
        : <DropEntry>[
            for (final e in entries)
              if (claimable(e.raw)) e,
          ];

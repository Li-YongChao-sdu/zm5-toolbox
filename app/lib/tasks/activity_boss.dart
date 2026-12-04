import '../battle/battle_sim.dart';
import '../battle/consumption.dart';
import '../battle/item_use.dart' show kFreeResurrectRoute;
import '../core/util.dart';
import '../domain/bag.dart' show bagClassOf;
import '../domain/dungeon_bag.dart';
import '../domain/stock.dart' show StockScope;
import 'bag_warehouse_helper.dart';
import 'bag_watch.dart';
import 'dungeon_modes.dart';
import 'dungeon_run.dart' show dungeonKeepNeeds;
import 'dungeon_run_params.dart';
import 'dungeon_run_plan.dart';
import 'dungeon_run_sim.dart';
import 'gain_log.dart';
import 'service/fight_time.dart';
import 'task.dart';

/// **活动 boss 类日常**（「挑战魔龙」/「GM切磋」/「挑战GM」/「挑战刑天」/「挑战牛魔」/
/// 「快速养成·挑战」）。
///
/// 官方机制（2026-10-18 从反编译源码 + test 号真服探针挖出）：
/// * 这类玩法都是 `DungeonHelper` 的**一个分组**（`modules/activityAlone/view/*.as`），
///   组里就**两关**：`shareDailyDungeonId = "普通mid;噩梦mid"`
///   （真服 `DungeonHelper.json`：魔龙 `500107;500108`、GM切磋 `500120;500127`、
///   邪·悟空 `500114;500115`、邪·瑶瑶 `500137;500138`）。
/// * 组内两关是**普通单人副本族**：`scene.copyHandler.createSinglePlayerCopy` →
///   `finishSingleCopy`（`CreateBattleServerCmd.as:147-160` / `ExitBattleServerCmd.as:72-83`），
///   和九宫塔那几族同源；`difficult==3`、`closeType==3`（不翻牌）、`isShowList==0`。
/// * **进本前官方先问一次服务端准入**：`ActivityAloneMediator.as:52-83` 的
///   `FightPowerManager.checkFightPowerById`（**本地**：`Dungeon[mid].powerMin2`
///   对比角色战力，`FightPowerManager.as:89-98`）→ 通过才 `ModelManager.getCanIn`
///   → `scene.copyHandler.canEnterCopy`，`code==200` 才 `goToBattle`。
///   ⚠️ 2026-10-18 真服探针（test 号）实测：**服务端也卡** ——
///   邪·悟空/邪·瑶瑶/GM切磋的**噩梦关**返回 `500 战力不足750000`，
///   普通关与魔龙（`powerMin2` 是哨兵 `268435455` = 不要求）返回 `200`；
///   已结束的活动返回 `500 活动已经结束`。
/// * 次数 = 整组共享，`DungeonHelper` 首关的 `Dungeon.dailyCountMax`
///   （魔龙/GM切磋 = 2、邪·悟空/邪·瑶瑶 = 1），已用 = 存档 `info.dungeon[mid].dailyCount`；
///   官方算法 `ItemVoManager.getDungeonHelperNumRemain:970-994`（与 `dungeon_modes.dart` 同源）。
///
/// **用户口径（2026-10-18）**：
/// * 「挑战噩梦」开 → 打噩梦关；**战力不够就直接跳过，不退回打普通 boss**（见 [run]）。
/// * 三个都带「刷图次数」参数；默认 = `min(免费次数上限, 剩余次数)`（把今天还剩的免费次数打满）。
///
/// 执行本体**复用刷图引擎**（`dungeon_run_sim.dart::dungeonRunPath`）：
/// 时长 / 抖动 / 星级 / 掉落领取 / 战绩上报都与刷图同一套实现。
const List<String> activityBossRoutes = <String>[
  'scene.copyHandler.canEnterCopy',
  'scene.copyHandler.createSinglePlayerCopy',
  'scene.copyHandler.syncDropInfo',
  'scene.copyHandler.getDungeonTreasureDrop',
  'scene.copyHandler.getDungeonTreasureReward',
  'scene.copyHandler.finishSingleCopy',
  'scene.copyHandler.getCard',
  // 翻牌第二步：`getCard` 只给牌面，`turnCard` 才把第一张（免费）翻到手。
  kTurnCardRoute,
  // 「道具消耗」：回元露走 `useItem`、还魂丹走死亡复活 `resurrect`（用户 2026-10-18）。
  'scene.itemHandler.useItem',
  'scene.copyHandler.resurrect',
  kFreeResurrectRoute,
];

/// 固定 helper type 的活动 boss 任务（「挑战魔龙」= 7、「GM切磋」= 20）。
///
/// 值 = `DungeonHelper.type`（`modules/activityAlone/view/MoLong.as:40` 写死 7、
/// `FightGm2.as:81` 的 `getDungeonHelperNumRemain(20)`）。
///
/// 挑战GM = 12（2026-11-03，依据 = 真服配置表，反编译源里没有 `FightGm.as`）：
/// * `FunctionOpen` 行 `fightGm`（id 65，content「挑战GM」，30 级解锁，activityId 2026）；
/// * `Activity` 表同名活动历次返场行（id 329…2026）的 `dungeonId` 恒为 `500112;500113`，
///   与 `DungeonHelper` type 12 那两行的 `shareDailyDungeonId` 完全一致（type 12
///   不被其它活动占用）；真服 `Dungeon.json`：500112/500113 关名就是「挑战GM（普通/噩梦）」。
/// * 每日 3 次（`Dungeon.dailyCountMax`）；噩梦关 `powerMin2=517000`（本地战力门槛）、
///   普通关禁法宝（`closeMagicWeapon=1`）、噩梦关可用（=0）。
const Map<String, int> kActivityBossHelperTypes = <String, int>{
  'challenge_mo_long': 7,
  'gm_spar': 20,
  // 挑战刑天：`XingTian.as` 的 `getRemain()` 写死 `getDungeonHelperNumRemain(10)`。
  'challenge_xing_tian': 10,
  // 挑战牛魔：`BullKing.as` 的 `getRemain()` 写死 `getDungeonHelperNumRemain(9)`
  // （`XingTian.as` 直接继承 `BullKing` 再改成 10，两者同源）。
  'challenge_bull_king': 9,
  // 挑战GM：`fightGm`（与「GM切磋」`fightGm2` 是两个功能，名字像但不是一个）。
  'challenge_gm': 12,
};

// ---------------------------------------------------------------------------
// 配置读取（**不硬编码 mid / 上限**）
// ---------------------------------------------------------------------------

/// `DungeonHelper` 里 `type == [type]` 的行（按 id 升序）。
List<Map<Object?, Object?>> activityBossHelperRows(
  Object? Function(String)? tables,
  int type,
) {
  final raw = tables?.call('DungeonHelper');
  final src = switch (raw) {
    Map() => raw.values,
    List() => raw,
    _ => const <Object?>[],
  };
  final out = <Map<Object?, Object?>>[
    for (final v in src)
      if (v is Map && asInt(v['type']) == type) v.cast<Object?, Object?>(),
  ];
  out.sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
  return out;
}

/// 活动 boss 组的**两关**（`shareDailyDungeonId`：`[0]` 普通 / `[1]` 噩梦）。
///
/// 读不到 / 不是两关 → 空列表（调用方据此**不表态、不硬发**）。
List<int> activityBossPairMids(Object? Function(String)? tables, int type) {
  final rows = activityBossHelperRows(tables, type);
  if (rows.isEmpty) return const <int>[];
  return idListOf(rows.first['shareDailyDungeonId']);
}

/// 按「挑战噩梦」开关取这一组的关：`true` → 第二关（噩梦），否则第一关（普通）。
///
/// 组里只有 / 读不到第二关时退回第一关（不崩）。
int activityBossPickMid(List<int> pair, bool nightmare) {
  if (pair.isEmpty) return 0;
  if (nightmare && pair.length > 1) return pair[1];
  return pair[0];
}

/// 按「挑战噩梦」选出**实际要打**的关，并顺带降级：选了噩梦但本地战力不够 →
/// 自动改打普通关（用户 2026-11-11 拍板；普通也不够时仍返回普通，由调用方判原因）。
///
/// [power] <= 0 = 战力未知 → 不降级（判不了就别改用户的选择）。
({int mid, bool fellBack}) activityBossEffectiveMid(
  Object? Function(String)? tables,
  int power,
  List<int> pair,
  bool nightmare,
) {
  final picked = activityBossPickMid(pair, nightmare);
  if (!nightmare || picked <= 0 || power <= 0) {
    return (mid: picked, fellBack: false);
  }
  if (activityBossPowerReason(tables, power, picked).isEmpty) {
    return (mid: picked, fellBack: false);
  }
  final normal = activityBossPickMid(pair, false);
  return (mid: normal, fellBack: normal > 0 && normal != picked);
}

/// 这次配置会打到的全部关卡（快速养成当周可能有两组 boss）。
///
/// [power] 有值时按 [activityBossEffectiveMid] 判「噩梦是否降级成普通」——
/// 能力判定（道具栏 / 法宝 / 妖王卡）要跟实际会进的那一关一致。
List<int> activityBossMids(
  Object? Function(String)? tables,
  List<int> types,
  bool nightmare, {
  int power = 0,
}) {
  final out = <int>[];
  for (final t in types) {
    final mid = activityBossEffectiveMid(
      tables,
      power,
      activityBossPairMids(tables, t),
      nightmare,
    ).mid;
    if (mid > 0) out.add(mid);
  }
  return out;
}

/// 当前「挑战噩梦」选择下，这些组能配什么（多组取并集）。
DungeonCapabilities activityBossCapabilities(
  DailyContext ctx,
  List<int> types,
  Map<String, Object?> values,
) {
  final mids = activityBossMids(
    ctx.tables,
    types,
    values['nightmare'] == true,
    power: ctx.power,
  );
  return mergeDungeonCapabilities(<DungeonCapabilities>[
    for (final mid in mids) dungeonCapabilities(ctx, mid),
  ]);
}

/// 这些组的**两档关（普通 / 噩梦）里，有没有任何一档允许用法宝**？
///
/// 用法宝由 `Dungeon.closeMagicWeapon` 决定（配置驱动，不按玩法硬编码）。
/// * 两档**都禁**（GM切磋 `500120;500127`、挑战刑天 `500105;500111`、
///   快速养成 `500114;500115` / `500137;500138` 全是 `closeMagicWeapon=1`）
///   → UI 上的「法宝使用次数 / 法宝抖动」**整项不显示**（用户 2026-10-20）；
/// * 任一档允许（挑战魔龙噩梦 `500108` 是 `0`）→ 保留该项，当前选到禁用档时**置灰**。
bool activityBossMagicWeaponEverUsable(DailyContext ctx, List<int> types) {
  for (final nightmare in const <bool>[false, true]) {
    final caps = activityBossCapabilities(
      ctx,
      types,
      <String, Object?>{'nightmare': nightmare},
    );
    if (caps.magicWeapon) return true;
  }
  return false;
}

/// 这一组**免费次数上限**（整组共享）：`resetType==1` → `challengeNumMax`（周任务），
/// 否则首关 `Dungeon.dailyCountMax`。哨兵 `268435455` / 读不到 → null（**判不了**）。
int? activityBossCap(Object? Function(String)? tables, int type) {
  final rows = activityBossHelperRows(tables, type);
  if (rows.isEmpty) return null;
  final first = rows.first;
  final max = asInt(first['resetType']) == 1
      ? asInt(first['challengeNumMax'])
      : asInt(_dungeonRowOf(tables, asInt(first['id']))?['dailyCountMax']);
  if (max <= 0 || max >= 268435455) return null;
  return max;
}

/// 这一组**今天还能打几次**（整组共享，官方 `getDungeonHelperNumRemain`）。
///
/// `null` = 判不了（表缺 / 上限是哨兵 = 不限次）；`<= 0` = 已用尽。
int? activityBossRemain(
  Object? Function(String)? tables,
  Map<int, int>? dungeonDaily,
  int type,
) {
  final rows = activityBossHelperRows(tables, type);
  if (rows.isEmpty) return null;
  final max = activityBossCap(tables, type);
  if (max == null) return null;
  // 名单可能被多行重复列（同一组共享同一份名单），按**去重后的名单**算。
  final seen = <int>{};
  var used = 0;
  for (final r in rows) {
    for (final id in idListOf(r['shareDailyDungeonId'])) {
      if (seen.add(id)) used += dungeonDaily?[id] ?? 0;
    }
  }
  return (max - used).clamp(0, max);
}

/// 关卡**本地战力门槛**（官方 `FightPowerManager.checkFightPowerById`）：
/// `Dungeon[mid].powerMin2` 是哨兵（真服 `-1`、部分表 `268435455`）/ 读不到 → 不要求（空串）；
/// 角色战力不足 → 返回一句人话原因。
String activityBossPowerReason(
  Object? Function(String)? tables,
  int power,
  int mid,
) {
  final row = _dungeonRowOf(tables, mid);
  if (row == null) return '';
  final need = asInt(row['powerMin2']);
  if (need <= 0 || need >= 268435455) return '';
  if (power >= need) return '';
  return '战力不足（需 ${compactWan(need)}）';
}

/// 「快速养成」当周的 boss 分组（`SpeedDevelop` 单行的 `dungeonHelperType`，
/// `SDPlayerView.as:41` 用它取 `dungeonHelperId`；`ActivityManager.speedDevelopRed:247-268`
/// 同源）。读不到 → 空列表（不猜）。
List<int> speedGrowBossTypes(Object? Function(String)? tables) {
  final t = tables?.call('SpeedDevelop');
  if (t is! Map) return const <int>[];
  for (final v in t.values) {
    if (v is Map && v['dungeonHelperType'] != null) {
      return idListOf(v['dungeonHelperType']);
    }
  }
  return const <int>[];
}

// ---------------------------------------------------------------------------
// 参数
// ---------------------------------------------------------------------------

/// 活动 boss 的参数（「刷图时间 / 时间抖动」的默认值按**当前选的那一关**给，
/// 与刷图同源走 [dungeonFightDefaults]）。
List<TaskParam> activityBossParams(
  DailyContext ctx, {
  required List<int> types,
  required bool withTimes,
}) {
  // 默认值只用于“首次打开”的预填；真正的当前选择由表单值里的 `nightmare` 决定，
  // 切难度时由 `DungeonConfigSpec` 把没被改过的时间/抖动换成新关默认值。
  //
  // **默认打噩梦**（用户 2026-10-30）：所以时长 / 抖动 / 法宝次数这些「按这一关算」
  // 的默认值也按**噩梦关**取，否则开关是开、时长还是普通关的档。
  final firstPair =
      types.isEmpty ? const <int>[] : activityBossPairMids(ctx.tables, types.first);
  final def = dungeonFightDefaults(
    ctx.tables,
    activityBossPickMid(firstPair, true),
    preset: ctx.preset,
  );
  // 法宝 / 妖王卡次数按**当前这一档关的默认刷图时长**分档（与执行层缺键回退同源）。
  final combat = dungeonCombatDefaults(def.clearSec);
  DungeonCapabilities caps(Map<String, Object?> v) =>
      activityBossCapabilities(ctx, types, v);
  // 法宝项：**两档关都禁用法宝**的玩法（GM切磋 / 挑战刑天 / 快速养成）→ 整项隐藏
  // （用户 2026-10-20）；任一档允许（挑战魔龙噩梦）→ 保留并在禁用档置灰。
  final magicWeaponUsable = activityBossMagicWeaponEverUsable(ctx, types);
  // 「刷图次数」默认 = `min(免费次数上限, 剩余次数)`（用户 2026-10-18）——默认把今天还剩的
  // 免费次数都打掉。多组（快速养成当周两个 boss）时按各组之和算。
  var capSum = 0;
  var remainSum = 0;
  var judged = false;
  for (final t in types) {
    final cap = activityBossCap(ctx.tables, t);
    final remain = activityBossRemain(ctx.tables, ctx.dungeonDaily, t);
    if (cap == null || remain == null) continue;
    capSum += cap;
    remainSum += remain;
    judged = true;
  }
  final timesDef = judged ? timesParamDefault(capSum, remainSum) : 1;
  return <TaskParam>[
    if (withTimes)
      TaskParam(
        key: 'times',
        label: '次数',
        kind: TaskParamKind.int,
        def: timesDef,
        min: 1,
        max: 99,
        hint: '最多打几次（默认 = 今天还剩的免费次数；受该玩法每日剩余次数限制，取较小值）',
      ),
    TaskParam(
      key: 'clearSec',
      label: '刷图时间',
      kind: TaskParamKind.int,
      def: def.clearSec,
      min: 1,
      max: 3600,
      hint: '一轮的总时长（秒）；活动 boss 没有三星时间，默认按内置档 60±10 给',
    ),
    fightIntervalParam(ctx.preset),
    // 「挑战噩梦」放在普通区最后（与刷图的「扫荡」开关同一位置，用户 2026-10-18）。
    TaskParam(
      key: 'nightmare',
      label: '挑战噩梦',
      shortLabel: '噩梦',
      kind: TaskParamKind.bool,
      // 只留开关，不再单占一列「挑战噩梦」标签（用户 2026-11-12）。
      toggleOnly: true,
      // **默认打噩梦**（用户 2026-10-30）：模板不再带这个键，初值只来自这里。
      def: true,
      hint: '开：优先打噩梦关；本地战力不够时自动改打普通关（普通也不够才跳过）。关：直接打普通关',
    ),
    TaskParam(
      key: 'jitterSec',
      label: '时间抖动',
      kind: TaskParamKind.int,
      def: def.jitterSec,
      min: 0,
      max: 600,
      advanced: true,
      hint: '每轮总时长上下浮动 ±N 秒（0 = 每次一样长）',
    ),
    // 战绩（用户 2026-10-18 拍板）：活动 boss 的结算也是 `finishSingleCopy` 九字段那颗，
    // 「最高连击」是客户端本地计数 → 给；「法宝次数」只在**这一关没关法宝**时给。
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
    // 法宝（用户 2026-10-20）：两档关都用不了法宝的玩法整项不显示；能用才给，
    // 且当前选到禁用档时置灰（多组时任意一组能用就算能用；运行时按每关再兜底成 0）。
    if (magicWeaponUsable)
      TaskParam(
        key: 'useMagicWeaponCnt',
        label: '法宝使用次数',
        kind: TaskParamKind.int,
        def: combat.magicBase,
        min: 0,
        max: 1000000,
        advanced: true,
        // `closeMagicWeapon=1` 的关（活动 boss 的「普通」关）→ **置灰**。
        enabledWhen: (v) => caps(v).magicWeapon,
        hint: '上报的法宝使用次数；默认按这一档关的默认刷图时长分档：'
            '≥150 秒 3±2、≥100 秒 2±1、≥60 秒 1±1、更短 1±0',
      ),
    if (magicWeaponUsable)
      TaskParam(
        key: 'useMagicWeaponCntJitter',
        label: '法宝抖动',
        kind: TaskParamKind.int,
        def: combat.magicJitter,
        min: 0,
        max: 1000000,
        advanced: true,
        enabledWhen: (v) => caps(v).magicWeapon,
        hint: '每轮在「法宝使用次数 ±N」内随机（0 = 固定）；默认跟着时长档走，见上一项',
      ),
    // Boss卡（妖王卡）：与回元露**同占道具栏那两格**，要**两道闸**都过才用得上
    // （道具栏能用 + `canTakeMonsterCard=1`）→ 不满足就不显示这一项
    // （用户 2026-10-18：福禄寿实测用不了妖王帖，同一判据）。
    TaskParam(
      key: 'useBossCardCnt',
      label: 'Boss卡次数',
      kind: TaskParamKind.int,
      def: combat.bossBase,
      min: 0,
      max: 1000000,
      advanced: true,
      enabledWhen: (v) => caps(v).bossCard,
      hint: '上报的 Boss 卡（妖王卡）使用次数；默认按图的默认刷图时长分档：'
          '≥60 秒 1±1、更短 0±1',
    ),
    TaskParam(
      key: 'useBossCardCntJitter',
      label: 'Boss卡抖动',
      kind: TaskParamKind.int,
      def: combat.bossJitter,
      min: 0,
      max: 1000000,
      advanced: true,
      enabledWhen: (v) => caps(v).bossCard,
      hint: '每轮在「Boss 卡次数 ±N」内随机（0 = 固定）；默认跟着时长档走，见上一项',
    ),
    // 「道具消耗」（用户 2026-10-18：非刷图任务也要能配）：下拉只列**背包里真的有的**
    // 道具；回元露要这一关的道具栏能用才出现，还魂丹任何关都能配。
    // 开关切到噩梦 / 普通时，这里会随表单值重算（不再用打开弹窗那一刻的关卡）。
    TaskParam(
      key: 'consumptions',
      label: '道具消耗',
      kind: TaskParamKind.consumptions,
      advanced: true,
      consumableOptionsFor: (v) => caps(v).consumables,
      // 活动 boss 一次只进一张图。
      consumptionTargets: const <ConsumptionTarget>[
        ConsumptionTarget('1', '本关'),
      ],
      hint: '到点在关卡内自动用道具：道具 = 用哪个，数量 = 用几个；'
          '时间% = 本关的百分之几时用，时间抖动 = 该时点上下浮动多少，'
          '数量抖动 = 数量上下浮动多少。'
          '回元露是道具栏药（只有本关有道具栏时才用得上），还魂丹是死亡复活药（哪关都能用）',
    ),
  ];
}

/// 「挑战魔龙」/「GM切磋」：一个固定 `DungeonHelper.type` 的活动 boss。
class ActivityBossTask implements Task {
  const ActivityBossTask({
    required this.type,
    required this.title,
    required this.helperType,
    required this.functionOpenName,
  });

  final String type;
  final String title;
  final int helperType;

  /// `FunctionOpen` 表的行名（魔龙 `moLong` / GM切磋 `fightGm2`）——
  /// 六面里的「不可执行 · 需 N 级解锁 / 需通关 X」由它给（`functionUnlock` 规则消费）。
  final String functionOpenName;

  @override
  TaskInfo get info => TaskInfo(
        type: type,
        title: title,
        // 用户 2026-10-18：不要问号提示。
        description: '',
        group: '活动',
        sub: '活动BOSS',
        routes: activityBossRoutes,
        functionOpenName: functionOpenName,
        bagRewards: const BagRewards.deferred(),
        params: const <TaskParam>[],
        paramsFor: (ctx) => activityBossParams(ctx,
            types: <int>[helperType], withTimes: true),
        dungeonConfigFor: (ctx) {
          final types = <int>[helperType];
          return DungeonConfigSpec(
            selectionKey: 'nightmare',
            midOf: (v) => activityBossEffectiveMid(
              ctx.tables,
              ctx.power,
              activityBossPairMids(ctx.tables, helperType),
              v['nightmare'] == true,
            ).mid,
            targetMids: (v) => activityBossMids(
              ctx.tables,
              types,
              v['nightmare'] == true,
              power: ctx.power,
            ),
            defaultsFor: (mid) {
              final d = dungeonFightDefaults(ctx.tables, mid);
              return (sec: d.clearSec, jitterSec: d.jitterSec);
            },
            combatDefaultsFor: (mid) =>
                dungeonCombatDefaultsFor(ctx.tables, mid),
          );
        },
        statusCopy: const TaskStatusCopy(),
        spendScope: StockScope.bag,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) =>
      runActivityBoss(ctx, types: <int>[helperType], label: title, withTimes: true);
}

/// 「快速养成·挑战」：当周 `SpeedDevelop.dungeonHelperType` 列出的两个 boss。
class SpeedGrowBossTask implements Task {
  const SpeedGrowBossTask();

  @override
  TaskInfo get info => TaskInfo(
        type: 'speed_grow_boss',
        title: '快速养成·挑战',
        description: '',
        group: '活动',
        sub: '活动BOSS',
        routes: activityBossRoutes,
        functionOpenName: 'speedDevelop',
        bagRewards: const BagRewards.deferred(),
        params: const <TaskParam>[],
        paramsFor: (ctx) => activityBossParams(ctx,
            types: speedGrowBossTypes(ctx.tables), withTimes: true),
        dungeonConfigFor: (ctx) {
          final types = speedGrowBossTypes(ctx.tables);
          return DungeonConfigSpec(
            selectionKey: 'nightmare',
            midOf: (v) {
              if (types.isEmpty) return 0;
              return activityBossEffectiveMid(
                ctx.tables,
                ctx.power,
                activityBossPairMids(ctx.tables, types.first),
                v['nightmare'] == true,
              ).mid;
            },
            targetMids: (v) => activityBossMids(
              ctx.tables,
              types,
              v['nightmare'] == true,
              power: ctx.power,
            ),
            defaultsFor: (mid) {
              final d = dungeonFightDefaults(ctx.tables, mid);
              return (sec: d.clearSec, jitterSec: d.jitterSec);
            },
            combatDefaultsFor: (mid) =>
                dungeonCombatDefaultsFor(ctx.tables, mid),
          );
        },
        statusCopy: const TaskStatusCopy(),
        spendScope: StockScope.bag,
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => runActivityBoss(
        ctx,
        types: speedGrowBossTypes(ctx.tables),
        label: '快速养成·挑战',
        withTimes: true,
      );
}

// ---------------------------------------------------------------------------
// 执行
// ---------------------------------------------------------------------------

/// 跑一批活动 boss 组（每组按「挑战噩梦」取关、按剩余次数开打）。
Future<TaskResult> runActivityBoss(
  TaskContext ctx, {
  required List<int> types,
  required String label,
  required bool withTimes,
}) async {
  if (types.isEmpty) {
    return TaskResult.fail('$label：拿不到关卡配置（存档或配置表没加载）');
  }
  final nightmare = ctx.params['nightmare'] == true;

  // 先把每组要打的关和剩余次数算出来；**次数全为 0** → 今日无事可做。
  // 选噩梦但本地战力不够 → 自动改打普通（普通也不够由下面的战力闸拦）。
  // 需要用户知道、但不单独占行的说明（收尾并进结果行）。
  final notes = <String>[];
  final plan = <({int type, int mid, int rounds})>[];
  var anyRemain = false;
  for (final t in types) {
    final pair = activityBossPairMids(ctx.tables, t);
    final effective = activityBossEffectiveMid(
      ctx.tables,
      ctx.daily?.power ?? 0,
      pair,
      nightmare,
    );
    final mid = effective.mid;
    if (mid <= 0) continue;
    final remain = activityBossRemain(ctx.tables, ctx.daily?.dungeonDaily, t);
    if (remain == null) return TaskResult.fail('$label：拿不到每日次数（配置缺）');
    if (remain > 0) anyRemain = true;
    final rounds = withTimes
        ? asInt(ctx.params['times'], orElse: 1).clamp(1, 99).clamp(0, remain)
        : remain;
    if (rounds <= 0) continue;
    if (effective.fellBack) {
      notes.add('${_nameOf(ctx, mid)} 噩梦战力不足，改打普通');
    }
    plan.add((type: t, mid: mid, rounds: rounds));
  }
  if (plan.isEmpty) {
    return TaskResult.ok(anyRemain ? '$label：没有可打的轮次' : '$label：今日次数已用尽');
  }

  // **战力门槛（本地，与客户端同源）**：降级后仍然不足 → **直接跳过**，一个包都不发。
  for (final p in plan) {
    final reason =
        activityBossPowerReason(ctx.tables, ctx.daily?.power ?? 0, p.mid);
    if (reason.isNotEmpty) {
      final name = _nameOf(ctx, p.mid);
      return TaskResult.fail('$label：$name $reason，已跳过');
    }
  }

  final rng = ctx.rng;
  final sim = BattleSim(
    request: (route, body) => ctx.request(route, body),
    // 结算 / 退本走单独通道：背包满被中止时也要发得出去，否则「次数扣了、
    // 奖励没结算、人还卡在副本里」（W-04，见 `TaskContext.requestEssential`；
    // 2026-11-03 挑战GM 事故：中止后连 `finishSingleCopy` 都被拦）。
    essentialRequest: (route, body) => ctx.requestEssential(route, body),
    rand: rng.nextDouble,
    claimConcurrency: ctx.dropClaimConcurrency,
    sleep: ctx.sleep,
    clock: ctx.clock,
  );
  ctx.quietGains = true;

  // **轮后背包实测**（与刷图同款 `tasks/bag_watch.dart`）：跑前估算拦不住
  // 「第 1 轮把包塞满」的增量，第一轮之后的真实消耗比任何配置估算都准。
  final bagWatch = BagWatch(ctx.bagFree)..start();
  // 腾位白名单（背包-仓库算法，2026-11-09）：关内消耗品 + 还魂丹不搬进仓库。
  final keepNeeds = dungeonKeepNeeds(
    consumptions: consumptionsOf(ctx.params['consumptions']),
  );
  // 跑前背包闸拦下的组（一句人话，收尾时汇总）。
  final skipped = <String>[];
  // 实际要跑的轮数（背包闸跳过的组不计，进度分母才不会虚高）。
  var planned = 0;
  var done = 0;
  var claimed = 0;
  final gained = <String, int>{};
  String? lastErr;

  for (var gi = 0; gi < plan.length; gi++) {
    final p = plan[gi];
    var groupDone = 0;
    // **跑前背包闸**（与刷图同源 `dungeon_bag.dart::dungeonBagPrecheck`）：
    // 这类关配了官方 `bagLimit`（挑战GM 普通关需材料 2 格、噩梦关材料+消耗品
    // 各 1 格），官方进本前 `getHasEnoughBag` 精确判；普通档 `fixedAttribute=1`
    // 打不开背包，只能拦在门外（2026-11-03 事故缺口①：不够时第 1 轮都不进，
    // 次数与道具都不动）。判不够 → **先腾位再重判**（背包-仓库算法，2026-11-09，
    // 与刷图跑前闸同构），腾不出来才跳过。
    String? precheckOf() => dungeonBagPrecheck(
      ctx.tables,
      ctx.bagFree?.call(),
      p.mid,
      classOf: (id) => bagClassOf(ctx.tables?.call('Prop'), id),
      rounds: p.rounds,
    );
    var bagStop = precheckOf();
    if (bagStop != null && ctx.bagWarehouseEnabled) {
      await ctx.makeRoom(needs: keepNeeds);
      bagStop = precheckOf();
    }
    if (bagStop != null) {
      skipped.add(bagStop);
      continue;
    }
    planned += p.rounds;
    final def = dungeonFightDefaults(ctx.tables, p.mid);
    // 法宝 / 妖王卡次数：缺键回退也按**这一关**的默认刷图时长分档（与编辑器的 `def` 同源）。
    final combat = dungeonCombatDefaults(def.clearSec);
    final clearSec =
        asInt(ctx.params['clearSec'], orElse: def.clearSec).clamp(1, 3600);
    final jitterSec =
        asInt(ctx.params['jitterSec'], orElse: def.jitterSec).clamp(0, 600);
    final intervalSec = asInt(ctx.params['intervalSec'], orElse: 1).clamp(0, 3600);
    final name = _nameOf(ctx, p.mid);
    for (var i = 0; i < p.rounds; i++) {
      if (ctx.aborted) break;
      // **停止的唯一检查点**：上一轮（一次进本→结算）跑完，下一轮不再开。
      if (ctx.stopBeforeNextRound('活动BOSS', done: done, total: planned)) break;
      // 「刷图间隔」：第一轮不等，之后每轮开打前等一下（模拟真人节奏、避开频繁请求）。
      if (i > 0 && intervalSec > 0) {
        await ctx.wait(Duration(seconds: intervalSec));
      }
      ctx.progress(
        label: name,
        scope: '第 ${gi + 1}/${plan.length} 组',
        done: groupDone,
        total: p.rounds,
        phase: '进本',
        fraction: p.rounds > 0 ? groupDone / p.rounds : null,
      );
      try {
        final r = await dungeonRunPath(
          ctx,
          sim,
          rng,
          <int>[p.mid],
          clearSec: clearSec,
          jitterSec: jitterSec,
          bossPct: 70,
          hpPct: def.hpPct,
          hpJitterPct: def.hpJitterPct,
          // 「道具消耗」（用户 2026-10-18）：与刷图同一套时间线（回元露 → `useItem`、
          // 还魂丹 → `resurrect`；回元露在本关没道具栏时会**自动跳过不发**）。
          consumptions: consumptionsOf(ctx.params['consumptions']),
          // 战绩：连击照参数（默认 100±50）；法宝**这一关关了法宝就恒 0**
          // （配置 `closeMagicWeapon=1`，界面上也不会显示该项）。
          maxCombo: jitteredStat(
            asInt(ctx.params['maxCombo'], orElse: kDungeonMaxCombo),
            asInt(ctx.params['maxComboJitter'], orElse: kDungeonMaxComboJitter),
            rng.nextDouble(),
          ),
          useMagicWeaponCnt: dungeonMagicWeaponUsable(ctx.tables, p.mid)
              ? () {
                  final fixed = normalizeMagicWeaponCounts(
                    magicBase: asInt(ctx.params['useMagicWeaponCnt'],
                        orElse: combat.magicBase),
                    magicJitter: asInt(ctx.params['useMagicWeaponCntJitter'],
                        orElse: combat.magicJitter),
                    clearSec: clearSec,
                  );
                  return jitteredStat(
                    fixed.magicBase,
                    fixed.magicJitter,
                    rng.nextDouble(),
                  );
                }()
              : 0,
          // Boss卡（妖王卡）：**两道闸都过才报**（道具栏能用 + `canTakeMonsterCard=1`），
          // 否则恒 0 —— 福禄寿同理（三关 `canTakeMonsterCard=0`，实测用不了妖王帖）。
          useBossCardCnt: dungeonBossCardUsable(ctx.tables, p.mid)
              ? jitteredStat(
                  asInt(ctx.params['useBossCardCnt'],
                      orElse: combat.bossBase),
                  asInt(ctx.params['useBossCardCntJitter'],
                      orElse: combat.bossJitter),
                  rng.nextDouble(),
                )
              : 0,
          round: i + 1,
          rounds: p.rounds,
          tag: name,
          scope: '第 ${gi + 1}/${plan.length} 组',
          // 官方进本前先问服务端准入（`canEnterCopy`）；被拒 = 这次没消耗，记失败继续下一组。
          precheckFirst: true,
        );
        claimed += r.drops;
        done++;
        groupDone++;
        for (final e in r.gained.entries) {
          gained[e.key] = (gained[e.key] ?? 0) + e.value;
        }
        // 每轮只刷瞬时行（只报本组进度；掉落由结果行汇总）。
        ctx.progress(
          label: name,
          scope: '第 ${gi + 1}/${plan.length} 组',
          done: groupDone,
          total: p.rounds,
          phase: '完成',
          fraction: p.rounds > 0 ? groupDone / p.rounds : null,
        );
        // **本轮跑完 → 看下一轮还放得下吗**（`tasks/bag_watch.dart`，
        // 2026-11-03 事故缺口②：第 1 轮把包塞满后第 2 轮无脑进）。
        // 打不开背包的关（活动BOSS 普通档）不能挂起（死等），只能如实停。
        if (i + 1 < p.rounds) {
          var stopForBag =
              bagWatch.afterRound(rejectedClaims: sim.claimsRejected);
          if (stopForBag != null) {
            if (canOpenBagIn(ctx.tables, p.mid)) {
              // **先腾位再挂起**（背包-仓库算法，2026-11-09）：腾出来了接着跑。
              if (ctx.bagWarehouseEnabled) {
                await ctx.makeRoom(needs: keepNeeds);
                stopForBag = bagWatch.afterRound();
              }
              if (stopForBag != null) {
                final go =
                    await ctx.pauseForBag(what: label, detail: stopForBag);
                if (!go) break;
                // 用户清完了：重记基线，接着跑（次数已扣的是上一轮，不重算）。
                bagWatch.start();
              }
            } else {
              break;
            }
          }
        }
      } on Object catch (e) {
        lastErr = '$e';
        ctx.log.debug('task', '$label $name 第 ${i + 1}/${p.rounds} 轮失败：$e');
        ctx.progress(
          label: name,
          scope: '第 ${gi + 1}/${plan.length} 组',
          done: groupDone,
          total: p.rounds,
          phase: '第 ${i + 1} 轮失败',
          fraction: p.rounds > 0 ? groupDone / p.rounds : null,
        );
        // **中止兜底**（2026-11-03 事故缺口③「没弹窗」的直接原因）：这轮若是被
        // 「背包满」中止（`syncDropInfo` 被服务端拒 → 公共层置中止），给一次挂起
        // 机会 —— 用户清完包，剩余轮次接着跑（失败那轮已扣的次数不退，如实少报）。
        // 打不开背包的关（普通档）不挂起：清不了包，死等没意义。
        if (ctx.aborted && ctx.abortReason.contains('背包') && i + 1 < p.rounds) {
          if (canOpenBagIn(ctx.tables, p.mid)) {
            // **先腾位再挂起**（背包-仓库算法，2026-11-09）：腾出来了接着跑。
            var freed = false;
            if (ctx.bagWarehouseEnabled) {
              final out = await ctx.makeRoom(needs: keepNeeds);
              freed = out.stored > 0;
            }
            if (freed) {
              bagWatch.start();
              continue;
            }
            final go = await ctx.pauseForBag(
              what: label,
              detail: '${ctx.abortReason}（第 ${i + 1} 轮失败）',
            );
            if (go) {
              bagWatch.start();
              continue;
            }
          } else {
            ctx.log.debug(
                'task', '${bagClosedReasonOf(ctx.tables, p.mid)}，只能停下');
          }
        }
        // P1：不重试；`create` 成功即已扣次数 → 本组不再发后续轮次。
        break;
      }
    }
    if (ctx.aborted) break;
  }

  // 收尾：删掉瞬时行（结果由引擎写的那一条统一报）。
  ctx.finishProgress();
  // 「获得」只在**结果行**报一次（下面的 `TaskResult` → 引擎的 ✅ 行）——
  // 不再单独补一条 `获得（共领 N 件）` 的 info 行（用户 2026-10-20）。
  final gainedText = formatGains(gained, itemName: ctx.itemName);
  if (ctx.aborted) {
    return TaskResult.fail('已中止（${ctx.abortReason}）：$done/$planned 轮');
  }
  if (done == 0) {
    // 全部组都被跑前闸拦下 → 是「跳过」不是「失败」（与刷图同款口径）。
    if (lastErr == null && skipped.isNotEmpty) {
      return TaskResult.ok('跳过：${skipped.join('；')}');
    }
    return TaskResult.fail('$label 失败${lastErr == null ? '' : '：$lastErr'}');
  }
  final skipTail = skipped.isEmpty ? '' : '；跳过 ${skipped.length} 组：${skipped.join('；')}';
  final noteTail = notes.isEmpty ? '' : '；${notes.join('；')}';
  final tail = done < planned ? '（有未完成的轮次）' : '';
  final gain = gainedText == null ? '' : ' · 领 $claimed 件：$gainedText';
  return TaskResult.ok('$label $done/$planned 轮$tail$skipTail$noteTail$gain');
}

/// 关卡名（给日志用）。查不到名字 → `该关卡`（**不吐裸 id**；明细走 debug 级）。
String _nameOf(TaskContext ctx, int mid) =>
    activityBossLevelName(ctx.tables, mid) ?? '该关卡';

/// 关卡名（`Dungeon[mid].name`）；认不出 → null（**不编**，也不吐裸 id）。
String? activityBossLevelName(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  final name = row == null ? null : '${row['name'] ?? ''}'.trim();
  return (name == null || name.isEmpty || name == 'null') ? null : name;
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

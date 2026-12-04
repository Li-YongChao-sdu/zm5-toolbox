import 'dart:math';

import '../core/util.dart';

/// 关卡流程表 —— `assets/gameinfo/DungeonRoute.json`（**生成物**，
/// 生成器 `swf/scripts/gen_dungeon_route.py`；依据地图 `.tmx` 的门 + `Dungeon` 表）。
///
/// **为什么需要它**：很多关的"通关"**不在本关地图里** —— 本关地图只有一扇门，
/// 通向它的 **BOSS 关**（主线 66 关）、**下一层**（九宫塔）或 **随机房间**；
/// 只有走到那扇"结算门"（`bId==0`）的关才结算，服务端再按 `finishBId` 把入口关记账。
/// 所以"刷某一关"实际是"按顺序进一串关卡，只结算最后一关"。
/// 客户端怎么表达、实测怎么验的：`docs/MAP-REF.md §4.2/§5.1`。
///
/// 表里每关三项（都可缺，键 = 入口关 id）：
/// * [main]  = **必经路径**（一条；相对本关，**不含本关 id**）。缺省 `[]` = 进本关 → 结算本关。
/// * [extra] = **额外分支**（一条；隐藏关 / 饰品BOSS 之类），可选做。
/// * [roomPool] / [roomCount] = **随机房间**（九宫塔各层）：先从这个池里随机抽
///   `roomCount` 间（顺序也随机），再接着走 [main]。池空 = 没有随机房。
///
/// 路径语义：`[本关, ...抽到的房间, ...路径]` 按序 `createSinglePlayerCopy`（每关都领掉落），
/// **只有最后一关** `finishSingleCopy`。
class DungeonRoute {
  const DungeonRoute({
    this.main = const <int>[],
    this.extra = const <int>[],
    this.roomPool = const <int>[],
    this.roomCount = 0,
  });

  /// 必经路径（相对本关；空 = 本关自己就能结算）。
  final List<int> main;

  /// 额外分支（相对本关；空 = 没有）。
  final List<int> extra;

  /// 随机房间的候选池（九宫塔各层；空 = 这一关没有随机房）。
  final List<int> roomPool;

  /// 从 [roomPool] 里**随机抽几间**（客户端 `Gateway.randomCount`）。
  final int roomCount;

  bool get hasExtra => extra.isNotEmpty;

  /// 这一关有没有"随机房间"这一段。
  bool get hasRooms => roomPool.isNotEmpty && roomCount > 0;

  /// 表里没有这一关（或表拿不到）= 进本关 → 结算本关。
  static const DungeonRoute none = DungeonRoute();
}

/// 查某关的流程。表拿不到 / 关卡不在表里 / id 非法 → [DungeonRoute.none]。
DungeonRoute dungeonRouteOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return DungeonRoute.none;
  final row = _rowOf(tables?.call('DungeonRoute'), mid);
  if (row == null) return DungeonRoute.none;
  final rooms = row['rooms'];
  final pool = (rooms is Map) ? _pathOf(rooms['pool']) : const <int>[];
  final count = (rooms is Map) ? asInt(rooms['count'], orElse: 0) : 0;
  return DungeonRoute(
    main: _pathOf(row['main']),
    extra: _pathOf(row['extra']),
    roomPool: pool,
    roomCount: count.clamp(0, pool.length),
  );
}

/// 要跑的路径（**一条**，含本关 id，可直接照做）。
///
/// * 不勾额外分支（[withExtra] = false）/ 表里没有额外分支 → 跑**必经**（`main`）。
/// * 勾了（[withExtra] = true）且有额外分支 → 跑**支线**（`extra`），**替换**必经。
///   游戏里"一次只走一扇门"：必经与支线常常收在**同一个结算关**上
///   （如 `14 施雨台` 两条都到 1008），两条都跑会把同一关 `finish` 两遍、掉落双计。
///   所以勾选 = 这一轮**改走那条支线**，不是"主路走完再顺带一趟"。
///
/// 返回的是**单元素列表**（历史接口形状，调用方取 `runs.first`）。
///
/// [pickRooms] = 怎么从房间池里抽（**每次调用都重抽**，与客户端"每次进本重新洗牌"一致；
/// 给了就用它，用于测试注入固定实现）。不给就**走 [rng] 抽**（默认抽法 [shufflePick]）——
/// 生产由 `tasks/dungeon_run.dart` 注入 `TaskContext.rng`（同一个任务内结果确定、跨次随机）。
/// [rng] 也不给时才退回 [_defaultRng]（见其注释）。
List<List<int>> dungeonRuns(
  Object? Function(String)? tables,
  int mid, {
  bool withExtra = false,
  List<int> Function(List<int> pool, int count)? pickRooms,
  Random? rng,
}) {
  if (mid <= 0) return const <List<int>>[];
  final r = dungeonRouteOf(tables, mid);
  final rooms = r.hasRooms
      ? (pickRooms ??
              (pool, count) => shufflePick(pool, count, rng ?? _defaultRng()))(
          r.roomPool, r.roomCount)
      : const <int>[];
  if (withExtra && r.extra.isNotEmpty) {
    return <List<int>>[
      <int>[mid, ...rooms, ...r.extra],
    ];
  }
  return <List<int>>[
    <int>[mid, ...rooms, ...r.main],
  ];
}

/// 生产默认随机源 —— **全文件唯一**创建 `Random()` 的地方（同 `battle_sim.dart::_defaultRand`
/// 的「注入默认值」形态，本文件不再把 `Random()` 裸散在抽取点上）。
///
/// 正常路径：`tasks/dungeon_run.dart` 注入 `TaskContext.rng`（本文件只经 [shufflePick] 用它）；
/// 只有 [chainHasBothSides]（纯 UI 判定，签名被 `ui/widgets/dungeon_editor.dart` 钉死、
/// 拿不到 rng）和旧调用方/测试才会走到这里。
Random _defaultRng() => Random();

/// 从**随机房间池**里抽 [count] 间（顺序也随机）—— 与客户端同义：
/// `ArrayUtils.randArray(pool)` 打乱 → `.length = randomCount` 截前 N 个
/// （`GatewayEntity.as:536-549`）。[rng] 由外部给（任务 `TaskContext.rng` 或测试的固定种子）。
List<int> shufflePick(List<int> pool, int count, Random rng) {
  final copy = <int>[...pool]..shuffle(rng);
  return copy.take(count.clamp(0, copy.length)).toList();
}

/// 取 `{levels: {mid: {...}}}` 里的一行；结构不对返回 null（**不抛**）。
/// **这一关是不是「混合房」**（同一张图里既有小怪、又有 boss）。
///
/// 判据来自配置，不是关卡名：`Dungeon.monsterID` 列出的怪里，既有 `boss==1` 的
/// 又有 `boss!=1` 的。两段都烘进了 `DungeonRoute.json`（`mixed` / `bossMonsters`），
/// 由 `swf/scripts/gen_dungeon_route.py` 生成。
///
/// 为什么要这个：**只有混合房才需要「小怪 / boss 各占多少时间」的占比设置** ——
/// 纯小怪房或纯 boss 房的占比恒为 100% / 0%，显示出来没意义（UI 据此隐藏该设置）。
///
/// 为什么不用关卡名：`1004 瑶池宫-宫殿` 就是 BOSS 关但名字里没有 BOSS，按名字判会漏。
bool isMixedLevelOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return false;
  final v = _topOf(tables?.call('DungeonRoute'))?['mixed'];
  if (v is! Map) return false;
  final raw = v[mid] ?? v['$mid'];
  return raw == true || (raw is num && raw.toInt() != 0);
}

/// 所有 `boss == 1` 的**怪 id**。
///
/// 用来在关内区分「这件掉落是哪个怪掉的」——进本回包 `drops[].monsterId` 就带这个
/// （客户端 `CreateBattleServerCmd.randMonster` 也在读它），从而把小怪掉的铺在
/// 前半段、boss 掉的铺在后半段。
///
/// 同样烘进 `DungeonRoute.json` 的 `bossMonsters` 段 —— `Monster` 表 5000+ 行 / 7 MB，
/// 不值得为此随包发布整张表。
Set<int> bossMonsterIdsOf(Object? Function(String)? tables) {
  final v = _topOf(tables?.call('DungeonRoute'))?['bossMonsters'];
  if (v is! List) return const <int>{};
  return <int>{
    for (final e in v)
      if (e is num && e.toInt() > 0) e.toInt(),
  };
}

/// 一关里**有什么怪**（决定它在时间划分里算哪一边）。
///
/// 三类都可从配置判出来（`Dungeon.monsterID` × `Monster.boss`，烘进
/// `DungeonRoute.json` 的 `mixed` / `bossOnly` 两段），**不看关卡名**
/// —— `1004 瑶池宫-宫殿` 是 BOSS 关但名字里没有 BOSS。
enum LevelSide {
  /// 纯小怪房：有怪、且没有 boss 怪。
  mob,

  /// 纯 boss 房：有怪、且**全是** boss 怪。
  boss,

  /// 混合房：同一张图里既有 boss 怪又有非 boss 怪。
  mixed,

  /// 认不出（表缺失 / 这关没有怪列表）。
  unknown,
}

/// 这关是纯小怪房 / 纯 boss 房 / 混合房。
///
/// 三个名单都在 `DungeonRoute.json` 里（`mobOnly` / `bossOnly` / `mixed`）。
/// **三份都要有**，否则「纯小怪房」和「这关没有怪列表」会混成同一种。
LevelSide levelSideOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return LevelSide.unknown;
  final top = _topOf(tables?.call('DungeonRoute'));
  if (top == null) return LevelSide.unknown;
  if (_flagIn(top['mixed'], mid)) return LevelSide.mixed;
  if (_flagIn(top['bossOnly'], mid)) return LevelSide.boss;
  if (_flagIn(top['mobOnly'], mid)) return LevelSide.mob;
  return LevelSide.unknown;
}

/// `mixed` / `bossOnly` 段是 `{id: true}` 的形状；认得 true / 非 0 数字。
bool _flagIn(Object? seg, int mid) {
  if (seg is! Map) return false;
  final v = seg[mid] ?? seg['$mid'];
  return v == true || (v is num && v.toInt() != 0);
}

/// 这一轮（链）里**既有小怪内容又有 boss 内容**吗 = 占比设置才有意义。
///
/// 两种「有」都算（用户要求 A、B 两种都支持）：
/// * **跨关**：链上既有纯小怪关、又有纯 boss 关
///   （例 `14 → 1009 → 1010 → 1008`：前三关小怪、末关 boss）；
/// * **关内**：链上某一关是混合房（同一张图既有小怪又有 boss，例 `5 天墉城墙`）。
///
/// `unknown` 两边都不算 —— 认不出就别声称「这里有小怪」。
bool chainHasBothSides(Object? Function(String)? tables, int mid) {
  final runs = dungeonRuns(tables, mid);
  if (runs.isEmpty) return false;
  var hasMob = false;
  var hasBoss = false;
  for (final m in runs.first) {
    switch (levelSideOf(tables, m)) {
      case LevelSide.mob:
        hasMob = true;
      case LevelSide.boss:
        hasBoss = true;
      case LevelSide.mixed:
        hasMob = true;
        hasBoss = true;
      case LevelSide.unknown:
        break;
    }
  }
  return hasMob && hasBoss;
}

/// 表顶层（结构不对返回 null，**不抛**；`levels` / 平铺两种形状都认）。
Map<Object?, Object?>? _topOf(Object? table) {
  if (table is! Map) return null;
  return table;
}

Map<Object?, Object?>? _rowOf(Object? table, int mid) {
  if (table is! Map) return null;
  final levels = table['levels'];
  if (levels is! Map) return null;
  final row = levels['$mid'] ?? levels[mid];
  return row is Map ? row.cast<Object?, Object?>() : null;
}

/// 路径数组 → 关卡 id 列表（丢掉非正数/非数字，防脏数据；顺序即执行顺序）。
List<int> _pathOf(Object? v) {
  if (v is! List) return const <int>[];
  final out = <int>[];
  for (final e in v) {
    final n = asInt(e, orElse: 0);
    if (n > 0 && !out.contains(n)) out.add(n);
  }
  return out;
}

/// 「刷图项」的定义与关卡行 —— 日常页「副本」组**一张表**的唯一事实源。
///
/// 一次刷图 = 一个**刷图项**（主线 / 精英 / 噩梦 / 十殿 / … / 天树王）。每个项：
/// * 有自己的任务类型（`dungeon_main` …），方案里一行就是一项；
/// * 关卡表是**项**的属性（不再有「档位 ▸ 大地图 ▸ 关区」三层 tab）；
/// * 每关可配「次数 / 扫荡 / 刷隐藏关」，整体配「模式」与「材料处理」。
///
/// 本文件**只读配置表与存档事实**，不发请求、不写任何状态。
library;

import '../battle/dungeon_route.dart' show dungeonRouteOf;
import '../core/util.dart';
import 'daily_task.dart';
import 'defaults_catalog.dart' show categoryKeyOfLevel;
import 'dungeon_defaults.dart' show dungeonLevelDefaults;
import 'dungeon_index.dart' show dungeonAreasOf, dungeonBandOf;
import 'dungeon_modes.dart';
import 'dungeon_refine.dart';
import 'dungeon_run_params.dart'
    show dungeonDailyCap, dungeonItemBarUsable;
import 'task.dart';

/// 刷图项的「玩法族」—— 决定模式下拉、材料处理、次数口径。
enum DungeonItemFlavor {
  /// 主线：逐关计次、不烧次数、**不限每关次数与总和**；有「一键通关」。
  main,

  /// 精英：逐关每日 2 次；有「一键通关 / 补强化石」；有材料处理。
  elite,

  /// 噩梦：共享宝箱每日 2 次；自定义 + 一键通关（不领宝箱一路通，用户 2026-11-03 四轮）。
  nightmare,

  /// `DungeonHelper` 玩法组（十殿 / 神兽森林 / …），整组共享每日次数。
  mode,
}

/// 一个刷图项。
class DungeonItem {
  const DungeonItem({
    required this.type,
    required this.title,
    required this.flavor,
    this.helperTypes = const <int>[],
    this.difficult,
    this.material = false,
    this.settingsCategory,
  });

  /// 任务类型（进方案步骤、进注册表）。
  final String type;

  /// 显示名（也是任务标题）。
  final String title;

  final DungeonItemFlavor flavor;

  /// `DungeonHelper.type`（**按顺序**收关；九宫玄塔把 1 / 8 两组并成一项）。
  final List<int> helperTypes;

  /// `Dungeon.difficult`（主线 0 / 精英 1 / 噩梦 2）；玩法组为空。
  final int? difficult;

  /// 有没有「材料处理」（主线、精英有；其余没有）。
  final bool material;

  /// 刷图设置里的分类 key（只有**单一分类**的项有；九宫玄塔按关卡现判）。
  final String? settingsCategory;

  bool get isMode => flavor == DungeonItemFlavor.mode;

  /// 主线：次数与总和都不设限（用户 2026-11-03）。
  bool get freeTimes => flavor == DungeonItemFlavor.main;

  /// 支持哪几种模式（下拉里的顺序）。
  List<DungeonItemMode> get modes {
    // 九宫塔的层级解锁是 `Dungeon.prevId` 链：`100021.prevId='100014;9'`
    // （九宫一层房间 + 普通主线「玉英宫」）、`100031.prevId='100021;15'`，
    // 客户端 `NineTower1View.checkPrevId`（:273-331）逐条判断。
    // 所以只有这一项开放逐层推进的「一键通关」，其它玩法组仍只有自定义。
    if (type == 'dungeon_nine_tower') {
      return const <DungeonItemMode>[
        DungeonItemMode.custom,
        DungeonItemMode.unlockNext,
      ];
    }
    // 十殿：自定义 + 养心法（按品阶刷丹药对应关卡）。
    if (type == 'dungeon_ten_yama') {
      return const <DungeonItemMode>[
        DungeonItemMode.custom,
        DungeonItemMode.heartMethod,
      ];
    }
    // 天树王 tab0：自定义 + 支线任务（三关对应三条支线，整组共享 2 次/天）。
    if (type == 'dungeon_tree_king') {
      return const <DungeonItemMode>[
        DungeonItemMode.custom,
        DungeonItemMode.branchQuest,
      ];
    }
    return switch (flavor) {
      DungeonItemFlavor.main => const <DungeonItemMode>[
        DungeonItemMode.custom,
        DungeonItemMode.clearAll,
        DungeonItemMode.ornament,
      ],
      DungeonItemFlavor.elite => const <DungeonItemMode>[
        DungeonItemMode.custom,
        DungeonItemMode.clearAll,
        DungeonItemMode.needStone,
      ],
      // 噩梦也有「一键通关」：不领共享宝箱一路通关（保住每日次数），
      // 直到下一关未解锁就停（用户 2026-11-03 四轮）。
      DungeonItemFlavor.nightmare => const <DungeonItemMode>[
        DungeonItemMode.custom,
        DungeonItemMode.clearAll,
      ],
      _ => const <DungeonItemMode>[DungeonItemMode.custom],
    };
  }
}

/// 刷图项的「怎么选关」。
enum DungeonItemMode {
  /// 自定义：按表格里填了次数的关跑。
  custom,

  /// 一键通关：按表内顺序一路通关（跳过已通的），**直到下一关未解锁就停**
  /// （用户 2026-11-03 四轮：不是跳过门槛继续打后面的关）。
  ///
  /// 精英 / 噩梦的关都挂着「需先通关主线同名关」的前置，所以**配置时不拦**、
  /// 真跑到那一关再按当时存档判（七轮补丁：方案里前面的步骤可能先把主线打通）。
  clearAll,

  /// 补强化石：只跑「已解锁且掉的强化石高于当前最低强化阶段」的关，
  /// 每关**用完当日次数**（用户 2026-11-03 四轮：不是每关只打 1 次）。
  needStone,

  /// 一键通关（只有九宫塔）：按表内顺序逐个打「还没通关、现在能进」的下一关，
  /// 每关 1 次；可选「通关到哪一关」（含）；被表外条件卡住 / 到终点时
  /// 回头重复打最后一关，把当天次数用完。
  ///
  /// 九宫塔层级解锁看 `Dungeon.prevId`（`100021.prevId='100014;9'`），
  /// 客户端 `NineTower1View.checkPrevId`（:273-331）逐条判断。
  unlockNext,

  /// 养心法（只有十殿阎罗）：按品阶养 1p 心法，从最低未满的一品开始刷；
  /// 该品丹药还炼不了时，退到能炼的最高品阶对应关卡。
  heartMethod,

  /// 支线任务（只有天树王）：按支线任务进度打 700101 / 700201 / 700301，
  /// 三条支线都完成后每天刷 700301（整组共享 2 次/天，本次不领奖）。
  branchQuest,

  /// 刷饰品（只有主线）：只选有隐藏图的关、单图设次数、走隐藏支线；
  /// **每局后自动卖掉背包里同种类战力更低的饰品**（不比品质，在穿 / 锁定不动）。
  ornament,
}

/// 模式文案（下拉）。
String dungeonItemModeLabel(DungeonItemMode m) => switch (m) {
  DungeonItemMode.custom => '自定义',
  DungeonItemMode.clearAll => '一键通关',
  DungeonItemMode.needStone => '补强化石',
  DungeonItemMode.unlockNext => '一键通关',
  DungeonItemMode.heartMethod => '养心法',
  DungeonItemMode.branchQuest => '支线任务',
  DungeonItemMode.ornament => '刷饰品',
};

/// 模式的一句话说明（问号弹出；五轮：简短直接）。
String dungeonItemModeHint(DungeonItemMode m) => switch (m) {
  DungeonItemMode.custom => '按表格里填的次数跑，没填 = 不刷',
  DungeonItemMode.clearAll => '按顺序通关，到所选关或下一关没解锁就停；噩梦不领宝箱',
  DungeonItemMode.needStone =>
    '只刷掉落强化石不低于当前所需阶段的关，每关打满当日次数',
  DungeonItemMode.unlockNext =>
    '按顺序把还没通的下一关各打 1 次，可设通关到哪一关；卡住或到终点后用剩余次数重复最后一关',
  DungeonItemMode.heartMethod =>
    '按品阶养 1p 心法：最低没满的一品能炼就刷它；炼不了就继续刷能炼的最高品阶',
  DungeonItemMode.branchQuest =>
    '从「驱逐青鸾」开始打没完成的支线；三条都完成后每天刷「金翅大鹏雕」',
  DungeonItemMode.ornament =>
    '只选有隐藏图的关、单图设次数、走隐藏支线；每局后自动卖掉背包里同种类战力更低的饰品',
};

/// **全部刷图项**（日常页「副本」组的行，按这个顺序）。
const List<DungeonItem> kDungeonItems = <DungeonItem>[
  DungeonItem(
    type: 'dungeon_main',
    title: '主线',
    flavor: DungeonItemFlavor.main,
    difficult: 0,
    material: true,
    settingsCategory: 'dungeon_normal',
  ),
  DungeonItem(
    type: 'dungeon_elite',
    title: '精英',
    flavor: DungeonItemFlavor.elite,
    difficult: 1,
    material: true,
    settingsCategory: 'dungeon_elite',
  ),
  DungeonItem(
    type: 'dungeon_nightmare',
    title: '噩梦',
    flavor: DungeonItemFlavor.nightmare,
    difficult: 2,
    settingsCategory: 'dungeon_nightmare',
  ),
  DungeonItem(
    type: 'dungeon_ten_yama',
    title: '十殿阎罗',
    flavor: DungeonItemFlavor.mode,
    helperTypes: <int>[3],
    settingsCategory: 'dungeon_ten_yama',
  ),
  DungeonItem(
    type: 'dungeon_pet_forest',
    title: '神兽森林',
    flavor: DungeonItemFlavor.mode,
    helperTypes: <int>[25],
    settingsCategory: 'dungeon_pet_forest',
  ),
  DungeonItem(
    type: 'dungeon_wxsg',
    title: '万象古树',
    flavor: DungeonItemFlavor.mode,
    helperTypes: <int>[27],
    settingsCategory: 'dungeon_wxsg',
  ),
  // 九宫塔整族（用户 2026-11-03 六轮：九宫玄塔 / 精英九宫玄塔 / 四象宝塔 /
  // 七宝玲珑塔**并成一个任务**）—— 四个 `DungeonHelper.type` 本来就**共享同一份
  // 每日次数名单**，一个任务正好一个次数口径。表里按大地图分节显示。
  DungeonItem(
    type: 'dungeon_nine_tower',
    title: '九宫玄塔',
    flavor: DungeonItemFlavor.mode,
    helperTypes: <int>[1, 8, 13, 21],
  ),
  DungeonItem(
    type: 'dungeon_tree_king',
    title: '天树王',
    flavor: DungeonItemFlavor.mode,
    helperTypes: <int>[4],
    settingsCategory: 'dungeon_tree_king',
  ),
];

/// 按任务类型找刷图项（不是刷图项 → null）。
DungeonItem? dungeonItemOf(String type) {
  for (final i in kDungeonItems) {
    if (i.type == type) return i;
  }
  return null;
}

/// 一关在「刷图项」表里的那一行。
class DungeonItemLevel {
  const DungeonItemLevel({
    required this.id,
    required this.name,
    required this.areaName,
    required this.band,
    required this.passed,
    required this.gateReason,
    required this.requirements,
    required this.freeRuns,
    required this.dailyCap,
    required this.sweepable,
    required this.sweepReason,
    required this.hasExtra,
    required this.stoneRank,
    required this.defaultsSec,
    required this.canUseItemBar,
    this.eliteId,
    this.isEliteNineTower = false,
  });

  final int id;
  final String name;

  /// 大地图名（表格分节标题）；认不出 → `其它`。
  final String areaName;
  final int band;

  /// 存档里已通关。
  final bool passed;

  /// 硬门槛（等级 / 前置 / 进入道具）；空 = 能配。
  final String gateReason;

  /// **通关要求全文**（不论当前是否已满足）：`需 36 级；需先通关「精英天雷门」`。
  /// 名字 Tooltip 用它；没有任何要求 = `无通关要求`。
  final String requirements;

  /// 今日还能免费跑几次（`null` = 不限次 / 判不了）。
  final int? freeRuns;

  /// 每日免费上限（`null` = 不限次 / 判不了）。
  final int? dailyCap;

  /// `Sweep` 表里有这一关（扫荡这一列出不出现）。
  final bool sweepable;

  /// 扫荡现在不可用的原因（空 = 可用）。
  final String sweepReason;

  /// 这一关流程里有隐藏关 / 支线（"刷隐藏关"这一列出不出现）。
  final bool hasExtra;

  /// 这关掉的强化石阶段（「补强化石」判据）；没有 → null。
  final int? stoneRank;

  /// 这一关的默认每轮时长（设置页没配时的回退值，也给表格做提示）。
  final int defaultsSec;

  /// 有没有道具栏（回元露能用）；目前只用于表头提示，暂无列。
  final bool canUseItemBar;

  /// 九宫塔普通层对应的**精英层 id**（表格里那一行的「精英」开关）；
  /// 其它项 / 精英行自身 → null。
  final int? eliteId;

  /// 这一行是九宫塔的**精英层**（不再单独列出，只做实际打图的目标行）。
  final bool isEliteNineTower;
}

/// 构建某个刷图项的关卡行（顺序 = 表里的顺序）。
///
/// [clearAllGate]：一键通关专用 —— **本项自己表内的前置关不当作门槛**。
/// 一键通关就是顺着 `prevId` 链一关关往前打，而存档快照是任务开始那一刻的：
/// 第 1 关刚打通，第 2 关仍会看到「需先通关第 1 关」，于是永远只打一关
/// （用户 2026-11-03 七轮实测：主线 / 精英都只跑了 1 关）。
/// 表**外**的前置（精英 / 噩梦要求的同名主线关）、等级、进入道具照样算门槛。
List<DungeonItemLevel> dungeonItemLevels(
  DailyContext ctx,
  DungeonItem item, {
  bool clearAllGate = false,
}) {
  final byId = <int, Map<Object?, Object?>>{
    for (final r in _rowsOf(ctx.tables?.call('Dungeon')))
      asInt(r['id']): r,
  };
  final areas = dungeonAreasOf(ctx.tables);
  final ids = dungeonItemLevelIds(ctx, item);
  final ignorePrev = clearAllGate ? ids.toSet() : const <int>{};
  final isNineTower = item.type == 'dungeon_nine_tower';
  final out = <DungeonItemLevel>[];
  for (final id in ids) {
    final row = byId[id];
    if (row == null) continue;
    final mode = dungeonModeOfLevel(ctx.tables, id);
    final isEliteNineTower = isNineTower && mode?.type == 8;
    final eliteId = isNineTower && !isEliteNineTower
        ? nineTowerEliteIdOf(ctx.tables, id)
        : null;
    final band = dungeonBandOf('${row['mapURL'] ?? ''}') ?? 0;
    // 地图区间表里找不到对应分组时**不给小节名**（用户 2026-11-12：
    // 原来兜底成「其它」，全是这几关时等于多了一条没信息量的表头）。
    var areaName = '';
    for (final a in areas) {
      if (a.covers(band)) {
        areaName = a.name;
        break;
      }
    }
    final def = dungeonLevelDefaults(ctx.tables, id);
    out.add(
      DungeonItemLevel(
        id: id,
        name: '${row['name'] ?? id}',
        areaName: areaName,
        band: band,
        passed: (ctx.passedLevels?[id] ?? 0) > 0,
        gateReason: dungeonLevelGateReason(ctx, row, ignorePrev: ignorePrev),
        requirements: dungeonLevelRequirementsOf(ctx, row),
        freeRuns: dungeonFreeRuns(ctx, id),
        dailyCap: dungeonDailyCap(ctx.tables, id),
        sweepable: sweepAvailable(ctx.tables, id),
        sweepReason: dungeonSweepDisabledReason(ctx.tables, id, ctx),
        hasExtra: dungeonRouteOf(ctx.tables, id).hasExtra,
        stoneRank: eliteStoneRankOf(ctx.tables, id),
        defaultsSec: def.clearSec,
        canUseItemBar: dungeonItemBarUsable(ctx.tables, id),
        eliteId: eliteId,
        isEliteNineTower: isEliteNineTower,
      ),
    );
  }
  return out;
}

/// 某个刷图项**当前可选的模式**（用户 2026-11-09：整项全部通关后隐藏「一键通关」）。
///
/// 判据 = 该项所有关卡都已通关（`passNum > 0`），且只对带一键通关的
/// 主线 / 精英 / 噩梦生效；关卡表读不到/为空时不隐藏（判不了不猜）。
///
/// [forRun] 决定这条隐藏规则管不管（用户 2026-11-13）：
/// * `true`（`▶ 运行`）→ 全部通关后不再给「一键通关」（跑了也没东西可领）；
/// * `false`（`+ 加入方案` / 编辑步骤）→ **照常显示**：方案是长期配置，
///   今天通关不代表以后不再需要一键通关。
List<DungeonItemMode> dungeonItemModesFor(
  DailyContext ctx,
  DungeonItem item, {
  List<DungeonItemLevel>? levels,
  bool forRun = false,
}) {
  final modes = item.modes;
  if (!forRun) return modes;
  if (!modes.contains(DungeonItemMode.clearAll)) return modes;
  if (item.flavor != DungeonItemFlavor.main &&
      item.flavor != DungeonItemFlavor.elite &&
      item.flavor != DungeonItemFlavor.nightmare) {
    return modes;
  }
  final rows = levels ?? dungeonItemLevels(ctx, item);
  if (rows.isEmpty || rows.any((r) => !r.passed)) return modes;
  return <DungeonItemMode>[
    for (final m in modes)
      if (m != DungeonItemMode.clearAll) m,
  ];
}

/// 这个模式能不能配「时光能量换次数」（用户 2026-11-11 拍板）。
///
/// * 噩梦 / 神兽森林 / 万象古树：只有自定义；
/// * 十殿阎罗：自定义 + 养心法；九宫玄塔：自定义 + 一键通关；
/// * 天树王：自定义 + 支线任务；
/// * 其余（主线 / 精英 / 一键通关 / 补强化石 / 刷饰品）**没有兑换** ——
///   主线 / 精英不烧共享次数，一键通关不领宝箱、刷饰品只清背包，都不该花能量换次数。
bool dungeonItemModeAllowsExchange(DungeonItem item, DungeonItemMode mode) {
  switch (item.type) {
    case 'dungeon_nightmare':
    case 'dungeon_pet_forest':
    case 'dungeon_wxsg':
      return mode == DungeonItemMode.custom;
    case 'dungeon_ten_yama':
      return mode == DungeonItemMode.custom ||
          mode == DungeonItemMode.heartMethod;
    case 'dungeon_nine_tower':
      return mode == DungeonItemMode.custom ||
          mode == DungeonItemMode.unlockNext;
    case 'dungeon_tree_king':
      return mode == DungeonItemMode.custom ||
          mode == DungeonItemMode.branchQuest;
  }
  return false;
}

/// 某个刷图项包含哪些关卡 id（顺序 = 表里的顺序）。
List<int> dungeonItemLevelIds(DailyContext ctx, DungeonItem item) {
  final rows = _rowsOf(ctx.tables?.call('Dungeon'));
  final byId = <int, Map<Object?, Object?>>{for (final r in rows) asInt(r['id']): r};
  switch (item.flavor) {
    case DungeonItemFlavor.main:
      return <int>[
        for (final id in dungeonMainStoryIds(ctx.tables))
          if (byId.containsKey(id)) id,
      ];
    case DungeonItemFlavor.elite:
    case DungeonItemFlavor.nightmare:
      final want = item.difficult ?? 1;
      final ids = <int>[
        for (final r in rows)
          if (asInt(r['difficult']) == want && asInt(r['isShowList']) == 1)
            asInt(r['id']),
      ]..sort();
      return ids;
    case DungeonItemFlavor.mode:
      final modes = dungeonModesOf(ctx.tables);
      final ids = <int>[];
      for (final t in item.helperTypes) {
        for (final m in modes) {
          if (m.type != t) continue;
          for (final id in m.levelIds) {
            if (!ids.contains(id) && byId.containsKey(id)) ids.add(id);
          }
        }
      }
      return ids;
  }
}

/// 主线关 id 链（`id=1` 顺 `nextId` 走到底）；表缺 → 空。
Set<int> dungeonMainStoryIds(Object? Function(String)? tables) {
  final byId = <int, Map<Object?, Object?>>{
    for (final r in _rowsOf(tables?.call('Dungeon'))) asInt(r['id']): r,
  };
  final out = <int>{};
  var id = 1;
  while (byId.containsKey(id) && out.add(id)) {
    final nx = asInt(byId[id]!['nextId'], orElse: -1);
    if (nx <= 0 || nx == 268435455) break;
    id = nx;
  }
  return out;
}

/// 服务端是否已确认这一项**今日免费次数用完**（组内任一关被 `canEnterCopy` 拒过）。
///
/// 镜像里的 `dailyCount` 和服务端不一致时（兑换次数把某一关减回去了、快照滞后），
/// 这一条让界面别再许一个执行层给不了的承诺。**买成功次数后会被清掉**
/// （`SpendAdmission.after`），所以它只表达"服务端最近一次说的是用完"。
bool dungeonItemFreeExhausted(DailyContext ctx, DungeonItem item) {
  if (ctx.freeExhaustedMids.isEmpty) return false;
  return dungeonItemLevelIds(ctx, item).any(ctx.freeExhaustedMids.contains);
}

/// 这一项今天还能刷几次（`null` = 不共享 / 不限次 / 判不了）。
///
/// **与执行层同一口径**：逐关 / 共享组 / 共享宝箱池三道闸取最小
/// （[dungeonFreeRuns]，与 `runDungeonLevel` 每轮开打前用的是同一个函数）。
/// 以前这里只报「组上限 − Σ 已刷」，逐关额度先到顶时会出现
/// 「界面说还剩 1 次、执行层一关都不让进」（用户 2026-11-13 九宫塔截图）。
///
/// 主线 / 精英逐关计次、彼此独立 → 整项没有一个能代表全部的剩余，返回 null。
int? dungeonItemSharedRemain(DailyContext ctx, DungeonItem item) {
  if (item.flavor == DungeonItemFlavor.main ||
      item.flavor == DungeonItemFlavor.elite) {
    return null;
  }
  final ids = dungeonItemLevelIds(ctx, item);
  if (ids.isEmpty) return null;
  // 服务端已经说过这一组免费用完：本地计数再怎么算都不该再报「还剩 N 次」。
  if (dungeonItemFreeExhausted(ctx, item)) return 0;
  int? min;
  for (final id in ids) {
    final left = dungeonFreeRuns(ctx, id);
    if (left == null) continue;
    if (min == null || left < min) min = left;
  }
  if (min != null) return min;
  // 三道闸都不适用（不限次）→ 保持原来的「不共享」语义。
  final first = ids.first;
  final mode = dungeonModeOfLevel(ctx.tables, first);
  if (mode != null) {
    final remain = dungeonSharedRemain(ctx, mode);
    if (remain != null) return remain;
  }
  final row = _dungeonRowOf(ctx.tables, first);
  if (row == null) return null;
  final share = dungeonTreasureShareId(ctx.tables, row);
  if (share <= 0) return null;
  final pool = ctx.dungeonTreasure;
  if (pool == null) return null;
  return (pool[share] ?? 0).clamp(0, 1 << 30);
}

/// 这一项**整组共享**的每日上限（与 [dungeonItemSharedRemain] 同源）；不共享 → null。
int? dungeonItemSharedCap(DailyContext ctx, DungeonItem item) {
  if (item.flavor == DungeonItemFlavor.main ||
      item.flavor == DungeonItemFlavor.elite) {
    return null;
  }
  final ids = dungeonItemLevelIds(ctx, item);
  if (ids.isEmpty) return null;
  final first = ids.first;
  final mode = dungeonModeOfLevel(ctx.tables, first);
  if (mode != null && mode.sharedDaily && mode.dailyMax > 0 && mode.dailyMax < 268435455) {
    return mode.dailyMax;
  }
  final row = _dungeonRowOf(ctx.tables, first);
  if (row == null) return null;
  final share = dungeonTreasureShareId(ctx.tables, row);
  if (share <= 0) return null;
  // 宝箱池的「上限」= 今天开箱前的最大次数（`DungeonGrade.openBoxNum` 未随包）→
  // 用「当前剩余 + 今天已开」算不出来，所以只给剩余；上限按剩余兜底（输入框不超剩余）。
  return null;
}

/// **输入框允许的最大次数**（单项）：
/// * 主线：999999（不设限，用户 2026-11-03）；
/// * 其余：该关每日上限（判不了 → 999999）。
int dungeonItemLevelMaxTimes(DungeonItem item, DungeonItemLevel level) {
  if (item.freeTimes) return 999999;
  return level.dailyCap ?? 999999;
}

/// 某一关当前可跑的次数上限（**运行**时按今日剩余，加入方案时按每日上限）。
int dungeonItemLevelCap(
  DungeonItem item,
  DungeonItemLevel level, {
  required bool forRun,
}) {
  if (item.freeTimes) return 999999;
  if (forRun) return level.freeRuns ?? level.dailyCap ?? 999999;
  return level.dailyCap ?? 999999;
}

/// 这一关现在的默认次数（表格初值）：能刷几次就给几次（最多到上限）。
int dungeonItemDefaultTimes(
  DungeonItem item,
  DungeonItemLevel level, {
  required bool forRun,
}) {
  if (item.freeTimes) return 1;
  final cap = dungeonItemLevelCap(item, level, forRun: forRun);
  if (cap <= 0) return 0;
  return cap;
}

/// 某一关走哪一份「刷图设置」分类（九宫玄塔合并后按关卡现判）。
///
/// 单一分类的项直接用 [DungeonItem.settingsCategory]；九宫玄塔没有单一分类，
/// 走 [categoryKeyOfLevel]（普通层 → `dungeon_nine_tower`，精英层 → `_elite`）。
String? dungeonItemCategoryOf(
  Object? Function(String)? tables,
  DungeonItem item,
  int mid,
) {
  final own = item.settingsCategory;
  if (own != null) return own;
  if (mid <= 0) return null;
  return categoryKeyOfLevel(tables, mid);
}

Map<Object?, Object?>? _dungeonRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  for (final r in _rowsOf(tables?.call('Dungeon'))) {
    if (asInt(r['id']) == mid) return r;
  }
  return null;
}

List<Map<Object?, Object?>> _rowsOf(Object? table) {
  final src = switch (table) {
    Map() => table.values,
    List() => table,
    _ => const <Object?>[],
  };
  return <Map<Object?, Object?>>[
    for (final v in src)
      if (v is Map) v.cast<Object?, Object?>(),
  ];
}

/// 刷图的**参数与关卡选择器** —— 从 `dungeon_run.dart` 拆出（只搬不改）。
///
/// 编辑器侧：步骤参数清单（关卡 / 扫荡 / 次数 / 时间 / 抖动 / 间隔 / 道具 / boss 时间占比 /
/// 剩余生命 / 生命抖动 / 隐藏关）+ 步骤行摘要 + 关卡选择器（读 `Dungeon`/`DungeonHelper`
/// 表 + 存档分组、置灰）。**纯读表 / 读存档，不发请求**。
library;

import 'dart:convert';

import '../battle/dungeon_route.dart';
import '../battle/item_use.dart';
import '../battle/material_deal.dart';
import '../core/util.dart';
import 'dungeon_defaults.dart';
import 'dungeon_modes.dart';
import 'dungeon_run_plan.dart';
import 'revive.dart';
import 'task.dart';

export '../battle/item_use.dart' show kReviveItemId;

/// 刷图「战绩」项的**默认基准 / 抖动**（任务参数的 `def` 与执行层缺键回退
/// **同一处给**，防两处漂移）。
///
/// 连击**按图的默认刷图时长分档**（见 [comboForClearSec]）；法宝 / 妖王卡同理
/// （见 [dungeonCombatDefaults]）。下面这对常量是**非刷图任务**（镇妖塔 / 活动BOSS /
/// 福禄寿）的连击默认，刷图本身不再用它们。
const int kDungeonMaxCombo = 100;
const int kDungeonMaxComboJitter = 50;
const int kDungeonBossCardCnt = 2;
const int kDungeonBossCardCntJitter = 2;

/// 「刷图次数」参数的默认值 —— **`min(免费次数上限, 剩余次数)`**（用户 2026-10-18 拍板）：
/// 默认 = 把今天**还剩的免费次数**都打掉。
///
/// [remain] 判不了（null / ≤0）→ 1（给个能显示的值；任务自己再按「今日次数」兜底）。
int timesParamDefault(int cap, int? remain) {
  final r = remain ?? 0;
  if (r <= 0) return 1;
  return (cap > 0 && cap < r) ? cap : r;
}

/// 「刷图次数」的**静态提示**：只讲规则，不写「今天还剩 N 次」这种账号数据。
/// 次数本身跟着 [dungeonTimesDefault] 变，提示文案不许跟着变
/// （用户 2026-11-08 拍板；由 `test/tasks/prompt_copy_test.dart` 钉死）。
const String kDungeonTimesHint = '最多打几次（默认 = 今天还剩的免费次数）；实际只打剩余的这几次';

/// 「刷图次数」的默认值 —— **唯一不预先算的默认值**。
///
/// 为什么它不在 `DungeonLevelDefaults` 里：它按「今天还剩几次免费」走，
/// 同一关上午是 2、下午就是 0，天生随时间变（其余默认值只依赖配置表）。
///
/// 2026-11-08：以前这里顺手返回一句带「还剩 N 次」的 hint，那是账号数据；
/// 现在**只返回次数**，提示统一走静态常量 [kDungeonTimesHint]。
///
/// **判据 = `dungeonFreeRuns`**（三道闸取最小：逐关 / 共享组 / 共享宝箱池），
/// 与执行层、状态列**同一个函数**。以前这里只读 `Dungeon.dailyCountMax`：
/// * 万象古树 `dailyCountMax=-1`（哨兵）→ 判成"不限次" → 兜底值写死 1 →
///   界面永远显示 1，而它其实还有 2 次（宝箱池）—— 用户 2026-10-31 报的现象；
/// * 神兽森林按「这一关自己」算 → 同组刷过之后默认值仍是满的 → 直接跑会超次。
///
/// * 判不了 / 真的不限次（三道闸全不适用）→ 1；
/// * 否则 = 剩余次数。
int dungeonTimesDefault(DailyContext ctx, int mid) {
  final remain = dungeonFreeRuns(ctx, mid);
  if (remain == null) return 1;
  return timesParamDefault(remain, remain);
}

/// 这一关的**每日免费次数上限**（`Dungeon.dailyCountMax`）；`null` = 不限次 / 判不了。
///
/// `<= 0` 与哨兵 `268435455` 都是「不限次」（普通关、噩梦、万象古树那一族都是哨兵）。
int? dungeonDailyCap(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  if (row == null) return null;
  final max = asInt(row['dailyCountMax']);
  if (max <= 0 || max >= 268435455) return null;
  return max;
}

/// 这一关今日还剩几次免费次数；`null` = 不限次 / 判不了。
///
/// 判据 = `Dungeon.dailyCountMax − 存档 info.dungeon[mid].dailyCount`
/// （官方 `ItemVoManager.isLevelNum:915-925`、`GotoBattleCheckCmd.as:25-33`）。
/// **执行层靠它收口**：设定 5 次但今天只剩 1 次 → 只跑 1 轮，别让第 2 轮去花点券买次数。
///
/// ⚠️ 逐关值只对**逐关计次**的档位有意义（普通 / 精英）；神兽森林 / 九宫塔 / 天树王
/// 是**整组共享**次数（`DungeonHelper.shareDailyDungeonId`），这里读到的是单关的
/// `dailyCountMax`，只能当个近似（选择器置灰已按共享名单算，见 `dungeon_modes.dart`）。
int? dungeonDailyRemain(DailyContext ctx, int mid) =>
    dungeonDailyRemainOf(ctx.tables, ctx.dungeonDaily, mid);

/// [dungeonDailyRemain] 的通用版：`tables` 与「已用次数」分开传。
///
/// 为什么要这一版：**执行层**手里是 `TaskContext`（只有 `tables` + `daily.dungeonDaily`），
/// 不是 `DailyContext`；两边要**同一套算法**，不能各写一份。
int? dungeonDailyRemainOf(
  Object? Function(String)? tables,
  Map<int, int>? used,
  int mid,
) {
  if (mid <= 0) return null;
  final max = dungeonDailyCap(tables, mid);
  if (max == null) return null;
  final u = used?[mid] ?? 0;
  return (max - u).clamp(0, max);
}

/// 战绩数：`base ± jitter` 均匀取整（[r] ∈ [0,1)，走注入的 rng → 测试可复现）；
/// `jitter <= 0` = 固定取 [base]；结果下限 0。
///
/// 用途：刷图的战绩项（最高连击 / 法宝使用次数 / Boss卡次数）**每轮各抽一次**，
/// 不每轮都发同一个死值。
int jitteredStat(int base, int jitter, double r) {
  if (jitter <= 0) return base < 0 ? 0 : base;
  final v = base + (2 * r - 1) * jitter;
  return v.round().clamp(0, 1 << 30);
}

/// 回元露各品级（`Prop.propType == 1009` = `PropType.YAO_RECOVER`）——
/// **道具栏**用的回血/回蓝药，走 `scene.itemHandler.useItem`（`battle/item_use.dart`）。
///
/// ⚠️ **能不能在本关用，看本关有没有"道具栏"**（[dungeonItemBarUsable]）；官方判据
/// `viewers/container/uis/RoleSkillView.as:742-777`。
const List<String> kRecoverConsumables = <String>[
  '101009001',
  '101009002',
  '101009003',
  '101009004',
  '101009005',
  '101009006',
  '101009009',
  '101009010',
  '101009013',
  '101009014',
];

/// 还魂丹（[kReviveItemId]，`Prop.propType == 1001` = `PropType.YAO_LIVE`）——
/// **死亡复活**用的药。定义在 `battle/item_use.dart`（与复活路由同处），这里
/// re-export 保持既有 import 不炸。

/// 「道具消耗」编辑器的候选：**回元露在前（常配的）、还魂丹在后**。
const List<String> kDungeonConsumables = <String>[
  ...kRecoverConsumables,
  kReviveItemId,
];

/// 本关**有没有"道具栏"** —— 决定 [kRecoverConsumables]（回元露）能不能在战斗里用。
///
/// **还魂丹（[kReviveItemId]）不受这条影响** —— 它走死亡复活那条线，任何关都能用
/// （用户 2026-10-18 口径，源码见 `RevivePlayerCmd.as`）。
///
/// 官方判据（道具格置灰的那串，`viewers/container/uis/RoleSkillView.as:742-777`）：
/// `isPk` / `isUnionBoss` / `isWorldBoss` / **`isShou`（福禄寿—寿星 `200301`）** /
/// `islh` / `isTongTian` / `countdownMode > 0` / `isSingleThree` / `isMultiplayer` 任一 → 置灰。
/// 其中前几个的判据见 `com/wdcgame/engine/model/LevelConfigVO.as:679-818`
/// 与 `ModelManager.getCanUseItem():624-643`。
///
/// **判不了**（这一关不在表里 / 表读不到）→ 返回 `true`（不误判成"不能用"）。
bool dungeonItemBarUsable(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  if (row == null) return true;
  final id = asInt(row['id']);
  // 判据照抄官方 `LevelConfigVO.as:661-819` + 运行态链（`ManEntity.as:1317-1372`）。
  //
  // ⚠️ **不要用 `canTakeItem` 当判据**（2026-10-18 用户实测推翻）：活动 boss 的**普通与噩梦
  // 都是 `canTakeItem=0`**，但噩梦关实测**能用回元露** →`canTakeItem` 管的是别的（进本前
  // 手动带道具那条），不是战斗内道具栏。真正的差别在 `fixedAttribute`（见下）。
  if (id == 200301) return false; // isShou 福禄寿—寿星
  if (id == 50020) return false; // isPk 竞技场
  if (id == 1100101) return false; // isTongTian 通天
  if (id >= 1410101 && id <= 1410121) return false; // isSingleThree
  if (id >= 800101 && id <= 800190) return false; // isUnionBoss
  if (id >= 1300101 && id <= 1301299) return false; // isWorldBoss
  if (id >= 900101 && id <= 900112) return false; // isPetTower 宠物爬塔
  // isPvP = 在 `Common.pvpDungeonId` 名单里（`LevelConfigVO.as:709-724`）。
  if (_semicolonIdsFromCommon(tables, 'pvpDungeonId').contains(id))
    return false;
  if (asInt(row['type']) == 16) return false; // islh
  // `fixedAttribute`（属性固定）：道具快捷键只放行 M 键（`models/ShortKey.as:64-70`）
  // → 回元露 这类道具键按不了。**活动 boss「普通」关就是这种，而它的「噩梦」关是 0
  // → 噩梦能用回元露**（用户 2026-10-18 实测，与源码一致）。
  if (asInt(row['fixedAttribute']) == 1) return false;
  // 倒计时关（镇妖塔等）→ `ModelManager.getCanUseItem()==false`（`ModelManager.as:624-643`）。
  // 塔层关的倒计时**不在 `Dungeon.custom`**，而是各塔层行 `DungeonTower.countdown`
  // （见 [dungeonTowerCountdown]）—— 两处都不为 0 才算倒计时关。
  if (_countdownModeOf(row) > 0) return false;
  if (dungeonTowerCountdown(tables, mid) > 0) return false;
  return true;
}

/// 这一关是不是**镇妖塔塔层**、以及它的倒计时秒数（`DungeonTower.countdown`）。
///
/// 官方塔层关：`DungeonTower` 每行有 `dungeonID`（= `Dungeon` 的 id）与 `countdown`
/// （如 `{"id":300032,"dungeonID":1000305,"countdown":55,"mode":"机关战"}`）。
/// 进本时客户端把它当 `Config.countdownMode` 用（`CreateBattleServerCmd.as:76`、
/// `ModelManager.getCanUseItem():630`）→ **塔里道具栏关闭**。
///
/// 读不到 / 不是塔层 → 0（不表态）。
int dungeonTowerCountdown(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return 0;
  final raw = tables?.call('DungeonTower');
  final src = switch (raw) {
    Map() => raw.values,
    List() => raw,
    _ => const <Object?>[],
  };
  for (final v in src) {
    if (v is! Map) continue;
    if (asInt(v['dungeonID']) != mid) continue;
    return asInt(v['countdown']);
  }
  return 0;
}

/// 从 `Common` 表某一行取以 `;` 分隔的关卡 id 串 → 集合（读不到 → 空）。
Set<int> _semicolonIdsFromCommon(
  Object? Function(String)? tables,
  String field,
) {
  final t = tables?.call('Common');
  final src = switch (t) {
    Map() => t.values,
    List() => t,
    _ => const <Object?>[],
  };
  for (final v in src) {
    if (v is! Map) continue;
    final raw = v[field];
    if (raw == null) continue;
    final out = <int>{};
    for (final s in '$raw'.split(';')) {
      final n = int.tryParse(s.trim());
      if (n != null) out.add(n);
    }
    if (out.isNotEmpty) return out;
  }
  return const <int>{};
}

/// 本关**能不能用 Boss卡（怪物卡）** —— 决定「Boss卡次数」这个上报项**有没有意义**。
///
/// 官方判据（2026-10-18 复核反编译；**修正过一版**）：Boss卡与回元露**同占道具栏那两个格子**，
/// 所以要过**两道**闸：
/// ① **通用道具栏闸门**（[dungeonItemBarUsable]，`viewers/container/uis/RoleSkillView.as:742-772`）
///    —— 卡片 `propType=2000`（≠ 表情卡 2100），`_loc3_` 仍是 false ⇒ 那段
///    `isPk/isUnionBoss/isWorldBoss/isShou/islh/getCanUseItem()` 置灰**对卡片同样生效**；
/// ② **卡片自己的闸门** `Dungeon.canTakeMonsterCard == 1`
///    （`RoleSkillView.as:798-808`、`prefabs/scripts/ManEntity.as:1365-1372`）。
/// `useBossCardCnt` 就是用卡时 +1（`viewers/container/BattleMapBase.as:3390-3405`）。
///
/// **判不了**（这一关不在表里 / 表读不到）→ `true`（不误判成"不能用"）。
bool dungeonBossCardUsable(Object? Function(String)? tables, int mid) {
  // 道具栏都用不了（如 福禄寿—寿星 / 活动 boss 普通关 / 镇妖塔）→ 卡片同样用不了。
  if (!dungeonItemBarUsable(tables, mid)) return false;
  final row = _dungeonRowOf(tables, mid);
  if (row == null) return true;
  return asInt(row['canTakeMonsterCard']) == 1;
}

/// 本关**能不能用「法宝」** —— 决定「法宝使用次数」这个上报项**有没有意义**。
///
/// 官方判据：`Dungeon.closeMagicWeapon == 1` → 整关不开法宝
/// （`viewers/container/BattleMapBase.as:2966-2996` 直接不创建法宝实体）。
/// **判不了**（这一关不在表里 / 表读不到）→ `true`（不误判成"不能用"）。
bool dungeonMagicWeaponUsable(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  if (row == null) return true;
  return asInt(row['closeMagicWeapon']) != 1;
}

/// 「道具消耗」的**可选道具清单**（用户 2026-10-18 拍板）：
/// **只列背包里真的有的**（官方 `RoleSkillView.as:819-824`：数量 0 的药格直接置灰），
/// 并且：
/// * **回元露**要**这一关的道具栏能用**（[dungeonItemBarUsable]）才出现；
/// * **还魂丹**（[kReviveItemId]）任何关都出现（走死亡复活），并且**免费复活还有次数**
///   时即使背包 0 个也出现（用户 2026-10-19 拍板：可用性 = 背包丹 + 免费复活）。
///
/// **拿不到背包 / 逐项判不了**（`bagCount == null` 或某道具返回 null）→ **保留该项**
/// （判不了就显示，别误判成"没有"）；返回**空列表** = 这一档现在一件都配不了（界面会提示）。
List<String> dungeonConsumableOptions(DailyContext ctx, int mid) {
  final bag = ctx.bagCount;
  final itemBar = dungeonItemBarUsable(ctx.tables, mid);
  // 背包未知只影响“有没有货”，**不影响**“这一关能不能用”——否则活动 boss
  // 普通关（没有道具栏）在拿不到背包时会错误地把回元露列出来，切难度也不会变。
  if (bag == null) {
    return <String>[if (itemBar) ...kRecoverConsumables, kReviveItemId];
  }
  bool maybeHas(String id) {
    final n = bag(id);
    return n == null || n > 0; // 判不了就显示
  }

  return <String>[
    if (itemBar)
      for (final id in kRecoverConsumables)
        if (maybeHas(id)) id,
    if (reviveCandidateVisible(ctx)) kReviveItemId,
  ];
}

/// **一张图能配什么** —— 打图类任务共用的一份只读能力快照。
///
/// 所有字段都由既有纯函数算出（这里不重写游戏规则），作用只是让任务声明和 UI
/// 不必各自把 `dungeonItemBarUsable` / `dungeonMagicWeaponUsable` / … 再抄一遍。
class DungeonCapabilities {
  const DungeonCapabilities({
    required this.itemBar,
    required this.magicWeapon,
    required this.bossCard,
    required this.sweep,
    required this.hasExtra,
    required this.bossSplit,
    required this.consumables,
  });

  /// 这一关有没有“道具栏”（回元露能不能用）。
  final bool itemBar;

  /// 这一关能不能用法宝（`closeMagicWeapon != 1`）。
  final bool magicWeapon;

  /// 这一关能不能带 Boss 卡（道具栏可用 + `canTakeMonsterCard == 1`）。
  final bool bossCard;

  /// 这一关在 `Sweep` 表里（扫荡开关出不出现）。
  final bool sweep;

  /// 这一关有没有隐藏关/额外分支（“刷隐藏关”出不出现）。
  final bool hasExtra;

  /// 这一关的链里是不是小怪、boss 两边都有（“boss时间占比”出不出现）。
  final bool bossSplit;

  /// 这一关能配的道具（已按道具栏、背包库存过滤）。
  final List<String> consumables;
}

/// 按当前关卡算一份能力快照；`mid <= 0` / 表读不到时按现有纯函数的“判不了”口径。
DungeonCapabilities dungeonCapabilities(DailyContext ctx, int mid) {
  return DungeonCapabilities(
    itemBar: dungeonItemBarUsable(ctx.tables, mid),
    magicWeapon: dungeonMagicWeaponUsable(ctx.tables, mid),
    bossCard: dungeonBossCardUsable(ctx.tables, mid),
    sweep: sweepAvailable(ctx.tables, mid),
    hasExtra: dungeonRouteOf(ctx.tables, mid).hasExtra,
    bossSplit: _dungeonBossSplit(ctx.tables, mid),
    consumables: dungeonConsumableOptions(ctx, mid),
  );
}

/// 多目标（快速养成当周两组 boss）取并集：
/// * 布尔能力 = 任意一张图能用就算能用（运行时再按每张图兜底）；
/// * 道具候选 = 各图合法候选按固定顺序去重合并。
DungeonCapabilities mergeDungeonCapabilities(
  Iterable<DungeonCapabilities> all,
) {
  final list = all.toList(growable: false);
  if (list.isEmpty) {
    return const DungeonCapabilities(
      itemBar: true,
      magicWeapon: true,
      bossCard: true,
      sweep: false,
      hasExtra: false,
      bossSplit: false,
      consumables: kDungeonConsumables,
    );
  }
  final ids = <String>{for (final c in list) ...c.consumables};
  return DungeonCapabilities(
    itemBar: list.any((c) => c.itemBar),
    magicWeapon: list.any((c) => c.magicWeapon),
    bossCard: list.any((c) => c.bossCard),
    sweep: list.every((c) => c.sweep),
    hasExtra: list.any((c) => c.hasExtra),
    bossSplit: list.any((c) => c.bossSplit),
    // 固定顺序 = `kDungeonConsumables`，保证下拉不会因分组顺序跳动。
    consumables: <String>[
      for (final id in kDungeonConsumables)
        if (ids.contains(id)) id,
    ],
  );
}

/// `Dungeon.custom` 里的 `s.countdownMode`（官方 `LevelParam.countdownMode` 读法：
/// `LevelConfigVO.buildFromObject` 解 `JSON.parse(custom).s`）。
/// 读不到 / 解析失败 → 0（= 不是倒计时关）。
int _countdownModeOf(Map<Object?, Object?> row) {
  final custom = row['custom'];
  if (custom is! String || custom.isEmpty) return 0;
  try {
    final v = jsonDecode(custom);
    final s = v is Map ? v['s'] : null;
    return s is Map ? asInt(s['countdownMode']) : 0;
  } on Object {
    return 0;
  }
}

/// 精英关掉落材料的「源阶段」：从该图 `showItemIds` 里的部位材料（101006xxx）
/// 反算。高阶段图的 id 不按每 30 关整齐递增，不能用 mid 线性公式。查不到 → null。
int? eliteSourceStage(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  final shown = '${row?['showItemIds']}';
  // 只认 001~081（27 阶段 × 3 部位）。101006101~144 是另一批各自独立 type 的
  // 材料，按三位数会被算成「第 34+ 阶段」，下拉就会冒出根本不存在的阶段项。
  final m = RegExp(r'101006(0[0-8]\d)').firstMatch(shown);
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  return ((n - 1) ~/ 3) + 1;
}

/// 取 `Dungeon` 表里 `id == mid` 的行（表可能是 Map 或 List）；查不到 → null。
Map<Object?, Object?>? _dungeonRowOf(
  Object? Function(String)? tables,
  int mid,
) {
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

/// 步骤行摘要 chip：**只挑三类** —— 刷图次数 / 每轮时长（或扫荡）/ 是否刷隐藏关。
///
/// 刷图参数很多（关卡/次数/时间/抖动/间隔/道具/boss比例/…），通用「label+value」
/// 逐个拼出来太长；用户只要一眼看到「刷几次、一次多久、带不带隐藏关」。
///
/// 纯函数、不读存档/网络，方便单测钉死「只含这三类、且短」。
String dungeonRunSummary(Map<String, Object?> params) {
  final times = asInt(params['times'], orElse: 1);
  final sec = asInt(params['clearSec'], orElse: 0);
  final sweep = params['sweep'] == true;
  final parts = <String>[
    '$times 次',
    // 扫荡不看每轮时长，直接说「扫荡」；否则给「N 秒/轮」（老方案没存这个键就不报，不编）。
    if (sweep) '扫荡' else if (sec > 0) '$sec 秒/轮',
    if (params['hidden'] == true) '刷隐藏关',
  ];
  return parts.join(' · ');
}

/// 扫荡开启时仍然可用的配置：扫荡开关自己 + 刷图次数 + 刷图间隔。
///
/// `times` 决定扫多少次、`intervalSec` 决定两轮之间等多久；其余战斗模拟项
/// （时间/抖动/战绩/道具/关卡选择）都用不上，统一静默置灰。
const Set<String> _kSweepKeepEnabled = <String>{
  'sweep',
  'times',
  'intervalSec',
};

/// 普通多图任务的「使用位置」：按这条链上的关卡顺序生成。
///
/// 链来自 `DungeonRoute`（入口关 + 随机房间 + main/extra），
/// 与执行层 `dungeonRuns` 的顺序一致；随机房间只知道“第几间”，不知道具体 id。
List<ConsumptionTarget> dungeonConsumptionTargets(
  Object? Function(String)? tables,
  int mid, {
  bool hidden = false,
}) {
  if (mid <= 0) {
    return const <ConsumptionTarget>[ConsumptionTarget('1', '本关')];
  }
  final route = dungeonRouteOf(tables, mid);
  final branch = hidden && route.extra.isNotEmpty ? route.extra : route.main;
  final total = 1 + route.roomCount + branch.length;
  final out = <ConsumptionTarget>[];
  for (var i = 0; i < total; i++) {
    final key = '${i + 1}';
    String label;
    if (i == 0) {
      label = dungeonTieredLevelName(_dungeonRowOf(tables, mid), mid);
    } else if (i <= route.roomCount) {
      label = '随机房间 $i';
    } else {
      final id = branch[i - 1 - route.roomCount];
      label = dungeonTieredLevelName(_dungeonRowOf(tables, id), id);
    }
    if (total == 1) {
      label = '本关';
    } else {
      label = '第 ${i + 1} 关 · $label';
      if (i == total - 1) label = '$label（结算）';
    }
    out.add(ConsumptionTarget(key, label));
  }
  return out;
}

/// 「扫荡开着时，这一项还用不用得上」——白名单之外一律静默置灰。
///
/// 扫荡开关必须一直能点，否则打开后就关不掉了；次数/间隔是扫荡真正会用的
/// 两个参数，也不能灰。
bool Function(Map<String, Object?>)? _sweepGate(String key) =>
    _kSweepKeepEnabled.contains(key) ? null : (v) => v['sweep'] != true;

/// 「boss 时间占比」只在该关**链上小怪/boss 两边都有**时显示。
///
/// **不再限制「普通档」**：九宫玄塔 / 天树王也是多房链（小怪房 → boss 房），
/// 只是 `difficult == 3`；旧判据会把它们误藏。精英 / 噩梦如果是单张地图，
/// [chainHasBothSides] 自然返回 false，不需要再加档位门槛。
bool _dungeonBossSplit(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return false;
  // 多房链（九宫玄塔 / 天树王）：路径长度 > 1，链上两边都有就显示。
  // 单图：只有普通档的混合房有意义；精英 / 噩梦（含「精英九宫」这种单图）
  // 即使配置标了 mixed，也按单图 boss 处理，不显示占比。
  final path = dungeonRuns(tables, mid).first;
  if (path.length > 1) return chainHasBothSides(tables, mid);
  final row = _dungeonRowOf(tables, mid);
  return asInt(row?['difficult']) == 0 && chainHasBothSides(tables, mid);
}

/// 刷图参数 schema（`dungeon_run` 的 `paramsFor` 就是它，模板也走同一条）。
///
/// [mid] 非空 = 显式指定关卡（模板编辑时按某张图现取 schema）；不传就按
/// `ctx.stepParams['mid']`。**档位预设取 `ctx.preset`** —— 只有离线生成内置模板时非空，
/// 运行时恒 null（用哪份模板就取哪份 JSON 的落盘值）。
List<TaskParam> dungeonRunParams(DailyContext ctx, {int? mid}) {
  // 编辑器侧的**预填默认值**：与 run 缺键回退**同一函数**（防两处算法漂移）。
  // 选中的关卡以 `values['mid']` 为准（对话框里切图由控制器换成新关默认值）。
  // `ctx.stepParams` 对刷图**只允许放「目标关卡」**（不许放整份历史参数）——
  // 这是「默认值随上次配置漂移」的根，2026-10-25 重构时定的纪律。
  final levelId = mid ?? asInt(ctx.stepParams['mid'], orElse: 0);
  // 这一关的全套默认值：**一处产出**（`dungeon_defaults.dart`），
  // 与执行层缺键回退、关卡行 `defaults` 同源。
  final def = dungeonLevelDefaults(ctx.tables, levelId, preset: ctx.preset);
  // 「刷图次数」是唯一不预先算的默认值：按今天**还剩的免费次数**走。
  final times = dungeonTimesDefault(ctx, levelId);
  return <TaskParam>[
    TaskParam(
      key: 'nightmareDynamicCards',
      label: '动态策略翻牌',
      kind: TaskParamKind.bool,
      def: false,
      hint: '依据牌面收益与翡翠钥匙库存决定是否继续翻牌。',
      visibleWhen: (values) {
        final table = ctx.tables?.call('Dungeon');
        final row = table is Map ? table['${values['mid'] ?? levelId}'] : null;
        return row is Map && asInt(row['difficult']) == 2;
      },
    ),
    // 扫荡开启后关卡不能再换（换关就等于换了扫荡目标）；先关扫荡再选。
    dungeonStageParam(ctx, enabledWhen: _sweepGate('mid')),
    TaskParam(
      key: 'times',
      label: '次数',
      kind: TaskParamKind.int,
      def: times,
      min: 1,
      max: 999,
      enabledWhen: _sweepGate('times'),
      hint: kDungeonTimesHint,
    ),
    // 刷图时间 = **一轮（这张图的整条链）**的总时长；链里有几关就在这几关之间摊。
    // 默认 = 该关「三星时间」的 80%；没有三星时间的玩法关按各玩法内置档给
    // （见 [dungeonFightDefaults]）。
    TaskParam(
      key: 'clearSec',
      label: '刷图时间',
      kind: TaskParamKind.int,
      def: def.clearSec,
      min: 1,
      max: 3600,
      enabledWhen: _sweepGate('clearSec'),
      hint:
          '一轮（这张图整条链）的总时长：链里有几关就摊到几关，进本/结算的耗时也算在内；'
          '默认：有三星时间的关按该关三星时间的 80% 给，没有三星时间的玩法'
          '（十殿阎罗 / 神兽森林 / 九宫玄塔族 / 天树王 / 万象古树 等）按各玩法内置档给',
    ),
    TaskParam(
      key: 'intervalSec',
      label: '刷图间隔',
      kind: TaskParamKind.int,
      def: def.intervalSec,
      min: 0,
      max: 3600,
      enabledWhen: _sweepGate('intervalSec'),
      hint: '两轮之间等待 N 秒',
    ),
    // **扫荡**开关（普通配置区）：只在「这张图可扫荡」（`Sweep` 表有这一关）时显示。
    // 开启后完全不走战斗模拟 / 关卡链，直接 `scene.copyHandler.sweep`（见 `dungeonRunSweep`）。
    TaskParam(
      key: 'sweep',
      label: '扫荡',
      kind: TaskParamKind.bool,
      def: false,
      hint: '开启后不模拟战斗，直接扫荡该关（每次消耗 10 速通能量）；只有可扫荡的关卡才显示',
      visibleWhen: (v) => sweepAvailable(ctx.tables, asInt(v['mid'])),
      // 前置关没通 / 本关星不够 / 战力不够 → 置灰并说明（官方 `Sweep` 表的三道门槛）。
      disabledReason: (v) =>
          dungeonSweepDisabledReason(ctx.tables, asInt(v['mid']), ctx),
    ),
    TaskParam(
      key: 'hidden',
      label: '刷隐藏关',
      shortLabel: '隐藏关',
      kind: TaskParamKind.bool,
      def: false,
      enabledWhen: _sweepGate('hidden'),
      hint:
          '勾选 = 这一轮只走该关的隐藏关 / 额外分支（隐藏关、饰品BOSS 等）那条支线，'
          '替换原本的必经路径',
      visibleWhen: (v) => dungeonRouteOf(ctx.tables, asInt(v['mid'])).hasExtra,
    ),
    // 精英关专属：通关后怎么处理掉落的部位材料 + 进阶材料（草/矿/布）。
    // 不处理 = 原样保留；出售 = 通关后逐个材料 sellObject 卖掉；兑换 = 换成指定阶段材料。
    TaskParam(
      key: 'materialDeal',
      label: '材料处理',
      kind: TaskParamKind.choice,
      options: <String>['不处理', '出售', '换成低级材料'],
      optionValues: <String>['keep', 'sell', 'exchange'],
      def: 'keep',
      enabledWhen: _sweepGate('materialDeal'),
      visibleWhen: (v) =>
          asInt(
            _dungeonRowOf(ctx.tables, asInt(v['mid'], orElse: 0))?['difficult'],
          ) ==
          1,
      hint:
          '通关后处理掉落的部位材料和进阶材料（草/矿/布）：'
          '出售 = 卖掉换灵魂；兑换 = 换成指定阶段的材料（默认不处理）',
    ),
    // 兑换目标：仅「换成低级材料」时显示。只能高阶段换低阶段，所以下拉只列
    // 比当前关卡掉落阶段低的目标，文案用该阶段的装备套名（如天玑）。
    TaskParam(
      key: 'exchangeStage',
      label: '换成',
      kind: TaskParamKind.choice,
      def: 1,
      enabledWhen: _sweepGate('exchangeStage'),
      fitWidth: true,
      visibleWhen: (v) =>
          v['materialDeal'] == 'exchange' &&
          asInt(
                _dungeonRowOf(
                  ctx.tables,
                  asInt(v['mid'], orElse: 0),
                )?['difficult'],
              ) ==
              1,
      // 源阶段推不出来（这张图的 showItemIds 没有部位材料）或本来就是第 1 阶
      // → 一条能换的都没有。必须置灰：否则下拉是空的、存档里还留着默认值 1，
      // 执行层会照 1 阶把所有高阶材料都换掉。
      disabledReason: (v) {
        final src = eliteSourceStage(ctx.tables, asInt(v['mid'], orElse: 0));
        return src == null || src <= 1 ? '这张图没有更低阶段的材料可换' : null;
      },
      optionsFor: (v) {
        final mid = asInt(v['mid'], orElse: 0);
        // 源阶段直接从该图 showItemIds 里的部位材料反算（高阶段图的 id 不按
        // 每 30 关整齐递增，线性公式会算错，导致下拉缺项/目标错位）。
        final srcStage = eliteSourceStage(ctx.tables, mid) ?? 0;
        final cat = StageCatalog.fromTables(ctx.tables);
        return <DynamicOption>[
          for (var s = 1; s < srcStage; s++)
            DynamicOption(s, cat.nameOf(s) ?? '阶段$s'),
        ];
      },
      hint:
          '把掉落的材料换成哪一阶段的同类型材料：只能换成比当前关卡低的阶段，'
          '低于所选阶段的材料原样保留',
    ),
    // 高级区：抖动 / boss 占比 / 生命 / 战绩 / 道具表。
    TaskParam(
      key: 'jitterSec',
      label: '时间抖动',
      kind: TaskParamKind.int,
      def: def.jitterSec,
      min: 0,
      max: 600,
      advanced: true,
      enabledWhen: _sweepGate('jitterSec'),
      hint: '整张图的总时长上下浮动 ±N 秒（0 = 每次一样长）；默认按该关三星时间的 10% 给',
    ),
    // 用户 2026-10-17 拍板：语义 = **boss 占总刷图时间的比例**，范围只准 **10..90**
    // （不给极值，免得 0% / 100% 把切分逻辑推到边界跳变）。默认 70 = boss 占七成。
    TaskParam(
      key: 'bossPct',
      label: 'boss时间占比',
      kind: TaskParamKind.int,
      def: 70,
      min: 10,
      max: 90,
      advanced: true,
      enabledWhen: _sweepGate('bossPct'),
      visibleWhen: (v) =>
          _dungeonBossSplit(ctx.tables, asInt(v['mid'], orElse: 0)),
      hint: 'boss 占总刷图时间的比例（10% ~ 90%，默认 70），其余给小怪',
    ),
    TaskParam(
      key: 'hpPct',
      label: '剩余生命',
      kind: TaskParamKind.int,
      def: def.hpPct,
      min: 0,
      max: 100,
      advanced: true,
      enabledWhen: _sweepGate('hpPct'),
      hint: '模拟通关时的残血百分比（默认 90）：低于该关三星血量（80%）就拿不到血量星',
    ),
    TaskParam(
      key: 'hpJitterPct',
      label: '生命抖动',
      kind: TaskParamKind.int,
      def: def.hpJitterPct,
      min: 0,
      max: 100,
      advanced: true,
      enabledWhen: _sweepGate('hpJitterPct'),
      hint: '剩余生命在 ±N% 内上下浮动，0 = 每次一样（默认 5）',
    ),
    TaskParam(
      key: 'maxCombo',
      label: '最高连击',
      kind: TaskParamKind.int,
      def: def.comboBase,
      min: 0,
      max: 1000000,
      advanced: true,
      enabledWhen: _sweepGate('maxCombo'),
      hint:
          '上报的最高连击数；默认按「刷图时间」分档（时间越长连击越高）：'
          '≥150秒 500±150、≥100秒 300±100、≥60秒 200±50、≥30秒 100±30、更短 50±10',
    ),
    TaskParam(
      key: 'maxComboJitter',
      label: '连击抖动',
      kind: TaskParamKind.int,
      def: def.comboJitter,
      min: 0,
      max: 1000000,
      advanced: true,
      enabledWhen: _sweepGate('maxComboJitter'),
      hint: '每轮在「最高连击 ±N」内随机（0 = 固定）；分档同上',
    ),
    TaskParam(
      key: 'useMagicWeaponCnt',
      label: '法宝使用次数',
      kind: TaskParamKind.int,
      def: def.magicBase,
      min: 0,
      max: 1000000,
      advanced: true,
      enabledWhen: _sweepGate('useMagicWeaponCnt'),
      hint:
          '上报的法宝使用次数；默认按这张图的默认刷图时长分档：'
          '≥150 秒 3±2、≥100 秒 2±1、≥60 秒 1±1、更短 1±0',
    ),
    TaskParam(
      key: 'useMagicWeaponCntJitter',
      label: '法宝抖动',
      kind: TaskParamKind.int,
      def: def.magicJitter,
      min: 0,
      max: 1000000,
      advanced: true,
      enabledWhen: _sweepGate('useMagicWeaponCntJitter'),
      hint: '每轮在「法宝使用次数 ±N」内随机（0 = 固定）；默认跟着文档时长档走，见上一项',
    ),
    TaskParam(
      key: 'useBossCardCnt',
      label: 'Boss卡次数',
      kind: TaskParamKind.int,
      def: def.bossBase,
      min: 0,
      max: 1000000,
      advanced: true,
      enabledWhen: _sweepGate('useBossCardCnt'),
      // Boss卡也占道具栏那两格，但闸门是 `canTakeMonsterCard`（与回元露不同）——
      // 这一关不让带卡 → **不显示**这一项（用户 2026-10-18）。
      visibleWhen: (v) =>
          dungeonBossCardUsable(ctx.tables, asInt(v['mid'], orElse: 0)),
      hint:
          '上报的 Boss 卡（妖王卡）使用次数；默认按图的默认刷图时长分档：'
          '≥60 秒 1±1、更短 0±1',
    ),
    TaskParam(
      key: 'useBossCardCntJitter',
      label: 'Boss卡抖动',
      kind: TaskParamKind.int,
      def: def.bossJitter,
      min: 0,
      max: 1000000,
      advanced: true,
      enabledWhen: _sweepGate('useBossCardCntJitter'),
      visibleWhen: (v) =>
          dungeonBossCardUsable(ctx.tables, asInt(v['mid'], orElse: 0)),
      hint: '每轮在「Boss 卡次数 ±N」内随机（0 = 固定）；默认跟着时长档走，见上一项',
    ),
    TaskParam(
      key: 'consumptions',
      label: '道具消耗',
      kind: TaskParamKind.consumptions,
      advanced: true,
      enabledWhen: _sweepGate('consumptions'),
      // 下拉**只列背包里真的有的**（官方道具栏同款：数量 0 的格子置灰），
      // 且随所选关卡现算（见 [dungeonConsumableOptions]）。
      consumableOptionsFor: (v) =>
          dungeonConsumableOptions(ctx, asInt(v['mid'], orElse: 0)),
      // 使用位置按所选入口关的整条链现算（第 1 关 / 第 2 关…）。
      consumptionTargetsFor: (v) => dungeonConsumptionTargets(
        ctx.tables,
        asInt(v['mid'], orElse: 0),
        hidden: v['hidden'] == true,
      ),
      hint:
          '到点在关卡内自动用道具：先选使用位置（第几关），'
          '时间% = 选中那一关自己的百分之几时用，时间抖动 = 该时点上下浮动多少。'
          '回元露是道具栏药（只有本关有道具栏时才用得上），还魂丹是死亡复活药（哪关都能用）',
    ),
  ];
}

/// 关卡选择器：三档都收 —— **普通 = 主线链**（`difficult==0` 且顺着 `nextId` 从 1 能走到）、
/// **精英/噩梦 = `isShowList==1`**；按档（普通/精英/噩梦）分组，组内按 id；
/// 等级/前置/次数不满足 → 置灰（原因）。
///
/// 另外把**新玩法档**（`DungeonHelper` 分组：神兽森林 / 万象古树 / 九宫塔 / 天树王）
/// 也收进来，接在三档之后：这些关 `isShowList=0`、`difficult=3|41`，列表里没有，
/// 但同属**普通单人副本族**，刷图能刷；它们的分组/置灰见 `dungeon_modes.dart`。
TaskParam dungeonStageParam(
  DailyContext ctx, {
  bool Function(Map<String, Object?>)? enabledWhen,
}) {
  final dungeons = ctx.tables?.call('Dungeon');
  final options = <String>[];
  final values = <Object?>[];
  final groups = <String>[];
  final disabled = <String>[];

  final rows = _rowsOf(dungeons);
  final byId = <int, Map<Object?, Object?>>{
    for (final r in rows) asInt(r['id']): r,
  };
  final story = _mainStoryIds(byId);
  final picked = <Map<Object?, Object?>>[
    for (final r in rows)
      if (asInt(r['isShowList']) == 1 ||
          (asInt(r['difficult']) == 0 && story.contains(asInt(r['id']))))
        r,
  ];
  picked.sort((a, b) {
    final t = _tierRank(a).compareTo(_tierRank(b));
    return t != 0 ? t : asInt(a['id']).compareTo(asInt(b['id']));
  });
  for (final r in picked) {
    options.add('${r['name']}');
    values.add(asInt(r['id']));
    groups.add(tierNameOf(asInt(r['difficult'])));
    disabled.add(dungeonStageDisabledReason(ctx, r));
  }
  // **新玩法档**：接在三档之后，各自按 id。表里没有这关（配置不齐）→ 不收。
  for (final mode in dungeonModesOf(ctx.tables)) {
    for (final id in mode.levelIds) {
      final r = byId[id];
      if (r == null) continue;
      options.add('${r['name']}');
      values.add(id);
      groups.add(mode.name);
      disabled.add(dungeonModeDisabledReason(ctx, mode, r));
    }
  }
  return TaskParam(
    key: 'mid',
    label: '关卡',
    kind: TaskParamKind.choice,
    options: options,
    optionValues: values,
    optionGroups: groups,
    optionDisabled: disabled,
    enabledWhen: enabledWhen,
    hint:
        '普通=主线（无限刷、无翻牌）；精英=每关每日 2 次；噩梦=共享宝箱每日 2 次（可进但空箱无奖）；'
        '神兽森林/九宫玄塔/天树王=按玩法分组、每日次数**整组共享**；万象古树=共享宝箱。'
        '灰色=当前存档不可刷',
  );
}

/// 档位官方名（`difficult` → 名；`TeamRoomView.as:150` 同源）。
String tierNameOf(int difficult) => switch (difficult) {
  0 => '普通',
  1 => '精英',
  2 => '噩梦',
  _ => '其它',
};

/// 「刷隐藏关」勾选框 —— **只在所选关卡流程表里确实有额外分支（`extra`）时才显示**
/// （`visibleWhen`；表见 `assets/gameinfo/DungeonRoute.json`）。
///
/// 勾上以后的动作 = 这一轮**改走 `extra` 那条支线、替换必经**（见 [dungeonRuns]）——
/// 游戏里"一次只走一扇门"，必经与支线常收在**同一个结算关**上，不是主路走完再顺带一趟。
/// 精英/噩梦不在表里（表只收主线普通关）→ 它们**不会**出现这个勾选框
/// （精英档的子关地图里根本没有门，游戏里进不去，见 `docs/MAP-REF.md §3.1/§3.4`）。
TaskParam dungeonHiddenParam(DailyContext ctx) => TaskParam(
  key: 'hidden',
  label: '刷隐藏关',
  shortLabel: '隐藏关',
  kind: TaskParamKind.bool,
  def: false,
  enabledWhen: _sweepGate('hidden'),
  hint:
      '勾选 = 这一轮只走该关的隐藏关 / 额外分支（隐藏关、饰品BOSS 等）那条支线，'
      '替换原本的必经路径',
  visibleWhen: (v) => dungeonRouteOf(ctx.tables, asInt(v['mid'])).hasExtra,
);

int _tierRank(Map<Object?, Object?> r) => asInt(r['difficult']).clamp(0, 9);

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

/// 主线（普通）关 id 集合：从 id=1 顺 `nextId` 走到底（`nextId==268435455` 停）。
Set<int> _mainStoryIds(Map<int, Map<Object?, Object?>> byId) {
  final out = <int>{};
  var id = 1;
  while (byId.containsKey(id) && out.add(id)) {
    final nx = asInt(byId[id]!['nextId'], orElse: -1);
    if (nx <= 0 || nx == 268435455) break;
    id = nx;
  }
  return out;
}

/// 关卡的**硬门槛**：等级 / 前置 / 进入道具 —— 与「今天还能不能打」无关。
///
/// 判据与**新玩法档**共用（`dungeon_modes.dart::dungeonLevelGateReason`），别各写一套。
/// 用途：决定「加入方案 / 配置」（**配置行为**）能不能点 —— 今天次数打完也不影响
/// 把它配进方案明天跑（用户 2026-10-30）。
String dungeonStageGateReason(DailyContext ctx, Map<Object?, Object?> row) =>
    dungeonLevelGateReason(ctx, row);

/// 关卡的**今日用量**原因：今日次数已满 / 噩梦宝箱用完 —— 只影响「这一次能不能运行」。
///
/// 返回空串 = 今天还能打。
String dungeonStageTodayReason(DailyContext ctx, Map<Object?, Object?> row) {
  final mid = asInt(row['id']);
  // **判据与执行层完全一致**：`dungeonFreeRuns` = 三道闸取最小
  // （逐关 / 共享组 / 共享宝箱池）。以前这里只比 `dailyCountMax`，
  // 于是「同组已经刷过别的关」在状态列上看不出来（虽然列表状态列另有一套对的算法），
  // 而万象古树（`difficult==41`）的宝箱判据被 `difficult==2` 卡住了 → 漏判。
  final left = dungeonFreeRuns(ctx, mid);
  if (left != null && left <= 0) {
    // 说清是哪一道闸用完的：宝箱池用完和次数用完，对用户的含义不一样。
    final shareRow = _dungeonRowOf(ctx.tables, mid);
    final share = shareRow == null
        ? 0
        : dungeonTreasureShareId(ctx.tables, shareRow);
    if (share > 0 && (ctx.dungeonTreasure?[share] ?? 0) <= 0) {
      return '今日宝箱已用完';
    }
    final max = asInt(row['dailyCountMax']);
    if (max > 0 && max < 268435455) {
      final used = ctx.dungeonDaily?[mid] ?? 0;
      return '今日次数已满（$used/$max）';
    }
    return '今日次数已用完';
  }
  return '';
}

/// 关卡是否可刷；返回空串 = 可刷，否则返回置灰原因。
///
/// 等级 / 前置（硬门槛，[dungeonStageGateReason]）+ 共享每日次数 / 宝箱
/// （[dungeonStageTodayReason]）。**只用于「本次运行」与状态列**；
/// 配置行为看 [dungeonStageGateReason]。
String dungeonStageDisabledReason(DailyContext ctx, Map<Object?, Object?> row) {
  final gate = dungeonStageGateReason(ctx, row);
  if (gate.isNotEmpty) return gate;
  return dungeonStageTodayReason(ctx, row);
}

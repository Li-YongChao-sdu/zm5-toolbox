/// 新玩法档（`DungeonHelper` 分组）的**纯逻辑**：一组有哪些关、今天还能刷几次、能不能刷。
///
/// **为什么需要它**：下面这几个玩法的关卡 `isShowList=0`、`difficult=3|41`，
/// **不在副本列表里**，所以原来的选择器（`isShowList==1` 或普通主线）收不到。
/// 但它们其实是**普通单人副本族**（`scene.copyHandler.createSinglePlayerCopy` /
/// `finishSingleCopy`），刷图能刷，只是入口要另找 —— 入口就是 `DungeonHelper`：
/// 客户端每个玩法面板都用 `ItemVoManager.getDungeonHelpers(type)` 取一组关
/// （`NineTower1View.as:129` / `NineTower2View.as:111` / `NineTower3View.as:111` /
/// `TKCommonView.as:63` / `Forest1View.as:95`），**每日次数按这一组共享**。
///
/// 次数算法有官方样板，照抄 `ItemVoManager.getDungeonHelperNumRemain:970-994`：
/// `上限(=Dungeon.dailyCountMax[组内第一关]) − Σ(共享名单里每一关的已刷次数)`。
library;

import '../core/util.dart';
import '../domain/function_open.dart' show kRoleLevelUnreadyReason;
import '../domain/spend_plan.dart';
import '../domain/stock.dart' show kBagWarehouseScope;
import '../game/archive.dart' show dungeonDailyOf, dungeonTreasureOf;
import 'daily_task.dart';

/// 一个新玩法档 = `DungeonHelper` 里 `type` 相同的那组关（**共享一份每日次数**）。
class DungeonMode {
  const DungeonMode({
    required this.type,
    required this.name,
    required this.levelIds,
    required this.shareIds,
    required this.dailyMax,
  });

  /// `DungeonHelper.type`（官方按它取一组关：`getDungeonHelpers(type)`）。
  final int type;

  /// 分组显示名（选择器分组 / 编辑器 tab）。见 [kDungeonModeNames] 的来源。
  final String name;

  /// 组内关卡 id（**升序**；= `DungeonHelper` 里 type 命中的行）。
  final List<int> levelIds;

  /// 共享名单（`DungeonHelper.shareDailyDungeonId`）；空 = 这组不共享每日次数
  /// （如万象古树 `300113`：`shareDailyDungeonId = "-1"`，次数走共享**宝箱**）。
  final List<int> shareIds;

  /// 每日上限（`Dungeon.dailyCountMax[名单第一关]`；`resetType==1` 的组改用
  /// `DungeonHelper.challengeNumMax`；哨兵 `268435455` = 不限次）。
  final int dailyMax;

  bool get sharedDaily => shareIds.isNotEmpty;
}

/// `DungeonHelper.type` → 分组名。**只收刷图能刷的这几组** ——
/// 表里还有 3人组队（6）/ 各种活动（5、7、9…24、26）等十几种 type，
/// 各有各的玩法链（`demonTowerHandler.*` / 组队 / 活动），**别顺手收进来**。
///
/// 名字全部**从源码/配置取**，不自己起：
/// * `tenYama`（官方名「十殿」，`CreateGmCmd.as:141-153` 第 7 项 / `docs/GAME-REF.md`）：
///   15 关（`400101..401501`，十殿 + 五狱），**整组共享 3 次/天**（`shareDailyDungeonId`
///   列全 15 关、上限取首关 `Dungeon.dailyCountMax=3`）；普通单人副本族，且 `Sweep`
///   表含这 15 关 → **可扫荡**（`BasicSweepModule.as:22-25`「十殿继承 BasicSweepModule」
///   + `TenYamaModule.as:120-128` `getDungeonHelperNumRemain(3)`）。用户 2026-10-18 要求
///   把它做进刷图 tab。
/// * `nineTower`（模块官方名「九宫塔」，`CreateGmCmd.as:141-153` 第 14 项 /
///   `docs/GAME-REF.md` 模块清单）：外层 3 个 tab，tab1 内层再分
///   「九宫玄塔 / 精英九宫玄塔」（`NineTower1View.as:61` `type = tabbar.tabbarIndex == 0 ? 1 : 8`、
///   `NineTower1View.as:64` `100011 / 100101`），tab2 = 四象宝塔（`NineTower2View.as:28` `type = 13`）、
///   tab3 = 七宝玲珑塔（`NineTower3View.as:28` `type = 21`）。
///   关卡名也带同样的前缀（`Dungeon` 表：`九宫玄塔一层` / `精英九宫玄塔-第1层` /
///   `四象宝塔-持国天王` / `七宝玲珑塔-托塔天王·一`）。
/// * `forest`（官方名「神兽森林（次页万象古树）」，`docs/GAME-REF.md` 模块清单）：
///   `Forest1View.as:95` 取 type 25 = 主页 12 关；次页是 `Forest2View`，其关底
///   `300113 丹熏山` 走共享宝箱 `1400600`（`Forest2View.as:19-25`，
///   与 `ShareCountManager.wxgsId = 1400600` 同源）。
/// * `treeKing`（官方名「天树王」）：tab0 `commonPanel` = type 4
///   （`TKCommonView.as:63` 取 `getDungeonHelpers(4)`，对应 700101/700201/700301）。
///   tab1 `difficultyPanel`（`700601/700602/700603`）**另一条链**（`beginDungeonWing`/
///   `endDungeonWing`），**不进刷图选择器** —— 由 `sky_tree.dart` 独立任务承接。
const Map<int, String> kDungeonModeNames = <int, String>{
  25: '神兽森林',
  27: '万象古树',
  1: '九宫玄塔',
  8: '精英九宫玄塔',
  13: '四象宝塔',
  21: '七宝玲珑塔',
  4: '天树王',
  3: '十殿阎罗',
};

/// 天树王 tab1「噩梦天树王」（`700601 噩梦盘云根 / 700602 噩梦擎天茎 / 700603 噩梦覆日梢`）
/// —— **不进刷图选择器**，由 `sky_tree.dart` 独立任务承接。
///
/// 它不属于普通单人副本族：走的是 `scene.copyHandler.beginDungeonWing` /
/// `getDungeonWingReward` / `endDungeonWing`（`CreateBattleServerCmd.as:102-111`、
/// `PickUpDropItemCmd.as:163-170`、`ExitBattleServerCmd.as:95-105`），
/// 进本 body 为空（**打哪张由服务端定**）、掉落字段是 `drop`、结算 body 里**没有**
/// `rnd/star/starInfo`，且「本周剩余次数」只有 `getDungeonWingId` 回包才知道
/// （上限表 `DungeonWingHelper` 未随包）—— 与刷图的选图/次数/结算口径全不一致。
///
/// 这个常量只留给「这张图属于翼链族」的判据；选择器**不据此收关**。
const int kDungeonWingLevelId = 700601;

/// 从 `DungeonHelper` 提取新玩法档：按 [kDungeonModeNames] 的顺序，表里没行的组不出现。
///
/// 组内关卡 = 表里 `type` 命中的行（**不是** `shareDailyDungeonId` 名单：九宫塔的
/// 4 个 type 共用**同一份 25 关名单**，按名单分会把四组混成一坨）。
List<DungeonMode> dungeonModesOf(Object? Function(String)? tables) {
  final helper = _rowsOf(tables?.call('DungeonHelper'));
  if (helper.isEmpty) return const <DungeonMode>[];
  final out = <DungeonMode>[];
  for (final entry in kDungeonModeNames.entries) {
    final rows = <Map<Object?, Object?>>[
      for (final r in helper)
        if (asInt(r['type']) == entry.key) r,
    ]..sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
    if (rows.isEmpty) continue;
    final first = rows.first;
    out.add(DungeonMode(
      type: entry.key,
      name: entry.value,
      levelIds: <int>[for (final r in rows) asInt(r['id'])],
      shareIds: idListOf(first['shareDailyDungeonId']),
      dailyMax: _dailyMaxOf(tables, first),
    ));
  }
  return out;
}

/// 这关属于哪个玩法档（不在任何一组 → null）。用于「今日」列显示**共享剩余**。
DungeonMode? dungeonModeOfLevel(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  for (final m in dungeonModesOf(tables)) {
    if (m.levelIds.contains(mid)) return m;
  }
  return null;
}

/// 九宫塔**普通层 → 精英层**（`DungeonHelper` type 1 / type 8 按 `order` 配对）。
///
/// 官方两张表同 `order` 就是同一层（如 `100011 坎宫` ↔ `100101 坎宫`）；
/// 不按名字硬编码，表里加层也能自动跟上。找不到 → null。
int? nineTowerEliteIdOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  final helper = _rowsOf(tables?.call('DungeonHelper'));
  var order = 0;
  for (final r in helper) {
    if (asInt(r['id']) == mid && asInt(r['type']) == 1) {
      order = asInt(r['order']);
      break;
    }
  }
  if (order <= 0) return null;
  for (final r in helper) {
    if (asInt(r['type']) == 8 && asInt(r['order']) == order) {
      return asInt(r['id']);
    }
  }
  return null;
}

/// 九宫塔**精英层 → 普通层**（[nineTowerEliteIdOf] 的反向；旧配置迁移用）。
int? nineTowerNormalIdOf(Object? Function(String)? tables, int eliteMid) {
  if (eliteMid <= 0) return null;
  final helper = _rowsOf(tables?.call('DungeonHelper'));
  var order = 0;
  for (final r in helper) {
    if (asInt(r['id']) == eliteMid && asInt(r['type']) == 8) {
      order = asInt(r['order']);
      break;
    }
  }
  if (order <= 0) return null;
  for (final r in helper) {
    if (asInt(r['type']) == 1 && asInt(r['order']) == order) {
      return asInt(r['id']);
    }
  }
  return null;
}

/// 一关的掉落道具 id（`Dungeon.dropId` → `Drop.itemId`）。
///
/// `dropId` 有两种分隔符（`;` 分段、`,` 并列），`itemId` 用 `;`；
/// `-1` / 空值跳过。表缺 / 这关没有掉落 → 空集合。
Set<String> dungeonDropItemIds(Object? Function(String)? tables, int mid) {
  final row = _dungeonRowOf(tables, mid);
  final drop = tables?.call('Drop');
  if (row == null || drop is! Map) return const <String>{};
  final out = <String>{};
  for (final seg in '${row['dropId'] ?? ''}'.split(';')) {
    for (final one in seg.split(',')) {
      final did = int.tryParse(one.trim());
      if (did == null || did <= 0) continue;
      final drow = drop['$did'] ?? drop[did];
      if (drow is! Map) continue;
      for (final it in '${drow['itemId'] ?? ''}'.split(';')) {
        final id = it.trim();
        if (id.isEmpty || id == '-1') continue;
        out.add(id);
      }
    }
  }
  return out;
}

/// 这一组**今天还能刷几次**（官方 `ItemVoManager.getDungeonHelperNumRemain:970-994`）：
/// `上限 − Σ(共享名单里每一关的已刷次数)`，下界 0。
///
/// 返回 null = 判不了 / 不适用（这组不共享每日次数，或上限是哨兵 `268435455` = 不限次）。
/// `ctx.dungeonDaily` 缺（还没进档）时按 0 次算 —— 与官方「读不到的记录 = 0」一致。
int? dungeonSharedRemain(DailyContext ctx, DungeonMode mode) {
  if (!mode.sharedDaily) return null;
  if (mode.dailyMax <= 0 || mode.dailyMax >= 268435455) return null;
  var used = 0;
  for (final id in mode.shareIds) {
    used += ctx.dungeonDaily?[id] ?? 0;
  }
  return (mode.dailyMax - used).clamp(0, mode.dailyMax);
}

/// **这一关今天还能免费跑几次** —— 三道闸取最小，全仓唯一入口。
///
/// 三道闸（官方各有出处，`docs/mech/dungeon.md §3`）：
/// 1. **逐关**：`Dungeon.dailyCountMax − used[mid]`（`ItemVoManager.isLevelNum:915-925`）；
/// 2. **共享组**：`DungeonHelper.shareDailyDungeonId` 整组求和（`getDungeonHelperNumRemain:970-994`）；
/// 3. **共享宝箱池**：`dungeonTreasure[Dungeon.treasureShareId].remainCnt`（`ShareCountManager.as:49-54`）。
///
/// **为什么要取最小**：配置里它们会同时存在（万象古树逐关 `-1`、组不共享、只有宝箱 2 次；
/// 噩梦逐关 `-1`、只有宝箱 2 次；十殿逐关 3、组共享 3）。任何一道算漏，
/// 都会让执行层多跑几轮 —— 多出来的那几轮服务端直接收钱（`consume_type=coin`）。
///
/// 返回 `null` = **这一关不限次**（三道闸全都不适用：哨兵 268435455 / 没配宝箱）。
/// 注意与「判不了」区分：判不了也返回 null，语义是「不要据此砍轮数」——
/// 调用方拿到 null 就照用户设定跑，不猜。
int? dungeonFreeRunsOf(
  Object? Function(String)? tables,
  Map<int, int>? usedDaily,
  Map<int, int>? treasure,
  int mid,
) {
  if (mid <= 0) return null;
  final gauges = <int>[];

  // ① 逐关（与 `dungeon_run_params.dart::dungeonDailyRemainOf` 同一口径：
  //   `dailyCountMax<=0` 或哨兵 268435455 = 不限次 → 这一道闸不适用）
  final ownRow = _dungeonRowOf(tables, mid);
  final ownMax = ownRow == null ? -1 : asInt(ownRow['dailyCountMax']);
  if (ownMax > 0 && ownMax < 268435455) {
    gauges.add((ownMax - (usedDaily?[mid] ?? 0)).clamp(0, ownMax));
  }

  // ② 共享组
  final mode = dungeonModeOfLevel(tables, mid);
  if (mode != null && mode.sharedDaily &&
      mode.dailyMax > 0 &&
      mode.dailyMax < 268435455) {
    var used = 0;
    for (final id in mode.shareIds) {
      used += usedDaily?[id] ?? 0;
    }
    gauges.add((mode.dailyMax - used).clamp(0, mode.dailyMax));
  }

  // ③ 共享宝箱池（`Dungeon.treasureShareId`，缺则回 `DungeonGrade.treasureShareId`）
  // **池子不在存档里 = 不知道**（跳过这道闸）：没打过噩梦的号存档没有这个池，
  // 按 0 算会把整组关卡显示成「次数已用完」。
  final share = ownRow == null ? 0 : dungeonTreasureShareId(tables, ownRow);
  final poolLeft = share > 0 && treasure != null ? treasure[share] : null;
  if (poolLeft != null) {
    gauges.add(poolLeft.clamp(0, 1 << 30));
  }

  if (gauges.isEmpty) return null;
  var min = gauges.first;
  for (final g in gauges) {
    if (g < min) min = g;
  }
  return min;
}

/// [dungeonFreeRunsOf] 的 `DailyContext` 版（界面 / 选择器用）。
///
/// **只算 `dailyCount` 的账**，"服务端最近一次说用完"那条结论由调用方叠加
/// （`dungeonItemSharedRemain` / `DungeonDailyRule` 各自按组判，且兑换次数 /
/// 进本成功就会清掉）。别把它塞进这里做成一道闸：`copyBuyCountByEnergy` 会把
/// `dailyCount` 减回去，旧结论一永久化，界面就永远停在 0（用户 2026-11-13 报的
/// 九宫塔「换完次数还说没次数」）。执行层要实时值请用 [dungeonFreeRunsLive]。
int? dungeonFreeRuns(DailyContext ctx, int mid) => dungeonFreeRunsOf(
  ctx.tables,
  ctx.dungeonDaily,
  ctx.dungeonTreasure,
  mid,
);

/// **实时镜像**里的这一关还能免费跑几次（每次调用现算，不缓存）。
///
/// 执行层（每轮开打前、扫荡守卫）一律用这个 —— 任务开始时的 `DailyContext`
/// 是快照，跑起来之后会跟服务端差好几轮（兑换次数、扫荡、结算回包都在改
/// `dailyCount`）。[info] 为 null（没进档）→ null = 判不了，调用方不据此砍轮数。
int? dungeonFreeRunsLive(
  Object? Function(String)? tables,
  Object? info,
  int mid,
) {
  if (info == null) return null;
  return dungeonFreeRunsOf(
    tables,
    dungeonDailyOf(info),
    dungeonTreasureOf(info),
    mid,
  );
}

/// **等级 + 进入道具 + 前置**能不能进（官方 `UserModelManager.getCanEnterLevel:641-704`，
/// 顺序：等级 → 每日次数 → 消耗道具 → 前置；次数在各自调用方里判）。
/// 空串 = 通过；非空 = 置灰原因。三档与新玩法档**共用这一份**（别各写一套）。
///
/// * 等级：`需要 X 级`（**不报当前等级** —— 官方提示也只说要求，`UserModelManager.as:645-648`）；
/// * 进入道具：`consume_type=="item"` 时查背包（`consume_subType` 个 `consume_count`），
///   不足给 `需 <道具名> ×n（当前 m）`（官方 `getHasEnoughConsume:707-726`）；
/// * 前置：`prevId` 是**一列**（分号分隔），逐个列出**还没通关**的前置关卡名，**带难度前缀**
///   —— `需先通关「<名>」「<名>」`（官方 `:670-703`：每一关都要 `passNum≥1`）。
///
/// [ignorePrev]：**不当下判**的前置关 id（「一键通关」用，见
/// `dungeonItemLevels(clearAllGate:)`）—— 这些关本次就会顺次打通，
/// 用任务开始时的存档快照去判只会得出「永远差一关」。
String dungeonLevelGateReason(
  DailyContext ctx,
  Map<Object?, Object?> row, {
  Set<int> ignorePrev = const <int>{},
}) {
  final need = asInt(row['needLevel']);
  // 等级读到的是 [DailyContext.effectiveRoleLevel]（存档优先、栏位兜底）：
  // 只读栏位元数据会拿过期值（实测同一账号一会儿 1 级一会儿 93 级）→ 误判「等级不足」。
  // 真要判却是 0（两处都读不到）→ 说「数据未就绪」，不编一个「需要 N 级」。
  final level = ctx.effectiveRoleLevel;
  if (need > 0) {
    if (level <= 0) return kRoleLevelUnreadyReason;
    if (level < need) return '需要 $need 级';
  }
  final consume = _consumeReason(ctx, row);
  if (consume.isNotEmpty) return consume;
  return _unpassedPrevReason(ctx, row, ignorePrev);
}

/// **通关要求全文**（不论当前是否已满足）—— 关卡名 Tooltip 用。
///
/// 与 [dungeonLevelGateReason] 的区别：后者只在**当前不满足**时给原因；
/// 这里把等级 / 进入道具 / 前置关**全部列出来**，让用户随时能看到这一关要求什么。
/// 没有任何要求 → `无通关要求`。
String dungeonLevelRequirementsOf(
  DailyContext ctx,
  Map<Object?, Object?> row,
) {
  final parts = <String>[];
  final need = asInt(row['needLevel']);
  if (need > 0) parts.add('需 $need 级');
  for (final n in dungeonEntryItemNeedsOfRow(row)) {
    final id = n.alternatives.isEmpty ? '' : n.alternatives.first;
    final name = id.isEmpty ? '道具' : ctx.materialLabel(id);
    parts.add('需 $name ×${n.count}');
  }
  final prev = '${row['prevId'] ?? ''}';
  if (prev.isNotEmpty && prev != '-1') {
    for (final part in prev.split(';')) {
      final pid = int.tryParse(part.trim());
      if (pid == null || pid <= 0) continue;
      parts.add(
        '需先通关「${dungeonTieredLevelName(_dungeonRowOf(ctx.tables, pid), pid)}」',
      );
    }
  }
  return parts.isEmpty ? '无通关要求' : parts.join('；');
}

/// 难度前缀（`difficult` → 档位名）：**只给精英/噩梦加**，普通与其它难度不加。
///
/// 官方唯一的用户可见先例 `TeamHallView.as:196-205`：列出未通关的前置关时，
/// `difficult==1` 拼 `"需要通关精英"`、`==2` 拼 `"需要通关噩梦"`，紧接着**直接拼关卡名**
/// （`:205` `_loc3_ += _loc2_.name`）；`difficult==0/3/41` 不拼任何前缀。
///
/// **为什么必须加**：精英与普通关**同名**（`30000+普通id×10`，见 `GAME-REF §6` 三档表），
/// 而精英/噩梦的 `prevId` 里**同时挂着同难度的上一关和普通档的同名关**
/// （例：`Dungeon[30210 精英雷罚殿].prevId == "30200;21"` = 精英天雷门 + 普通雷罚殿）。
/// 不带前缀就只剩「天雷门」「雷罚殿」，用户分不出哪个是哪个难度的。
String dungeonDifficultyPrefix(int difficult) => switch (difficult) {
      1 => '精英',
      2 => '噩梦',
      _ => '',
    };

/// 带难度前缀的关卡名（前置关提示用）；行取不到 → `关卡 <id>`（不猜难度）。
String dungeonTieredLevelName(Map<Object?, Object?>? row, int mid) {
  if (row == null) return '关卡 $mid';
  return '${dungeonDifficultyPrefix(asInt(row['difficult']))}${row['name']}';
}

/// 进入关卡要消耗的道具够不够（官方 `getHasEnoughConsume:707-726`）。
///
/// `consume_type/subType/count` 都是分号分隔的一列；只认 `type=="item"` 的那几项
/// （`coin` 那类走货币、不在背包道具判定里）。
///
/// **2026-11-06 收口**：判定改走 `SpendPlan`（唯一"够不够"实现），范围 =
/// **背包 + 仓库**（用户拍板：进本前还在主界面，可以把仓库里的道具取到背包）。
/// 老实现逐项 `bagCount(...)` 比较、读不到背包就 `continue`（判不了当通过）——
/// 现在读不到会如实说「数量读不到」。
String _consumeReason(DailyContext ctx, Map<Object?, Object?> row) {
  final needs = dungeonEntryItemNeedsOfRow(row);
  if (needs.isEmpty) return '';
  final plan = planSpend(
    ctx.stock,
    SpendRequest(items: needs, scope: kBagWarehouseScope),
    nameOf: ctx.materialLabel,
  );
  if (plan.affordable) return '';
  return plan.reason ?? '进本道具不足';
}

/// 进本道具需求（`Dungeon` 行里 `consume_type=="item"` 的项）。
///
/// 全表只有 4 关用到（天马苑 / 灵花圃 / 清风廊 / 幽竹谷，各 1~2 个）；
/// 其余 181 关扣货币、727 关不扣。**执行前要用它取料**（见 `runDungeonLevel`）。
List<ItemNeed> dungeonEntryItemNeedsOfRow(Map<Object?, Object?> row) {
  final types = '${row['consume_type'] ?? ''}'.split(';');
  final subs = '${row['consume_subType'] ?? ''}'.split(';');
  final counts = '${row['consume_count'] ?? ''}'.split(';');
  final out = <ItemNeed>[];
  for (var i = 0; i < types.length; i++) {
    if (types[i].trim() != 'item') continue;
    if (i >= subs.length || i >= counts.length) continue;
    final sub = asInt(subs[i], orElse: 0);
    final need = asInt(counts[i], orElse: 0);
    if (sub <= 0 || need <= 0) continue;
    out.add((alternatives: <String>['$sub'], count: need));
  }
  return out;
}

/// 按关卡 id 取进本道具需求（找不到该关 → 空表）。
List<ItemNeed> dungeonEntryItemNeedsOf(
  Object? Function(String table)? tables,
  int mid,
) {
  final table = tables?.call('Dungeon');
  if (table is! Map) return const <ItemNeed>[];
  final row = table['$mid'] ?? table[mid];
  if (row is! Map) return const <ItemNeed>[];
  return dungeonEntryItemNeedsOfRow(row.cast<Object?, Object?>());
}

/// 前置关卡里**还没通关**的那几个，逐个列名字（官方 `getCanEnterLevel:670-703`：
/// `prevId.split(";")` 每一关都要 `passNum≥1`）。
///
/// `prevId` 是分号分隔的一列（如九宫玄塔 `100021` 的 `"100014;9"`）；`-1` = 无前置。
/// **关名带难度前缀**（[dungeonTieredLevelName]）—— 因为 `prevId` 会跨难度
/// （精英/噩梦关同时要求同难度的上一关**和**普通档同名关，见 [dungeonDifficultyPrefix]）。
String _unpassedPrevReason(
  DailyContext ctx,
  Map<Object?, Object?> row, [
  Set<int> ignorePrev = const <int>{},
]) {
  final prev = '${row['prevId'] ?? ''}';
  if (prev.isEmpty || prev == '-1') return '';
  final unpassed = <String>[];
  for (final part in prev.split(';')) {
    final pid = int.tryParse(part.trim());
    if (pid == null || pid <= 0) continue;
    if (ignorePrev.contains(pid)) continue;
    if ((ctx.passedLevels?[pid] ?? 0) > 0) continue;
    unpassed.add(dungeonTieredLevelName(_dungeonRowOf(ctx.tables, pid), pid));
  }
  if (unpassed.isEmpty) return '';
  return '需先通关「${unpassed.join('」「')}」';
}

/// 新玩法档里一关「现在能不能刷」；空串 = 可刷，非空 = 置灰原因。
///
/// 依次判：等级/前置 → **共享每日次数** → 共享宝箱。
/// 次数**不是**逐关 `Dungeon.dailyCountMax`（那是这一关自己的字段，对共享组没意义，
/// 例如九宫塔 4 组 25 关共用 3 次）。
String dungeonModeDisabledReason(
  DailyContext ctx,
  DungeonMode mode,
  Map<Object?, Object?> row,
) {
  final gate = dungeonLevelGateReason(ctx, row);
  if (gate.isNotEmpty) return gate;
  final remain = dungeonSharedRemain(ctx, mode);
  if (remain != null && remain <= 0) {
    return '今日次数已满（${mode.dailyMax - remain}/${mode.dailyMax}）';
  }
  // 共享宝箱（万象古树 `difficult==41`，宝箱 `Dungeon.treasureShareId`；与噩梦同族）：
  // 客户端读的是 `ShareCountManager.openBoxCount(share) = dungeonTreasure[share].remainCnt ?? 0`
  // （`ShareCountManager.as:49-54`），所以**读不到也当 0（用完）**；但存档整个拿不到时
  // 不判（`ctx.dungeonTreasure == null` = 还没进档，不是"没次数"）。
  final share = dungeonTreasureShareId(ctx.tables, row);
  if (share > 0 &&
      ctx.dungeonTreasure != null &&
      (ctx.dungeonTreasure?[share] ?? 0) <= 0) {
    return '今日宝箱已用完';
  }
  return '';
}

/// 共享宝箱池 id：`Dungeon.treasureShareId`，**这一列缺就回 `DungeonGrade.treasureShareId`**。
///
/// 官方只认 `DungeonGrade[mid].treasureShareId`（`GAME-REF §6`「噩梦的次数是共享宝箱池」）。
/// 两张表当前**不一致**：万象古树 `Dungeon[300113]` 两张都有 `1400600`，但噩梦 27 关
/// （`40010…40270`）**只有 `DungeonGrade` 有** `1400200`、`Dungeon.treasureShareId` 是空的
/// —— 所以读表必须回退，否则这一族一旦走这条路径就永远判不出「宝箱用完」。
/// 两处都没有 → 0（不判宝箱）。
int dungeonTreasureShareId(
  Object? Function(String)? tables,
  Map<Object?, Object?> row,
) {
  final own = asInt(row['treasureShareId']);
  if (own > 0) return own;
  return asInt(_gradeRowOf(tables, asInt(row['id']))?['treasureShareId']);
}

/// 这关是不是**神兽森林**的关：`Dungeon.mapURL` 以 `beast_` 开头
/// （官方判据 `LevelConfigVO.isPetForest_Level()` = `mapURL.indexOf("beast_") == 0`，
/// `LevelConfigVO.as:786-789`）。
///
/// 用于 `battle_sim.dart` 的 `selectMonster`：这类关进本后官方要补发一次
/// `scene.copyHandler.getSelectMonster`（`LoadBattleAssetCmd.as:171-174`）。
bool isPetForestLevel(Object? Function(String)? tables, int mid) {
  final url = '${_dungeonRowOf(tables, mid)?['mapURL'] ?? ''}';
  return url.startsWith('beast_');
}

/// 这张图**能不能扫荡**：`Sweep` 配置表里有该 `mid` 的行（键是**字符串的关卡 id**）。
///
/// 官方扫荡走 `scene.copyHandler.sweep`；只有 `Sweep` 表里列出的关（精英 30010–30800、
/// 噩梦 40010–40260、神兽森林 300101–300112、九宫塔、天树王等）才可扫荡。
/// 表拿不到 / 没有这一关 → false（不显示扫荡开关，也不误报）。
bool sweepAvailable(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return false;
  final t = tables?.call('Sweep');
  if (t is! Map) return false;
  return t['$mid'] != null || t[mid] != null;
}

/// 这一关**现在能不能扫荡**；空串 = 能用，非空 = 一句人话（界面据此置灰 + 下面补一行）。
///
/// 官方口径（2026-10-18 反编译源码核对）：
/// * 按钮**出现**的条件 = 先通关 `Sweep.openSweepDungeonId` 那一关
///   （`modules/BasicSweepModule.as:61-67`、`modules/createTeam/view/TeamDoorView.as:449-463`：
///   `btnSweep.visible = isPassLevel(SweepVo.openSweepDungeonId)`）。
/// * 再要 `本关已达星数 >= Sweep.star` **且** `战力 >= Sweep.powerMin`
///   （`modules/sweep/SweepModule.as:130-144`）才有得扫。
///
/// 表里**没有这一关的行** → 返回空串（那时控件**根本不出现**，不在这儿表态）。
/// 读不到存档记录（还没进档）按 0 算 —— 与官方「读不到的记录 = 0」同口径。
String dungeonSweepDisabledReason(
  Object? Function(String)? tables,
  int mid,
  DailyContext ctx,
) {
  final row = _sweepRowOf(tables, mid);
  if (row == null) return '';
  // ① 前置关：`openSweepDungeonId`（哨兵 268435455 / 非正 = 不要求）。
  final gate = asInt(row['openSweepDungeonId'], orElse: -1);
  if (gate > 0 && gate < 268435455 && (ctx.passedLevels?[gate] ?? 0) <= 0) {
    final name = dungeonTieredLevelName(_dungeonRowOf(tables, gate), gate);
    return '扫荡未解锁：需先通关「$name」';
  }
  // ② 星级：本关已达星数要够 `Sweep.star`。
  final needStar = asInt(row['star']);
  final haveStar = ctx.dungeonStars?[mid] ?? 0;
  if (needStar > 0 && needStar < 268435455 && haveStar < needStar) {
    return '扫荡未解锁：本关需 $needStar 星（当前 $haveStar 星）';
  }
  // ③ 战力：`Sweep.powerMin`。
  final needPower = asInt(row['powerMin']);
  if (needPower > 0 && needPower < 268435455 && ctx.power < needPower) {
    return '战力未达标，需 $needPower';
  }
  return '';
}

/// `Sweep` 表里 `mid` 那一行（键是**字符串**的关卡 id）；没有 → null。
Map<Object?, Object?>? _sweepRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  final t = tables?.call('Sweep');
  if (t is! Map) return null;
  final row = t['$mid'] ?? t[mid];
  return row is Map ? row.cast<Object?, Object?>() : null;
}

/// `";"` 分隔的 id 串 → id 列表（也认 List；非正数/重复丢掉）。
///
/// `DungeonHelperVo` 里 `shareDailyDungeonId` 是 `Vector.<Number>`，随包 JSON 里
/// 是 `"100011;100021;…"` 字符串 —— 两种形状都要认（表可能来自 Map 或 List）。
List<int> idListOf(Object? v) {
  final raw = switch (v) {
    List() => v,
    String() => v.split(';'),
    null => const <Object?>[],
    _ => <Object?>[v],
  };
  final out = <int>[];
  for (final e in raw) {
    final n = asInt(e, orElse: 0);
    if (n > 0 && !out.contains(n)) out.add(n);
  }
  return out;
}

/// 这一组的每日上限：`Dungeon.dailyCountMax[组内第一关]`
/// （官方 `ItemVoManager.getDungeonHelperNumRemain:977-982`：先按 id 排、取 `[0]` 那关；
///  `resetType==1` 的组改用 `challengeNumMax`，见 `:979-982`）。
int _dailyMaxOf(Object? Function(String)? tables, Map<Object?, Object?> first) {
  if (asInt(first['resetType']) == 1) return asInt(first['challengeNumMax']);
  return asInt(_dungeonRowOf(tables, asInt(first['id']))?['dailyCountMax']);
}

/// 取 `Dungeon` 里 `id == mid` 的行（表可能是 Map 或 List）。
Map<Object?, Object?>? _dungeonRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  for (final r in _rowsOf(tables?.call('Dungeon'))) {
    if (asInt(r['id']) == mid) return r;
  }
  return null;
}

/// 取 `DungeonGrade` 里 `id == mid` 的行（共享宝箱池 `treasureShareId` 在这张表）。
Map<Object?, Object?>? _gradeRowOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  for (final r in _rowsOf(tables?.call('DungeonGrade'))) {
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

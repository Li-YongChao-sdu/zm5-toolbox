/// 法宝「操作」（合成 / 进阶）的纯逻辑。
///
/// 官方依据：
/// * 合成：`MagicWeaponProxy.data`（`MagicWeaponProxy.as:39-131`）按 `series`
///   只列**还没拥有的那一个基础法宝**，并要求 `dungeonId` 已通关、
///   `showItemId` 已拥有；配方在 `MagicweaponLev[<配置键>_0]`
///   （`MagicContentView.as:198-203`）。
/// * 进阶：`MagicContentView.checkIsAdvance`（`:313-330`）在
///   `Equipment.isAdvance == 1` 且当前 `level == MagicweaponAdvance.levelMax`
///   时出现「进阶」；请求 `scene.magicWeaponHandler.advance {entityId}`
///   （`MagicWeaponProxy.as:202-211`）。
///
/// 本文件只读配置 + 存档，不发包。
library;

import '../core/util.dart';
import 'consume_recipe.dart';
import 'exchange_index.dart' show PropExchangeIndex;
import 'exchange_plan.dart';
import 'magic_weapon.dart';
import 'spend_plan.dart';
import 'stock.dart';

/// 一项法宝操作的候选。
enum MagicWeaponAct { compose, advance }

class MagicWeaponCandidate {
  const MagicWeaponCandidate({
    required this.act,
    required this.configKey,
    required this.itemId,
    required this.name,
    required this.series,
    required this.entityId,
    required this.needs,
    this.level = 0,
    this.levelMax = 0,
  });

  final MagicWeaponAct act;

  /// `Magicweapon` 表的键（配方用它取 `MagicweaponLev` / `MagicweaponAdvance`）。
  final String configKey;

  /// 存档里法宝条目的 `id` —— 实测 = `Magicweapon` **表键**
  /// （抓包 `p1.equipments.amulet.id == '130010001'`）；不是行内 `resourceId`。
  final String itemId;

  final String name;
  final int series;

  /// 已拥有时才有（进阶请求体用它）。
  final String entityId;

  final List<({List<String> alternatives, int count})> needs;
  final int level;
  final int levelMax;
}

/// 一个 `Magicweapon` 配置行。
class MagicWeaponConfigRow {
  const MagicWeaponConfigRow({
    required this.configKey,
    required this.itemId,
    required this.row,
  });

  final String configKey;
  final String itemId;
  final Map<String, Object?> row;
}

/// 整张 `Magicweapon` 表 → 配置行列表（键 = 表键，`itemId` = 行内 id）。
List<MagicWeaponConfigRow> magicWeaponConfigRows(Object? table) {
  if (table is! Map) return const <MagicWeaponConfigRow>[];
  final out = <MagicWeaponConfigRow>[];
  for (final e in table.entries) {
    final row = e.value;
    if (row is! Map) continue;
    final key = '${e.key}';
    out.add(
      MagicWeaponConfigRow(
        configKey: key,
        // 存档条目 id = 表键（真服抓包核对）；行内 `id` 是资源 / 原画 id。
        itemId: key,
        row: row.cast<String, Object?>(),
      ),
    );
  }
  return out;
}

/// 每个 `series` 取 `order` 最小的那一行（官方列表只显示基础形态）。
List<MagicWeaponConfigRow> baseMagicWeaponRows(Object? table) {
  final all = magicWeaponConfigRows(table);
  final best = <int, MagicWeaponConfigRow>{};
  for (final r in all) {
    final series = asInt(r.row['series']);
    if (series <= 0) continue;
    final order = asInt(r.row['order'], orElse: 1 << 30);
    final cur = best[series];
    if (cur == null || order < asInt(cur.row['order'], orElse: 1 << 30)) {
      best[series] = r;
    }
  }
  final out = best.values.toList(growable: false)
    ..sort((a, b) => asInt(a.row['showOrder']).compareTo(asInt(b.row['showOrder'])));
  return out;
}

/// 当前可合成的法宝候选。
///
/// [passedLevels] = 已通关关卡；[bagCount] = 背包某 id 数量（null = 读不到）。
List<MagicWeaponCandidate> magicWeaponComposeCandidates(
  Object? magicTable,
  Object? levelTable,
  Object? info,
  Map<int, int>? passedLevels,
  int? Function(String itemId)? bagCount,
) {
  final rows = baseMagicWeaponRows(magicTable);
  final owned = _ownedSeriesOf(info, magicTable);
  final out = <MagicWeaponCandidate>[];
  for (final r in rows) {
    final series = asInt(r.row['series']);
    if (owned.contains(series)) continue;
    final dungeonId = asInt(r.row['dungeonId'], orElse: 0);
    if (dungeonId > 0 && (passedLevels?[dungeonId] ?? 0) <= 0) continue;
    final showItemId = asInt(r.row['showItemId'], orElse: -1);
    if (showItemId > 0 && (bagCount?.call('$showItemId') ?? 0) <= 0) continue;
    final recipe = _recipeRow(levelTable, '${r.configKey}_0');
    if (recipe == null) continue;
    out.add(
      MagicWeaponCandidate(
        act: MagicWeaponAct.compose,
        configKey: r.configKey,
        itemId: r.itemId,
        name: '${r.row['name'] ?? '法宝'}',
        series: series,
        entityId: '',
        needs: itemNeedsOf(recipe),
      ),
    );
  }
  return out;
}

/// 当前可进阶的法宝候选（已拥有、已满级、配置允许进阶）。
List<MagicWeaponCandidate> magicWeaponAdvanceCandidates(
  Object? magicTable,
  Object? advanceTable,
  Object? info,
) {
  final owned = magicWeaponsOf(info).weapons;
  final out = <MagicWeaponCandidate>[];
  for (final w in owned) {
    final row = magicWeaponRowOf(magicTable, w.id);
    if (row == null) continue;
    if (asInt(row['isAdvance']) != 1) continue;
    final configKey = _configKeyOf(magicTable, w.id) ?? w.id;
    final recipe = _recipeRow(advanceTable, configKey);
    if (recipe == null) continue;
    final levelMax = asInt(recipe['levelMax'], orElse: 0);
    if (levelMax <= 0 || w.level < levelMax) continue;
    out.add(
      MagicWeaponCandidate(
        act: MagicWeaponAct.advance,
        configKey: configKey,
        itemId: w.id,
        name: w.name.isNotEmpty ? w.name : '${row['name'] ?? '法宝'}',
        series: asInt(row['series']),
        entityId: w.entityId,
        needs: itemNeedsOf(recipe),
        level: w.level,
        levelMax: levelMax,
      ),
    );
  }
  return out;
}

/// `Magicweapon` 表里某个 `itemId` 对应的表键；查不到 → null。
String? _configKeyOf(Object? table, String itemId) {
  if (table is! Map || itemId.isEmpty) return null;
  final direct = table[itemId];
  if (direct is Map) return itemId;
  for (final e in table.entries) {
    final row = e.value;
    if (row is Map && '${row['id'] ?? ''}' == itemId) return '${e.key}';
  }
  return null;
}

/// 已拥有的法宝 `series` 集合。
Set<int> _ownedSeriesOf(Object? info, Object? magicTable) {
  final out = <int>{};
  for (final w in magicWeaponsOf(info).weapons) {
    final row = magicWeaponRowOf(magicTable, w.id);
    if (row == null) continue;
    final series = asInt(row['series']);
    if (series > 0) out.add(series);
  }
  return out;
}

Map<String, Object?>? _recipeRow(Object? table, String key) {
  if (table is! Map || key.isEmpty) return null;
  final v = table[key];
  return v is Map ? v.cast<String, Object?>() : null;
}

/// 一次高换低的兑换动作（`scene.itemHandler.propExchange {tId, sId, num}`）。
class MagicWeaponExchange {
  const MagicWeaponExchange({
    required this.tId,
    required this.sId,
    required this.count,
  });

  final int tId;
  final int sId;
  final int count;
}

/// 背包现有材料是否已经够（不发作，也不兑换）。
/// 规划「材料不足 → 用同类更高阶段材料 1:1 兑换」。
///
/// 返回 [enough] = 兑换后全部材料都够；[exchanges] = 要依次发的兑换包。
/// 换不到（目标不在 `PropExchange` / 同 type 没有更高阶段 / 高阶段也不够）→
/// `enough == false`，调用方应**整件跳过**（不执行部分兑换，避免白扣材料）。
({bool enough, List<MagicWeaponExchange> exchanges})
magicWeaponOpsExchangePlan({
  required List<({List<String> alternatives, int count})> needs,
  required Stock stock,
  required PropExchangeIndex index,
}) {
  // **唯一实现**：`domain/exchange_plan.dart::planExchange`（数量口径 = 背包 + 仓库）。
  // 2026-11-08 收口前这里自己走一遍阶段循环，与进阶 / 炉子各写一份，口径漂移。
  final plan = planExchange(needs: needs, stock: stock, index: index);
  return (
    enough: plan.enough,
    exchanges: <MagicWeaponExchange>[
      for (final a in plan.actions)
        MagicWeaponExchange(tId: a.tId, sId: a.sId, count: a.num),
    ],
  );
}

/// 兑换表索引；没有表 / 表为空 → null（判不了就不兑换）。
PropExchangeIndex? magicWeaponOpsExchangeIndexOf(
  Object? Function(String table)? tables,
) {
  final raw = tables?.call('PropExchange');
  if (raw is! Map || raw.isEmpty) return null;
  final index = PropExchangeIndex.fromTables(tables);
  return index.isEmpty ? null : index;
}

// ---------------------------------------------------------------------------
// 一键养成：每个法宝系列「合成 → 升级 → 进阶」的现算状态
//
// 官方口径（与 v1 的候选模型同源，2026-11-04 核对）：
// * 合成：`MagicContentView.as:198-203` 用 `MagicweaponLev[<基础表键>_0]`；
//   请求 `MagicContentMediator.as:35-41` = `{magicWeaponId: 基础表键, index: 0}`。
// * 升级：`MagicContentView.as:192-196` 用当前形态的
//   `MagicweaponLev[<当前表键>_<当前等级>]`；请求
//   `MagicContentMediator.as:43-47` = `{entityId}`。
// * 进阶：`MagicContentView.as:313-330` 要求当前行 `isAdvance == 1` 且
//   `level == MagicweaponAdvance.levelMax`；请求
//   `MagicContentMediator.as:48-59` = `{entityId}`。
// * 高换低：`scene.itemHandler.propExchange {tId, sId, num}`，同 type、源等级更高、1:1；
//   灵魂（`spirit`）不做兑换。
//
// 本段只读存档 + 配置，不发包；任务 / 规则 / 编辑器共用同一份判据。
// ---------------------------------------------------------------------------

/// 一个法宝系列当前能做的下一步。
enum MagicWeaponSeriesKind {
  /// 还没拥有 → 下一步是合成。
  locked,

  /// 已拥有但还没穿戴到法宝槽 → 下一步是穿戴。
  wearReady,

  /// 已拥有、当前等级有升级配方 → 下一步是升级。
  leveling,

  /// 已拥有、到 `MagicweaponAdvance.levelMax` 且配置允许进阶 → 下一步是进阶。
  advanceReady,

  /// 有配方但材料不够（高换低也换不到）。
  insufficient,

  /// 没有下一步配方：满阶 / 配置不允许再进阶。
  maxed,
}

/// 一个法宝系列的现状（纯读存档 + 配置算出来，不发包）。
class MagicWeaponSeriesState {
  const MagicWeaponSeriesState({
    required this.baseKey,
    required this.name,
    required this.series,
    required this.kind,
    required this.owned,
    required this.entityId,
    required this.weaponId,
    required this.level,
    required this.levelMax,
    required this.operable,
    required this.spiritCost,
    required this.actionLabel,
    this.reason = '',
    this.exchanges = const <MagicWeaponExchange>[],
    this.itemNeeds = const <({List<String> alternatives, int count})>[],
    this.weapon,
  });

  /// 基础形态的 `Magicweapon` 表键（合成请求用它）。
  final String baseKey;

  /// 基础形态的名字（列表统一显示基础名，不看当前是第几阶）。
  final String name;

  /// `Magicweapon.series`。
  final int series;

  final MagicWeaponSeriesKind kind;

  /// 存档里是否已拥有该系列。
  final bool owned;

  /// 当前法宝实例 id（升级 / 进阶请求体用它）。
  final String entityId;

  /// 当前形态的 `Magicweapon` 表键（查 `MagicweaponLev[表键_等级]` 用）。
  final String weaponId;

  final int level;

  /// `MagicweaponAdvance.levelMax`；没有进阶配方 → 0。
  final int levelMax;

  /// 现在能不能真的发一次操作（材料够、或读不到背包交给服务端）。
  final bool operable;

  /// 本次配方要扣的灵魂数（本地记账用；高换低不换灵魂）。
  final int spiritCost;

  /// 当前（或停住时）那一步的动作名：合成 / 升级 / 进阶。
  final String actionLabel;

  /// 不能继续时的原因（`材料不足` / `没有配方`）。
  final String reason;

  /// 材料不够时算出的一次高换低动作（`operable == false` 时为空）。
  final List<MagicWeaponExchange> exchanges;

  /// 当前这一步（合成 / 升级 / 进阶）要的背包材料；背包-仓库算法据此从仓库补料。
  final List<({List<String> alternatives, int count})> itemNeeds;

  /// 当前法宝实例（没有 → null）。
  final OwnedMagicWeapon? weapon;

  /// 列表里显示的状态：未解锁 / Lv N / 可进阶 / 材料不足 / 满阶。
  String get statusLabel => switch (kind) {
    MagicWeaponSeriesKind.locked => '未解锁',
    MagicWeaponSeriesKind.wearReady => '待穿戴',
    MagicWeaponSeriesKind.leveling => 'Lv $level',
    MagicWeaponSeriesKind.advanceReady => '可进阶',
    MagicWeaponSeriesKind.insufficient => '材料不足',
    MagicWeaponSeriesKind.maxed => '满阶',
  };

  /// 停止 / 执行时的那一步动作：合成 / 升级 / 进阶；满阶为空串。
  String get stepLabel => actionLabel;
}

/// 按用户选中的单个法宝筛选；`id` 为空 = 不操作（默认不选）。
List<MagicWeaponConfigRow> magicWeaponOpsSelectedSeries(
  List<MagicWeaponConfigRow> bases,
  String id,
) {
  if (id.isEmpty) return const <MagicWeaponConfigRow>[];
  return <MagicWeaponConfigRow>[
    for (final b in bases)
      if (b.configKey == id) b,
  ];
}

/// 现算所有法宝系列的现状（按基础形态的 `showOrder` 排序）。
List<MagicWeaponSeriesState> magicWeaponSeriesStatesOf({
  required Object? magicTable,
  required Object? levelTable,
  required Object? advanceTable,
  required Object? info,
  Stock? stock,
  bool exchangeDown = false,
  PropExchangeIndex? exchangeIndex,
  Map<int, OwnedMagicWeapon>? overrides,
}) {
  final out = <MagicWeaponSeriesState>[];
  for (final base in baseMagicWeaponRows(magicTable)) {
    final series = asInt(base.row['series']);
    out.add(
      magicWeaponSeriesStateOf(
        magicTable: magicTable,
        levelTable: levelTable,
        advanceTable: advanceTable,
        info: info,
        base: base,
        stock: stock,
        exchangeDown: exchangeDown,
        exchangeIndex: exchangeIndex,
        weaponOverride: overrides?[series],
      ),
    );
  }
  return out;
}

/// 现算一个法宝系列的现状。
///
/// [stock] = 库存（null = 读不到，此时不判材料、交给服务端）。
/// [weaponOverride] = 本次运行里从回包拿到的新法宝（服务端已生效，但镜像还没并）。
MagicWeaponSeriesState magicWeaponSeriesStateOf({
  required Object? magicTable,
  required Object? levelTable,
  required Object? advanceTable,
  required Object? info,
  required MagicWeaponConfigRow base,
  Stock? stock,
  bool exchangeDown = false,
  PropExchangeIndex? exchangeIndex,
  int? spirit,
  OwnedMagicWeapon? weaponOverride,
}) {
  final series = asInt(base.row['series']);
  final name = '${base.row['name'] ?? '法宝'}';
  final ownedWeapon =
      weaponOverride ?? _ownedWeaponOfSeries(info, magicTable, series);

  MagicWeaponSeriesState build({
    required MagicWeaponSeriesKind kind,
    required bool operable,
    required int level,
    required int levelMax,
    required int spiritCost,
    required String reason,
    String actionLabel = '',
    List<MagicWeaponExchange> exchanges = const <MagicWeaponExchange>[],
    List<({List<String> alternatives, int count})> itemNeeds =
        const <({List<String> alternatives, int count})>[],
  }) => MagicWeaponSeriesState(
    baseKey: base.configKey,
    name: name,
    series: series,
    kind: kind,
    owned: ownedWeapon != null,
    entityId: ownedWeapon?.entityId ?? '',
    weaponId: ownedWeapon?.id ?? base.configKey,
    level: level,
    levelMax: levelMax,
    operable: operable,
    spiritCost: spiritCost,
    actionLabel: actionLabel,
    reason: reason,
    exchanges: exchanges,
    itemNeeds: itemNeeds,
    weapon: ownedWeapon,
  );

  // 还没拥有：先看有没有 `MagicweaponLev[<基础表键>_0]` 合成配方。
  if (ownedWeapon == null) {
    final recipe = _recipeRow(levelTable, '${base.configKey}_0');
    if (recipe == null) {
      return build(
        kind: MagicWeaponSeriesKind.locked,
        operable: false,
        level: 0,
        levelMax: 0,
        spiritCost: 0,
        actionLabel: '合成',
        reason: '没有配方',
      );
    }
    final cost = spiritCostOf(recipe);
    final plan = _affordPlan(
      needs: itemNeedsOf(recipe),
      spiritCost: cost,
      stock: stock,
      exchangeDown: exchangeDown,
      exchangeIndex: exchangeIndex,
    );
    return build(
      kind: plan.enough
          ? MagicWeaponSeriesKind.locked
          : MagicWeaponSeriesKind.insufficient,
      operable: plan.enough,
      level: 0,
      levelMax: 0,
      spiritCost: cost,
      actionLabel: '合成',
      reason: plan.enough ? '' : '材料不足',
      exchanges: plan.exchanges,
      itemNeeds: itemNeedsOf(recipe),
    );
  }

  // 已拥有但还没穿戴到法宝槽：先穿戴，再谈升级/进阶。
  // 例外（2026-11-07 合并养成）：这只法宝本身已满阶（没有当前等级配方、
  // 也没有可用进阶）时，穿它只会把身上那只换下来 —— 没有任何收益，
  // 状态按「满阶」表态，别让一只躺背包的满阶法宝把整条任务永远钉在"待穿戴"。
  if (_wornAmuletEntityId(info) != ownedWeapon.entityId) {
    final row = magicWeaponRowOf(magicTable, ownedWeapon.id);
    final level = ownedWeapon.level;
    final canLevel = _recipeRow(levelTable, '${ownedWeapon.id}_$level') != null;
    final advanceRecipe = _recipeRow(advanceTable, ownedWeapon.id);
    final canAdvance = row != null &&
        asInt(row['isAdvance']) == 1 &&
        advanceRecipe != null &&
        asInt(advanceRecipe['levelMax'], orElse: 0) > 0 &&
        level >= asInt(advanceRecipe['levelMax'], orElse: 0);
    if (!canLevel && !canAdvance) {
      return build(
        kind: MagicWeaponSeriesKind.maxed,
        operable: false,
        level: level,
        levelMax: asInt(advanceRecipe?['levelMax'], orElse: 0),
        spiritCost: 0,
        reason: '',
      );
    }
    return build(
      kind: MagicWeaponSeriesKind.wearReady,
      operable: true,
      level: level,
      levelMax: 0,
      spiritCost: 0,
      actionLabel: '穿戴',
      reason: '',
    );
  }

  final row = magicWeaponRowOf(magicTable, ownedWeapon.id);
  final level = ownedWeapon.level;
  final levelRecipe = _recipeRow(levelTable, '${ownedWeapon.id}_$level');
  final isAdvanceRow = row != null && asInt(row['isAdvance']) == 1;
  final advanceRecipe = _recipeRow(advanceTable, ownedWeapon.id);
  final advanceMax = asInt(advanceRecipe?['levelMax'], orElse: 0);

  // 先看进阶：官方只在 `isAdvance == 1` 且当前等级到 `levelMax` 时出进阶。
  if (isAdvanceRow &&
      advanceRecipe != null &&
      advanceMax > 0 &&
      level >= advanceMax) {
    final cost = spiritCostOf(advanceRecipe);
    final plan = _affordPlan(
      needs: itemNeedsOf(advanceRecipe),
      spiritCost: cost,
      stock: stock,
      exchangeDown: exchangeDown,
      exchangeIndex: exchangeIndex,
    );
    return build(
      kind: plan.enough
          ? MagicWeaponSeriesKind.advanceReady
          : MagicWeaponSeriesKind.insufficient,
      operable: plan.enough,
      level: level,
      levelMax: advanceMax,
      spiritCost: cost,
      actionLabel: '进阶',
      reason: plan.enough ? '' : '材料不足',
      exchanges: plan.exchanges,
      itemNeeds: itemNeedsOf(advanceRecipe),
    );
  }

  // 再看升级：当前等级的配方存在就还能升一级。
  if (levelRecipe != null) {
    final cost = spiritCostOf(levelRecipe);
    final plan = _affordPlan(
      needs: itemNeedsOf(levelRecipe),
      spiritCost: cost,
      stock: stock,
      exchangeDown: exchangeDown,
      exchangeIndex: exchangeIndex,
    );
    return build(
      kind: plan.enough
          ? MagicWeaponSeriesKind.leveling
          : MagicWeaponSeriesKind.insufficient,
      operable: plan.enough,
      level: level,
      levelMax: advanceMax,
      spiritCost: cost,
      actionLabel: '升级',
      reason: plan.enough ? '' : '材料不足',
      exchanges: plan.exchanges,
      itemNeeds: itemNeedsOf(levelRecipe),
    );
  }

  // 既不能进阶、也没有当前等级配方 = 满阶 / 配置到此为止。
  return build(
    kind: MagicWeaponSeriesKind.maxed,
    operable: false,
    level: level,
    levelMax: advanceMax,
    spiritCost: 0,
    reason: '',
  );
}

/// 材料是否够：物品（可选高换低）+ 灵魂（不换）。
///
/// **口径与四态判定同一个 `planSpend`**（背包 + 仓库；开关关着时 [Stock] 自己
/// 退化成只看背包）。以前这里自己遍历 `bagCount` 比大小、把读不到当 0，
/// 于是"法则说可操作、跑起来说材料不足"（同一问题的另一个入口）。
///
/// [stock] 读不到材料 → `enough: true`（不判、不兑换，交给服务端）。
({bool enough, List<MagicWeaponExchange> exchanges}) _affordPlan({
  required List<({List<String> alternatives, int count})> needs,
  required Stock? stock,
  required int spiritCost,
  required bool exchangeDown,
  required PropExchangeIndex? exchangeIndex,
}) {
  const noExchange = <MagicWeaponExchange>[];
  final s = stock;
  if (s == null) return (enough: true, exchanges: noExchange);
  final plan = planSpend(
    s,
    SpendRequest(
      items: needs,
      coins: <String, int>{'spirit': spiritCost},
      scope: kBagWarehouseScope,
    ),
  );
  if (plan.isUnknown) return (enough: true, exchanges: noExchange);
  if (plan.affordable) return (enough: true, exchanges: noExchange);
  if (!exchangeDown || exchangeIndex == null) {
    return (enough: false, exchanges: noExchange);
  }
  // 灵魂换不出来：高换低只管物品。
  if (plan.shortages.any((e) => e.itemId == 'spirit')) {
    return (enough: false, exchanges: noExchange);
  }
  final ex = magicWeaponOpsExchangePlan(
    needs: needs,
    stock: s,
    index: exchangeIndex,
  );
  if (!ex.enough) return (enough: false, exchanges: noExchange);
  return (enough: true, exchanges: ex.exchanges);
}

/// 角色 1 当前穿戴在法宝槽的法宝 entityId；空槽 / 读不到 → null。
String? _wornAmuletEntityId(Object? info) {
  if (info is! Map) return null;
  final p1 = info['p1'];
  final equipments = p1 is Map ? p1['equipments'] : null;
  final amulet = equipments is Map ? equipments['amulet'] : null;
  if (amulet is! Map) return null;
  final id = '${amulet['entityId'] ?? ''}';
  return id.isEmpty ? null : id;
}

/// 某系列已拥有的法宝；同一系列有多件时取 `order` 最大的那件。
OwnedMagicWeapon? _ownedWeaponOfSeries(
  Object? info,
  Object? magicTable,
  int series,
) {
  if (series <= 0) return null;
  OwnedMagicWeapon? best;
  var bestOrder = -1;
  for (final w in magicWeaponsOf(info).weapons) {
    final row = magicWeaponRowOf(magicTable, w.id);
    if (row == null || asInt(row['series']) != series) continue;
    final order = asInt(row['order'], orElse: 0);
    if (best == null || order >= bestOrder) {
      best = w;
      bestOrder = order;
    }
  }
  return best;
}

// ---------------------------------------------------------------------------
// 列表显示名（只管显示；写回方案仍用基础名，见 list_picker.dart）
// ---------------------------------------------------------------------------

/// 表行自带阶数前缀（`二阶牛魔怒吼` / `1阶…`）；一阶基础名没有，要补 `1阶`。
final RegExp _tierPrefixRe = RegExp(r'^[0-9一二三四五六七八九十百]+阶');

/// 法宝选择器一行的**显示名**：`X阶<当前形态名>+<等级>`。
///
/// 阶数取当前形态的 `Magicweapon` 表行 `name`（[MagicWeaponSeriesState.weaponId]
/// 就是表键）：高阶行自带「二阶牛魔怒吼」，一阶只有基础名「牛魔怒吼」→ 补 `1阶`；
/// 等级来自 [OwnedMagicWeapon.level]（[MagicWeaponSeriesState.level] 同源）。
/// 未拥有时不拼等级、只显示基础名 —— 还没合成，没有等级可显示。
///
/// 只用于显示：`ListPickerEditor._pick` 仍把基础名写进 `config['name']`，
/// 免得带阶文案污染已保存的方案与摘要。
String magicWeaponDisplayLabelOf(
  MagicWeaponSeriesState state,
  Object? Function(String table)? tables,
) {
  if (!state.owned) return state.name;
  final row = magicWeaponRowOf(tables?.call('Magicweapon'), state.weaponId);
  final raw = row == null ? '' : '${row['name'] ?? ''}'.trim();
  final name = raw.isNotEmpty ? raw : state.name;
  final level = state.weapon?.level ?? state.level;
  final tiered = _tierPrefixRe.hasMatch(name) ? name : '1阶$name';
  return '$tiered+$level';
}

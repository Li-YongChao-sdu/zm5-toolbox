/// 装备**强化阶段**的纯读表判定 —— 精英「补强化石」模式用。
///
/// 口径来源（全部来自配置/源码，不猜）：
/// * 强化石 id = `Prop 1010050NN`（`101005002` = 赤血石 … `101005029` = 蚀月石，
///   `101005001` 是万能强化石，不算阶段）；
/// * 「阶段序号」= 石头的 `NN − 1`（赤血 = 1，橙玉 = 2 … 蚀月 = 28）——
///   同一阶段 5 个小级（`XX0`…`XX5`）；
/// * 装备当前强化等级 = 存档里**在穿装备**的 `level` 字段（`info.p1.equipments[部位].level`）。
///   官方强化面板就是用 `series + "00" + (level + 1)` 去查 `EquRefine` 拿下一级要用的石头
///   （`swf/decompiled/scripts/modules/refine/view/StrongView.as:189-190`），
///   所以 `level` 就是已强化的级数，不是装备等级；
/// * 精英关掉哪一档石头 = `Dungeon.showItemIds` 里的 `101005xxx`（每关固定一档）。
///
/// 为什么不用另发读包：`info.p1.equipments[*].level` 在既有抓包里就有
/// （`tmp/exports_backup/*.json` 的 `payload.info.p1`），与 `Equipment.series` +
/// `EquRefine` 组合即可算出，不需要客户端另行请求。
library;

import '../core/util.dart';

/// 强化石 id → 阶段序号（赤血 = 1 … 蚀月 = 28）；认不出 / 万能石 → null。
int? stoneRankOfId(Object? id) {
  final m = RegExp(r'101005(\d{3})').firstMatch('$id');
  if (m == null) return null;
  final n = int.tryParse(m.group(1)!);
  if (n == null || n < 2) return null; // 001 = 万能强化石，不属于任何阶段
  return n - 1;
}

/// 阶段序号 → 强化石 id（`1` → `101005002`）；越界 → null。
String? stoneIdOfRank(int rank) {
  if (rank <= 0) return null;
  final n = rank + 1;
  if (n > 999) return null;
  return '101005${n.toString().padLeft(3, '0')}';
}

/// 补强化石判不出阶段的原因（`lowestWornStageEx` 的 fail 字段）。
enum RefineStageFail {
  /// 配置快照缺 `EquRefine` 表（索引为空）。
  noTable,

  /// 存档里没有该角色的 `equipments`（没进档）。
  noEquip,

  /// 有在穿装备，但一件都认不出（装备 id 不在 `Equipment` 表 / 强化等级不在 `EquRefine` 表）。
  unrecognized,
}

/// 装备强化阶段索引：`(series, refineLev)` → 该级要用的强化石阶段。
class RefineIndex {
  RefineIndex._(this._bySeries, this._seriesOfEquip);

  final Map<int, Map<int, int>> _bySeries;
  final Map<String, int> _seriesOfEquip;

  static final RefineIndex _empty = RefineIndex._(
    const <int, Map<int, int>>{},
    const <String, int>{},
  );

  /// 从配置表构建（`EquRefine` + `Equipment`）；表缺 / 结构不对 → 空索引。
  factory RefineIndex.fromTables(Object? Function(String)? tables) {
    if (tables == null) return _empty;
    final bySeries = <int, Map<int, int>>{};
    for (final r in _rowsOf(tables('EquRefine'))) {
      final series = asInt(r['series']);
      final lev = asInt(r['refineLev'], orElse: -1);
      if (series <= 0 || lev < 0) continue;
      final rank = stoneRankOfId(_stoneField(r['consume_subType']));
      if (rank == null) continue;
      (bySeries[series] ??= <int, int>{})[lev] = rank;
    }
    final seriesOfEquip = <String, int>{};
    for (final r in _rowsOf(tables('Equipment'))) {
      final id = '${r['id'] ?? ''}';
      final s = asInt(r['series']);
      if (id.isEmpty || s <= 0) continue;
      seriesOfEquip[id] = s;
    }
    if (bySeries.isEmpty) return _empty;
    return RefineIndex._(bySeries, seriesOfEquip);
  }

  bool get isEmpty => _bySeries.isEmpty;

  /// 某系列装备**强化到 [level] 后，再往上一级**要用的石头阶段。
  ///
  /// 装备在当前级时，下一级（`refineLev = level + 1`）那一行就是「现在缺的石头」。
  /// 已到顶 / 表里没有 → null。
  int? stoneRankToNext(int series, int level) {
    final rows = _bySeries[series];
    if (rows == null) return null;
    return rows[level + 1];
  }

  /// 一件装备（`id` + 当前强化等级）现在缺的石头阶段。
  int? stoneRankOfEquip(Object? equip) {
    if (equip is! Map) return null;
    final id = '${equip['id'] ?? ''}';
    final series = _seriesOfEquip[id];
    if (series == null) return null;
    return stoneRankToNext(series, asInt(equip['level']));
  }

  /// **1p 在穿装备里最低的那一档强化石阶段**（「补强化石」的判据）。
  ///
  /// 取 [role] 对应角色（`p1` / `p2`）的 `equipments`，逐件算「现在缺的石头」，
  /// 取最小；没有在穿装备 / 表读不到 → null（调用方按「判不了」处理，不猜）。
  ///
  /// 为什么取「缺的石头」而不是「已到的阶段」：装备当前级再往上一级要用的那颗
  /// 才是你**真正需要去刷**的；已到的阶段那批石头包里已经有了。
  int? lowestWornStage(Object? rawInfo, {int role = 1}) =>
      lowestWornStageEx(rawInfo, role: role).stage;

  /// 同 [lowestWornStage]，判不了时给原因（配置弹窗提示用）。
  ({int? stage, RefineStageFail? fail}) lowestWornStageEx(
    Object? rawInfo, {
    int role = 1,
  }) {
    if (isEmpty) return (stage: null, fail: RefineStageFail.noTable);
    if (rawInfo is! Map) return (stage: null, fail: RefineStageFail.noEquip);
    final p = rawInfo['p$role'];
    final equipments = p is Map ? p['equipments'] : null;
    if (equipments is! Map || equipments.isEmpty) {
      return (stage: null, fail: RefineStageFail.noEquip);
    }
    int? min;
    for (final e in equipments.values) {
      final rank = stoneRankOfEquip(e);
      if (rank == null) continue;
      if (min == null || rank < min) min = rank;
    }
    if (min == null) return (stage: null, fail: RefineStageFail.unrecognized);
    return (stage: min, fail: null);
  }
}

/// 某个精英关掉的强化石阶段（`Dungeon.showItemIds` 里的 `101005xxx`）；没有 → null。
int? eliteStoneRankOf(Object? Function(String)? tables, int mid) {
  if (mid <= 0 || tables == null) return null;
  for (final r in _rowsOf(tables('Dungeon'))) {
    if (asInt(r['id']) != mid) continue;
    final shown = '${r['showItemIds'] ?? ''}';
    return stoneRankOfId(RegExp(r'101005\d{3}').firstMatch(shown)?.group(0));
  }
  return null;
}

/// 阶段序号 → 强化石名（`Prop.101005xxx.name`），读不到 → `第 N 阶`。
String stoneNameOf(Object? Function(String)? tables, int rank) {
  final id = stoneIdOfRank(rank);
  if (id == null) return '第 $rank 阶';
  for (final r in _rowsOf(tables?.call('Prop'))) {
    if ('${r['id'] ?? ''}' != id) continue;
    final name = '${r['name'] ?? ''}'.trim();
    if (name.isNotEmpty) return name;
  }
  return '第 $rank 阶';
}

/// 配置里最大的强化石阶段（`Prop` 里 `1010050NN` 的最大 NN − 1）；读不到 → 28。
int maxStoneRank(Object? Function(String)? tables) {
  var max = 0;
  for (final r in _rowsOf(tables?.call('Prop'))) {
    final id = '${r['id'] ?? ''}';
    if (!id.startsWith('101005')) continue;
    final rank = stoneRankOfId(id);
    if (rank != null && rank > max) max = rank;
  }
  return max <= 0 ? 28 : max;
}

/// `consume_subType` 里第一个强化石 id（形如 `spirit;101005002+101005001 4;1`）。
String? _stoneField(Object? consume) {
  final s = '${consume ?? ''}';
  return RegExp(r'101005\d{3}').firstMatch(s)?.group(0);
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

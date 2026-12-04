/// 配置表里的 `consume_type / consume_subType / consume_count` 三列解析。
///
/// 官方所有「消耗」行都是同一套写法（`EquRefine` / `EquAdvance` /
/// `MagicweaponLev` / `MagicweaponAdvance` …）：
/// * 三列都用 `;` 分组，第 i 组互相对应；
/// * 组内 `consume_subType` 用 `,` 分隔多个材料，`consume_count` 同样用 `,`；
/// * 强化石的 `101005005+101005001` 表示「绿魂石 **或** 万能强化石」，
///   同一组数量只算一次（`ConsumeManager.getShowValues` 的 `+` 语义）。
///
/// 本文件只做**纯解析**，不读表、不发包。解析不出来 → 空列表（调用方不猜）。
library;

import '../core/util.dart';

/// 一条道具需求：要 [count] 个，候选 id 列表 [alternatives]（配置里的 `a+b` = 二选一）。
///
/// 定义在这里（而不是 `spend_plan.dart`）是因为**解析**与**计划**都要用它：
/// 配置表的三列 → [ConsumeGroup] → [ItemNeed] → `SpendPlan`。
typedef ItemNeed = ({List<String> alternatives, int count});

/// 一组消耗（`type` = `coin` / `item` / `spirit` …）。
class ConsumeGroup {
  const ConsumeGroup({
    required this.type,
    required this.rawSubTypes,
    required this.counts,
  });

  final String type;

  /// 组内原始 subType：可能带 `+`（例如 `101005005+101005001`）。
  final List<String> rawSubTypes;

  /// 与 [rawSubTypes] 平行的数量；长度不足时按最后一个补齐。
  final List<int> counts;

  /// 这一组里的 item 需求：每个元素 = 「候选 id 列表 + 数量」。
  List<({List<String> alternatives, int count})> get itemNeeds {
    if (type != 'item') return const <({List<String> alternatives, int count})>[];
    final out = <({List<String> alternatives, int count})>[];
    for (var i = 0; i < rawSubTypes.length; i++) {
      final raw = rawSubTypes[i].trim();
      if (raw.isEmpty) continue;
      final count = i < counts.length ? counts[i] : (counts.isEmpty ? 0 : counts.last);
      if (count <= 0) continue;
      out.add((
        alternatives: <String>[
          for (final a in raw.split('+'))
            if (a.trim().isNotEmpty) a.trim(),
        ],
        count: count,
      ));
    }
    return out;
  }

  /// 币 / 灵魂类的一组数量（`spirit` 等）；不是该组 → 0。
  int coinCountOf(String subType) {
    if (type != 'coin') return 0;
    for (var i = 0; i < rawSubTypes.length; i++) {
      if (rawSubTypes[i].trim() != subType) continue;
      return i < counts.length ? counts[i] : (counts.isEmpty ? 0 : counts.last);
    }
    return 0;
  }
}

/// 解析一行消耗配置；认不出 → 空列表。
List<ConsumeGroup> consumeGroupsOf(Object? row) {
  if (row is! Map) return const <ConsumeGroup>[];
  final types = _split('${row['consume_type'] ?? ''}');
  final subs = _split('${row['consume_subType'] ?? ''}');
  final counts = _split('${row['consume_count'] ?? ''}');
  final out = <ConsumeGroup>[];
  for (var i = 0; i < types.length; i++) {
    final type = types[i].trim();
    if (type.isEmpty) continue;
    final rawSubs = i < subs.length ? _split(subs[i], sep: ',') : const <String>[];
    final rawCounts = i < counts.length
        ? <int>[
            for (final c in _split(counts[i], sep: ','))
              asInt(c, orElse: 0),
          ]
        : const <int>[];
    out.add(
      ConsumeGroup(
        type: type,
        rawSubTypes: rawSubs,
        counts: rawCounts,
      ),
    );
  }
  return out;
}

/// 某个 subType 在 `PropExchange` 之外的「普通材料需求」：所有 item 组展开。
List<({List<String> alternatives, int count})> itemNeedsOf(Object? row) {
  final out = <({List<String> alternatives, int count})>[];
  for (final g in consumeGroupsOf(row)) {
    out.addAll(g.itemNeeds);
  }
  return out;
}

/// 一行里的灵魂消耗（`type=coin && subType=spirit`）。
int spiritCostOf(Object? row) {
  for (final g in consumeGroupsOf(row)) {
    final n = g.coinCountOf('spirit');
    if (n > 0) return n;
  }
  return 0;
}

List<String> _split(String raw, {String sep = ';'}) =>
    raw.split(sep).map((e) => e.trim()).toList(growable: false);

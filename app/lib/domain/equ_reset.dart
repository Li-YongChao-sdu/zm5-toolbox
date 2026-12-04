/// 装备普通洗练材料表 `EquReset` 的纯读解析（不发包、不 import Flutter）。
///
/// 表按**装备 id** 建一行：`consume_subType` 列材料 id、`consume_count` 列对应
/// 单次洗练数量，两列都用逗号分隔、顺序一一对应（部分行可能用分号，统一兼容）。
/// 普通洗练（`reset` 带 type=0）服务端就按这里扣材料；高级洗练 type=1 才用洗炼石。
library;

import '../core/util.dart';

/// 一条普通洗练材料需求。
class EquResetNeed {
  const EquResetNeed({required this.id, required this.count});

  final String id;
  final int count;
}

List<String> _splitMulti(Object? raw) {
  if (raw is num) return <String>['$raw'];
  if (raw is! String) return const <String>[];
  return raw
      .split(RegExp('[,;]'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}

/// 取某件装备的普通洗练材料行；表键 / 行内 id 两套都认。
Map<String, Object?>? _rowOf(Object? table, String equipId) {
  if (table is! Map || equipId.isEmpty) return null;
  final direct = table[equipId] ??
      (int.tryParse(equipId) == null ? null : table[int.parse(equipId)]);
  if (direct is Map) return direct.cast<String, Object?>();
  for (final v in table.values) {
    if (v is Map && '${v['id'] ?? ''}' == equipId) {
      return v.cast<String, Object?>();
    }
  }
  return null;
}

/// 某件装备普通洗练一次要的材料列表；缺表 / 没配 → 空表（不猜）。
List<EquResetNeed> equResetNeedsOf(Object? table, String equipId) {
  final row = _rowOf(table, equipId);
  if (row == null) return const <EquResetNeed>[];
  final ids = _splitMulti(row['consume_subType']);
  final counts = _splitMulti(row['consume_count']);
  final out = <EquResetNeed>[];
  for (var i = 0; i < ids.length; i++) {
    final count = i < counts.length ? asInt(counts[i], orElse: 1) : 1;
    out.add(EquResetNeed(id: ids[i], count: count));
  }
  return out;
}

/// 某件装备是否支持普通洗练：以 `EquReset` 表为准，表里配了材料才算可洗
/// （饰品等没有配置的装备返回 false，服务端也会回「该装备暂时无法洗练」）。
bool equResetWashable(Object? table, String equipId) =>
    equResetNeedsOf(table, equipId).isNotEmpty;

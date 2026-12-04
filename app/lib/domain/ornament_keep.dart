/// 「只留最高战力装备」的纯逻辑（原「只留最高战力饰品」，2026-11-10 拓宽）。
///
/// 口径（用户 2026-11-10 拍板）：
/// * 只看**背包**里的装备（`bag.equip` 桶），在穿的不算；
/// * 检查面 = **装备 + 饰品**（饰品 `part == 'ornament'`，武器 / 防具 / 头盔等
///   其余装备部位一并纳入）；**称号 `part == 'title'` 排除**；
/// * 按「部位 `part` + 种类 `Equipment.series`」复合分组（同一种装备的不同形态
///   同 series；复合键防止不同部位的 series 数字碰巧相同被跨部位误组）；
/// * 每组用官方战力权重算战力，只留最高的一件，其余出售；
/// * **跨组不比较**（不同部位 / 不同种类互不影响）；
/// * 锁定的不卖（官方 `Prop.checkLock`）。
library;

import '../core/util.dart';
import 'bag.dart' show isLocked;
import 'equipment.dart';

/// 清理计划：要出售的背包装备 entityId（每组除最高战力外的全部）。
class OrnamentCleanupPlan {
  const OrnamentCleanupPlan(this.sellEntityIds);

  static const OrnamentCleanupPlan empty = OrnamentCleanupPlan(<String>[]);

  final List<String> sellEntityIds;

  bool get isEmpty => sellEntityIds.isEmpty;
}

/// 现算背包装备的清理计划；表缺 → 空计划（不猜、不拦）。
///
/// [onlyPart] 非空时只处理这一部位（刷饰品只传 `'ornament'`：别把顺手刷到的
/// 武器 / 防具也卖了）。
///
/// [keepPerGroup] = 每组保留几件（1 = 只留最高战力，0 = 全清）。
/// 神兽森林「保留装备数量」用它：留 N 套最高战力，其余全卖（用户 2026-11-11）。
///
/// [groupBySeries] = 分组是否带「种类」（`Equipment.series`）。默认带；
/// 神兽森林的掉落**没有系列**，只按部位分组（用户 2026-11-11）。
OrnamentCleanupPlan ornamentCleanupPlan(
  Object? info,
  Object? Function(String)? tables, {
  String? onlyPart,
  int keepPerGroup = 1,
  bool groupBySeries = true,
}) {
  final equipTable = tables?.call('Equipment');
  final powerTable = tables?.call('PowerAttribute');
  if (equipTable is! Map) return OrnamentCleanupPlan.empty;

  Map<String, Object?>? rowOf(String id) {
    final direct = equipTable[id];
    if (direct is Map) return direct.cast<String, Object?>();
    for (final v in equipTable.values) {
      if (v is Map && '${v['id'] ?? ''}' == id) {
        return v.cast<String, Object?>();
      }
    }
    return null;
  }

  // 复合分组键：部位 + 种类。
  final groups = <String, List<Map<String, Object?>>>{};
  for (final node in bagEquipmentsOf(info)) {
    if (isLocked(node)) continue;
    final id = '${node['id'] ?? ''}';
    final row = rowOf(id);
    if (row == null) continue;
    final part = '${row['part'] ?? node['part'] ?? ''}';
    // 称号不是装备 / 饰品，不参与清理。
    if (part.isEmpty || part == 'title') continue;
    if (onlyPart != null && part != onlyPart) continue;
    final series = asInt(row['series']);
    // 带种类分组时没有种类的装备跳过（判不出同种）；只按部位时照收。
    if (groupBySeries && series <= 0) continue;
    final key = groupBySeries ? '$part#$series' : part;
    groups
        .putIfAbsent(key, () => <Map<String, Object?>>[])
        .add(node);
  }

  final sell = <String>[];
  final keep = keepPerGroup < 0 ? 0 : keepPerGroup;
  groups.forEach((key, list) {
    if (list.length <= keep) return;
    list.sort(
      (a, b) => equipmentPowerOf(b, powerTable).compareTo(
        equipmentPowerOf(a, powerTable),
      ),
    );
    for (final node in list.skip(keep)) {
      final eid = '${node['entityId'] ?? ''}';
      if (eid.isNotEmpty) sell.add(eid);
    }
  });
  return OrnamentCleanupPlan(List<String>.unmodifiable(sell));
}

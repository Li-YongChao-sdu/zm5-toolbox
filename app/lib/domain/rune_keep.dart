/// 符魂清理计划（镇妖塔每局后出售弱符魂）—— 纯逻辑，不发包。
///
/// 用户 2026-11-10 口径：
/// * 类别 = `Rune.part`（0 天市 / 1 紫微 / 2 太微）；**不比品质**，只比战力；
/// * 基准 = **法宝背包（`bag.magicWeapon`）里**法宝**已镶嵌**的同类最高战力，
///   不看在穿的法宝（用户 2026-11-18）；
/// * 只动符魂包：已镶嵌的、锁定的都不卖；
/// * 某一类**一根都没镶嵌** → 这一类背包符魂全留着（别把唯一能用的清空）；
/// * 背包里比基准更强的也不卖（留着还能换上去）；
/// * 开了「保留可传承符魂」时，可传承给更高一档同类符魂的低阶符魂不卖
///   （官方 `RuneInheritView.as:103-105`：同 part、源 `inheritlevel+1` 等于目标
///   `inheritlevel`；`MagicRuneView.as:312`：目标 `inheritTiket>0` 才有传承入口）。
library;

import '../core/util.dart';
import 'mechanics/power.dart';
import 'rune.dart' show runeRowOf;

class RuneCleanupPlan {
  const RuneCleanupPlan({this.sellEntityIds = const <String>[]});

  /// 要从符魂包卖掉的 `entityId`（只含背包里、未锁定、同类别更弱的）。
  final List<String> sellEntityIds;

  bool get isEmpty => sellEntityIds.isEmpty;
}

/// 算一遍符魂清理计划；读不到存档 / 表 → 空计划（什么都不卖）。
///
/// [keepInheritable] = 可传承给更高一档同类符魂的低阶符魂不卖（默认开）。
RuneCleanupPlan runeCleanupPlan(
  Object? info,
  Object? Function(String)? tables, {
  bool keepInheritable = true,
}) {
  if (info is! Map) return const RuneCleanupPlan();
  final calc = PowerCalculator(powerAttrTable: tables?.call('PowerAttribute'));
  final runeTable = tables?.call('Rune');
  final inheritable = keepInheritable
      ? _inheritableRuneKeysOf(runeTable)
      : const <String>{};

  // 每类**背包法宝**已镶嵌的最高战力（基准）。
  final bagBest = <int, int>{};
  for (final weapon in _bagWeaponsOf(info)) {
    for (final node in _runesOf(weapon['inlay'])) {
      final part = _partOf(node, runeTable);
      if (part < 0) continue;
      final p = calc.powerOfItem(node);
      if (p > (bagBest[part] ?? -1)) bagBest[part] = p;
    }
  }

  final bag = info['bag'];
  final runeBag = bag is Map ? bag['rune'] : null;
  final sell = <String>[];
  for (final node in _runesOf(runeBag)) {
    if (asBool(node['lock'])) continue;
    final entityId = '${node['entityId'] ?? ''}'.trim();
    if (entityId.isEmpty) continue;
    final part = _partOf(node, runeTable);
    final best = bagBest[part];
    if (best == null) continue; // 这一类没镶嵌 → 全留着
    if (calc.powerOfItem(node) >= best) continue; // 不比基准弱 → 留着
    if (_isInheritable(node, part, runeTable, inheritable)) continue;
    sell.add(entityId);
  }
  return RuneCleanupPlan(sellEntityIds: sell);
}

/// 法宝背包（`bag.magicWeapon`）里的法宝。
List<Map<Object?, Object?>> _bagWeaponsOf(Map info) {
  final out = <Map<Object?, Object?>>[];
  final bag = info['bag'];
  final bucket = bag is Map ? bag['magicWeapon'] : null;
  final values = switch (bucket) {
    Map() => bucket.values,
    List() => bucket,
    _ => const <Object?>[],
  };
  for (final v in values) {
    if (v is Map) out.add(v.cast<Object?, Object?>());
  }
  return out;
}

/// 可传承的源符键（`part#inheritlevel`）：同 part 存在 `inheritlevel+1` 且
/// `inheritTiket > 0` 的目标行。纯按 `Rune` 表现算，不写死符魂 id。
Set<String> _inheritableRuneKeysOf(Object? runeTable) {
  if (runeTable is! Map) return const <String>{};
  final rows = <Map<String, Object?>>[];
  for (final v in runeTable.values) {
    if (v is Map) rows.add(v.cast<String, Object?>());
  }
  final targetLevels = <int, Set<int>>{};
  for (final r in rows) {
    final level = asInt(r['inheritlevel'], orElse: -1);
    final ticket = asInt(r['inheritTiket'], orElse: 0);
    final part = asInt(r['part'], orElse: -1);
    if (level <= 0 || ticket <= 0 || part < 0) continue;
    targetLevels.putIfAbsent(part, () => <int>{}).add(level);
  }
  final out = <String>{};
  for (final r in rows) {
    final level = asInt(r['inheritlevel'], orElse: -1);
    final part = asInt(r['part'], orElse: -1);
    if (level <= 0 || part < 0) continue;
    if (targetLevels[part]?.contains(level + 1) ?? false) {
      out.add('$part#$level');
    }
  }
  return out;
}

/// 这根背包符魂是不是「可传承」的源符（按配置行判定；查不到 → 不算）。
bool _isInheritable(
  Map<String, Object?> node,
  int part,
  Object? runeTable,
  Set<String> inheritable,
) {
  if (inheritable.isEmpty) return false;
  final row = runeRowOf(runeTable, '${node['id'] ?? ''}');
  final level = asInt(row?['inheritlevel'], orElse: -1);
  if (level <= 0) return false;
  return inheritable.contains('$part#$level');
}

/// 一个 `inlay` / `bag.rune` 桶里的符魂节点（Map / List 都认）。
Iterable<Map<String, Object?>> _runesOf(Object? bucket) sync* {
  final values = switch (bucket) {
    Map() => bucket.values,
    List() => bucket,
    _ => const <Object?>[],
  };
  for (final v in values) {
    if (v is! Map) continue;
    if ('${v['type'] ?? ''}' != 'rune') continue;
    yield v.cast<String, Object?>();
  }
}

/// 符魂类别：实例节点上的 `part` 优先，缺了再按 `Rune` 配置行查。
int _partOf(Map<String, Object?> node, Object? runeTable) {
  final direct = asInt(node['part'], orElse: -1);
  if (direct >= 0) return direct;
  return asInt(runeRowOf(runeTable, '${node['id'] ?? ''}')?['part'], orElse: -1);
}

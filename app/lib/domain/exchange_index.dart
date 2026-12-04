/// 材料兑换索引（纯 Dart）。
///
/// 官方兑换模块（swf 反编译 modules/propExchange/）：路由
/// `scene.itemHandler.propExchange`，规则 = 同 `type`、源 `level >= 目标 level`
/// （高阶段同类型材料换低阶段），比例 1:1。`type/level` 都在 `PropExchange`
/// 配置表（key 就是 9 位 subType，行带 type/level）。
///
/// 放在 `domain/` 的原因：进阶 / 洗练 / 法宝 / 炼丹炉的**判定**都要它
/// （`domain/advance_batch.dart`、`domain/exchange_plan.dart`、
/// `domain/magic_weapon_ops.dart`），若留在 `battle/` 会形成
/// `domain → battle` 的反向依赖。
library;

import '../core/util.dart';

/// 兑换表索引：subType → (type, level)；type → 按 level 升序的材料列表。
class PropExchangeIndex {
  PropExchangeIndex._();

  final Map<int, ({int type, int level})> _bySub = {};
  final Map<int, List<({int level, int sub})>> _byType = {};

  /// 从配置表构建；没有配置源时返回空索引（调用方应据此判失败，不猜）。
  factory PropExchangeIndex.fromTables(Object? Function(String table)? tables) {
    final idx = PropExchangeIndex._();
    final raw = tables?.call('PropExchange');
    if (raw is Map) {
      for (final e in raw.entries) {
        final sub = int.tryParse(e.key);
        final row = e.value;
        if (sub == null || row is! Map) continue;
        final type = asInt(row['type']);
        final level = asInt(row['level']);
        if (type == 0 || level == 0) continue;
        idx._bySub[sub] = (type: type, level: level);
        (idx._byType[type] ??= <({int level, int sub})>[])
            .add((level: level, sub: sub));
      }
    }
    for (final l in idx._byType.values) {
      l.sort((a, b) => a.level.compareTo(b.level));
    }
    return idx;
  }

  bool get isEmpty => _bySub.isEmpty;

  /// 该 type 一共有几个阶段（没有该 type 返回 0）。
  int stageCount(int type) => _byType[type]?.length ?? 0;

  /// 配置里单个 type 最大的阶段数（部位/草/矿/布目前都是 27 阶）；空索引返回 0。
  ///
  /// 这是「阶段号」唯一合法的上限 —— **不许在外面硬编码**：2026-11-02 的错位 bug
  /// 就是执行层写死 `clamp(1, 10)`，选「神将」（第 20 阶）被压成第 10 阶，
  /// 换出了水渝甲/常仪发/羲和环。
  int get maxStages =>
      _byType.values.fold(0, (m, l) => l.length > m ? l.length : m);

  /// 源材料的 (type, level)；不参与兑换（如止血草）返回 null。
  ({int type, int level})? entryOf(int sub) => _bySub[sub];

  /// 这个材料在**它自己那一类**里是第几阶段（1-based，按 `level` 升序）。
  ///
  /// 材料处理按「阶段」下决定（不按具体材料），所以要把 subType 折算成阶段号。
  /// 不吃兑换的材料 → null。
  int? stageOfSub(int sub) {
    final e = _bySub[sub];
    if (e == null) return null;
    final list = _byType[e.type];
    if (list == null) return null;
    for (var i = 0; i < list.length; i++) {
      if (list[i].sub == sub) return i + 1;
    }
    return null;
  }

  /// 某 type 下第 [stage] 阶段（1-based）的材料；阶段越界返回 null。
  ({int level, int sub})? targetAt(int type, int stage) {
    final l = _byType[type];
    if (l == null || stage < 1 || stage > l.length) return null;
    return l[stage - 1];
  }
}

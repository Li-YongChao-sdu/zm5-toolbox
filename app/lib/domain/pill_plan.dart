/// 丹药 / 心法 / 回元露的**品阶模型**（纯 Dart，任务与 UI 共用）。
///
/// 一句话：`Compose` 里 60 条丹药配方按 `Medical.grade` 分成 1~10 品，每品
/// 6 种心法（生命/魔法/攻击/防御/回血/回魔）；一品的 6 种丹药吃满后，这一品的
/// 材料就可以改去合成对应的回元露，或者（下一品炉还没解锁时）留着继续冲炉等级。
///
/// 两个任务共用本文件，禁止各写一套：
/// * `tasks/grow/stove_compose.dart` 的「丹药合成」模式；
/// * `tasks/dungeon_item_task.dart` 十殿「养心法」的「自动出售已满心法材料」。
///
/// 官方依据：`Medical`（`grade / numMax / heartId`）、`Compose`（`labelType==3`
/// 是丹药、`targetId` 对应 `Medical.id`）、`ComposeLevel`（炉等级经验阈值）。
library;

import '../core/util.dart';
import 'mechanics/medical_catalog.dart';
import 'mechanics/stove_catalog.dart';

/// 一个品阶（1~10）的丹药配方 + 心法。
class PillGradePlan {
  const PillGradePlan({
    required this.grade,
    required this.recipes,
    required this.medicals,
    required this.materialIds,
    required this.minComposeLevel,
  });

  final int grade;

  /// 该品的 6 条丹药配方（可能不足 6 条，按表实际）。
  final List<ComposeRecipe> recipes;

  /// 与配方一一对应（按 `targetId` 查 `Medical`）。
  final List<MedicalInfo> medicals;

  /// 该品所有配方用到的材料 id（去重）。
  final Set<String> materialIds;

  /// 该品最低需要的炉等级（6 条里最小；炉到这个等级才可能开炼）。
  final int minComposeLevel;

  /// 该品是否**全部**心法都吃满。
  bool allFull(Map<String, Object?> role, MedicalCatalog catalog) {
    if (medicals.isEmpty) return false;
    for (final m in medicals) {
      if (!catalog.isFull(role, m)) return false;
    }
    return true;
  }

  /// 该品还有哪些丹药没吃满（= 还需要继续合成/服用的配方）。
  List<ComposeRecipe> recipesNeeding(
    Map<String, Object?> role,
    MedicalCatalog catalog,
  ) {
    final out = <ComposeRecipe>[];
    for (var i = 0; i < recipes.length; i++) {
      final m = medicals[i];
      if (catalog.usedCount(role, m) < m.numMax) out.add(recipes[i]);
    }
    return out;
  }
}

/// 把 `Compose` 丹药配方按 `Medical.grade` 分组；读不到的表 → 空。
///
/// 排序：品阶升序，品内按配方 id 升序（与游戏面板顺序一致）。
List<PillGradePlan> pillGradePlans(
  StoveCatalog stove,
  MedicalCatalog medical,
) {
  final byGrade = <int, List<({ComposeRecipe recipe, MedicalInfo medical})>>{};
  final materials = <int, Set<String>>{};
  for (final r in stove.ofKind(ComposeKind.pill)) {
    final m = medical.byTargetId(r.targetId);
    if (m == null) continue;
    (byGrade[m.grade] ??= <({ComposeRecipe recipe, MedicalInfo medical})>[])
        .add((recipe: r, medical: m));
    final ids = materials[m.grade] ??= <String>{};
    for (final mat in r.materials) {
      if (mat.type == 'item') ids.add(mat.id);
    }
  }
  final grades = byGrade.keys.toList()..sort();
  final out = <PillGradePlan>[];
  for (final g in grades) {
    final pairs = byGrade[g]!
      ..sort((a, b) => a.recipe.id.compareTo(b.recipe.id));
    var minLevel = pairs.first.recipe.composeLevel;
    for (final p in pairs) {
      if (p.recipe.composeLevel < minLevel) minLevel = p.recipe.composeLevel;
    }
    out.add(
      PillGradePlan(
        grade: g,
        recipes: List<ComposeRecipe>.unmodifiable(
          <ComposeRecipe>[for (final p in pairs) p.recipe],
        ),
        medicals: List<MedicalInfo>.unmodifiable(
          <MedicalInfo>[for (final p in pairs) p.medical],
        ),
        materialIds: Set<String>.unmodifiable(materials[g] ?? const <String>{}),
        minComposeLevel: minLevel,
      ),
    );
  }
  return out;
}

/// 某一品的回元露配方：按**材料重叠最多**自动配对，不按名字写死。
///
/// `Compose.labelType==1` 里产物名含「回元露」的配方，与各品丹药材料集合求交集，
/// 交集最大的那一品就是它的「对应品」。配置表换名字/换顺序也能自动跟上。
/// 读不到 `Prop` 表 → 空（不猜）。
Map<int, ComposeRecipe> returnPotionByGrade(
  StoveCatalog stove,
  List<PillGradePlan> grades,
  Object? propTable,
) {
  final out = <int, ComposeRecipe>{};
  if (propTable is! Map) return out;
  for (final r in stove.ofKind(ComposeKind.item)) {
    final name = _propNameOf(propTable, r.targetId);
    if (!name.contains('回元露')) continue;
    int? bestGrade;
    var bestOverlap = 0;
    for (final g in grades) {
      var overlap = 0;
      for (final m in r.materials) {
        if (g.materialIds.contains(m.id)) overlap++;
      }
      if (overlap > bestOverlap) {
        bestOverlap = overlap;
        bestGrade = g.grade;
      }
    }
    if (bestGrade != null && bestOverlap > 0) {
      out.putIfAbsent(bestGrade, () => r);
    }
  }
  return out;
}

/// 药材箱 → 品阶：`Prop` 里名字含「药材箱」、可批量使用的道具，按它开出的材料
/// （`attributeV1`）与各品丹药材料的**重叠最多**自动配对，不按「一殿 = 一品」写死。
///
/// 返回 品阶 → 药材箱的 9 位配置 id（同一品多箱时取表里先出现的那一个）。
/// 读不到 `Prop` 表 → 空（不猜）。
Map<int, String> herbBoxByGrade(
  Object? propTable,
  List<PillGradePlan> grades,
) {
  final out = <int, String>{};
  if (propTable is! Map || grades.isEmpty) return out;
  for (final e in propTable.entries) {
    final id = '${e.key}';
    final row = e.value;
    if (row is! Map) continue;
    if (!'${row['name'] ?? ''}'.contains('药材箱')) continue;
    if (asInt(row['isUse'], orElse: 1) == 0) continue;
    if (asInt(row['isBatch'], orElse: 0) != 1) continue;
    final mats = _idSetOf(row['attributeV1']);
    if (mats.isEmpty) continue;
    int? bestGrade;
    var bestOverlap = 0;
    for (final g in grades) {
      var overlap = 0;
      for (final m in mats) {
        if (g.materialIds.contains(m)) overlap++;
      }
      if (overlap > bestOverlap) {
        bestOverlap = overlap;
        bestGrade = g.grade;
      }
    }
    if (bestGrade != null) out.putIfAbsent(bestGrade, () => id);
  }
  return out;
}

Set<String> _idSetOf(Object? raw) {
  final src = switch (raw) {
    List() => raw,
    null => const <Object?>[],
    _ => <Object?>[raw],
  };
  final out = <String>{};
  for (final v in src) {
    for (final p in '$v'.split(RegExp('[;,]'))) {
      final s = p.trim();
      if (s.isNotEmpty && int.tryParse(s) != null) out.add(s);
    }
  }
  return out;
}

/// 当前炉等级下，**下一品**是否还没解锁（= 下一品最低炉等级 > 当前炉等级）。
///
/// 返回下一品计划；没有下一品 / 已解锁 → null。
PillGradePlan? nextLockedGrade(List<PillGradePlan> grades, int stoveLevel) {
  for (final g in grades) {
    if (g.minComposeLevel > stoveLevel) return g;
  }
  return null;
}

/// 当前炉等级下能炼的最高品阶（没有能炼的 → null）。
PillGradePlan? highestCraftableGrade(
  List<PillGradePlan> grades,
  int stoveLevel,
) {
  PillGradePlan? best;
  for (final g in grades) {
    if (g.minComposeLevel <= stoveLevel) best = g;
  }
  return best;
}

/// 某品材料是否**还被别的品需要**（用于出售：别的品没满就不能卖）。
bool materialStillNeeded(
  String materialId,
  Iterable<PillGradePlan> grades,
  Map<String, Object?> role,
  MedicalCatalog medical,
) {
  for (final g in grades) {
    if (!g.materialIds.contains(materialId)) continue;
    if (!g.allFull(role, medical)) return true;
  }
  return false;
}

/// `Prop` 表查产物名：先按 9 位表键，再按行内 8 位 `id`。
String _propNameOf(Object table, String id) {
  if (table is! Map || id.isEmpty) return '';
  final direct = table[id] ?? (int.tryParse(id) == null ? null : table[int.parse(id)]);
  if (direct is Map) return '${direct['name'] ?? ''}'.trim();
  for (final v in table.values) {
    if (v is Map && '${v['id'] ?? ''}' == id) {
      return '${v['name'] ?? ''}'.trim();
    }
  }
  return '';
}

/// 默认值模板的**全量快照构建**（只给离线工具用，应用运行时不再计算）。
///
/// 内置模板「稳如老狗」是一份随安装包发布的只读 JSON（`assets/templates/`），
/// 由 `tool/gen_builtin_defaults.dart` 在**构建期**用当时的配置表生成；应用启动直接读它，
/// 不再按当前配置表现算。用户新建模板 = 复制这份快照。
library;

import '../domain/template.dart';
import 'defaults_catalog.dart';
import 'dungeon_index.dart';
import 'dungeon_run_plan.dart';
import 'task.dart';

/// 用一整张配置表生成全量默认值：分类 → 关卡 → 字段 → 值。
///
/// 刷图类按目录里的**每一张图**各一份（关卡 key = 关卡 id），其它玩法各一份
/// （关卡 key = [kSingleLevelKey]）。值来自任务 schema 的 `def`，与配置弹窗同一份；
/// [preset] 由 ctx 带进任务，**三档内置模板的差别全在这里**（运行时恒 null）。
DefaultsByCategory buildFullDefaultsSnapshot(
  Object? Function(String) tables, {
  FightPreset? preset,
}) {
  // 刷图目录只建一次，按分类分组。
  final byCategory = <String, List<int>>{};
  final catalog = buildDungeonCatalog(
    DailyContext.tablesOnly(tables),
    ignoreGates: true,
  );
  for (final row in catalog.allLevels) {
    final cat = categoryKeyOfLevel(tables, row.id);
    if (cat == null) continue;
    byCategory.putIfAbsent(cat, () => <int>[]).add(row.id);
  }

  final out = <String, Map<String, Map<String, Object?>>>{};
  for (final c in kDefaultCategories) {
    final levels = <String, Map<String, Object?>>{};
    if (kDungeonRunCategoryKeys.contains(c.key)) {
      for (final id in byCategory[c.key] ?? const <int>[]) {
        final ctx = DailyContext.tablesOnly(
          tables,
          stepParams: <String, Object?>{'mid': id},
          preset: preset,
        );
        levels['$id'] = defaultValuesFor(ctx, c.key, '$id', mid: id);
      }
    } else {
      levels[kSingleLevelKey] = defaultValuesFor(
        DailyContext.tablesOnly(tables, preset: preset),
        c.key,
        kSingleLevelKey,
      );
    }
    if (levels.isNotEmpty) out[c.key] = levels;
  }
  return out;
}

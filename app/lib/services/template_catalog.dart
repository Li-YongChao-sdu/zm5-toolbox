/// 模板分类目录的**服务层门面**：给 UI 用的只读视图。
///
/// 架构约束 A7 禁止 `ui/` 直接 import `tasks/` 的具体实现文件，所以分类目录与
/// 关卡参数 schema（`tasks/defaults_catalog.dart` / `tasks/daily_task.dart`）经这里
/// 转一次；UI 只认本文件。
library;

import '../core/util.dart';
import '../domain/template.dart';
import '../tasks/defaults_catalog.dart';
import '../tasks/task.dart';
import 'dungeon_catalog.dart';

/// UI 侧的分类视图（只读）。
class TemplateCategoryView {
  const TemplateCategoryView({
    required this.key,
    required this.title,
    required this.group,
  });

  final String key;
  final String title;
  final String group;

  /// true = 刷图类（详情区复用刷图编辑器）；false = 其它玩法（单卡片 + 配置）。
  bool get isDungeon => kDungeonRunCategoryKeys.contains(key);
}

/// 全部 20 个分类（先「刷图」13 类，再「其它」7 类）。
List<TemplateCategoryView> get templateCategories => <TemplateCategoryView>[
  for (final c in kDefaultCategories)
    TemplateCategoryView(key: c.key, title: c.title, group: c.group),
];

/// 按 key 取分类；没有 → null。
TemplateCategoryView? templateCategory(String key) {
  for (final c in templateCategories) {
    if (c.key == key) return c;
  }
  return null;
}

/// 默认值模板页右侧的一个 **tab**：一个 tab 可以装多个分类。
class TemplateCategoryTab {
  const TemplateCategoryTab({
    required this.key,
    required this.title,
    required this.categories,
  });

  /// tab key（UI 选中状态用）。
  final String key;

  /// tab 标题。
  final String title;

  /// 归在这个 tab 下的分类（第一个是主分类，其余作为附带的单卡行）。
  final List<TemplateCategoryView> categories;
}

/// 「其他」tab 的 key（其它玩法统一放在这里）。
const String kOtherTemplateTabKey = 'other';

/// 其它玩法分类的 key 集合（都并进「其他」tab）。
const Set<String> kOtherTemplateCategoryKeys = <String>{
  'arena',
  'fu_lu_shou',
  'demon_tower',
  'card_house',
  'pet_trial',
  'star_maze',
  'climb_high',
  'activity_boss',
};

/// 分类 → 它所在的 tab key。
///
/// * 噩梦天树王并进「天树王」tab；
/// * 其它玩法（竞技场/福禄寿/镇妖塔/藏宝洞/灵宠试炼/星斗幻境/爬高/活动BOSS）
///   统一并进「其他」tab；
/// * 其余分类自己一个 tab。
String templateTabKeyOf(String categoryKey) {
  if (categoryKey == 'dungeon_tree_king_nightmare') return 'dungeon_tree_king';
  if (kOtherTemplateCategoryKeys.contains(categoryKey)) {
    return kOtherTemplateTabKey;
  }
  return categoryKey;
}

/// 全部 tab（顺序 = 分类出现顺序；「其他」排在最后）。
List<TemplateCategoryTab> get templateCategoryTabs {
  final byKey = <String, List<TemplateCategoryView>>{};
  final titles = <String, String>{};
  for (final c in templateCategories) {
    final tabKey = templateTabKeyOf(c.key);
    final list = byKey.putIfAbsent(tabKey, () => <TemplateCategoryView>[]);
    list.add(c);
    if (!titles.containsKey(tabKey)) {
      titles[tabKey] = tabKey == kOtherTemplateTabKey ? '其他' : c.title;
    }
  }
  // 「其他」放最后：先收集非 other，再补 other。
  final out = <TemplateCategoryTab>[
    for (final e in byKey.entries)
      if (e.key != kOtherTemplateTabKey)
        TemplateCategoryTab(key: e.key, title: titles[e.key]!, categories: e.value),
  ];
  final other = byKey[kOtherTemplateTabKey];
  if (other != null) {
    out.add(
      TemplateCategoryTab(
        key: kOtherTemplateTabKey,
        title: '其他',
        categories: other,
      ),
    );
  }
  return out;
}

/// tab → 该 tab 下的分类（找不到 → 空表）。
List<TemplateCategoryView> templateCategoriesOfTab(String tabKey) {
  for (final t in templateCategoryTabs) {
    if (t.key == tabKey) return t.categories;
  }
  return const <TemplateCategoryView>[];
}

/// 分类 → 该分类代表的 [DailyTaskInfo]（关卡表里当任务行渲染用）。
///
/// 刷图类 = `dungeon_run`；其它玩法取 [categoryTaskTypeOf]（如「噩梦天树王」= `sky_tree`）。
DailyTaskInfo? templateTaskInfoOf(String categoryKey) {
  final type = kDungeonRunCategoryKeys.contains(categoryKey)
      ? 'dungeon_run'
      : categoryTaskTypeOf(categoryKey);
  return type == null ? null : getDailyTaskInfo(type);
}

/// 任务类型 → 分类 key（任务行的「配置」回调反查分类用）。
String? templateCategoryOfTaskType(String taskType) => categoryKeyOfTask(taskType);

/// 刷图关卡 → 分类 key。
String? templateCategoryOfLevel(int mid, Object? Function(String)? tables) =>
    categoryKeyOfLevel(tables, mid);

/// **只有配置表、没有账号状态**的上下文（模板编辑按某关现算 schema 用）。
DailyContext templateDefaultsContext(
  Object? Function(String)? tables, {
  int? mid,
}) => DailyContext.tablesOnly(
  tables,
  stepParams: mid == null ? const <String, Object?>{} : <String, Object?>{'mid': mid},
);

/// 某分类某关卡的完整参数 schema（去掉 `mid/times/sweep/hidden/consumptions`）。
List<TaskParam> templateDefaultParamsFor(
  DailyContext ctx,
  String categoryKey,
  String levelKey, {
  int? mid,
}) => defaultParamsFor(ctx, categoryKey, levelKey, mid: mid);

/// 参数弹窗要的 [TaskInfo]：**参数就是模板这一关的 schema**（`mid` 只作占位）。
///
/// 刷图类：参数 = `{'mid': 这一关}` + 刷图 schema（已去掉次数/扫荡/隐藏/道具使用）；
/// 其它玩法类：参数 = 该任务 schema（已去掉次数/道具使用）。
/// [levelKey] 是模板里的关卡档（刷图 = 关卡 id 字符串，其它 = `single`）。
TaskInfo templateParamsInfo(
  DailyContext ctx,
  String categoryKey,
  String levelKey, {
  int? mid,
}) {
  final id = mid ?? int.tryParse(levelKey) ?? 0;
  final params = <TaskParam>[
    if (kDungeonRunCategoryKeys.contains(categoryKey))
      TaskParam(
        key: 'mid',
        label: '关卡',
        kind: TaskParamKind.int,
        def: id,
      ),
    ...templateDefaultParamsFor(ctx, categoryKey, levelKey, mid: mid),
  ];
  final type = kDungeonRunCategoryKeys.contains(categoryKey)
      ? 'dungeon_run'
      : categoryTaskTypeOf(categoryKey);
  final info = type == null ? null : getDailyTaskInfo(type);
  return TaskInfo(
    type: info?.type ?? type ?? categoryKey,
    title: info?.title ?? (templateCategory(categoryKey)?.title ?? categoryKey),
    description: info?.description ?? '',
    group: info?.group ?? '',
    sub: info?.sub ?? '',
    routes: info?.routes ?? const <String>[],
    params: params,
    // 不传 `paramsFor`：这里的 `params` 已经是「这一关的 schema」，再展开会覆盖它。
    dungeonConfigFor: info?.dungeonConfigFor,
    background: info?.background ?? TaskBackgroundMode.none,
    backgroundDefault: info?.backgroundDefault ?? false,
  );
}

/// 只看**这一分类**的刷图目录（模板页复用刷图编辑器；行不置灰）。
///
/// 关卡的归属判定与日常页**同一个函数**（`templateCategoryOfLevel`），只是这里把
/// 「等级不够 / 前置没打 / 没次数」那套置灰关掉 —— 模板页没有账号存档。
DungeonCatalog templateDungeonCatalog(
  Object? Function(String)? tables,
  String categoryKey,
) {
  final full = buildDungeonCatalog(
    templateDefaultsContext(tables),
    ignoreGates: true,
  );
  return full.whereLevels(
    (row) => templateCategoryOfLevel(row.id, tables) == categoryKey,
  );
}

/// 把打图类任务的「切图默认值」改成**模板优先**。
///
/// 弹窗里换关卡时，`DungeonConfigDraft` 会按新关重新填时间 / 抖动 / 法宝与妖王卡次数。
/// 那份值默认来自任务现算（三星时间 80% 之类）；本函数把它换成「当前启用模板的值」，
/// 模板缺这一项时才回落到现算值 —— 与用户 2026-10-29 的口径一致：默认值只有模板一个来源。
///
/// [taskType] 用来判分类：刷图按 `mid` 查关卡归属，其它玩法按任务类型（关卡 `single`）。
DungeonConfigSpec templateAwareDungeonSpec(
  DungeonConfigSpec spec,
  DailyContext ctx, {
  required String taskType,
  required Map<String, Object?> Function(String categoryKey, String levelKey)
  defaultsFor,
}) {
  (String, String)? keyFor(int mid) {
    if (taskType != 'dungeon_run') {
      final cat = categoryKeyOfTask(taskType);
      return cat == null ? null : (cat, kSingleLevelKey);
    }
    final cat = categoryKeyOfLevel(ctx.tables, mid);
    return cat == null ? null : (cat, '$mid');
  }

  Map<String, Object?> overridesOf(int mid) {
    final k = keyFor(mid);
    return k == null ? const <String, Object?>{} : defaultsFor(k.$1, k.$2);
  }

  int? numOf(Object? v) => v is num ? v.toInt() : null;

  final baseFight = spec.defaultsFor;
  final baseCombat = spec.combatDefaultsFor;
  return DungeonConfigSpec(
    selectionKey: spec.selectionKey,
    midOf: spec.midOf,
    targetMids: spec.targetMids,
    syncKeys: spec.syncKeys,
    defaultsFor: baseFight == null
        ? null
        : (mid) {
            final base = baseFight(mid);
            final o = overridesOf(mid);
            return (
              sec: numOf(o['clearSec']) ?? base.sec,
              jitterSec: numOf(o['jitterSec']) ?? base.jitterSec,
            );
          },
    combatDefaultsFor: baseCombat == null
        ? null
        : (mid) {
            final base = baseCombat(mid);
            final o = overridesOf(mid);
            return (
              magicBase: numOf(o['useMagicWeaponCnt']) ?? base.magicBase,
              magicJitter:
                  numOf(o['useMagicWeaponCntJitter']) ?? base.magicJitter,
              bossBase: numOf(o['useBossCardCnt']) ?? base.bossBase,
              bossJitter: numOf(o['useBossCardCntJitter']) ?? base.bossJitter,
            );
          },
  );
}

/// 模板里某分类某关卡**已存**的覆盖值（内置模板恒空）。
Map<String, Object?> templateStoredLevel(
  DefaultsTemplate template,
  String categoryKey,
  String levelKey,
) => template.level(categoryKey, levelKey);

/// 只有一个关卡的游戏玩法的关卡 key（写回模板时用）。
const String templateSingleLevelKey = kSingleLevelKey;

/// 把「当前启用模板」的覆盖值套到**已展开**的任务参数上，返回新 [TaskInfo]。
///
/// [info] 应当是 [resolveTaskInfo] 的结果（`params` 已是上下文相关 schema）；
/// [defaultsFor] = 按（分类 key, 关卡 key）取覆盖值（通常是
/// `TemplateService.defaultsFor`）；刷图的分类与关卡都随所选 `mid` 变，所以每次
/// 都要重新按解析后的参数判一遍。
TaskInfo applyTemplateDefaultsToTaskInfo(
  TaskInfo info,
  DailyContext ctx,
  Map<String, Object?> Function(String categoryKey, String levelKey) defaultsFor,
) {
  final base = info.params;
  final values = <String, Object?>{
    for (final p in base) p.key: p.defaultValue,
  };
  // 刷图的 `mid` 默认值 = 表里第一关（choice 的首项），不是**用户选的这一关** ——
  // 所以分类与关卡 key 都要先以 `ctx.stepParams['mid']` 为准。
  final selectedMid =
      info.type == 'dungeon_run' ? asInt(ctx.stepParams['mid'], orElse: 0) : 0;
  final lookupValues = selectedMid > 0
      ? <String, Object?>{...values, 'mid': selectedMid}
      : values;
  final category = categoryDefaultsOf(info.type, lookupValues, ctx.tables);
  if (category == null) return info;
  final levelKey = levelKeyOf(info.type, lookupValues, ctx: ctx);
  final overrides = defaultsFor(category, levelKey);
  if (overrides.isEmpty) return info;
  return info.withParams(applyDefaultOverrides(base, overrides));
}

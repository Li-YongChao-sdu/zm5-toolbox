/// 默认值模板的**分类目录**：20 个分类（只管 key / 名称 / 分组）。
///
/// 「某分类某关卡有哪些字段、默认值是多少」不再在这里写死 —— 由任务自己的
/// `paramsFor` 现算（见 [defaultParamsFor] / [defaultValuesFor]）。刷图任务的
/// 刷图分类直接调 `dungeonRunParams`（2026-11-03 起 `dungeon_run` 任务已移除，
/// 刷图设置页的 schema 是它的**执行细节**子集）；其它走分类代表任务的 `paramsFor`。
/// 路径**，模板字段永远跟配置弹窗一致，不会各写一套再漂移（用户 2026-10-29 拍板：
/// 按每张图各一份；2026-11-02 合并两条分支，让内置模板的档位预设对所有玩法生效）。
///
/// **不做的键**（[kDefaultExcludedKeys]）：`mid` / `times` / `sweep` / `hidden` /
/// `consumptions` —— 关卡的「怎么跑」开关与逐次随存档变的量，不做默认值。
library;

import '../core/util.dart';
import '../domain/template.dart';
import 'dungeon_modes.dart';
import 'dungeon_run_params.dart' show dungeonRunParams;
import 'task.dart';

/// 默认值模板**不做**的键（集中一处；服务层也读它过滤导入文件）。
///
/// * `mid`：关卡由「模板里的关卡档」决定，字段里不再存；
/// * `times`：刷图次数按今天还剩几次免费走，天生随时间变；
/// * `sweep` / `hidden`：每张图的「怎么跑」开关，属于这一次的配置；
/// * `consumptions`：道具消耗是逐次加进方案的清单；
/// * `nightmare`：活动 boss「挑战噩梦」——**打哪一档是任务自己的默认**（默认开），
///   模板只服务"跑得多快"，不该把难度也钉死（用户 2026-10-30：模板主要是为速度服务的）。
const Set<String> kDefaultExcludedKeys = <String>{
  'mid',
  'times',
  'sweep',
  'hidden',
  'consumptions',
  'nightmare',
  // 玩法选择（「刷什么」）只在任务弹窗配，刷图设置不重复显示（用户 2026-11-05）：
  // 福禄寿「优先速通」、灵宠试炼「自动挑战下一层」、镇妖塔「挑战层数」。
  'sweepFirst',
  'autoNext',
  'layer',
};

/// 默认值分类（只管展示：key / 名称 / 分组）。
class DefaultCategory {
  const DefaultCategory({
    required this.key,
    required this.title,
    required this.group,
  });

  /// 分类 key（进模板 JSON、默认值覆盖查表）。
  final String key;

  /// 显示名。
  final String title;

  /// 分组（「刷图」/「其它」）。
  final String group;
}

/// 20 个**默认值分类**（先刷图 13 类，再其它 7 类）。**没有「其它」兜底分类**。
///
/// 其中 12 类走刷图编辑器（见 `kDungeonRunCategoryKeys`），活动BOSS 的关卡不在刷图目录里，
/// 按「只有一个关卡」处理。
const List<DefaultCategory> kDefaultCategories = <DefaultCategory>[
  DefaultCategory(key: 'dungeon_normal', title: '普通', group: '刷图'),
  DefaultCategory(key: 'dungeon_elite', title: '精英', group: '刷图'),
  DefaultCategory(key: 'dungeon_nightmare', title: '噩梦', group: '刷图'),
  DefaultCategory(key: 'dungeon_ten_yama', title: '十殿阎罗', group: '刷图'),
  DefaultCategory(key: 'dungeon_pet_forest', title: '神兽森林', group: '刷图'),
  DefaultCategory(key: 'dungeon_wxsg', title: '万象古树', group: '刷图'),
  DefaultCategory(key: 'dungeon_nine_tower', title: '九宫玄塔', group: '刷图'),
  DefaultCategory(
    key: 'dungeon_nine_tower_elite',
    title: '精英九宫玄塔',
    group: '刷图',
  ),
  DefaultCategory(key: 'dungeon_four_symbols', title: '四象宝塔', group: '刷图'),
  DefaultCategory(key: 'dungeon_seven_treasure', title: '七宝玲珑塔', group: '刷图'),
  DefaultCategory(key: 'dungeon_tree_king', title: '天树王', group: '刷图'),
  DefaultCategory(
    key: 'dungeon_tree_king_nightmare',
    title: '噩梦天树王',
    group: '刷图',
  ),
  DefaultCategory(key: 'activity_boss', title: '活动BOSS', group: '刷图'),
  DefaultCategory(key: 'arena', title: '竞技场+斗宠', group: '其它'),
  DefaultCategory(key: 'fu_lu_shou', title: '福禄寿', group: '其它'),
  DefaultCategory(key: 'demon_tower', title: '镇妖塔', group: '其它'),
  DefaultCategory(key: 'card_house', title: '藏宝洞', group: '其它'),
  DefaultCategory(key: 'pet_trial', title: '灵宠试炼', group: '其它'),
  DefaultCategory(key: 'star_maze', title: '星斗幻境', group: '其它'),
  DefaultCategory(key: 'climb_high', title: '爬高', group: '其它'),
];

/// **走刷图编辑器**的分类（11 个）：关卡就是刷图目录里的那一张张图，模板按 `'$mid'` 存。
///
/// 不在这一组的两个「看着像刷图」的类：
/// * **活动BOSS**（`activity_boss`）：关卡由「挑战噩梦」开关 + `DungeonHelper` 组决定，
///   `Dungeon` 里这些关 `isShowList=0`、不在刷图目录 —— 用刷图编辑器会是一张空表；
/// * **噩梦天树王**（`dungeon_tree_king_nightmare`）：它是独立任务 `sky_tree`，
///   打哪张图由**服务端每周抽定**（三张图轮换），玩家没有图可选。
/// 两者都按「只有一个关卡」处理（`single` 档）。
const Set<String> kDungeonRunCategoryKeys = <String>{
  'dungeon_normal',
  'dungeon_elite',
  'dungeon_nightmare',
  'dungeon_ten_yama',
  'dungeon_pet_forest',
  'dungeon_wxsg',
  'dungeon_nine_tower',
  'dungeon_nine_tower_elite',
  'dungeon_four_symbols',
  'dungeon_seven_treasure',
  'dungeon_tree_king',
};

/// 分类 key → 分类（找不到 null）。
DefaultCategory? defaultCategoryOf(String key) {
  for (final c in kDefaultCategories) {
    if (c.key == key) return c;
  }
  return null;
}

/// 「其它玩法」分类 → 代表任务类型（刷图类返回 null）。
///
/// 多任务合成一个分类的（竞技场 + 斗宠）取竞技场那个 —— 两边的参数键一致
/// （`clearSec` / `jitterSec`）。
String? categoryTaskTypeOf(String categoryKey) {
  switch (categoryKey) {
    case 'arena':
      return 'arena';
    case 'fu_lu_shou':
      return 'fu_lu_shou_fu';
    case 'demon_tower':
      return 'demon_tower';
    case 'card_house':
      return 'card_house';
    case 'pet_trial':
      return 'pet_trial';
    case 'star_maze':
      return 'star_maze';
    case 'climb_high':
      return 'climb_high';
    case 'activity_boss':
      // 同一类里的几个活动 boss 参数键一致；取「挑战魔龙」作代表。
      return 'challenge_mo_long';
    case 'dungeon_tree_king_nightmare':
      // 噩梦天树王 = 独立任务（三张图由服务端每周抽定，没有「选图」这一步）。
      return 'sky_tree';
  }
  return null;
}

/// 某分类某关卡的**完整参数 schema**（与配置弹窗同一份，已剔除 [kDefaultExcludedKeys]）。
///
/// 两条路径：刷图分类 → `dungeonRunParams`（执行细节 schema）；其它 → 该玩法自己的任务类型
/// 的 `paramsFor(ctx)`。
///
/// 刷图要按**某一关**取 schema 时给 [mid]：没同步放进 `ctx.stepParams` 的话，
/// 用一个**只有配置表**的上下文重算（模板字段只依赖配置表，不依赖存档）。
List<TaskParam> defaultParamsFor(
  DailyContext ctx,
  String categoryKey,
  String levelKey, {
  int? mid,
}) {
  final wantMid = mid ??
      (kDungeonRunCategoryKeys.contains(categoryKey)
          ? int.tryParse(levelKey)
          : null);
  final c = wantMid != null && asInt(ctx.stepParams['mid']) != wantMid
      ? DailyContext.tablesOnly(
          ctx.tables,
          stepParams: <String, Object?>{...ctx.stepParams, 'mid': wantMid},
          preset: ctx.preset,
        )
      : ctx;
  // 刷图分类：`dungeon_run` 任务已随 2026-11-03 重构移除，直接取「执行细节」schema
  // （mid / times / sweep / hidden / consumptions 由排除清单剔除）。
  if (kDungeonRunCategoryKeys.contains(categoryKey)) {
    return <TaskParam>[
      for (final p in dungeonRunParams(c, mid: wantMid))
        if (!kDefaultExcludedKeys.contains(p.key)) p,
    ];
  }
  final type = categoryTaskTypeOf(categoryKey);
  if (type == null) return const <TaskParam>[];
  final info = getDailyTaskInfo(type);
  if (info == null) return const <TaskParam>[];
  final raw = info.paramsFor?.call(c) ?? info.params;
  return <TaskParam>[
    for (final p in raw)
      if (!kDefaultExcludedKeys.contains(p.key)) p,
  ];
}

/// 某分类某关卡的**字段默认值**（key → 值；来自 [defaultParamsFor] 的 `def`）。
Map<String, Object?> defaultValuesFor(
  DailyContext ctx,
  String categoryKey,
  String levelKey, {
  int? mid,
}) => <String, Object?>{
  for (final p in defaultParamsFor(ctx, categoryKey, levelKey, mid: mid))
    p.key: p.defaultValue,
};

/// 某个任务的参数 → 它在模板里的**关卡 key**。
///
/// 刷图 = 关卡 id（优先读 [ctx].stepParams（弹窗按这一关现取 schema 时用它），
/// 其次读 params 里的 `mid`）；其它玩法恒为 [kSingleLevelKey]。
String levelKeyOf(
  String taskType,
  Map<String, Object?> params, {
  DailyContext? ctx,
}) {
  if (taskType != 'dungeon_run') return kSingleLevelKey;
  final fromCtx = asInt(ctx?.stepParams['mid'], orElse: 0);
  final id = fromCtx > 0 ? fromCtx : asInt(params['mid'], orElse: 0);
  return '$id';
}

/// 刷图关卡 → 分类 key；判不了（缺表 / 未知关）→ null。
///
/// 顺序：噩梦天树王翼链 → `DungeonHelper.type` 玩法组 → `difficulty` 三档。
String? categoryKeyOfLevel(Object? Function(String)? tables, int mid) {
  if (mid <= 0) return null;
  if (mid >= 700601 && mid <= 700603) return 'dungeon_tree_king_nightmare';
  final mode = dungeonModeOfLevel(tables, mid);
  final byType = switch (mode?.type) {
    3 => 'dungeon_ten_yama',
    25 => 'dungeon_pet_forest',
    27 => 'dungeon_wxsg',
    1 => 'dungeon_nine_tower',
    8 => 'dungeon_nine_tower_elite',
    13 => 'dungeon_four_symbols',
    21 => 'dungeon_seven_treasure',
    4 => 'dungeon_tree_king',
    _ => null,
  };
  if (byType != null) return byType;
  final row = _dungeonRowOf(tables, mid);
  return switch (asInt(row?['difficult'], orElse: -1)) {
    0 => 'dungeon_normal',
    1 => 'dungeon_elite',
    2 => 'dungeon_nightmare',
    _ => null,
  };
}

/// 非刷图任务类型 → 分类 key；不属于默认值范围 → null。
String? categoryKeyOfTask(String taskType) {
  if (taskType == 'dungeon_run') return null;
  if (taskType == 'arena' || taskType == 'pet_arena') return 'arena';
  if (taskType.startsWith('fu_lu_shou')) return 'fu_lu_shou';
  if (taskType == 'demon_tower') return 'demon_tower';
  if (taskType == 'card_house') return 'card_house';
  if (taskType == 'pet_trial') return 'pet_trial';
  if (taskType == 'star_maze') return 'star_maze';
  if (taskType == 'climb_high') return 'climb_high';
  if (taskType == 'sky_tree') return 'dungeon_tree_king_nightmare';
  // 活动 boss 的几种任务类型（`registry.dart` 里都走 ActivityBossTask）。
  if (taskType == 'challenge_mo_long' ||
      taskType == 'gm_spar' ||
      taskType == 'challenge_gm' ||
      taskType == 'challenge_xing_tian' ||
      taskType == 'challenge_bull_king' ||
      taskType == 'speed_grow_boss') {
    return 'activity_boss';
  }
  return null;
}

/// 任务类型 + 已选参数 → 分类 key（刷图看 `mid`）。
String? categoryDefaultsOf(
  String taskType,
  Map<String, Object?> params,
  Object? Function(String)? tables,
) {
  if (taskType == 'dungeon_run') {
    return categoryKeyOfLevel(tables, asInt(params['mid'], orElse: 0));
  }
  return categoryKeyOfTask(taskType);
}

/// 取 `Dungeon` 表里 `id == mid` 的行（表可能是 Map 或 List）；查不到 → null。
Map<Object?, Object?>? _dungeonRowOf(
  Object? Function(String)? tables,
  int mid,
) {
  final raw = tables?.call('Dungeon');
  final src = switch (raw) {
    Map() => raw.values,
    List() => raw,
    _ => const <Object?>[],
  };
  for (final v in src) {
    if (v is Map && asInt(v['id']) == mid) return v.cast<Object?, Object?>();
  }
  return null;
}

/// 把默认值模板的覆盖值套到参数 schema 上：**只替换已有的 key**，
/// 未声明 / 未覆盖的 key 原样保留，返回新列表。
List<TaskParam> applyDefaultOverrides(
  List<TaskParam> params,
  Map<String, Object?> overrides,
) {
  final out = <TaskParam>[];
  for (final p in params) {
    if (!overrides.containsKey(p.key)) {
      out.add(p);
      continue;
    }
    out.add(p.withDefault(_normalize(p, overrides[p.key])));
  }
  return out;
}

/// 按参数类型把 JSON 值规整（int / double / bool / string）。
Object? _normalize(TaskParam p, Object? raw) {
  switch (p.kind) {
    case TaskParamKind.int:
    case TaskParamKind.exchange:
      if (raw is num) return raw.toInt();
      if (raw is String) return int.tryParse(raw) ?? p.def;
      return p.def;
    case TaskParamKind.bool:
      if (raw is bool) return raw;
      if (raw is num) return raw != 0;
      return p.def;
    case TaskParamKind.choice:
      final def = p.def;
      if (def is String) return '$raw';
      if (def is num) {
        if (raw is num) return raw;
        return num.tryParse('$raw') ?? p.def;
      }
      return raw;
    case TaskParamKind.consumptions:
    case TaskParamKind.order:
    case TaskParamKind.custom:
      return raw;
  }
}

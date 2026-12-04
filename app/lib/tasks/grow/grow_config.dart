/// 「养成」类任务的**统一参数**与**统一日志**（用户 2026-11-07 拍板）。
///
/// 这一族任务的共同点：一个面板里配「范围 + 做什么 + 代价」，跑起来按**固定顺序**
/// 执行若干步骤，每步可以单独关掉。
///
/// 参数只有一份形状（8 条任务共用，见 `docs/TASK-FACES.md` §9）：
///
/// ```json
/// {
///   "scope":   "unfinished",
///   "steps":   {"compose": false, "wear": false, "level": true},
///   "options": {"exchangeDown": false},
///   "recipes": {"4033": 2},
///   "lists":   {"sell": ["101005002"]}
/// }
/// ```
///
/// * `scope`   —— 对哪些对象做（空串 = 任务自己的默认档）；
/// * `steps`   —— **只存用户显式改过的开关**；缺键 = 用 [GrowStep.def]。
///   这样以后调默认值不会把老方案里的选择一起冲掉（与 `param_dialog` 的
///   「保存 = 在已存值上改」同一口径）；
/// * `options` —— 全局开关（高换低等），缺键 = 用调用方给的默认；
/// * `recipes` —— 合成类任务的「配方 → 次数」，别的任务为空；
/// * `lists`   —— 需要选清单的任务（出售 / 使用 / 服用），别的任务为空。
library;

import '../task.dart';

/// 每一步最多发多少次请求（防「回包没更新 / 服务端异常」时死循环）。
///
/// 2026-11-07 收口：以前散着 100 / 200 / 2000 / 40 四个魔法数字，合并后统一到这里。
const int kGrowMaxOpsPerStep = 200;

/// `steps` 里每个步骤的开关；缺键时用 [GrowStep.def]。
const String kGrowStepsKey = 'steps';
const String kGrowScopeKey = 'scope';
const String kGrowOptionsKey = 'options';
const String kGrowRecipesKey = 'recipes';
const String kGrowListsKey = 'lists';

/// 宝石合成模式「保护战力最高 N 颗」（JSON `gemKeep`：属性名 → N）。
const String kGrowGemKeepKey = 'gemKeep';

/// 一个养成步骤的**声明**（顺序 = 执行顺序；顺序由代码定死，用户只改开关）。
class GrowStep {
  const GrowStep({
    required this.key,
    required this.label,
    this.def = true,
    this.destructive = false,
    this.requires = const <String>[],
    this.hint = '',
  });

  /// 写进 `steps` 的键（稳定，改了就丢老配置）。
  final String key;

  /// 中文名：面板芯片、日志、状态后缀都用它。
  final String label;

  /// 默认开还是默认关。
  ///
  /// **口径**（用户 2026-11-07）：默认只做「不改变你现在穿什么、持有什么」的步骤 ——
  /// 穿戴 / 合成 / 解锁默认关；强化 / 进阶 / 升级 / 镶嵌默认开；
  /// 洗练 / 高换低 / 出售默认关（结果不可逆）。
  final bool def;

  /// true = 面板上用黄框提示「有代价」（洗练覆盖属性、高换低吃高阶材料等）。
  final bool destructive;

  /// 依赖的步骤：这些步骤被关掉时，本步骤判定为跳过（不报错）。
  final List<String> requires;

  /// 一句代价说明（面板黄框里那行小字）。
  final String hint;
}

/// 一个「养成范围」候选（面板第一段的分段选择器）。
class GrowScopeOption {
  const GrowScopeOption({
    required this.key,
    required this.label,
    this.hint = '',
    this.isDefault = false,
  });

  final String key;
  final String label;
  final String hint;
  final bool isDefault;
}

/// 养成任务的统一参数。
class GrowConfig {
  const GrowConfig({
    this.scope = '',
    this.steps = const <String, bool>{},
    this.options = const <String, Object?>{},
    this.recipes = const <String, int>{},
    this.lists = const <String, List<String>>{},
    this.gemKeep = const <String, int>{},
  });

  factory GrowConfig.fromJson(Object? raw) {
    if (raw is! Map) return const GrowConfig();
    return GrowConfig(
      scope: '${raw[kGrowScopeKey] ?? ''}'.trim(),
      steps: _boolMapOf(raw[kGrowStepsKey]),
      options: _objMapOf(raw[kGrowOptionsKey]),
      recipes: _intMapOf(raw[kGrowRecipesKey]),
      lists: _listMapOf(raw[kGrowListsKey]),
      gemKeep: _intMapOf(raw[kGrowGemKeepKey]),
    );
  }

  final String scope;
  final Map<String, bool> steps;
  final Map<String, Object?> options;
  final Map<String, int> recipes;
  final Map<String, List<String>> lists;

  /// 宝石合成模式的「保护战力最高 N 颗」（属性名 → N）；缺键用
  /// `domain/gem.dart::kGemKeepDefaults`。
  final Map<String, int> gemKeep;

  /// 某步骤做不做；没有显式配置时用 [def]。
  bool step(String key, {required bool def}) => steps[key] ?? def;

  /// 某步骤做不做（按声明取默认值）。
  bool does(GrowStep step) => this.step(step.key, def: step.def);

  /// 全局开关；没有显式配置时用 [def]。
  bool option(String key, {bool def = false}) {
    if (!options.containsKey(key)) return def;
    return options[key] == true;
  }

  /// 全局数值项（洗练次数等）；没有 / 认不出时用 [def]。
  int intOption(String key, {int def = 0}) {
    final v = options[key];
    if (v is int) return v;
    final n = int.tryParse('${v ?? ''}');
    return n ?? def;
  }

  /// 某配方合成几次（0 = 不合成）。
  int recipe(String id) => recipes[id] ?? 0;

  /// 清单（出售 / 使用 / 服用的对象 id）。
  List<String> list(String key) => lists[key] ?? const <String>[];

  Map<String, Object?> toJson() => <String, Object?>{
    kGrowScopeKey: scope,
    kGrowStepsKey: steps,
    kGrowOptionsKey: options,
    kGrowRecipesKey: recipes,
    kGrowListsKey: lists,
    kGrowGemKeepKey: gemKeep,
  };

  GrowConfig copyWith({
    String? scope,
    Map<String, bool>? steps,
    Map<String, Object?>? options,
    Map<String, int>? recipes,
    Map<String, List<String>>? lists,
    Map<String, int>? gemKeep,
  }) => GrowConfig(
    scope: scope ?? this.scope,
    steps: steps ?? this.steps,
    options: options ?? this.options,
    recipes: recipes ?? this.recipes,
    lists: lists ?? this.lists,
    gemKeep: gemKeep ?? this.gemKeep,
  );
}

/// **统一日志**：按步骤计数 + 最多 3 条「停住」原因。
///
/// 合并后一条任务会做好几件事，收尾那条日志必须是
/// `合成 2 · 升级 18 · 进阶 1`（`docs/TASK-FACES.md` §6），
/// 而不是一串「停住 N 个（…；…；…）」。
class GrowLog {
  GrowLog(this.ctx);

  final TaskContext ctx;

  /// 步骤名 → 做了几次（只统计关着的步骤不会进来的那些）。
  final Map<String, int> counts = <String, int>{};

  /// 步骤名 → 量词（`件` / `级` / `次`）；首次 [done] 时记住。
  final Map<String, String> units = <String, String>{};

  /// 停住原因（去重、最多 3 条，多了说明是同一个根因反复出现）。
  final List<String> stops = <String>[];

  /// 记一次成功。[unit] 是量词（穿戴用「件」、强化用「级」、其余「次」）。
  void done(String label, [int n = 1, String unit = '次']) {
    if (n <= 0) return;
    counts[label] = (counts[label] ?? 0) + n;
    units.putIfAbsent(label, () => unit);
  }

  /// 记一条停住原因（`reason` 要能直接念给用户听）。
  void stop(String reason) {
    final r = reason.trim();
    if (r.isEmpty || stops.contains(r)) return;
    if (stops.length >= 3) return;
    stops.add(r);
  }

  bool get isEmpty => counts.isEmpty && stops.isEmpty;

  /// 拼成收尾那句话：`合成 2 · 升级 18 · 进阶 1（进阶材料不足）`。
  ///
  /// [fallback] = 一件事都没做成时说什么（如 `已全部满阶`）。
  String build({required String fallback}) {
    final parts = <String>[
      for (final e in counts.entries)
        if (e.value > 0) '${e.key} ${e.value}${units[e.key] ?? '次'}',
    ];
    if (parts.isEmpty) {
      parts.add(fallback);
    }
    var text = parts.join(' · ');
    if (stops.isNotEmpty) text = '$text（${stops.join('；')}）';
    return text;
  }
}

/// 养成任务的**唯一参数声明**：整份配置放一个 Map，由专用面板渲染。
TaskParam growParam({
  required String label,
  String shortLabel = '',
  required String editor,
  String hint = '',
}) => TaskParam(
  key: 'cfg',
  label: label,
  shortLabel: shortLabel,
  kind: TaskParamKind.custom,
  editor: editor,
  wide: true,
  def: const <String, Object?>{},
  hint: hint,
);

Map<String, bool> _boolMapOf(Object? raw) {
  if (raw is! Map) return const <String, bool>{};
  final out = <String, bool>{};
  for (final e in raw.entries) {
    final k = '${e.key}'.trim();
    if (k.isEmpty) continue;
    final v = e.value;
    if (v is bool) out[k] = v;
  }
  return out;
}

Map<String, Object?> _objMapOf(Object? raw) {
  if (raw is! Map) return const <String, Object?>{};
  return <String, Object?>{
    for (final e in raw.entries)
      if ('${e.key}'.trim().isNotEmpty) '${e.key}'.trim(): e.value,
  };
}

Map<String, int> _intMapOf(Object? raw) {
  if (raw is! Map) return const <String, int>{};
  final out = <String, int>{};
  for (final e in raw.entries) {
    final k = '${e.key}'.trim();
    if (k.isEmpty) continue;
    final v = e.value;
    final n = v is int ? v : int.tryParse('$v');
    if (n == null || n < 0) continue;
    out[k] = n;
  }
  return out;
}

Map<String, List<String>> _listMapOf(Object? raw) {
  if (raw is! Map) return const <String, List<String>>{};
  final out = <String, List<String>>{};
  for (final e in raw.entries) {
    final k = '${e.key}'.trim();
    if (k.isEmpty) continue;
    final v = e.value;
    if (v is! List) continue;
    out[k] = <String>[
      for (final x in v)
        if ('$x'.trim().isNotEmpty) '$x'.trim(),
    ];
  }
  return out;
}

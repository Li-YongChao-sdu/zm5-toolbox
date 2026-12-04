/// 模板：方案模板 / 默认值模板。纯数据，不依赖 tasks / ui。
///
/// 落盘与导出共用同一种「信封」：顶层 `schema` / `kind` / `id` / `name`，
/// 方案配置放 `plan` 键下，默认值配置放 `defaults` 键下。
library;

import 'plan.dart';

/// 模板类型。
enum TemplateKind {
  /// 方案模板：只编辑、不可执行；应用到账号方案时是「追加」语义。
  plan('plan'),

  /// 默认值模板：全局唯一、同时只启用一个；只影响新增任务的初值。
  defaults('defaults');

  const TemplateKind(this.wire);

  /// 落盘 / 导出 JSON 里的 `kind` 值。
  final String wire;

  static TemplateKind? fromWire(Object? v) {
    for (final k in TemplateKind.values) {
      if (k.wire == v) return k;
    }
    return null;
  }
}

/// 默认值配置：**分类 key → 关卡 key → 字段 key → 值**。
///
/// 关卡 key：刷图 = 关卡 id（如 `'700101'`）；其它玩法只有一个「关卡」= [kSingleLevelKey]。
/// 用三层 `Map` 而不是固定字段，便于以后加模板类型 / 新分类 / 新关卡。
typedef DefaultsByCategory =
    Map<String, Map<String, Map<String, Object?>>>;

/// 只有一个关卡的游戏玩法的关卡 key。
const String kSingleLevelKey = 'single';

/// 方案模板。
class PlanTemplate {
  PlanTemplate({
    required this.id,
    required this.name,
    List<PlanStep>? steps,
  }) : steps = steps ?? <PlanStep>[];

  final String id;
  String name;

  /// 模板里的任务顺序 = 列表顺序（应用到方案时追加到末尾）。
  List<PlanStep> steps;

  /// 导出 / 落盘信封。
  Map<String, Object?> toJson() => <String, Object?>{
    'schema': kTemplateSchema,
    'kind': TemplateKind.plan.wire,
    'id': id,
    'name': name,
    'plan': <String, Object?>{'steps': steps.map((s) => s.toJson()).toList()},
  };

  factory PlanTemplate.fromJson(Map<String, Object?> j) {
    final plan = j['plan'];
    final raw = plan is Map ? plan['steps'] : null;
    return PlanTemplate(
      id: '${j['id']}',
      name: '${j['name'] ?? ''}',
      steps: planStepsFromJson((raw as List?) ?? const <Object?>[]),
    );
  }

  PlanTemplate clone() => PlanTemplate(
    id: id,
    name: name,
    steps: steps.map((s) => s.clone()).toList(),
  );
}

/// 默认值模板。
class DefaultsTemplate {
  DefaultsTemplate({
    required this.id,
    required this.name,
    DefaultsByCategory? categories,
    this.builtin = false,
  }) : categories = categories ?? <String, Map<String, Map<String, Object?>>>{};

  final String id;
  String name;

  /// 分类 key → 关卡 key → 字段 key → 值（只放允许的字段，`times/sweep/...` 不在这里）。
  DefaultsByCategory categories;

  /// 是否系统内置模板（只读、不可删）。由加载来源决定（扫描 assets 目录得到的内置
  /// 模板会标 true；用户落盘文件标 false），不写进 JSON。
  final bool builtin;

  /// 系统内置模板（扫描 assets 目录得到）：只读、不可删，永远存在。
  bool get isBuiltin => builtin;

  /// 取某分类的**全部关卡档**（没有则空 map）。
  Map<String, Map<String, Object?>> category(String key) =>
      categories[key] ?? const <String, Map<String, Object?>>{};

  /// 取某分类某一关卡的覆盖值（没有则空 map）。
  Map<String, Object?> level(String key, String levelKey) =>
      category(key)[levelKey] ?? const <String, Object?>{};

  Map<String, Object?> toJson() => <String, Object?>{
    'schema': kTemplateSchema,
    'kind': TemplateKind.defaults.wire,
    'id': id,
    'name': name,
    'defaults': <String, Object?>{'categories': categories},
  };

  factory DefaultsTemplate.fromJson(Map<String, Object?> j) {
    final d = j['defaults'];
    final raw = d is Map ? d['categories'] : null;
    final out = <String, Map<String, Map<String, Object?>>>{};
    if (raw is Map) {
      for (final ce in raw.entries) {
        final cv = ce.value;
        if (cv is! Map) continue;
        final levels = <String, Map<String, Object?>>{
          for (final le in cv.entries)
            if (le.value is Map)
              '${le.key}': <String, Object?>{
                for (final f in (le.value as Map).entries) '${f.key}': f.value,
              },
        };
        if (levels.isNotEmpty) out['${ce.key}'] = levels;
      }
    }
    return DefaultsTemplate(
      id: '${j['id']}',
      name: '${j['name'] ?? ''}',
      categories: out,
    );
  }

  DefaultsTemplate clone() => DefaultsTemplate(
    id: id,
    name: name,
    categories: <String, Map<String, Map<String, Object?>>>{
      for (final c in categories.entries)
        c.key: <String, Map<String, Object?>>{
          for (final l in c.value.entries)
            l.key: <String, Object?>{...l.value},
        },
    },
    builtin: builtin,
  );

  /// 返回一份标为「内置」的副本（扫描 assets 目录时调用；用户落盘文件不标）。
  DefaultsTemplate markBuiltin() => DefaultsTemplate(
    id: id,
    name: name,
    categories: <String, Map<String, Map<String, Object?>>>{
      for (final c in categories.entries)
        c.key: <String, Map<String, Object?>>{
          for (final l in c.value.entries)
            l.key: <String, Object?>{...l.value},
        },
    },
    builtin: true,
  );
}

/// 信封 schema 版本。
const int kTemplateSchema = 1;

/// 三个内置默认值模板的**稳定内部 id**（主键；显示名写在各自资产 JSON 里，不写死）。
///
/// 启动时扫描 `assets/templates/defaults/*.json`，按文件里的 `id` 识别内置模板；
/// 下面这三个 id 是生成工具写进资产文件的固定值，运行时据此判断「内置 / 用户」。
const String kBuiltinSteadyId = 'builtin_steady';
const String kBuiltinFastId = 'builtin_fast';
const String kBuiltinOnId = 'builtin_on';

/// 内置默认值模板的**展示顺序**（固定，不随文件名/显示名变化）：
/// 稳如老狗 → 快的一批 → 开了。
const List<String> kBuiltinDefaultsOrder = <String>[
  kBuiltinSteadyId,
  kBuiltinFastId,
  kBuiltinOnId,
];

/// 解析结果：只可能是这两种模板之一。
sealed class TemplateDocument {
  const TemplateDocument();

  String get id;
  String get name;
  TemplateKind get kind;
  Map<String, Object?> toJson();

  /// 按 `kind` 识别类型；不认识 / 缺字段抛 [FormatException]。
  factory TemplateDocument.fromJson(Map<String, Object?> j) {
    final kind = TemplateKind.fromWire(j['kind']);
    if (kind == null) {
      throw FormatException('不认识的模板类型：${j['kind']}');
    }
    final id = j['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('模板缺少 id');
    }
    return switch (kind) {
      TemplateKind.plan => PlanTemplateDoc(PlanTemplate.fromJson(j)),
      TemplateKind.defaults => DefaultsTemplateDoc(
        DefaultsTemplate.fromJson(j),
      ),
    };
  }

  /// 模板本体（导出 / 落盘都写这个信封）。
  factory TemplateDocument.ofPlan(PlanTemplate t) => PlanTemplateDoc(t);
  factory TemplateDocument.ofDefaults(DefaultsTemplate t) =>
      DefaultsTemplateDoc(t);
}

class PlanTemplateDoc extends TemplateDocument {
  const PlanTemplateDoc(this.plan);
  final PlanTemplate plan;

  @override
  String get id => plan.id;
  @override
  String get name => plan.name;
  @override
  TemplateKind get kind => TemplateKind.plan;
  @override
  Map<String, Object?> toJson() => plan.toJson();
}

class DefaultsTemplateDoc extends TemplateDocument {
  const DefaultsTemplateDoc(this.defaults);
  final DefaultsTemplate defaults;

  @override
  String get id => defaults.id;
  @override
  String get name => defaults.name;
  @override
  TemplateKind get kind => TemplateKind.defaults;
  @override
  Map<String, Object?> toJson() => defaults.toJson();
}

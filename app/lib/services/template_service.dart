/// 模板服务：方案模板 / 默认值模板的增删改查、启用、导入导出。
///
/// **存储**：一类模板一个目录、一个模板一个文件（见 [TemplateStore]）：
/// * 方案模板 `<数据目录>/templates/plans/<名称>.json`
/// * 默认值模板 `<数据目录>/templates/defaults/<名称>.json`
///
/// 文件名就是模板名称（重名补 `-1`、`-2`…），打开目录就能认出来；文件内容就是导出用的
/// 同一种信封，所以「导出」= 把这些文件拷出去。
///
/// **内置模板**例外：它们是随安装包发布的只读 JSON，放在 `assets/templates/defaults/`
/// 目录下（一个文件一个模板：稳如老狗 / 快的一批 / 开了），由
/// `tool/gen_builtin_defaults.dart` 在构建期离线生成；应用启动时**扫描该目录**加载，
/// 不在数据目录、也不现算。内置模板只读、不可删，区分靠它们的 `builtin` 标记
/// （来自目录来源，不写进 JSON）。不 import 任何 UI / Flutter。
library;

import 'dart:convert';
import 'dart:math';

import '../data/repos.dart';
import '../data/template_store.dart';
import '../domain/plan.dart';
import '../domain/template.dart';
import '../tasks/defaults_catalog.dart';

/// 解析单个内置模板资产文本（不碰 Flutter / 资产系统）；供 bootstrap 扫描后调用。
///
/// 解析失败（不是对象 / kind 不对）→ 抛 [FormatException]，由调用方决定是否启动失败。
DefaultsTemplate parseBuiltinDefaultsAsset(
  String raw, {
  bool markBuiltin = true,
}) {
  final dynamic decoded = jsonDecode(raw);
  if (decoded is! Map) throw const FormatException('内置默认值模板不是对象');
  final doc = TemplateDocument.fromJson(Map<String, Object?>.from(decoded));
  if (doc is! DefaultsTemplateDoc) {
    throw const FormatException('内置默认值模板的 kind 不是 defaults');
  }
  final t = doc.defaults;
  return markBuiltin ? t.markBuiltin() : t;
}

class TemplateService {
  TemplateService({
    required this.settings,
    required this.builtins,
    required this.store,
  });

  final SettingsRepo settings;

  /// 内置模板列表（只读资产，启动时扫描 `assets/templates/defaults/` 得到）；应用内不再现算。
  final List<DefaultsTemplate> builtins;

  /// 用户模板的落盘目录（`<数据目录>/templates/`）。
  final TemplateStore store;

  /// 内置模板的 id 集合（运行时据此判断只读 / 跳过删除导入）。
  Set<String> get builtinIds => <String>{for (final b in builtins) b.id};

  /// 兜底启用的内置模板：优先「稳如老狗」，没有就取列表第一个。
  ///
  /// 正常启动路径（bootstrap 扫描 `assets/templates/defaults/`）保证 `builtins` 非空；
  /// 这里只在退化输入（测试未注入内置）下返回一个空的稳如老狗占位，避免硬崩。
  DefaultsTemplate get _fallbackBuiltin {
    if (builtins.isEmpty) {
      return DefaultsTemplate(
        id: kBuiltinSteadyId,
        name: '稳如老狗',
        categories: const <String, Map<String, Map<String, Object?>>>{},
      );
    }
    return builtins.firstWhere(
      (b) => b.id == kBuiltinSteadyId,
      orElse: () => builtins.first,
    );
  }

  // ------------------------------------------------------------------
  // 读
  // ------------------------------------------------------------------

  /// 全部方案模板（按文件名顺序）。
  List<PlanTemplate> planTemplates() => <PlanTemplate>[
    for (final j in store.all(TemplateKind.plan)) PlanTemplate.fromJson(j),
  ];

  /// 全部默认值模板：**内置（扫描 assets 目录）按固定顺序在前，其后是用户自建**。
  ///
  /// 内置顺序由 [kBuiltinDefaultsOrder] 固定（稳如老狗 → 快的一批 → 开了），
  /// 不随文件名/显示名变化；未知的内置 id 落到末尾，再按名称兜底。
  /// 内置模板就是 assets 里的只读 JSON（启动时扫描加载），与用户落盘文件同构、分开存储。
  List<DefaultsTemplate> defaultsTemplates() {
    final out = <DefaultsTemplate>[...builtins];
    // 按固定顺序排；不在顺序表里的内置排到最后。
    int rank(String id) {
      final i = kBuiltinDefaultsOrder.indexOf(id);
      return i < 0 ? kBuiltinDefaultsOrder.length : i;
    }
    out.sort((a, b) => rank(a.id).compareTo(rank(b.id)));
    for (final j in store.all(TemplateKind.defaults)) {
      final t = DefaultsTemplate.fromJson(j);
      if (!builtinIds.contains(t.id)) out.add(t);
    }
    return out;
  }

  PlanTemplate? planTemplate(String id) {
    for (final t in planTemplates()) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// 按 id 取默认值模板；内置 id 恒可用，找不到 → null。
  DefaultsTemplate? defaultsTemplate(String id) {
    for (final b in builtins) {
      if (b.id == id) return b;
    }
    for (final j in store.all(TemplateKind.defaults)) {
      final t = DefaultsTemplate.fromJson(j);
      if (t.id == id && !builtinIds.contains(t.id)) return t;
    }
    return null;
  }

  // ------------------------------------------------------------------
  // 写
  // ------------------------------------------------------------------

  /// 从账号方案生成一个方案模板（步骤深拷贝，与来源方案脱钩）。
  Future<PlanTemplate> savePlanTemplate(String name, Plan plan) async {
    final t = PlanTemplate(
      id: _newId('plan'),
      name: _freeName(TemplateKind.plan, name),
      steps: plan.steps.map((s) => s.clone()).toList(),
    );
    await store.put(TemplateKind.plan, t.toJson());
    return t;
  }

  /// 保存 / 覆盖方案模板（编辑步骤 / 改名后用）。改名会让文件跟着改名。
  Future<void> putPlanTemplate(PlanTemplate t) async {
    await store.put(
      TemplateKind.plan,
      PlanTemplate(
        id: t.id,
        name: _freeName(TemplateKind.plan, t.name, exceptId: t.id),
        steps: t.steps,
      ).toJson(),
    );
  }

  /// 新建默认值模板：**基于当前选中的模板派生**（复制它的全量分类）。
  ///
  /// 用户之后只需要改想改的那几档；没改过的关卡也在这份文件里，
  /// 因此「启用哪份模板 → 日常页加/跑就只从哪份文件取值」，没有根默认值回落。
  Future<DefaultsTemplate> createDefaultsTemplate(String name) async {
    final base = activeDefaultsTemplate;
    final t = DefaultsTemplate(
      id: _newId('defaults'),
      name: _freeName(TemplateKind.defaults, name),
      categories: base.categories,
    );
    await store.put(TemplateKind.defaults, t.toJson());
    return t;
  }

  /// 保存 / 覆盖默认值模板（内置模板只读，写入一律忽略）。
  Future<void> putDefaultsTemplate(DefaultsTemplate t) async {
    if (t.isBuiltin) return;
    await store.put(
      TemplateKind.defaults,
      DefaultsTemplate(
        id: t.id,
        name: _freeName(TemplateKind.defaults, t.name, exceptId: t.id),
        categories: t.categories,
      ).toJson(),
    );
  }

  /// 删除模板（内置模板不可删）。删掉的正好是启用中的默认值模板 → 回到兜底内置模板。
  Future<void> removeTemplate(TemplateKind kind, String id) async {
    if (kind == TemplateKind.defaults && builtinIds.contains(id)) return;
    await store.remove(kind, id);
    if (kind == TemplateKind.defaults && settings.activeDefaultsTemplateId == id) {
      settings.activeDefaultsTemplateId = _fallbackBuiltin.id;
      await settings.save();
    }
  }

  /// 把模板里的任务**追加**到 [target] 末尾（不覆盖原步骤），返回新方案。
  ///
  /// 参数原样拷贝模板里的值，不读账号当前默认值。
  Plan appendPlanTemplate(String templateId, Plan target) {
    final t = planTemplate(templateId);
    if (t == null) throw StateError('模板不存在：$templateId');
    return Plan(
      id: target.id,
      name: target.name,
      steps: <PlanStep>[
        ...target.steps.map((s) => s.clone()),
        ...t.steps.map((s) => s.clone()),
      ],
      confirmDanger: target.confirmDanger,
      schedule: target.schedule,
    );
  }

  // ------------------------------------------------------------------
  // 默认值模板启用
  // ------------------------------------------------------------------

  /// 当前启用的默认值模板；**没启用 / 指向已删模板 → 兜底内置模板（稳如老狗）**。
  ///
  /// 也就是说「默认值」永远来自某一份模板，不再有「没有模板 → 原始默认值」这种状态。
  DefaultsTemplate get activeDefaultsTemplate {
    final id = settings.activeDefaultsTemplateId;
    if (id != null) {
      final t = defaultsTemplate(id);
      if (t != null) return t;
    }
    return _fallbackBuiltin;
  }

  /// 启用某个默认值模板（同一时刻只有一个）；内置 id 同样直接存。
  Future<void> activateDefaultsTemplate(String id) async {
    settings.activeDefaultsTemplateId = id;
    await settings.save();
  }

  /// 取消启用 → 回到兜底内置模板（与「默认值永远来自模板」一致）。
  Future<void> deactivateDefaultsTemplate() async {
    settings.activeDefaultsTemplateId = _fallbackBuiltin.id;
    await settings.save();
  }

  /// 当前启用模板里**某分类某一张图**的取值。
  ///
  /// 只返回**允许的字段**：导入文件里写进 `mid` / `times` / `sweep` / `hidden` /
  /// `consumptions` 的也一律过滤（这些由任务 / 存档现算，不做默认值）。
  /// 新增任务时实时读这里（改模板后不需要重新启用）。
  Map<String, Object?> defaultsFor(String categoryKey, String levelKey) {
    final level = activeDefaultsTemplate.level(categoryKey, levelKey);
    return <String, Object?>{
      for (final e in level.entries)
        if (!kDefaultExcludedKeys.contains(e.key)) e.key: e.value,
    };
  }

  /// **整体替换**某分类某一张图那一档（不做逐键合并，避免上一版留下的键残存）。
  ///
  /// 以落盘的最新版本为底（不是界面上可能已过期的副本）；[values] 里的排除键
  /// （`mid` / `times` / …）一律丢弃；写空 = 这一档恢复成**内置模板**里的值（没有则删档）。
  Future<void> putDefaultsLevel(
    DefaultsTemplate t,
    String categoryKey,
    String levelKey,
    Map<String, Object?> values,
  ) async {
    if (t.isBuiltin) return;
    final latest = defaultsTemplate(t.id) ?? t;
    final clean = <String, Object?>{
      for (final e in values.entries)
        if (!kDefaultExcludedKeys.contains(e.key)) e.key: e.value,
    };
    final cats = <String, Map<String, Map<String, Object?>>>{
      for (final c in latest.categories.entries)
        c.key: <String, Map<String, Object?>>{
          for (final l in c.value.entries) l.key: <String, Object?>{...l.value},
        },
    };
    final levels = cats.putIfAbsent(
      categoryKey,
      () => <String, Map<String, Object?>>{},
    );
    final restore = clean.isEmpty ? _builtinLevel(categoryKey, levelKey) : null;
    if (clean.isNotEmpty) {
      levels[levelKey] = clean;
    } else if (restore != null && restore.isNotEmpty) {
      levels[levelKey] = <String, Object?>{...restore};
    } else {
      levels.remove(levelKey);
    }
    if (levels.isEmpty) cats.remove(categoryKey);
    await store.put(
      TemplateKind.defaults,
      DefaultsTemplate(id: latest.id, name: latest.name, categories: cats).toJson(),
    );
  }

  /// 取某关在某份内置模板里的值（多份内置里第一份有值的即返回）。
  Map<String, Object?> _builtinLevel(String categoryKey, String levelKey) {
    for (final b in builtins) {
      final lvl = b.level(categoryKey, levelKey);
      if (lvl.isNotEmpty) return lvl;
    }
    return const <String, Object?>{};
  }

  // ------------------------------------------------------------------
  // 导入 / 导出
  // ------------------------------------------------------------------

  /// 导出用的一个文件：**用户模板直接取落盘文件的原文与文件名**（= 拷贝）；
  /// 内置模板不在数据目录，只能按信封重新序列化。
  ({String fileName, String content}) exportFile(TemplateDocument doc) {
    final f = store.fileOf(doc.kind, doc.id);
    if (f != null) return f;
    return (
      fileName: exportFileName(doc.name),
      content: const JsonEncoder.withIndent('  ').convert(doc.toJson()),
    );
  }

  /// 解析一个导入文件；JSON 不合法 / 不是模板 → 抛 [FormatException]。
  TemplateDocument parseImport(String text) {
    final decoded = _decode(text);
    return TemplateDocument.fromJson(decoded);
  }

  /// 解析一批导入文件（UI 多选）；坏文件抛 [FormatException]（由调用方提示）。
  List<TemplateDocument> parseImports(Iterable<String> texts) =>
      <TemplateDocument>[for (final t in texts) parseImport(t)];

  /// 导入：同 id 原地更新、异 id 同名才补 `-1`（`_freeName` 按 [exceptId] 区分）；
  /// 按类型落到各自目录。
  ///
  /// 内置模板的 id 是保留的：带这些 id 的文件一律跳过（不让外部文件改写内置模板）。
  Future<void> importDocuments(Iterable<TemplateDocument> docs) async {
    for (final d in docs) {
      if (builtinIds.contains(d.id)) continue;
      switch (d) {
        case PlanTemplateDoc(:final plan):
          await store.put(
            TemplateKind.plan,
            PlanTemplate(
              id: plan.id,
              name: _freeName(TemplateKind.plan, plan.name, exceptId: plan.id),
              steps: plan.steps,
            ).toJson(),
          );
        case DefaultsTemplateDoc(:final defaults):
          await store.put(
            TemplateKind.defaults,
            DefaultsTemplate(
              id: defaults.id,
              name: _freeName(
                TemplateKind.defaults,
                defaults.name,
                exceptId: defaults.id,
              ),
              categories: defaults.categories,
            ).toJson(),
          );
      }
    }
  }

  /// 导出文件名：`<名称>.json`，非法字符替换成 `_`（与落盘文件名同一规则）。
  String exportFileName(String name) {
    var safe = name.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (safe.isEmpty) safe = 'template';
    return '$safe.json';
  }

  /// 同类模板里没被占用的名称：占用了就在后面补 `-1`、`-2`…
  String _freeName(TemplateKind kind, String name, {String? exceptId}) {
    final base = name.trim();
    if (!store.nameTaken(kind, base, exceptId: exceptId)) return base;
    var n = 1;
    while (store.nameTaken(kind, '$base-$n', exceptId: exceptId)) {
      n++;
    }
    return '$base-$n';
  }

  Map<String, Object?> _decode(String text) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on Object catch (e) {
      throw FormatException('不是合法的 JSON：$e');
    }
    if (decoded is! Map) throw const FormatException('模板文件顶层必须是对象');
    return Map<String, Object?>.from(decoded);
  }

  String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(1 << 20)}';
}

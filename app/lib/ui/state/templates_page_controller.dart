import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../domain/plan.dart';
import '../../domain/template.dart';
import '../../services/template_service.dart';

/// 模板页的两个二级 Tab。
enum TemplateTab { plan, defaults }

/// 模板页的界面状态（只存「看哪一页 / 选中哪个」+ 一个刷新计数）。
class TemplatesPageState {
  const TemplatesPageState({
    this.tab = TemplateTab.plan,
    this.planId,
    this.defaultsId,
    this.revision = 0,
  });

  final TemplateTab tab;
  final String? planId;
  final String? defaultsId;

  /// 每次改数据 +1：模板内容 / 启用状态都在服务里，界面靠它重读。
  final int revision;

  TemplatesPageState copyWith({
    TemplateTab? tab,
    String? planId,
    String? defaultsId,
    int? revision,
    bool clearPlan = false,
    bool clearDefaults = false,
  }) => TemplatesPageState(
    tab: tab ?? this.tab,
    planId: clearPlan ? null : (planId ?? this.planId),
    defaultsId: clearDefaults ? null : (defaultsId ?? this.defaultsId),
    revision: revision ?? this.revision,
  );
}

final templateServiceProvider = Provider<TemplateService>(
  (ref) => ref.watch(runtimeProvider).templates,
);

final templatesPageControllerProvider =
    StateNotifierProvider<TemplatesPageController, TemplatesPageState>(
      (ref) => TemplatesPageController(ref.read(templateServiceProvider)),
    );

/// 模板页控制器：所有读写都经 [TemplateService]，改完 bump 一次让界面重读。
class TemplatesPageController extends StateNotifier<TemplatesPageState> {
  TemplatesPageController(this._svc) : super(const TemplatesPageState());

  final TemplateService _svc;

  void _bump([TemplatesPageState? next]) {
    state = (next ?? state).copyWith(revision: state.revision + 1);
  }

  void selectTab(TemplateTab tab) => state = state.copyWith(tab: tab);

  void selectPlan(String? id) =>
      state = id == null ? state.copyWith(clearPlan: true) : state.copyWith(planId: id);

  void selectDefaults(String? id) => state = id == null
      ? state.copyWith(clearDefaults: true)
      : state.copyWith(defaultsId: id);

  /// 从一份方案生成方案模板（步骤深拷贝），返回新模板。
  Future<PlanTemplate> savePlanTemplate(String name, Plan plan) async {
    final t = await _svc.savePlanTemplate(name, plan);
    _bump(state.copyWith(planId: t.id));
    return t;
  }

  Future<void> renamePlanTemplate(PlanTemplate t, String name) async {
    final copy = t.clone()..name = name.trim();
    await _svc.putPlanTemplate(copy);
    _bump();
  }

  Future<void> deletePlanTemplate(String id) async {
    await _svc.removeTemplate(TemplateKind.plan, id);
    _bump(state.copyWith(clearPlan: true));
  }

  Future<void> movePlanStep(PlanTemplate t, int oldIndex, int newIndex) async {
    final steps = <PlanStep>[for (final s in t.steps) s.clone()];
    final s = steps.removeAt(oldIndex);
    steps.insert(newIndex, s);
    await _svc.putPlanTemplate(PlanTemplate(id: t.id, name: t.name, steps: steps));
    _bump();
  }

  Future<void> removePlanStep(PlanTemplate t, int index) async {
    final steps = <PlanStep>[for (final s in t.steps) s.clone()]..removeAt(index);
    await _svc.putPlanTemplate(PlanTemplate(id: t.id, name: t.name, steps: steps));
    _bump();
  }

  Future<void> setPlanStepParams(
    PlanTemplate t,
    int index,
    Map<String, Object?> params,
  ) async {
    final steps = <PlanStep>[for (final s in t.steps) s.clone()];
    final item = steps[index];
    steps[index] = PlanStep(
      taskType: item.taskType,
      enabled: item.enabled,
      autoContinue: item.autoContinue,
      params: <String, Object?>{...params},
    );
    await _svc.putPlanTemplate(PlanTemplate(id: t.id, name: t.name, steps: steps));
    _bump();
  }

  Future<DefaultsTemplate> createDefaultsTemplate(String name) async {
    // 新建 = 直接复制内置模板那份全量 JSON（不在运行时计算）。
    final t = await _svc.createDefaultsTemplate(name);
    _bump(state.copyWith(defaultsId: t.id));
    return t;
  }

  Future<void> renameDefaultsTemplate(DefaultsTemplate t, String name) async {
    final copy = t.clone()..name = name.trim();
    await _svc.putDefaultsTemplate(copy);
    _bump();
  }

  Future<void> deleteDefaultsTemplate(String id) async {
    await _svc.removeTemplate(TemplateKind.defaults, id);
    _bump(state.copyWith(clearDefaults: true));
  }

  /// 写某分类**某一张图**的那一档默认值（改已启用的模板不需要重新启用）。
  ///
  /// 服务层是**整体替换**：这一关存的就是这一份，不会残留上一版的键。
  Future<void> setDefaultsValues(
    DefaultsTemplate t,
    String category,
    String levelKey,
    Map<String, Object?> values,
  ) async {
    await _svc.putDefaultsLevel(t, category, levelKey, values);
    _bump();
  }

  Future<void> activateDefaults(String id) async {
    await _svc.activateDefaultsTemplate(id);
    _bump();
  }

  Future<void> deactivateDefaults() async {
    await _svc.deactivateDefaultsTemplate();
    _bump();
  }

  /// 导入一批模板（坏文件由调用方先拦下）。
  Future<void> importDocuments(Iterable<TemplateDocument> docs) async {
    await _svc.importDocuments(docs);
    _bump();
  }
}

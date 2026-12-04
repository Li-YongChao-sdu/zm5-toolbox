/// 方案（「一键日常」跑哪些步骤、按什么顺序）。纯 data class。
library;

import 'schedule.dart';

/// 新遗迹领奖只在已选中的步骤中收尾，活跃领奖随后执行；保留原行号供状态与参数回写。
List<int> seasonalExecutionOrder(List<PlanStep> steps) {
  final indices = List<int>.generate(steps.length, (i) => i);
  if (!steps.any((s) => s.taskType == 'relic_task_reward' && s.enabled)) {
    return indices;
  }
  int rank(PlanStep step) => step.taskType == 'liveness_reward'
      ? 2
      : step.taskType == 'relic_task_reward'
      ? 1
      : 0;
  indices.sort((a, b) {
    final order = rank(steps[a]).compareTo(rank(steps[b]));
    return order == 0 ? a.compareTo(b) : order;
  });
  return indices;
}

/// 解析方案步骤。
List<PlanStep> planStepsFromJson(List<Object?> raw) {
  final out = <PlanStep>[];
  for (final e in raw.whereType<Map>()) {
    final j = Map<String, Object?>.from(e);
    if ('${j['taskType']}' == 'fu_lu_shou') {
      // 迁移（2026-10-17）：福禄寿由「一个任务跑三关」拆成「三关各一个任务」——
      // 老方案里的那一步**展开成 福/禄/寿 三步**（各带一份同样的参数），免得老方案
      // 掉成「未知任务类型」。三关的 key 见 `tasks/fu_lu_shou.dart` 的 `kFuLuShouTypes`；
      // 这里不 import `tasks/` —— `domain/` 是最底层，只认落盘的数据形状（不引上层）。
      for (final t in const <String>[
        'fu_lu_shou_fu',
        'fu_lu_shou_lu',
        'fu_lu_shou_shou',
      ]) {
        out.add(
          PlanStep(
            taskType: t,
            enabled: j['enabled'] as bool? ?? true,
            autoContinue:
                j['autoContinue'] as bool? ?? j['background'] as bool? ?? true,
            params: j['params'] is Map
                ? Map<String, Object?>.from(j['params'] as Map)
                : null,
          ),
        );
      }
      continue;
    }
    out.add(PlanStep.fromJson(j));
  }
  return out;
}

/// 方案里的一步。
///
/// [params] 是这一步的可调参数（按「账号×存档槽」各自独立保存），
/// 具体有哪些 key 由 `tasks/task.dart` 的 `TaskInfo.params` schema 声明。
class PlanStep {
  PlanStep({
    required this.taskType,
    this.enabled = true,
    this.autoContinue = true,
    Map<String, Object?>? params,
  }) : params = params ?? <String, Object?>{};

  /// 任务类型，对应 `tasks/registry.dart` 里的 key。
  String taskType;
  bool enabled;

  /// 这个任务没跑完时，是否自动进入后台继续（候领/循环）。
  ///
  /// **关闭只影响“跑完后的后台继续”**：手动/定时的首次执行照常。
  bool autoContinue;

  /// 本步骤的参数（如刷图次数），空 = 用任务默认值。
  Map<String, Object?> params;

  Map<String, Object?> toJson() => {
    'taskType': taskType,
    'enabled': enabled,
    if (!autoContinue) 'autoContinue': false,
    if (params.isNotEmpty) 'params': params,
  };

  /// 深拷贝（参数 map 也复制一份，避免模板与方案共享可变状态）。
  PlanStep clone() => PlanStep(
    taskType: taskType,
    enabled: enabled,
    autoContinue: autoContinue,
    params: <String, Object?>{...params},
  );

  factory PlanStep.fromJson(Map<String, Object?> j) => PlanStep(
    taskType: j['taskType'] as String,
    enabled: j['enabled'] as bool? ?? true,
    // 新键优先；旧版本写的 `background` 继续兼容。
    autoContinue:
        j['autoContinue'] as bool? ?? j['background'] as bool? ?? true,
    params: j['params'] is Map
        ? Map<String, Object?>.from(j['params'] as Map)
        : null,
  );
}

/// 一个方案。
class Plan {
  Plan({
    required this.id,
    required this.name,
    required this.steps,
    this.confirmDanger = true,
    this.schedule,
  });

  final String id;
  String name;

  /// 执行顺序 = 列表顺序。
  List<PlanStep> steps;

  /// 跑之前弹危险操作确认框。
  bool confirmDanger;

  /// 方案级定时；null / enabled=false = 只允许直接执行。
  ///
  /// `Plan` 也用于运行时临时方案（刷图单跑等），那些场景不带定时。
  ScheduleConfig? schedule;

  int get enabledStepCount => steps.where((s) => s.enabled).length;

  /// 深拷贝（步骤逐条复制）。
  Plan clone() => Plan(
    id: id,
    name: name,
    steps: steps.map((s) => s.clone()).toList(),
    confirmDanger: confirmDanger,
    schedule: schedule == null
        ? null
        : ScheduleConfig.fromJson(schedule!.toJson()),
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'steps': steps.map((s) => s.toJson()).toList(),
    'confirmDanger': confirmDanger,
    if (schedule != null) 'schedule': schedule!.toJson(),
  };

  factory Plan.fromJson(Map<String, Object?> j) => Plan(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    steps: planStepsFromJson(((j['steps'] as List?) ?? const [])),
    confirmDanger: j['confirmDanger'] as bool? ?? true,
    schedule: j['schedule'] is Map
        ? ScheduleConfig.fromJson(
            Map<String, Object?>.from(j['schedule'] as Map),
          )
        : null,
  );
}

/// 一个存档槽上的「方案」= 直接用 [Plan]（原来另有一个几乎重复的 [SlotPlan]）。
///
/// 合并理由：两者字段完全一样（id/name/steps），落盘的 JSON 也兼容 ——
/// [Plan.toJson] 只多了个 `confirmDanger`（读旧数据时默认 `true`，忽略多余键），
/// 所以**旧 `accounts.json` 不用迁移**。名字保留是为了不一次性改 30 处引用。
typedef SlotPlan = Plan;

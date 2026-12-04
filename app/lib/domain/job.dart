/// 「一键方案」模型。
///
/// 一份一键方案 = **一组目标**（哪个账号的哪个存档用哪个日常方案）+ 一个**启动方式**。
/// 启动方式只有：
/// * [JobTrigger.manual]  —— 直接执行；
/// * [JobTrigger.schedule] —— 到本机时间（HH:mm / 星期）执行。
///
/// **任务没跑完要不要继续**不在这里配置，见 `PlanStep.autoContinue`。
/// 多 actor（跨账号联动）仍是未来扩展：`targets` 留成"一组"即可。
library;

import 'multiplayer.dart';
import 'schedule.dart';

/// 一键方案的种类。
///
/// * [daily] —— 账号 · 档 · 日常方案（原有行为，旧数据没有这个字段 → 默认它）；
/// * [multiplayer] —— 多人任务（槽位 / 关卡 / 设置都在 [Job.multiplayer]）。
///
/// **两种方案走同一个调度器**：批量页左栏、后台定时、触发配置都不分家；
/// 只是执行时交给不同的执行器（`RunService` / `MultiplayerService`）。
enum JobKind { daily, multiplayer }

/// 一个目标：某账号 · 某存档 · 某日常方案。
class JobTarget {
  JobTarget({
    required this.accountId,
    required this.slot,
    required this.planId,
  });

  String accountId;
  int slot;
  String planId;

  Map<String, Object?> toJson() => {
    'accountId': accountId,
    'slot': slot,
    'planId': planId,
  };

  factory JobTarget.fromJson(Map<String, Object?> j) => JobTarget(
    accountId: j['accountId'] as String? ?? '',
    slot: (j['slot'] as num?)?.toInt() ?? 0,
    planId: j['planId'] as String? ?? '',
  );
}

/// 启动方式。
enum JobTrigger {
  /// 直接执行。
  manual,

  /// 到点执行。
  schedule,
}

/// 兼容旧名字：一键方案的定时配置 = 通用 [ScheduleConfig]。
typedef JobTriggerConfig = ScheduleConfig;

class Job {
  Job({
    required this.id,
    required this.name,
    List<JobTarget>? targets,
    this.trigger = JobTrigger.manual,
    ScheduleConfig? triggerConfig,
    this.triggerEnabled = true,
    this.kind = JobKind.daily,
    this.multiplayer,
  }) : targets = targets ?? <JobTarget>[],
       triggerConfig =
           triggerConfig ??
           (trigger == JobTrigger.manual ? null : ScheduleConfig());

  String id;
  String name;

  /// 方案种类；多人方案的 [targets] 为空，配置在 [multiplayer]。
  JobKind kind;

  /// 多人任务配置（[kind] = [JobKind.multiplayer] 时必有）。
  MultiplayerConfig? multiplayer;

  /// 要跑的目标（顺序 = 执行顺序）。
  List<JobTarget> targets;

  /// 触发方式。
  JobTrigger trigger;

  /// 定时配置；`manual` 时为 null。
  ScheduleConfig? triggerConfig;

  /// 定时总开关；直接执行不受影响。
  bool triggerEnabled;

  /// 该 Job 是否会在后台自动运行。
  bool get isBackground =>
      trigger == JobTrigger.schedule &&
      triggerEnabled &&
      (triggerConfig?.enabled ?? false);

  /// 多人方案的“可执行目标数”= 槽位里选了账号的个数（日常方案看 [targets]）。
  int get runnableCount => kind == JobKind.multiplayer
      ? (multiplayer?.slots.where((s) => s.accountId.isNotEmpty).length ?? 0)
      : targets.length;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    if (kind != JobKind.daily) 'kind': kind.name,
    if (multiplayer != null) 'multiplayer': multiplayer!.toJson(),
    'trigger': trigger.name,
    'triggerEnabled': triggerEnabled,
    if (triggerConfig != null) 'triggerConfig': triggerConfig!.toJson(),
    'targets': targets.map((t) => t.toJson()).toList(),
  };

  factory Job.fromJson(Map<String, Object?> j) {
    final trigger = JobTrigger.values.firstWhere(
      (t) => t.name == j['trigger'],
      orElse: () => JobTrigger.manual,
    );
    final rawCfg = j['triggerConfig'];
    final kind = JobKind.values.firstWhere(
      (k) => k.name == j['kind'],
      orElse: () => JobKind.daily,
    );
    final rawMulti = j['multiplayer'];
    return Job(
      id: j['id'] as String? ?? '',
      name: j['name'] as String? ?? '',
      kind: kind,
      multiplayer: rawMulti is Map
          ? MultiplayerConfig.fromJson(Map<String, Object?>.from(rawMulti))
          : null,
      trigger: trigger,
      triggerConfig: rawCfg is Map
          ? JobTriggerConfig.fromJson(Map<String, Object?>.from(rawCfg))
          : (trigger == JobTrigger.manual ? null : JobTriggerConfig()),
      triggerEnabled: j['triggerEnabled'] as bool? ?? true,
      targets: ((j['targets'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => JobTarget.fromJson(Map<String, Object?>.from(e)))
          .toList(),
    );
  }
}

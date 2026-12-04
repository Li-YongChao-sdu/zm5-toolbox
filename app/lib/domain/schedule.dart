/// 方案级定时配置（日常方案 / 一键方案共用）。
///
/// **只回答“什么时候启动”**：不承载候领、循环等任务行为；
/// 任务没跑完要不要继续，由任务配置里的 `PlanStep.autoContinue` 决定。
library;

/// 本机时间（`HH:mm` / `HH:mm:ss`）的定时配置。
class ScheduleConfig {
  ScheduleConfig({
    this.enabled = true,
    List<String>? times,
    List<int>? weekdays,
  }) : times = times ?? <String>['08:00:00'],
       weekdays = weekdays ?? <int>[];

  /// 是否启用定时。`false` = 只允许直接执行。
  bool enabled;

  /// 本机时间 `HH:mm` 或 `HH:mm:ss`（旧数据是前者，按 `HH:mm:00` 读）；
  /// 结构支持多个，一期 UI 编辑一个。
  List<String> times;

  /// 1=周一 … 7=周日；空 = 每天。
  List<int> weekdays;

  ScheduleConfig copy() => ScheduleConfig(
    enabled: enabled,
    times: List<String>.from(times),
    weekdays: List<int>.from(weekdays),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'enabled': enabled,
    'times': times,
    'weekdays': weekdays,
  };

  factory ScheduleConfig.fromJson(Map<String, Object?> j) {
    final times = ((j['times'] as List?) ?? const <Object?>[])
        .whereType<String>()
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: true);
    final weekdays = ((j['weekdays'] as List?) ?? const <Object?>[])
        .whereType<num>()
        .map((e) => e.toInt())
        .where((e) => e >= 1 && e <= 7)
        .toSet()
        .toList(growable: true);
    return ScheduleConfig(
      // 老数据没有 enabled → 视为启用（有 times 就按时跑）。
      enabled: j['enabled'] as bool? ?? true,
      times: times.isEmpty ? <String>['08:00:00'] : times,
      weekdays: weekdays,
    );
  }
}

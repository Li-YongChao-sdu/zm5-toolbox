/// 后台 / 定时条目的公共模型（从 `background_service.dart` 拆出）。
///
/// 调用方仍可只 `import 'services/background_service.dart'`：那边 `export` 了本文件。
library;

import '../domain/account.dart';
import '../domain/plan.dart';
import '../tasks/task.dart';

/// 后台/定时条目的运行态。
enum BackgroundPhase {
  idle,
  waiting,
  waitingLogin,

  /// 等前置任务 / 活动状态变化，不是用户暂停；收到信号后会重新评估。
  waitingCondition,
  queued,
  running,
  paused,
  done,
  disabled,
  invalid,
}

/// 定时来源。
enum ScheduleSource { plan, job }

/// 后台调度模型的**唯一条目**：一条「跑什么」+「下次什么时候」。
///
/// 两种来源共用这一份骨架（[phase] / [nextAt] / `last*` / [message]）：
/// * [ScheduleEntryState] —— **时间驱动**：下次 = 你配的 `HH:mm`（`Plan.schedule` /
///   一键方案 `Job.triggerConfig`）；
/// * [TaskQueueItem] —— **任务驱动**：下次 = 任务自己说（`TaskInfo.isFinished` +
///   规则/触发声明的 `nextAt`）。
///
/// 「什么时候醒」与「跑完去哪」都只在 `BackgroundService` 一处算
/// （`_nextWakeAt` / `_nextRunAfter`），所以加一种来源不用再写一套 Timer、红点、
/// 视图签名；页面继续按 [ScheduleEntryState] / [TaskQueueItem] 两个视图取数据。
abstract class BackgroundEntry {
  BackgroundEntry({required this.key});

  final String key;

  BackgroundPhase phase = BackgroundPhase.waiting;

  /// 下次什么时候（**本机时间**）；null = 只等信号（存档变化 / 任务结算 / 登录）。
  DateTime? nextAt;
  DateTime? lastRunAt;
  bool? lastOk;
  String message = '';

  bool get needsAttention =>
      phase == BackgroundPhase.paused || phase == BackgroundPhase.invalid;

  String get issueKey {
    if (!needsAttention) return '';
    return '$key|${phase.name}|$message|'
        '${lastRunAt?.millisecondsSinceEpoch ?? 0}';
  }
}

/// 方案级定时的展示状态。
class ScheduleEntryState extends BackgroundEntry {
  ScheduleEntryState({
    required super.key,
    required this.source,
    required this.title,
    this.accountId,
    this.slot,
    this.planId,
    this.jobId,
    this.targetCount = 0,
  });

  final ScheduleSource source;
  String title;
  final String? accountId;
  final int? slot;
  final String? planId;
  final String? jobId;
  int targetCount;
}

/// 任务级后台继续（候领 / 循环）。
class TaskQueueItem extends BackgroundEntry {
  TaskQueueItem({
    required super.key,
    required this.accountId,
    required this.accountLabel,
    required this.slot,
    required this.planId,
    required this.planName,
    required this.taskType,
    required this.title,
    required this.mode,
    Map<String, Object?>? params,
  }) : params = params ?? <String, Object?>{};

  final String accountId;
  String accountLabel;
  final int slot;
  final String planId;
  String planName;
  final String taskType;
  String title;
  final TaskBackgroundMode mode;

  /// 直接运行（不属于任何方案）的条目要自带参数；方案条目以步骤参数为准。
  Map<String, Object?> params;

  Map<String, Object?> toJson() => <String, Object?>{
    'accountId': accountId,
    'slot': slot,
    'planId': planId,
    'taskType': taskType,
    'mode': mode.name,
    'params': params,
    'phase': phase.name,
    'nextAt': nextAt?.toIso8601String(),
    'lastRunAt': lastRunAt?.toIso8601String(),
    'lastOk': lastOk,
    'message': message,
  };

  factory TaskQueueItem.fromJson(Map<String, Object?> j) =>
      TaskQueueItem(
          key: '${j['accountId']}|${j['slot']}|${j['planId']}|${j['taskType']}',
          accountId: '${j['accountId'] ?? ''}',
          accountLabel: '',
          slot: (j['slot'] as num?)?.toInt() ?? 0,
          planId: '${j['planId'] ?? ''}',
          planName: '',
          taskType: '${j['taskType'] ?? ''}',
          title: '',
          params: j['params'] is Map
              ? Map<String, Object?>.from(j['params'] as Map)
              : const <String, Object?>{},
          mode: TaskBackgroundMode.values.firstWhere(
            (e) => e.name == j['mode'],
            // 旧字段兼容：watch/repeat 已改名。
            orElse: () => j['mode'] == 'watch'
                ? TaskBackgroundMode.waitClaim
                : j['mode'] == 'repeat'
                ? TaskBackgroundMode.cycle
                : TaskBackgroundMode.none,
          ),
        )
        ..phase = BackgroundPhase.values.firstWhere(
          (e) => e.name == j['phase'],
          orElse: () => BackgroundPhase.waiting,
        )
        ..nextAt = DateTime.tryParse('${j['nextAt'] ?? ''}')
        ..lastRunAt = DateTime.tryParse('${j['lastRunAt'] ?? ''}')
        ..lastOk = j['lastOk'] as bool?
        ..message = '${j['message'] ?? ''}';
}

/// 某个「账号 · 存档」的后台任务汇总（退出账号 / 切换存档前的提示用）。
///
/// 三类与后台真实执行一一对应：
/// * [scheduled] —— 定时方案 / 一键方案定时（`ScheduleEntryState`）；
/// * [waitClaim] —— 候领任务（`TaskQueueItem.mode == waitClaim`，到点再回来领）；
/// * [cycle] —— 循环任务（`TaskQueueItem.mode == cycle`，一直循环做）。
class SlotBackgroundTasks {
  const SlotBackgroundTasks({
    this.scheduled = const <String>[],
    this.waitClaim = const <String>[],
    this.cycle = const <String>[],
  });

  /// 定时方案 / 一键方案定时。
  final List<String> scheduled;

  /// 候领任务（到点再回来领）。
  final List<String> waitClaim;

  /// 循环任务。
  final List<String> cycle;

  bool get isEmpty =>
      scheduled.isEmpty && waitClaim.isEmpty && cycle.isEmpty;
  bool get isNotEmpty => !isEmpty;
  int get total => scheduled.length + waitClaim.length + cycle.length;

  /// 给弹窗正文用的分类型清单（空类型不列）：`['定时：…', '候领：…', '循环：…']`。
  List<String> get lines => <String>[
    if (scheduled.isNotEmpty) '定时：${scheduled.join('、')}',
    if (waitClaim.isNotEmpty) '候领：${waitClaim.join('、')}',
    if (cycle.isNotEmpty) '循环：${cycle.join('、')}',
  ];
}

/// 后台行的「六面」（与日常页同一套引擎判定）：**标题 / 问号提示 / ⓘ 详情**。
///
/// 为什么要过服务：① 标题可能是**现算的变体名**（新手养成 → 斗战胜佛），写死在
/// `TaskInfo.title` 里会跟日常页对不上；② 详情要现拼，页面不该自己拿引擎。
class QueueFace {
  const QueueFace({
    required this.title,
    required this.description,
    required this.eval,
  });

  /// 显示用标题（已在服务里把 `titleOverride` 解析掉）。
  final String title;

  /// 问号提示（`TaskInfo.description`）；空 = 这个任务不需要问号。
  final String description;

  /// 可执行性判定：`hasDetail` 决定要不要显示 ⓘ，`fullDetail` 点开才拼。
  final ExecutabilityResult eval;
}

/// 后台队列条目的配置视图（UI 打开统一任务配置框用）。
class QueueConfigView {
  const QueueConfigView({
    required this.account,
    required this.slot,
    required this.plan,
    required this.step,
    required this.info,
    required this.ctx,
  });

  final Account account;
  final SlotInfo slot;
  final SlotPlan plan;
  final PlanStep step;
  final TaskInfo info;
  final DailyContext ctx;
}

/// 执行过程模型。纯 data class。
///
/// **不做重试**（DEV.md P1）：每一步只有「成功 / 失败 + 一句消息」，
/// 引擎拿到后写日志、推进下一步，不做任何重试或中止决策。
library;

import 'account.dart';
import 'plan.dart';

/// **本次执行是哪一层触发的** —— 决定日志的层级前缀与层框（见 `docs/STYLE.md` §9.1）。
///
/// 三个入口一一对应（用户 2026-10-20 拍板）：
/// * [direct]     日常页「运行」**单个任务**（只 1 个 step）→ 日志不带前缀；
/// * [accountPlan] 日常页「运行清单」（一个账号档的整份方案）→ 每行带 `[3/7]`；
/// * [totalPlan]  一键页「一键日常」（多个账号 × 多个档）→ 再叠 `账号[X]`。
enum RunLevel {
  /// 直接执行单个任务。
  direct,

  /// 账号方案级：一个账号 · 一个档的一整份清单。
  accountPlan,

  /// 总方案级：一键页跑的全部目标。
  totalPlan,
}

/// **这一次执行是谁发起的** —— 决定「执行按钮」此刻该长什么样（[RunControl]）。
///
/// 为什么要记发起方：后台（候领 / 循环 / 定时）**不是用户点的**，它要停靠的是
/// 「停用条目」这个持久状态；用一次性的停止信号去停它，几秒后它又按自己的节奏跑，
/// 用户看到的就是「停止没生效」。所以后台那一趟只把按钮置灰、不给停止按钮。
class RunOrigin {
  const RunOrigin({
    required this.level,
    this.interactive = true,
    this.jobId = '',
    this.accountId = '',
    this.slot = 0,
    this.planId = '',
    this.taskType = '',
    this.mid,
  });

  /// 哪一层触发（直接执行 / 账号方案 / 一键）。
  final RunLevel level;

  /// `true` = 用户亲手点的（日常页 / 一键页）；`false` = 后台自动跑。
  final bool interactive;

  /// 总方案级执行的是**哪一份一键方案**（一键页左栏每一行据此判「是不是我在跑」）。
  ///
  /// 一键执行横跨多个账号 · 多个方案，`planId` 只能记第一个目标的那一个 ——
  /// 拿它去定位「哪一行」会在多目标方案里张冠李戴，所以另记 `jobId`。其余层为空。
  final String jobId;

  final String accountId;
  final int slot;

  /// 方案级执行的方案 id；直接执行时为空。
  final String planId;

  /// 直接执行的任务类型（`dungeon_run` / `arena` …）；方案级为空。
  final String taskType;

  /// 直接执行且是刷图时的关卡 id（用于「哪一关那一行」变红）。
  final int? mid;

  bool get isDirect => level == RunLevel.direct;
}

/// 一个执行按钮的四种脸（**唯一枚举**，四处按钮共用，见 [RunControl]）。
enum RunButtonFace {
  /// 空闲：▶ 可点。
  run,

  /// 这一次执行是用户点的 → ⏹ 红，可点。
  stop,

  /// 已点过停止：⏹ 灰、不可再点。
  stopping,

  /// 有执行在进行（但不是这一行 / 或是后台跑的）→ ▶ 灰。
  disabled,
}

/// **「这个执行按钮此刻该显示什么」的唯一实现**（`domain` 层纯数据，可单测）。
///
/// 四处执行入口（方案头 / 任务行 / 关卡行 / 档位任务行）都问它，不各写一套 `if`：
/// 本次执行的那一行 → ⏹ 红；其余行 → 灰；后台那一趟 → 全灰。
class RunControl {
  const RunControl({this.running = false, this.stopping = false, this.origin});

  /// 空闲态（widget 的默认值用；测试构造时可省）。
  static const RunControl idle = RunControl();

  final bool running;

  /// 用户已点过停止（本次执行还在收尾）。
  final bool stopping;

  final RunOrigin? origin;

  /// 这次执行**允许**给停止按钮吗（只有用户亲手点的才允许）。
  bool get stoppable => running && (origin?.interactive ?? false);

  /// 正在「直接执行 / 账号方案执行」且为用户亲手发起 → 此刻**切账号 / 切存档会打断
  /// 正在跑的任务**，UI 应锁定这两个动作（见 `accounts_page.dart` / `slots_tab.dart`）。
  ///
  /// 一键日常（[RunLevel.totalPlan]）自身就跨账号 · 档地跑，切档是它自己的节奏，不锁；
  /// 后台自动跑（[RunOrigin.interactive] = false）停靠「后台」页的停用条目，也不锁。
  bool get locksWorkspace =>
      running &&
      (origin?.interactive ?? false) &&
      (origin?.level == RunLevel.direct ||
          origin?.level == RunLevel.accountPlan);

  /// 某一行的脸。[planId] / [taskType] / [mid] / [jobId] 按按钮种类给一个即可：
  /// 方案头给 planId、任务行给 taskType、关卡行给 mid、一键页左栏给 jobId。
  ///
  /// 给了的键必须**全部**与本次执行一致才算「这一行」（避免刷图任务行与别的关卡行错配）。
  RunButtonFace faceOf({
    String planId = '',
    String taskType = '',
    int? mid,
    String jobId = '',
  }) {
    if (!running) return RunButtonFace.run;
    final o = origin;
    if (o == null) return RunButtonFace.disabled;
    var mine = true;
    if (planId.isNotEmpty) mine = mine && o.planId == planId;
    if (taskType.isNotEmpty) mine = mine && o.taskType == taskType;
    if (mid != null) mine = mine && o.mid == mid;
    if (jobId.isNotEmpty) mine = mine && o.jobId == jobId;
    if (planId.isEmpty && taskType.isEmpty && mid == null && jobId.isEmpty) {
      mine = false;
    }
    if (!mine) return RunButtonFace.disabled;
    // 后台自动跑的那一趟：只置灰，不给停止（要停请到「后台」页停用条目）。
    if (!o.interactive) return RunButtonFace.disabled;
    return stopping ? RunButtonFace.stopping : RunButtonFace.stop;
  }

  /// 置灰时 tooltip 要写清原因（UI-STYLE §4「置灰必须说明为什么」）。
  String get disabledTooltip => running && (origin?.interactive == false)
      ? '后台任务正在执行（要停请到「后台」页停用条目）'
      : '有执行在进行';

  /// 停止按钮的 tooltip：点它之后**当前这一轮跑完**才停。
  String get stopTooltip => '停止：当前这一轮跑完就停';
}

/// 一个任务的执行结果。
class TaskResult {
  /// 成功。
  const TaskResult.ok([this.message = '完成']) : ok = true;

  /// 失败。
  const TaskResult.fail([this.message = '失败']) : ok = false;

  final bool ok;
  final String message;
}

/// 一次步骤记录（同时是 `step_results` 的一行）。
class StepResult {
  const StepResult({
    required this.taskType,
    required this.title,
    required this.ok,
    required this.message,
    required this.at,
    required this.tookMs,
  });

  final String taskType;
  final String title;
  final bool ok;
  final String message;
  final DateTime at;
  final int tookMs;

  Map<String, Object?> toJson() => {
        'taskType': taskType,
        'title': title,
        'ok': ok,
        'message': message,
        'at': at.toIso8601String(),
        'tookMs': tookMs,
      };

  factory StepResult.fromJson(Map<String, Object?> j) => StepResult(
        taskType: j['taskType'] as String,
        title: j['title'] as String? ?? '',
        ok: j['ok'] as bool? ?? false,
        message: j['message'] as String? ?? '',
        // 步骤发生时刻，纯展示（日志时间戳）；坏/缺失时退到「现在」——
        // 不参与成败判定，为一条坏时间戳丢掉整条步骤记录不值当。
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
        tookMs: (j['tookMs'] as num?)?.toInt() ?? 0,
      );
}

/// 一次「一键日常」执行（粒度 = 账号 × 存档槽）。
class Run {
  Run({
    required this.id,
    required this.planId,
    required this.planName,
    required this.accountId,
    required this.accountLabel,
    required this.startedAt,
    this.slot = 0,
  });

  final String id;
  final String planId;
  final String planName;
  final String accountId;
  final String accountLabel;
  final DateTime startedAt;

  /// 存档槽（0 起）。
  final int slot;

  DateTime? finishedAt;
  bool stopped = false;
  final List<StepResult> steps = <StepResult>[];

  int get okCount => steps.where((s) => s.ok).length;
  int get failCount => steps.where((s) => !s.ok).length;
  bool get isRunning => finishedAt == null;
  Duration get took =>
      (finishedAt ?? DateTime.now()).difference(startedAt);

  /// UI 上显示的汇总句，例如 `成功 4 / 失败 1 · 用时 12s`（停止过再补 `· 已停止`）。
  String get summary =>
      '成功 $okCount / 失败 $failCount · 用时 ${took.inSeconds}s'
      '${stopped ? ' · 已停止' : ''}';

  Map<String, Object?> toJson() => {
        'id': id,
        'planId': planId,
        'planName': planName,
        'accountId': accountId,
        'accountLabel': accountLabel,
        'slot': slot,
        'startedAt': startedAt.toIso8601String(),
        'finishedAt': finishedAt?.toIso8601String(),
        'stopped': stopped,
        'steps': steps.map((s) => s.toJson()).toList(),
      };

  factory Run.fromJson(Map<String, Object?> j) => Run(
        id: j['id'] as String,
        planId: j['planId'] as String? ?? '',
        planName: j['planName'] as String? ?? '',
        accountId: j['accountId'] as String? ?? '',
        accountLabel: j['accountLabel'] as String? ?? '',
        slot: (j['slot'] as num?)?.toInt() ?? 0,
        // 开始时刻，只用于展示与 `took`（用时）计算；坏/缺失时退到「现在」即可。
        startedAt: DateTime.tryParse(j['startedAt'] as String? ?? '') ?? DateTime.now(),
      )
        ..finishedAt = j['finishedAt'] == null
            ? null
            : DateTime.tryParse(j['finishedAt'] as String)
        ..stopped = j['stopped'] as bool? ?? false
        ..steps.addAll(
          ((j['steps'] as List?) ?? const [])
              .whereType<Map>()
              .map((e) => StepResult.fromJson(Map<String, Object?>.from(e))),
        );
}

/// 一次执行目标：账号 × 存档槽 × 方案。
///
/// 「一键日常」勾选的每个槽位生成一个 target；[steps] 不传时
/// 取 `account.dailiesOf(slot)` 的快照引用（清单默认为空 → 跳过并记日志）。
/// [planId]/[planName] 默认空 = 旧目标（执行时按「账号·档N」命名）。
class RunTarget {
  RunTarget({
    required this.account,
    required this.slot,
    this.planId = '',
    this.planName = '',
    List<PlanStep>? steps,
  }) : steps = steps ?? account.dailiesOf(slot);

  final Account account;
  final int slot;
  final List<PlanStep> steps;

  /// 方案身份（多方案时由 UI 指定；空 = 默认方案兜底）。
  final String planId;
  final String planName;

  /// 唯一键（同一账号不同槽 = 不同目标）。
  String get key => '${account.id}:$slot';
}

/// 引擎执行事件的**纯数据**（无 IO，DEV.md §3.1）。
///
/// 原来住在 `engine/events.dart`（那里还留 `EngineEvents` 总线并 re-export 本文件）。
/// 下移到 `domain/` 的理由：它们是**描述执行进度的纯类型**，被 UI
/// （`ui/pages/batch_page.dart`）与 services（`services/run_trace.dart`）共同读取；
/// 放最底层后，UI 才不必 import `engine/`。
library;

/// 执行阶段（UI 用）。
enum RunPhase {
  /// 整次「一键日常」开始。
  runStart,

  /// 一个方案开始（同一方案首次进入）。
  planStart,

  /// 一个步骤开始（真正要发包的那一步）。
  stepStart,

  /// 一个步骤结束（跑完 / 跳过 / 失败都算）。
  stepFinish,

  /// 单个账号结束（含连不上的失败）。
  accountFinish,

  /// 整次结束。
  runFinish,
}

/// 引擎发给 UI 的一条进度事件。
///
/// 除阶段外带上**定位与结果**（账号/档/方案/第几步/标题/成败），UI 据此
/// 在「日常」与「一键」的任务框里点亮「运行中 / 已完成 / 失败」。
class EngineEvent {
  const EngineEvent(
    this.phase, {
    this.accountId = '',
    this.slot = 0,
    this.planId = '',
    this.planName = '',
    this.stepIndex = -1,
    this.stepCount = 0,
    this.title = '',
    this.ok = true,
    this.skipped = false,
    this.stopped = false,
    this.message = '',
  });

  final RunPhase phase;

  /// 定位（`planStart` / `stepStart` / `stepFinish` 带）。
  final String accountId;
  final int slot;
  final String planId;
  final String planName;

  /// 第几步（0 基；`-1` = 不带）+ 方案总步数。
  final int stepIndex;
  final int stepCount;

  /// 任务标题（`stepStart` / `stepFinish` 带）。
  final String title;

  /// 该步结果（`stepFinish` 带）：`skipped` = 不可执行跳过（视为成功）。
  final bool ok;
  final bool skipped;

  /// `stepFinish` / `accountFinish` 带：**这一趟是被用户停止收掉的**。
  ///
  /// 与 [ok] 无关 —— 停止不是失败（已跑完的那一轮照样成功），只是后面不再开始；
  /// UI 据此把方案头写成「已停止 · 完成 2/3」而不是「已完成」。
  final bool stopped;
  final String message;
}

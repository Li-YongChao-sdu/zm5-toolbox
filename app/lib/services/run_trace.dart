import 'package:flutter/foundation.dart';

import '../core/clock.dart';
import '../engine/events.dart';

/// 单步状态（任务框里点亮用）。
enum StepStatus { pending, running, done, failed, skipped }

/// 一个「方案」（账号 · 档 · 方案）**最近一次**执行的进度。
class PlanTrace {
  PlanTrace({
    required this.accountId,
    required this.slot,
    required this.planId,
    required this.planName,
    required this.stepCount,
    this.at,
  });

  final String accountId;
  final int slot;
  final String planId;
  final String planName;

  /// 方案总步数。执行开始后用户仍可增删步骤，所以这里要跟着方案长度更新
  /// （[syncLength] / [removeAt] / [clearAll]），不能把开跑那一刻的数字钉死。
  int stepCount;

  /// 第几步在跑（-1 = 没在跑）+ 它的标题。
  int currentIndex = -1;
  String currentTitle = '';

  /// 每步状态（0 基下标；缺省 = pending）。
  final Map<int, StepStatus> steps = <int, StepStatus>{};

  /// 本方案是否已收尾 + 是否连不上（aborted）+ 是否被用户停止。
  bool finished = false;
  bool aborted = false;
  bool stopped = false;
  String error = '';

  /// 最近一次活动的时刻（UI 标「上次 X:XX」，避免把旧结果显示成本次）。
  DateTime? at;

  StepStatus statusOf(int index) => steps[index] ?? StepStatus.pending;

  /// 拖拽排序时同步移动逐位置状态（与方案步骤的 removeAt/insert 同语义）。
  ///
  /// 状态按**位置下标**存，步骤移动后若不跟着走，新拖到该位置的任务会读到
  /// 上一个任务留下的红色。pending 不占键，重排后按新位置重建。
  void reorder(int oldIndex, int newIndex, {int? length}) {
    if (oldIndex == newIndex) return;
    final maxIndex = steps.keys.isEmpty
        ? -1
        : steps.keys.reduce((a, b) => a > b ? a : b);
    // 列表长度优先用调用方给的**当前**方案步数：执行开始后增删过步骤，
    // 旧的 stepCount 会偏小 → `removeAt(oldIndex)` 直接 RangeError
    // （用户 2026-11-11 日志里的未捕获异常）。
    final len = length ?? (stepCount > maxIndex ? stepCount : maxIndex + 1);
    if (len <= 0) return;
    // 越界一律 no-op：拖拽回调偶尔会给出方案已经删掉的下标，不能让它炸到 UI 层。
    if (oldIndex < 0 || oldIndex >= len) return;
    if (newIndex < 0 || newIndex >= len) return;
    stepCount = len;
    final list = <StepStatus>[
      for (var i = 0; i < len; i++) steps[i] ?? StepStatus.pending,
    ];
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);
    steps
      ..clear()
      ..addEntries(<MapEntry<int, StepStatus>>[
        for (var i = 0; i < list.length; i++)
          if (list[i] != StepStatus.pending) MapEntry<int, StepStatus>(i, list[i]),
      ]);

    // 当前在跑的位置按同一映射换算；映射后越界则重置为无。
    if (currentIndex >= 0) {
      int mapped;
      if (currentIndex == oldIndex) {
        mapped = newIndex;
      } else {
        var mid = currentIndex > oldIndex ? currentIndex - 1 : currentIndex;
        if (mid >= newIndex) mid += 1;
        mapped = mid;
      }
      if (mapped < 0 || mapped >= list.length) {
        currentIndex = -1;
        currentTitle = '';
      } else {
        currentIndex = mapped;
      }
    }
  }

  /// 方案步骤数变了（末尾增删 / 套用模板）→ 同步进度长度，丢掉越界位置的状态。
  void syncLength(int length) {
    final n = length < 0 ? 0 : length;
    stepCount = n;
    steps.removeWhere((i, _) => i >= n);
    if (currentIndex >= n) {
      currentIndex = -1;
      currentTitle = '';
    }
  }

  /// 删掉方案第 [index] 步：状态整体左移，和 `plan.steps.removeAt` 同语义。
  void removeAt(int index) {
    if (index < 0) return;
    final next = <int, StepStatus>{};
    steps.forEach((i, s) {
      if (i < index) {
        next[i] = s;
      } else if (i > index) {
        next[i - 1] = s;
      }
    });
    steps
      ..clear()
      ..addAll(next);
    if (stepCount > 0) stepCount--;
    if (currentIndex == index) {
      currentIndex = -1;
      currentTitle = '';
    } else if (currentIndex > index) {
      currentIndex--;
    }
  }

  /// 方案清空：进度也归零。
  void clearAll() {
    stepCount = 0;
    steps.clear();
    currentIndex = -1;
    currentTitle = '';
  }

  int get doneCount => steps.values
      .where((s) => s == StepStatus.done || s == StepStatus.skipped)
      .length;
  int get failCount => steps.values.where((s) => s == StepStatus.failed).length;

  /// `HH:mm`（没有时间 = 空）。
  String get timeLabel => at == null
      ? ''
      : '${at!.hour.toString().padLeft(2, '0')}:'
            '${at!.minute.toString().padLeft(2, '0')}';

  /// 头部进度文案：`运行中 2/5 · 联盟贡献` / `已完成 5/5` / `已停止 · 完成 2/5` / `连接失败`。
  String get summary {
    if (aborted) return error.isEmpty ? '连接失败' : '连接失败：$error';
    if (!finished) {
      return currentIndex < 0
          ? '运行中'
          : '运行中 $doneCount/$stepCount · $currentTitle';
    }
    // 停止不是失败：先报「已停止 · 完成 2/3」，剩下的没开始。
    if (stopped) return '已停止 · 完成 $doneCount/$stepCount';
    if (failCount > 0) return '已完成 $doneCount/$stepCount · $failCount 项失败';
    return '已完成 $doneCount/$stepCount';
  }
}

/// 逐方案 / 逐步骤执行进度（UI 订阅它点亮任务框）。
///
/// 由 `RunService` 订阅 `EngineEvents` 喂养；本身只是 `ChangeNotifier`，
/// 页面用 `ListenableBuilder` 监听即可。
///
/// **按方案保留最近一次结果**：一次执行只重置**参与本次的方案**，不整体清空 ——
/// 「日常」单跑一个方案不会把「一键」里其它账号/方案的结果抹掉（用户反馈缺陷）。
class RunTrace extends ChangeNotifier {
  RunTrace({this.clock = const SystemClock()});

  /// 时间源：测试注入 [FakeClock] 后，`PlanTrace.at` / `timeLabel` 可断言。
  final Clock clock;

  final Map<String, PlanTrace> _plans = <String, PlanTrace>{};

  /// 本次执行涉及的方案 key（`runFinish` 只收尾这些）。
  final Set<String> _currentRun = <String>{};

  /// 本次执行是否还在进行。
  bool running = false;

  static String keyOf(String accountId, int slot, String planId) =>
      '$accountId|$slot|$planId';

  /// 某「账号 · 档 · 方案」的最近一次进度（没有 = null）。
  PlanTrace? planOf(String accountId, int slot, String planId) =>
      _plans[keyOf(accountId, slot, planId)];

  /// 某「账号 · 档」下所有方案的进度（一键页分组头用）。
  List<PlanTrace> plansOfSlot(String accountId, int slot) => _plans.values
      .where((p) => p.accountId == accountId && p.slot == slot)
      .toList(growable: false);

  /// 某账号该方案的进度长度同步（加步 / 套用模板时用；方案 id 全局唯一，
  /// 调用方拿不到档号也能命中）。
  void syncPlanLength(String accountId, String planId, int length) {
    for (final p in _plans.values) {
      if (p.accountId == accountId && p.planId == planId) p.syncLength(length);
    }
  }

  /// 某账号该方案的进度归零（清空清单时用）。
  void clearPlan(String accountId, String planId) {
    for (final p in _plans.values) {
      if (p.accountId == accountId && p.planId == planId) p.clearAll();
    }
  }

  /// 全部清空（应用退出 / 手动清）。
  void reset() {
    _plans.clear();
    _currentRun.clear();
    running = false;
    notifyListeners();
  }

  /// **强制通知订阅者重画**（不改任何状态）。
  ///
  /// 心跳（在线任务进度随时间推进）/ 回包变更时由 `RunService` 调用 —— 页面按
  /// **实时镜像**重算六面，与引擎侧同源（单一 Listenable，不新增第二个）。
  void ping() => notifyListeners();

  void onEvent(EngineEvent e) {
    final now = clock.now();
    switch (e.phase) {
      case RunPhase.runStart:
        // 不清空历史：只标记「本次执行开始」。
        running = true;
        _currentRun.clear();
      case RunPhase.planStart:
        final k = keyOf(e.accountId, e.slot, e.planId);
        _currentRun.add(k);
        _plans[k] = PlanTrace(
          accountId: e.accountId,
          slot: e.slot,
          planId: e.planId,
          planName: e.planName,
          stepCount: e.stepCount,
          at: now,
        );
      case RunPhase.stepStart:
        final p = _plans[keyOf(e.accountId, e.slot, e.planId)];
        if (p != null) {
          p.currentIndex = e.stepIndex;
          p.currentTitle = e.title;
          p.steps[e.stepIndex] = StepStatus.running;
          p.at = now;
        }
      case RunPhase.stepFinish:
        final p = _plans[keyOf(e.accountId, e.slot, e.planId)];
        if (p != null) {
          p.steps[e.stepIndex] = e.skipped
              ? StepStatus.skipped
              : (e.ok ? StepStatus.done : StepStatus.failed);
          if (p.currentIndex == e.stepIndex) {
            p.currentIndex = -1;
            p.currentTitle = '';
          }
          p.at = now;
        }
      case RunPhase.accountFinish:
        final p = _plans[keyOf(e.accountId, e.slot, e.planId)];
        if (p != null) {
          p.finished = true;
          p.stopped = e.stopped;
          p.currentIndex = -1;
          p.currentTitle = '';
          p.at = now;
          if (!e.ok && p.steps.isEmpty) {
            p.aborted = true;
            p.error = e.message;
          }
        }
      case RunPhase.runFinish:
        running = false;
        // 只收尾**本次跑过**的方案（被手动停止 / 熔断漏掉收尾的）。
        for (final k in _currentRun) {
          final p = _plans[k];
          if (p != null && !p.finished) {
            p.finished = true;
            p.currentIndex = -1;
            p.currentTitle = '';
            p.at = now;
          }
        }
    }
    notifyListeners();
  }
}

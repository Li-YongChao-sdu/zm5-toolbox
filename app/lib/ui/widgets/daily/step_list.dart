import 'package:flutter/material.dart';

import '../../../bootstrap.dart';
import '../../../domain/account.dart';
import '../../../domain/plan.dart';
import '../../../services/run_trace.dart';
import '../../../services/task_catalog.dart';
import '../../../services/template_catalog.dart';
import '../../../tasks/registry.dart';
import '../../../tasks/task.dart';
import 'step_row.dart';

/// 中栏方案里的**步骤清单**：`ReorderableListView`（拖拽排序）+ 一行行 [DailyStepRow]。
///
/// 原 `daily_page._stepList` / `_stepCompleted`；搬出来只挪位置 —— 拖拽 key 机制
/// （`buildDefaultDragHandles: false` + 行首手柄 + `ValueKey('$i-类型')`）、危险判定、
/// 执行状态、「已完成」判定、参数 / 移除动作口径一律不变。
///
/// 依赖（引擎 / 运行时 / 上下文）与动作回调**全部由调用方显式传入** —— 本控件不再
/// 读页面状态、也不弹框（弹参数配置走 `onOpenParamDialog` 上抛）。
class DailyStepList extends StatefulWidget {
  const DailyStepList({
    super.key,
    required this.account,
    required this.slot,
    required this.plan,
    required this.engine,
    required this.runtime,
    required this.revision,
    required this.contextForStep,
    required this.onReorder,
    required this.onRemoveStep,
    required this.onOpenParamDialog,
  });

  final Account account;
  final SlotInfo slot;
  final SlotPlan plan;

  /// 可执行性引擎（「已完成」判定 / 标题覆写用）。
  final ExecutabilityEngine engine;

  /// 运行时（危险路由表 + 本次执行进度都在它上面）。
  final AppRuntime runtime;

  /// 状态修订号（`stateRevisionProvider`：存档镜像 | 活动配置 | 签到记录）。
  /// 变了 = 四态可能变，整份行缓存作废重算（拖动排序时它不变 → 全命中）。
  final String revision;

  /// 按**这一步**的参数生成可执行性上下文（外层按「当前账号 · 当前存档」构造）。
  ///
  /// 方案清单里的每一步要用**自己落盘的参数**判（刷图选的关 / 镇妖塔层数 /
  /// 幻兽喂养选的宠 / 活动 boss 的噩梦开关…）；同一份结果同时给标题覆写与「已完成」。
  final DailyContext Function(Map<String, Object?> stepParams) contextForStep;

  /// 拖动排序：把第 [oldIndex] 步移到 [newIndex]。
  final void Function(int oldIndex, int newIndex) onReorder;

  /// 移除某一步。
  final ValueChanged<int> onRemoveStep;

  /// 打开某一步的「参数配置」。
  final ValueChanged<int> onOpenParamDialog;

  @override
  State<DailyStepList> createState() => _DailyStepListState();
}

/// 一步解析出来的**行视图**：标题 / 危险 / 已完成 / 任务信息。
///
/// 为什么缓存：拖动排序时 `ReorderableListView` 每帧重建所有可见行，而
/// 「`paramsFor` 展开 + 引擎判定」对刷图任务是整张关卡表加全套规则（用户
/// 2026-11-10 报的拖动卡顿）。拖动只改顺序 —— 步骤、参数、存档、修订号全不变，
/// 所以按步骤缓存，每帧只剩查表 + 现读执行状态（本来就很便宜）。
class _StepView {
  const _StepView({
    required this.params,
    required this.ctx,
    required this.revision,
    required this.info,
    required this.title,
    required this.danger,
    required this.completed,
  });

  /// 失效判据（三件套）：参数 map 换实例（编辑过）/ 上下文换实例（存档变）/
  /// 修订号变（活动配置、签到记录等）→ 重算。
  final Map<String, Object?> params;
  final DailyContext ctx;
  final String revision;

  final TaskInfo? info;
  final String title;
  final bool danger;
  final bool completed;
}

class _DailyStepListState extends State<DailyStepList> {
  /// 步骤 → 行视图。键用 [PlanStep] 本身：排序 / 状态刷新都是同一批实例，
  /// 只有改参数（换新 map）、换档、换方案才产生新实例。
  final Map<PlanStep, _StepView> _views = <PlanStep, _StepView>{};

  @override
  void didUpdateWidget(covariant DailyStepList old) {
    super.didUpdateWidget(old);
    // 换方案 / 删步骤后，清掉已经不在清单里的行缓存，别越攒越多。
    if (!identical(old.plan, widget.plan)) {
      final alive = widget.plan.steps.toSet();
      _views.removeWhere((step, _) => !alive.contains(step));
    }
  }

  _StepView _viewOf(PlanStep step) {
    final ctx = widget.contextForStep(step.params);
    final hit = _views[step];
    if (hit != null &&
        identical(hit.params, step.params) &&
        identical(hit.ctx, ctx) &&
        hit.revision == widget.revision) {
      return hit;
    }
    final base = buildTask(step.taskType)?.info;
    final info = base == null ? null : resolveTaskInfo(base, ctx);
    // 每步**只判一次**：同一份结果既给标题覆写（职业变体名，如「斗战胜佛」），
    // 也给下面的「已完成」。
    final stepInfo = getDailyTaskInfo(step.taskType);
    final eval = stepInfo == null ? null : widget.engine.evaluate(stepInfo, ctx);
    final view = _StepView(
      params: step.params,
      ctx: ctx,
      revision: widget.revision,
      info: info,
      title: eval?.titleOverride ?? info?.title ?? '未知任务 ${step.taskType}',
      danger:
          info != null &&
          info.routes.any(
            (r) =>
                widget.runtime.guard.spendTicket.contains(r) ||
                widget.runtime.guard.irreversible.contains(r),
          ),
      // 取不到任务信息 = 未完成（与原来的口径一致）。
      completed: eval?.completed ?? false,
    );
    _views[step] = view;
    return view;
  }

  @override
  Widget build(BuildContext context) {
    final steps = widget.plan.steps;
    return ReorderableListView.builder(
      // 关掉列表自带的「≡」拖拽把手（桌面端会以 trailing 叠加，压到「移除」上）；
      // 排序用行首自带的 ⠿ 手柄（ReorderableDragStartListener）。
      buildDefaultDragHandles: false,
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: steps.length,
      onReorderItem: widget.onReorder,
      itemBuilder: (context, i) {
        final step = steps[i];
        final view = _viewOf(step);
        // 执行进度（在跑 / 跑完）现读：它在 trace 上，不进缓存。
        final status =
            widget.runtime.runs.trace
                .planOf(widget.account.id, widget.slot.index, widget.plan.id)
                ?.statusOf(i) ??
            StepStatus.pending;
        return DailyStepRow(
          // 用步骤对象本身做 key：拖拽时行状态跟着走，不用「下标+类型」这种
          // 会随位置变化的 key。
          key: ObjectKey(step),
          index: i,
          step: step,
          title: view.title,
          danger: view.danger,
          status: status,
          completed: view.completed,
          info: view.info,
          onParams: () => widget.onOpenParamDialog(i),
          onRemove: () => widget.onRemoveStep(i),
        );
      },
    );
  }
}

/// 解析**上下文相关参数**（`paramsFor`）：把 [TaskInfo] 按当前上下文展开成可用的
/// [TaskInfo]（无 `paramsFor` 钩子时原样返回）。
///
/// 原 `daily_page._resolveTaskInfo`；搬出来只挪位置 —— 展开后连 `summarize` 钩子
/// 都保留（刷图靠它压短 chip），`routes` / 分类 / 活动信息也不丢。页面侧调参数弹窗
/// 时同样用它（同一份口径，不再各写一份）。
///
/// [defaultsFor] 非空 = **新增任务**路径：按（分类, 关卡）把「当前启用的默认值模板」
/// 套到 schema 的 `def` 上（`resolveTaskInfo` 之后再套，刷图随 `mid` 走）。编辑已落盘
/// 步骤时不传它，已存参数优先。
TaskInfo resolveTaskInfo(
  TaskInfo info,
  DailyContext ctx, {
  Map<String, Object?> Function(String categoryKey, String levelKey)? defaultsFor,
}) {
  final resolved = _resolveParams(info, ctx);
  if (defaultsFor == null) return resolved;
  return applyTemplateDefaultsToTaskInfo(resolved, ctx, defaultsFor);
}

TaskInfo _resolveParams(TaskInfo info, DailyContext ctx) {
  final pf = info.paramsFor;
  if (pf == null) return info;
  return TaskInfo(
    type: info.type,
    title: info.title,
    description: info.description,
    group: info.group,
    sub: info.sub,
    routes: info.routes,
    params: pf(ctx),
    paramsFor: pf,
    dungeonConfigFor: info.dungeonConfigFor,
    functionOpenName: info.functionOpenName,
    isActivity: info.isActivity,
    activityId: info.activityId,
    bagRewards: info.bagRewards,
    paramRisks: info.paramRisks,
    // 上下文相关参数展开后，自定义摘要钩子 / 后台能力不能丢。
    summarize: info.summarize,
    statusCopy: info.statusCopy,
    background: info.background,
    // 后台开关的默认位置也不能丢 —— 丢了回落 true，药园的后台默认就被打开。
    backgroundDefault: info.backgroundDefault,
    isFinished: info.isFinished,
  );
}

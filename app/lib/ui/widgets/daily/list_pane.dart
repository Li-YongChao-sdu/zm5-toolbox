import 'package:flutter/material.dart';

import '../../../bootstrap.dart';
import '../../../domain/account.dart';
import '../../../domain/plan.dart';
import '../../../domain/run.dart' show RunButtonFace;
import '../../../services/task_catalog.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../zm5_dropdown.dart';
import '../zm5_icon_button.dart';
import 'step_list.dart';

/// 中栏：**当前方案的清单** —— 单行表头（方案下拉[切方案，每个 item 行尾挂
/// 重命名 / 删除] + 增加方案 + 图标 + 右侧高频动作组：保存模板 / 追加模板 /
/// 清空 / 定时 / 运行本方案）+ [DailyStepList]。
///
/// 每条步骤行尾自带【重命名】【删除】图标（见 [DailyStepRow]）。
///
/// 原 `daily_page._listPane` / `_planProgress` / `_miniAction`；搬出来只挪位置 ——
/// 表头布局、方案下拉项、按钮可用性（清单空 / 无角色时置灰）、进度色彩与文案一律不变。
///
/// 需要 `context` 的弹框（新建 / 重命名 / 删除 / 清空确认 / 参数配置）都**留在页面**，
/// 由回调上抛；写状态的动作（排序 / 移除）也走回调，本控件只渲染。
class DailyListPane extends StatelessWidget {
  const DailyListPane({
    super.key,
    required this.account,
    required this.slot,
    required this.plan,
    required this.engine,
    required this.runtime,
    required this.revision,
    required this.contextForStep,
    required this.onSelectPlan,
    required this.onNewPlan,
    required this.onRenamePlan,
    required this.onDeletePlan,
    required this.onSchedulePlan,
    required this.onRunPlan,
    required this.onClearPlan,
    required this.onSaveAsTemplate,
    required this.onAppendTemplate,
    required this.onReorder,
    required this.onRemoveStep,
    required this.onOpenParamDialog,
  });

  final Account account;
  final SlotInfo slot;
  final SlotPlan plan;
  final ExecutabilityEngine engine;
  final AppRuntime runtime;

  /// 状态修订号（`stateRevisionProvider`），透传给步骤清单做行缓存的失效判据。
  final String revision;

  /// 按**各步骤自己的参数**生成可执行性上下文（外层按「当前账号 · 当前存档」构造）。
  ///
  /// 方案清单读的是**落盘的这一份**：某一步配了什么，就按什么判。
  final DailyContext Function(Map<String, Object?> stepParams) contextForStep;

  /// 切换当前方案（下拉 `onChanged`）。
  final ValueChanged<String> onSelectPlan;
  final VoidCallback onNewPlan;

  /// 重命名 / 删除**指定的方案** —— 来自方案下拉每个 item 行尾的
  /// 【重命名】【删除】图标（用户 2026-10-31：不用先选中、在菜单里直接管）。
  final void Function(SlotPlan plan) onRenamePlan;
  final void Function(SlotPlan plan) onDeletePlan;
  final VoidCallback onSchedulePlan;
  final VoidCallback onRunPlan;
  final VoidCallback onClearPlan;

  /// 把当前方案保存成「方案模板」。
  final VoidCallback onSaveAsTemplate;

  /// 把方案模板里的任务**追加**到当前方案。
  final VoidCallback onAppendTemplate;
  final void Function(int oldIndex, int newIndex) onReorder;
  final ValueChanged<int> onRemoveStep;
  final ValueChanged<int> onOpenParamDialog;

  @override
  Widget build(BuildContext context) {
    final steps = plan.steps;
    // 方案头的执行按钮：**这一个方案**在跑 → ⏹ 红；别的方案/后台在跑 → ▶ 灰。
    // 四态的唯一来源（`domain/run.dart::RunControl`），不在这里另写 if。
    final control = runtime.runs.control;
    final face = control.faceOf(planId: plan.id);
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: LayoutBuilder(
              builder: (ctx, c) {
                // 单行表头（与右栏 tab 等高、内容起始线对齐）。
                // 两层分组：左组（方案下拉 + 新建）占剩余空间，右组（五个动作 + 进度）固定、
                // 右对齐。原来强制 `width: 520` 会把右侧动作推到屏幕外；后又试过
                // `ConstrainedBox(minWidth)` + `spaceBetween`，但 `Zm5Select(maxWidth:180)`
                // 始终占 180 宽、总宽超左栏又会触发整行横滚把「运行」推出视口。
                // 现改为：外层普通 Row（受父级宽度约束、有界）→ `Expanded` 左组 + 固定右组；
                // **右组不参与缩放/滚动**，永远钉在最右、可见；左栏太窄放不下下拉+新建时，
                // 只让左组内部横滚，绝不挤右边的执行按钮。
                return Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Zm5Select<String>(
                              key: const ValueKey<String>('plan-selector'),
                              bordered: false,
                              minWidth: 80,
                              maxWidth: 180,
                              value: plan.id,
                              items: [
                                for (final p in slot.plans) Zm5Option(p.id, p.name),
                              ],
                              onChanged: onSelectPlan,
                              // 每个 item 行尾挂【重命名】【删除】图标（用户 2026-10-31：
                              // 弹出菜单里直接管方案，不用先选中）。触发框宽度不变，
                              // 弹出菜单按图标数自动加宽（见 `Zm5Select.itemActions`）。
                              itemActions: [
                                for (final p in slot.plans) ...[
                                  Zm5ItemAction<String>(
                                    p.id,
                                    Zm5Icons.rename,
                                    '重命名方案',
                                    () => onRenamePlan(p),
                                  ),
                                  Zm5ItemAction<String>(
                                    p.id,
                                    Icons.delete_outline,
                                    '删除方案',
                                    () => onDeletePlan(p),
                                    danger: true,
                                  ),
                                ],
                              ],
                            ),
                            // 增加方案：顶栏 + 图标（用户明确要求）。
                            _miniAction(
                              key: const ValueKey<String>('plan-new'),
                              icon: Icons.add,
                              tooltip: '新建方案',
                              onTap: onNewPlan,
                            ),
                          ],
                        ),
                      ),
                    ),
                    // 右组：五个高频动作右对齐（保存模板 / 追加模板 / 清空 / 定时 / 运行）
                    // + 执行进度。固定宽度 → 始终在可视区最右，窄窗也不会被遮。
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _miniAction(
                          key: const ValueKey<String>('plan-save-template'),
                          icon: Icons.dashboard_customize_outlined,
                          tooltip: '保存为方案模板',
                          onTap: steps.isEmpty ? null : onSaveAsTemplate,
                        ),
                        _miniAction(
                          key: const ValueKey<String>('plan-append-template'),
                          icon: Icons.playlist_add,
                          tooltip: '从方案模板追加',
                          onTap: onAppendTemplate,
                        ),
                        // 清空清单：扫帚小图标按钮（与「删除方案」的垃圾桶区分），
                        // 清单为空时置灰。
                        _miniAction(
                          key: const ValueKey<String>('plan-clear'),
                          icon: Icons.delete_sweep_outlined,
                          tooltip: '清空清单',
                          onTap: steps.isEmpty ? null : onClearPlan,
                        ),
                        _miniAction(
                          icon: plan.schedule?.enabled == true
                              ? Icons.schedule
                              : Icons.schedule_outlined,
                          tooltip: plan.schedule?.enabled == true
                              ? '方案定时已启用'
                              : '设置方案定时',
                          color: plan.schedule?.enabled == true
                              ? context.zc.info
                              : null,
                          onTap: onSchedulePlan,
                        ),
                        // 运行 / 停止（同一枚按钮换脸）：本方案跑起来后 ▶ 原地变 ⏹，
                        // 其余情况一律置灰并写清原因（UI-STYLE §4）。
                        _miniAction(
                          key: const ValueKey<String>('plan-run'),
                          icon: (face == RunButtonFace.stop ||
                                  face == RunButtonFace.stopping)
                              ? Icons.stop
                              : Icons.play_arrow,
                          tooltip: switch (face) {
                            RunButtonFace.run => '运行本方案',
                            RunButtonFace.stop => control.stopTooltip,
                            RunButtonFace.stopping => '正在停止…',
                            RunButtonFace.disabled => steps.isEmpty ||
                                    slot.status == 0
                                ? '还没有选中存档'
                                : control.disabledTooltip,
                          },
                          color: face == RunButtonFace.stop
                              ? context.zc.danger
                              : null,
                          onTap: switch (face) {
                            RunButtonFace.run => steps.isEmpty ||
                                    slot.status == 0
                                ? null
                                : onRunPlan,
                            RunButtonFace.stop => runtime.runs.stop,
                            RunButtonFace.stopping ||
                            RunButtonFace.disabled =>
                              null,
                          },
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: steps.isEmpty
                ? const EmptyState(message: '清单是空的', icon: Icons.playlist_add)
                : DailyStepList(
                    account: account,
                    slot: slot,
                    plan: plan,
                    engine: engine,
                    runtime: runtime,
                    revision: revision,
                    contextForStep: contextForStep,
                    onReorder: onReorder,
                    onRemoveStep: onRemoveStep,
                    onOpenParamDialog: onOpenParamDialog,
                  ),
          ),
        ],
      ),
    );
  }

  /// 表头里的紧凑小图标按钮（新建/删除方案）—— 走共用的 `zm5IconButton`。
  Widget _miniAction({
    Key? key,
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
    Color? color,
  }) => zm5IconButton(
    key: key,
    tooltip: tooltip,
    icon: icon,
    size: 16,
    color: color,
    onPressed: onTap,
  );
}

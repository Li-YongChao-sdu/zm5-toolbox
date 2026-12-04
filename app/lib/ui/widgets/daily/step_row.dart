import 'package:flutter/material.dart';

import '../../../domain/plan.dart';
import '../../../services/run_trace.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../step_status.dart';
import '../tag.dart';
import '../zm5_icon_button.dart';
import 'plan_summary.dart';
import 'status_chip.dart';

/// 方案步骤行**不显示「参数配置」入口**的任务类型（参数照旧生效，只是不给入口）。
///
/// 星斗幻境的时长 / 间隔是随模板走的内部细节，用户 2026-11-11 要求方案里不再给
/// 设置按钮；任务本身的 [TaskInfo.paramsFor] 保留，执行仍按默认值跑。
const Set<String> kStepSettingsHiddenTypes = <String>{'star_maze'};

/// 方案清单里的一行步骤：拖拽手柄 + 序号 + 标题（危险 / 已完成标记 + 配置摘要）
/// + 执行状态 + 「参数配置 / 移除」图标动作。
///
/// 原 `daily_page._stepList` 的 itemBuilder；搬出来只挪位置 —— 全部判定（危险路由、
/// 执行状态、"已完成"标记、摘要文案）都在外层算好，本控件只负责渲染。
class DailyStepRow extends StatelessWidget {
  const DailyStepRow({
    super.key,
    required this.index,
    required this.step,
    required this.title,
    required this.danger,
    required this.status,
    required this.completed,
    required this.info,
    required this.onParams,
    required this.onRemove,
  });

  /// 在方案里的下标（0 起）。
  final int index;

  /// 这一步。
  final PlanStep step;

  /// 已解析好的标题（规则覆写 / 任务名 / 兜底）。
  final String title;

  /// 这一步会扣点券或做了撤不回来。
  final bool danger;

  /// 本次执行状态。
  final StepStatus status;

  /// 该步任务是否已被判定为「今日完成」。
  final bool completed;

  /// 已解析的任务信息（无配置项的任务可能为 null）。
  final TaskInfo? info;

  /// 「参数配置」点击。
  final VoidCallback onParams;

  /// 「移除」点击。
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final tinfo = info;
    // 有参数，或者任务本身支持候领/循环，都要能打开配置弹窗：
    // 后者可能一个参数都没有，但「没跑完时自动继续」开关仍要能改。
    final canConfigure =
        tinfo != null &&
        !kStepSettingsHiddenTypes.contains(tinfo.type) &&
        (tinfo.params.isNotEmpty ||
            tinfo.background != TaskBackgroundMode.none);
    // `ReorderableListView` 要求每项自带 key（由外层传 `ValueKey('$index-类型')`）。
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: SizedBox(
        height: 36,
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: index,
              child: Icon(
                Icons.drag_indicator,
                size: 16,
                color: context.zc.muted,
              ),
            ),
            const SizedBox(width: Gaps.sm),
            SizedBox(
              width: 22,
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  fontSize: Zm5Text.caption,
                  color: context.zc.muted,
                ),
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: Zm5Text.body,
                        color: status == StepStatus.failed
                            ? context.zc.danger
                            : null,
                      ),
                    ),
                  ),
                  if (danger) ...[
                    const SizedBox(width: Gaps.xs),
                    Tooltip(
                      message:
                          '这一步会扣点券或做了撤不回来的事，'
                          '跑之前会先问你一次',
                      child: Icon(
                        Icons.warning_amber,
                        size: 14,
                        color: context.zc.danger,
                      ),
                    ),
                  ],
                  if (completed) ...[
                    const SizedBox(width: 6),
                    const CompletedChip(),
                  ],
                  const SizedBox(width: 6),
                  Flexible(
                    child: _summaryChip(
                      info: tinfo,
                      params: step.params,
                      index: index,
                      canConfigure: canConfigure,
                      onParams: onParams,
                    ),
                  ),
                ],
              ),
            ),
            // 执行状态（已完成 / 运行中 / 失败 / 跳过）。
            const SizedBox(width: 6),
            StepStatusIcon(status, size: 15),
            if (stepStatusLabel(status).isNotEmpty) ...[
              const SizedBox(width: Gaps.xs),
              Text(
                stepStatusLabel(status),
                style: TextStyle(
                  fontSize: Zm5Text.micro,
                  color: stepStatusColor(context, status),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(width: Gaps.iconGroup),
            // 行内两个图标动作：任务配置（有参数或支持候领/循环才显示）+ 移除。
            // 并排图标按钮之间统一留 `Gaps.iconGroup`（用户：按钮离太近）。
            // 排序用左侧拖拽手柄（ReorderableDragStartListener）。
            if (canConfigure) ...[
              zm5IconButton(
                key: ValueKey<String>('plan-step-params-$index'),
                tooltip: tinfo.params.isEmpty ? '任务配置' : '参数配置',
                icon: Zm5Icons.settings,
                onPressed: onParams,
              ),
              const SizedBox(width: Gaps.iconGroup),
            ],
            zm5IconButton(
              key: ValueKey<String>('plan-step-remove-$index'),
              tooltip: '移除',
              icon: Icons.remove_circle_outline,
              color: context.zc.danger,
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

/// 方案步骤的「配置摘要」小标签（默认 / 灵魂 / 3 次 · 45 秒 / 高级）。
///
/// 有参数的任务**点这颗 chip = 打开参数配置**（和行尾的 `tune` 图标同一个动作）；
/// 摘要文案本身由纯函数 [planStepSummary] 生成（最多 3 个 token）。
Widget _summaryChip({
  required TaskInfo? info,
  required Map<String, Object?> params,
  required int index,
  required bool canConfigure,
  required VoidCallback onParams,
}) {
  final chip = Zm5Tag(planStepSummary(info, params));
  if (!canConfigure) return chip;
  return Tooltip(
    message: '点开任务配置',
    child: InkWell(
      key: ValueKey<String>('plan-step-summary-$index'),
      borderRadius: BorderRadius.circular(Radii.chip),
      onTap: onParams,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: chip,
      ),
    ),
  );
}

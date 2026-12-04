import 'package:flutter/material.dart';

import '../../../domain/run.dart' show RunButtonFace, RunControl;
import '../../../services/arena_season_reward.dart';
import '../../../tasks/task.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../hint_icon.dart';
import '../zm5_icon_button.dart';
import 'arena_season_reward_button.dart';
import 'status_chip.dart';

/// 任务表里「任务」列的 flex（与 [task_list.dart] 的表头对齐用）。
const int kTaskTitleFlex = 6;

/// 任务表里「状态」列的 flex（与表头对齐用）。
const int kTaskStatusFlex = 5;

/// 任务表里「操作」列的**固定宽度**：最多 3 个 26 见方的图标按钮 + 两个
/// [Gaps.iconGroup] 间距。行与表头都按它留位，列才对齐。
const double kTaskOpsWidth = 26 * 3 + Gaps.iconGroup * 2;

/// 任务表里的一行（**与关卡表同视觉**）：左 3px 竖条 + 任务名（+问号说明）+
/// 状态芯片 + 操作（ⓘ 详情 / 加入方案 / 运行）。
///
/// 左竖条取**状态色**（与芯片同源），一眼看出这一行是能做 / 做完 / 做不了。
class DailyTaskRow extends StatelessWidget {
  const DailyTaskRow({
    super.key,
    required this.info,
    required this.eval,
    required this.canRun,
    this.control = RunControl.idle,
    required this.onAdd,
    required this.onRun,
    this.onStop,
    required this.onDetail,
  });

  final DailyTaskInfo info;

  /// 该任务的可执行性判定（`executabilityEngineProvider` 现算后传入）。
  final ExecutabilityResult eval;

  /// 是否选中了有存档的档（= 原来 `slot != null && slot.status != 0`）。
  final bool canRun;

  /// 「执行按钮此刻该长什么样」（`RunService.control`；四态的唯一来源）。
  final RunControl control;

  /// 「加入方案」点击。
  final VoidCallback onAdd;

  /// 「运行」点击（仅在可执行时被调用）。
  final VoidCallback onRun;

  /// 「停止」点击（本次执行正是这个任务时，▶ 变 ⏹）。
  final VoidCallback? onStop;

  /// ⓘ 详情点击：接收按钮 context（用来定位浮层）+ 详情。
  final void Function(BuildContext buttonContext, TaskDetail detail) onDetail;

  @override
  Widget build(BuildContext context) {
    final zc = context.zc;
    // 四态统一读 `eval.state`（引擎给的机器可读身份）：左竖条与芯片同一个来源，
    // 不会再出现「竖条黄、文案红」。
    final state = eval.state;
    final completed = state == ExecState.completed;
    final executable = state == ExecState.executable;
    // 待完成（黄）没有「原因」，用它的后缀那句（如「活跃度还差 N 点」）当置灰提示。
    final reason = eval.reasons.isNotEmpty
        ? eval.reasons.join('；')
        : (eval.pending ? eval.suffix : '');
    // 支持候领/循环的任务，待完成时也可以运行：运行后会进入后台等候。
    final backgroundCapable = info.background != TaskBackgroundMode.none;
    final pendingRunnable = state == ExecState.pending && backgroundCapable;
    // 已完成但引擎放了行（动作类任务 / 能兑换次数的副本）：▶ 仍可点。
    final manualRun = completed && eval.manualRunOnCompleted;
    final runnable =
        canRun && (executable || pendingRunnable || manualRun);
    // 执行按钮四态：本任务在跑 → ⏹；别的任务/后台在跑 → ▶ 灰；否则按本行能不能跑。
    // 空闲态仍尊重本行自己的判定（不可执行的行不给点，原因沿用下面那句原文案）。
    final localFace = control.faceOf(taskType: info.type);
    final face = localFace == RunButtonFace.run && !runnable
        ? RunButtonFace.disabled
        : localFace;
    final runTooltip = !canRun
        ? '还没有选中存档'
        : manualRun
            ? '今天已经做过了，仍可手动再跑一次'
            : completed
                ? '今天已经做过了'
                : executable
                    ? '运行一次'
                    : pendingRunnable
                        ? '待完成，运行后进入后台等候'
                        : '现在不能运行 —— ${reason.isEmpty ? '条件没满足' : reason}';
    final desc = info.description.trim();
    // 左竖条 = 状态色（与芯片同源）：可执行=绿、已完成=蓝、待完成=黄、不可执行=红。
    final bar = switch (state) {
      ExecState.completed => zc.info,
      ExecState.pending => zc.warn,
      ExecState.executable => zc.ok,
      ExecState.blocked => zc.danger,
    };

    return Column(
      children: [
        Container(
          key: ValueKey<String>('daily-task-row-${info.type}'),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(width: 3, color: bar)),
          ),
          padding: const EdgeInsets.fromLTRB(9, 3, 8, 3),
          child: Row(
            children: [
              Expanded(
                flex: kTaskTitleFlex,
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        // 标题可被规则覆写（职业变体名，如「斗战胜佛」）；
                        // 拿不到才用任务自己的静态标题（`TaskInfo.title`）。
                        eval.titleOverride ?? info.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: Zm5Text.body,
                          fontWeight: FontWeight.w500,
                          color: completed
                              ? zc.info
                              : (executable ? null : zc.muted),
                        ),
                      ),
                    ),
                    // 任务说明收进标题右侧的问号里，点一下 / 悬停才看（`HintIcon`）。
                    if (desc.isNotEmpty) ...[
                      const SizedBox(width: Gaps.xs),
                      HintIcon(
                        desc,
                        key: ValueKey<String>('daily-task-hint-${info.type}'),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                flex: kTaskStatusFlex,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: StatusChip(eval: eval),
                ),
              ),
              SizedBox(
                width: kTaskOpsWidth,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    // 有详情才显示 ⓘ（点开小弹层看进度）；详情按需现拼。
                    if (eval.hasDetail) ...[
                      Builder(
                        builder: (bctx) => zm5IconButton(
                          key: ValueKey<String>(
                              'daily-task-detail-${info.type}'),
                          tooltip: '查看进度详情',
                          icon: Icons.info_outline,
                          onPressed: () {
                            final d = eval.fullDetail;
                            if (d == null) return;
                            onDetail(bctx, d);
                          },
                        ),
                      ),
                      const SizedBox(width: Gaps.iconGroup),
                    ],
                    zm5IconButton(
                      key: ValueKey<String>('daily-task-add-${info.type}'),
                      tooltip: '加入方案',
                      icon: Icons.add,
                      onPressed: onAdd,
                    ),
                    const SizedBox(width: Gaps.iconGroup),
                    zm5IconButton(
                      key: ValueKey<String>('daily-task-run-${info.type}'),
                      // 置灰时 tooltip 写清原因（UI-STYLE §图标按钮）。
                      tooltip: switch (face) {
                        RunButtonFace.run => runTooltip,
                        RunButtonFace.stop => control.stopTooltip,
                        RunButtonFace.stopping => '正在停止…',
                        RunButtonFace.disabled =>
                          runnable ? control.disabledTooltip : runTooltip,
                      },
                      icon: (face == RunButtonFace.stop ||
                              face == RunButtonFace.stopping)
                          ? Icons.stop
                          : Icons.play_arrow,
                      color: face == RunButtonFace.stop ? zc.danger : null,
                      onPressed: switch (face) {
                        RunButtonFace.run => onRun,
                        RunButtonFace.stop => onStop,
                        RunButtonFace.stopping ||
                        RunButtonFace.disabled =>
                          null,
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (info.type == 'arena_apply' || info.type == 'pet_arena_apply')
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: Gaps.sm, bottom: Gaps.xs),
              child: ArenaSeasonRewardButton(
                kind: info.type == 'arena_apply'
                    ? ArenaRewardKind.arena : ArenaRewardKind.pet,
              ),
            ),
          ),
        const Divider(height: 1),
      ],
    );
  }
}

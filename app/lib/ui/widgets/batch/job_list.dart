import 'package:flutter/material.dart';

import '../../../domain/job.dart';
import '../../../domain/run.dart' show RunButtonFace, RunControl;
import '../../theme.dart';
import '../../tokens.dart';
import '../tag.dart';
import '../zm5_icon_button.dart';

/// 「一键」页左栏：一键方案列表（含每项的**执行** / 配置 / 重命名 / 删除图标动作）。
///
/// **执行按钮就在行上**（2026-10-30 用户点定）：原来页面底部条那对「一键日常 /
/// 停止」两个大按钮删掉了 —— 一份方案跑不跑，看这一行自己的 ▶ / ⏹ 就够，
/// 底部条那块位置改回纯状态（触发摘要 + 进度）。
///
/// 按钮长什么样**不在这里判**：`RunControl.faceOf(jobId:)`（四态的唯一来源）。
/// 本控件只把四态翻成图标 + tooltip + 回调，不另写一套 `if (running)`。
class JobList extends StatelessWidget {
  const JobList({
    super.key,
    required this.jobs,
    required this.selectedJobId,
    required this.controlOf,
    required this.running,
    required this.hasRunnable,
    required this.onSelect,
    required this.onNewJob,
    required this.onRun,
    required this.onStop,
    required this.onConfigure,
    required this.onRename,
    required this.onDelete,
    this.triggerLabelOf,
  });

  final List<Job> jobs;

  /// 当前选中的方案 id（底色 / 图标实心）。
  final String? selectedJobId;

  /// 执行按钮的唯一判定源（按方案种类取：日常 → `RunService.control`；
  /// 多人 → `MultiplayerService.control`）。一行在跑 → 它变 ⏹、其余全灰。
  final RunControl Function(Job job) controlOf;

  /// 有执行在进行（**含别的页面 / 后台**）→ 新建 / 配置 / 改名 / 删除置灰。
  final bool running;

  /// 这一份方案有没有可执行目标（没有 → ▶ 置灰）。
  final bool Function(Job job) hasRunnable;

  final void Function(Job job) onSelect;
  final VoidCallback onNewJob;
  final void Function(Job job) onRun;
  final void Function(Job job) onStop;
  final void Function(Job job) onConfigure;
  final void Function(Job job) onRename;
  final void Function(Job job) onDelete;

  /// 每行的触发小标记（`直接` / `⏱08:00`）；null = 不显示。
  /// 只为「一眼看出会不会自动跑」，**不参与行高**（仍是 44 的行）。
  final String Function(Job job)? triggerLabelOf;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(
              children: [
                const Text(
                  '一键方案',
                  style: TextStyle(
                    fontSize: Zm5Text.body,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: Gaps.xs),
                zm5IconButton(
                  tooltip: '新建一键方案',
                  icon: Icons.add,
                  size: 18,
                  onPressed: running ? null : onNewJob,
                ),
                const Spacer(),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: [for (final j in jobs) _jobTile(context, j)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _jobTile(BuildContext context, Job j) {
    final primary = Theme.of(context).colorScheme.primary;
    final selected = j.id == selectedJobId;
    final label = triggerLabelOf?.call(j) ?? '';
    final control = controlOf(j);
    final face = control.faceOf(jobId: j.id);
    return InkWell(
      // 选中**不因别人在跑而禁**：只是切换右栏看哪一份，不动任何执行状态。
      onTap: () => onSelect(j),
      child: Container(
        height: 44,
        padding: const EdgeInsets.only(left: 12, right: 2),
        color: selected ? primary.withValues(alpha: 0.12) : null,
        child: Row(
          children: [
            Icon(
              selected ? Icons.rocket_launch : Icons.rocket_launch_outlined,
              size: 16,
              color: selected ? primary : context.zc.muted,
            ),
            const SizedBox(width: Gaps.sm),
            Expanded(
              child: Text(
                j.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: Zm5Text.body,
                  fontWeight: selected ? FontWeight.w500 : FontWeight.normal,
                ),
              ),
            ),
            if (label.isNotEmpty) ...[
              Zm5Tag(label),
              const SizedBox(width: Gaps.xs),
            ],
            // 执行 / 停止（同一枚按钮换脸）：本行跑起来后 ▶ 原地变红 ⏹，
            // 别的行 / 别的页面在跑时一律置灰并写明原因（UI-STYLE §4）。
            _runAction(context, j, control, face),
            const SizedBox(width: Gaps.iconGroup),
            zm5IconButton(
              tooltip: '配置…',
              icon: Zm5Icons.settings,
              onPressed: running ? null : () => onConfigure(j),
            ),
            const SizedBox(width: Gaps.iconGroup),
            zm5IconButton(
              tooltip: '重命名',
              icon: Zm5Icons.rename,
              onPressed: running ? null : () => onRename(j),
            ),
            const SizedBox(width: Gaps.iconGroup),
            zm5IconButton(
              tooltip: '删除',
              icon: Icons.delete_outline,
              color: context.zc.danger,
              onPressed: running ? null : () => onDelete(j),
            ),
          ],
        ),
      ),
    );
  }

  /// 行内执行按钮：四态 → 一枚图标按钮。
  ///
  /// 置灰的两种原因分开写：**这一行没东西可跑**（清单空 / 存档没选中）与
  /// **有执行在进行**（可能来自别的页面，`control.disabledTooltip` 说明）。
  Widget _runAction(
    BuildContext context,
    Job j,
    RunControl control,
    RunButtonFace face,
  ) {
    final empty = !hasRunnable(j);
    final emptyTip = j.kind == JobKind.multiplayer
        ? '这份多人方案还没有选账号'
        : '这份方案没有可执行的日常清单（或存档未选中）';
    final tooltip = switch (face) {
      RunButtonFace.run => empty ? emptyTip : '执行这份方案',
      RunButtonFace.stop => control.stopTooltip,
      RunButtonFace.stopping => '正在停止…',
      RunButtonFace.disabled => empty && !control.running
          ? emptyTip
          : control.disabledTooltip,
    };
    final onTap = switch (face) {
      RunButtonFace.run => empty ? null : () => onRun(j),
      RunButtonFace.stop => () => onStop(j),
      RunButtonFace.stopping || RunButtonFace.disabled => null,
    };
    return zm5IconButton(
      key: ValueKey<String>('job-run-${j.id}'),
      tooltip: tooltip,
      icon: (face == RunButtonFace.stop || face == RunButtonFace.stopping)
          ? Icons.stop
          : Icons.play_arrow,
      color: face == RunButtonFace.stop
          ? context.zc.danger
          : (onTap == null ? null : context.zc.ok),
      onPressed: onTap,
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../../domain/job.dart';
import '../../../services/run_trace.dart';
import '../../../tasks/registry.dart';
import '../../state/batch_page_controller.dart';
import '../../theme.dart';
import '../../tokens.dart';
import '../empty_state.dart';
import '../step_status.dart';
import '../tag.dart';
import '../zm5_button.dart';

/// 「一键」页右栏主体：**只读目标视图**（账号 · 档 ▸ 方案），跑到哪一步点亮哪一行。
///
/// 进度直读引擎执行轨迹（`runtimeProvider.runs.trace`，P4 单点订阅）；
/// 每步是否危险直读 guard 规则。步骤行的右键菜单由页面回调上抛。
class JobTargetsView extends ConsumerWidget {
  const JobTargetsView({
    super.key,
    required this.job,
    required this.resolved,
    required this.running,
    required this.onConfigure,
    required this.onStepMenu,
  });

  final Job job;

  /// 已解析出的目标（账号 · 档 ▸ 方案）。
  final List<BatchRes> resolved;

  /// 运行中 → 「配置…」空态动作置灰。
  final bool running;

  final VoidCallback onConfigure;

  /// 步骤行右键（单独运行 / 去日常页配置）。
  final void Function(TapDownDetails details, BatchRes res) onStepMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (resolved.isEmpty) {
      return Card(
        child: EmptyState(
          message: '这份一键方案还没有选中日常方案',
          icon: Icons.checklist_rtl,
          action: Zm5Button(
            label: '配置…',
            icon: Zm5Icons.settings,
            kind: Zm5ButtonKind.primary,
            onPressed: running ? null : onConfigure,
          ),
        ),
      );
    }

    // 按「账号·档」分组，保持 job.targets 的顺序。
    final groups = <String, List<BatchRes>>{};
    for (final r in resolved) {
      groups
          .putIfAbsent('${r.account.id}|${r.slot.index}', () => <BatchRes>[])
          .add(r);
    }

    return Card(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 6),
        children: [
          for (final entry in groups.entries) ...[
            _groupRow(context, ref, entry.value),
            // 扁平到「任务」一层：每步一行（方案名做 chip），跑起来逐行点亮。
            for (final r in entry.value)
              for (var i = 0; i < r.plan.steps.length; i++)
                if (r.plan.steps[i].enabled) _stepRow(context, ref, r, i),
          ],
        ],
      ),
    );
  }

  Widget _groupRow(BuildContext context, WidgetRef ref, List<BatchRes> group) {
    final r = group.first;
    final s = r.slot;
    final roles = s.rolesLabel;
    final rt = ref.read(runtimeProvider);
    // 只统计**这一组里实际列出的方案**（避免陈旧条目混进汇总）。
    var done = 0;
    var total = 0;
    var failed = 0;
    var aborted = false;
    var busy = false;
    var any = false;
    DateTime? lastAt;
    for (final res in group) {
      final p = rt.runs.trace.planOf(
        res.account.id,
        res.slot.index,
        res.plan.id,
      );
      if (p == null) continue;
      any = true;
      done += p.doneCount;
      total += p.stepCount;
      failed += p.failCount;
      if (p.aborted) aborted = true;
      if (!p.finished) busy = true;
      if (p.at != null && (lastAt == null || p.at!.isAfter(lastAt))) {
        lastAt = p.at;
      }
    }
    final hhmm = lastAt == null
        ? ''
        : '${lastAt.hour.toString().padLeft(2, '0')}:'
              '${lastAt.minute.toString().padLeft(2, '0')}';
    final right = !any
        ? ''
        : (aborted
              ? '连接失败'
              : (busy
                    ? '运行中 $done/$total'
                    : '已完成 $done/$total${hhmm.isEmpty ? '' : ' · $hhmm'}'));
    final rightColor = aborted
        ? context.zc.danger
        : (busy ? context.zc.info : context.zc.ok);
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(Icons.save_outlined, size: 16, color: context.zc.muted),
          const SizedBox(width: Gaps.sm),
          Text(
            r.account.label,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
          ),
          const SizedBox(width: Gaps.sm),
          Text('档${s.index}', style: const TextStyle(fontSize: Zm5Text.body)),
          if (roles != '—') ...[
            const SizedBox(width: Gaps.sm),
            Text(
              '$roles · Lv.${s.roleLevel}',
              style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted),
            ),
          ],
          if (failed > 0 && !busy) ...[
            const SizedBox(width: Gaps.sm),
            Icon(Icons.error_outline, size: 14, color: context.zc.danger),
          ],
          if (right.isNotEmpty) ...[
            const Spacer(),
            if (busy)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: rightColor,
                  ),
                ),
              ),
            Text(
              right,
              style: TextStyle(
                fontSize: Zm5Text.captionSm,
                color: rightColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 一步一行：`[状态] 任务名 [方案名] … 已完成/运行中/失败/跳过`。
  Widget _stepRow(BuildContext context, WidgetRef ref, BatchRes r, int i) {
    final step = r.plan.steps[i];
    final info = buildTask(step.taskType)?.info;
    final title = info?.title ?? step.taskType;
    final rt = ref.read(runtimeProvider);
    final st =
        rt.runs.trace
            .planOf(r.account.id, r.slot.index, r.plan.id)
            ?.statusOf(i) ??
        StepStatus.pending;
    final danger =
        info != null &&
        info.routes.any(
          (x) =>
              rt.guard.spendTicket.contains(x) ||
              rt.guard.irreversible.contains(x),
        );
    final label = stepStatusLabel(st);
    return GestureDetector(
      onSecondaryTapDown: (d) => onStepMenu(d, r),
      child: Container(
        height: 32,
        padding: const EdgeInsets.only(left: 44, right: 12),
        child: Row(
          children: [
            StepStatusIcon(st, size: 14),
            const SizedBox(width: Gaps.sm),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: Zm5Text.bodySm,
                  color: st == StepStatus.failed ? context.zc.danger : null,
                ),
              ),
            ),
            if (danger) ...[
              const SizedBox(width: Gaps.xs),
              Icon(Icons.warning_amber, size: 13, color: context.zc.danger),
            ],
            const SizedBox(width: Gaps.sm),
            _planChip(r.plan.name),
            const Spacer(),
            if (label.isNotEmpty)
              Text(
                label,
                style: TextStyle(
                  fontSize: Zm5Text.micro,
                  color: stepStatusColor(context, st),
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _planChip(String name) => Zm5Tag(name);
}

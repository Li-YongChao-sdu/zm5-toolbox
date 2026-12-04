import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../services/background_schedule.dart';
import '../../services/background_service.dart';
import '../../services/double11_dog_ops.dart';
import '../../tasks/task.dart';
import '../nav.dart';
import '../theme.dart';
import '../tokens.dart';
import '../widgets/daily/schedule_dialog.dart';
import '../widgets/daily/task_detail_popup.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/hint_icon.dart';
import '../widgets/section_header.dart';
import '../widgets/tag.dart';
import '../widgets/toast.dart';
import '../widgets/zm5_button.dart';
import '../widgets/zm5_icon_button.dart';

/// 「后台」页：方案定时 + 任务候领/循环队列。
///
/// 唯一状态源 = `AppRuntime.background`；本页只展示配置/删除与全局暂停。
/// 任务是否后台继续在统一任务配置框里决定。
class BackgroundPage extends ConsumerStatefulWidget {
  const BackgroundPage({super.key});

  @override
  ConsumerState<BackgroundPage> createState() => _BackgroundPageState();
}

class _BackgroundPageState extends ConsumerState<BackgroundPage> {
  @override
  Widget build(BuildContext context) {
    final rt = ref.read(runtimeProvider);
    return ListenableBuilder(
      listenable: rt.background,
      builder: (context, _) {
        final bg = rt.background;
        _markSeen(bg.issueSignature);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context, bg),
            const SizedBox(height: Gaps.sm),
            Expanded(child: _body(context, bg)),
          ],
        );
      },
    );
  }

  void _markSeen(String signature) {
    if (signature == ref.read(backgroundSeenProvider)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(backgroundSeenProvider) != signature) {
        ref.read(backgroundSeenProvider.notifier).state = signature;
      }
    });
  }

  Widget _header(BuildContext context, BackgroundService bg) {
    final schedules = bg.scheduleStates;
    final queue = bg.queueItems;
    DateTime? next;
    for (final s in schedules) {
      if (s.nextAt == null) continue;
      if (s.phase == BackgroundPhase.invalid ||
          s.phase == BackgroundPhase.disabled) {
        continue;
      }
      if (next == null || s.nextAt!.isBefore(next)) next = s.nextAt;
    }
    for (final q in queue) {
      if (q.nextAt == null) continue;
      if (next == null || q.nextAt!.isBefore(next)) next = q.nextAt;
    }
    final summary = <String>[
      '定时 ${schedules.length}',
      '队列 ${queue.length}',
      if (next != null) '下次 ${_clock(next)}',
    ].join(' · ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Gaps.md,
          vertical: Gaps.sm,
        ),
        child: Row(
          children: [
            Icon(Icons.schedule_outlined, size: 17, color: context.zc.info),
            const SizedBox(width: Gaps.sm),
            Expanded(
              child: Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: Zm5Text.caption,
                  color: context.zc.muted,
                ),
              ),
            ),
            Zm5Button(
              key: const ValueKey<String>('bg-pause-all'),
              label: bg.paused ? '恢复' : '暂停全部',
              icon: bg.paused ? Icons.play_arrow : Icons.pause,
              kind: Zm5ButtonKind.secondary,
              onPressed: bg.paused ? bg.resumeAll : bg.pauseAll,
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, BackgroundService bg) {
    final schedules = bg.scheduleStates;
    final queue = bg.queueItems;
    if (schedules.isEmpty && queue.isEmpty) {
      return Card(
        child: EmptyState(
          message: '还没有定时或后台任务\n去方案里设置定时，或在任务配置里打开「未完成时自动继续」',
          icon: Icons.schedule_outlined,
          action: Zm5Button(
            label: '去一键页',
            icon: Icons.rocket_launch_outlined,
            kind: Zm5ButtonKind.primary,
            onPressed: () => ref
                .read(navIndexProvider.notifier)
                .state = kBatchPageIndex,
          ),
        ),
      );
    }
    return Card(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: Gaps.xs),
        children: [
          if (schedules.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(Gaps.md, Gaps.xs, Gaps.md, 0),
              child: SectionHeader('定时'),
            ),
            for (final s in schedules) _scheduleRow(context, bg, s),
          ],
          if (queue.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(Gaps.md, Gaps.sm, Gaps.md, 0),
              child: SectionHeader('后台队列'),
            ),
            for (final q in queue) _queueRow(context, bg, q),
          ],
        ],
      ),
    );
  }

  Widget _scheduleRow(
    BuildContext context,
    BackgroundService bg,
    ScheduleEntryState s,
  ) {
    final isJob = s.source == ScheduleSource.job;
    final color = _statusColor(context, s.phase);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: 6),
      child: Row(
        children: [
          Icon(
            isJob ? Icons.rocket_launch_outlined : Icons.schedule,
            size: 16,
            color: context.zc.muted,
          ),
          const SizedBox(width: Gaps.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: Zm5Text.body,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: Gaps.sm),
                    Zm5Tag(isJob ? '批量' : '方案'),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  _scheduleDetail(s),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: Zm5Text.caption, color: color),
                ),
              ],
            ),
          ),
          const SizedBox(width: Gaps.sm),
          zm5IconButton(
            key: ValueKey<String>('bg-schedule-config-${s.key}'),
            tooltip: '配置',
            icon: Zm5Icons.settings,
            onPressed: () async {
              if (isJob) {
                ref.read(batchJobIdProvider.notifier).state = s.jobId;
                ref.read(navIndexProvider.notifier).state = kBatchPageIndex;
                return;
              }
              final current = bg.scheduleFor(s.key);
              if (current == null) return;
              final cfg = await showScheduleDialog(
                context,
                current: current,
                title: '方案定时 · ${s.title}',
              );
              if (cfg == null) return;
              await bg.updatePlanSchedule(s.key, cfg);
            },
          ),
          const SizedBox(width: Gaps.iconGroup),
          zm5IconButton(
            key: ValueKey<String>('bg-schedule-delete-${s.key}'),
            tooltip: '删除定时',
            icon: Icons.delete_outline,
            color: context.zc.danger,
            onPressed: () async {
              await bg.deleteSchedule(s.key);
              if (context.mounted) showTopToast(context, '已删除定时');
            },
          ),
        ],
      ),
    );
  }

  Widget _queueRow(
    BuildContext context,
    BackgroundService bg,
    TaskQueueItem q,
  ) {
    final mode = q.mode == TaskBackgroundMode.cycle ? '循环' : '候领';
    final color = _statusColor(context, q.phase);
    // 与日常页同一套「六面」：标题解析过变体名、问号提示、ⓘ 详情（判定在服务里算）。
    final face = bg.queueFace(q.key);
    final title = face?.title ?? (q.title.isEmpty ? q.taskType : q.title);
    final desc = (face?.description ?? '').trim();
    final detail = face?.eval.hasDetail == true ? face!.eval : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gaps.md, vertical: 6),
      child: Row(
        children: [
          Icon(
            q.mode == TaskBackgroundMode.cycle
                ? Icons.autorenew
                : Icons.hourglass_empty,
            size: 16,
            color: context.zc.muted,
          ),
          const SizedBox(width: Gaps.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: Zm5Text.body,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    // 任务说明收进问号（与日常页同一个组件、同一条 `description`）。
                    if (desc.isNotEmpty)
                      HintIcon(
                        desc,
                        key: ValueKey<String>('bg-queue-hint-${q.key}'),
                      ),
                    const SizedBox(width: Gaps.sm),
                    Zm5Tag(mode),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${q.accountLabel} · 档${q.slot} · ${_queueDetail(q)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: Zm5Text.caption, color: color),
                ),
              ],
            ),
          ),
          const SizedBox(width: Gaps.sm),
          if (detail != null) ...[
            Builder(
              builder: (bctx) => zm5IconButton(
                key: ValueKey<String>('bg-queue-detail-${q.key}'),
                tooltip: '查看进度详情',
                icon: Icons.info_outline,
                onPressed: () {
                  final d = detail.fullDetail;
                  if (d == null) return;
                  _showDetailPopup(bctx, d);
                },
              ),
            ),
            const SizedBox(width: Gaps.iconGroup),
          ],
          zm5IconButton(
            key: ValueKey<String>('bg-queue-config-${q.key}'),
            tooltip: '配置',
            icon: Zm5Icons.settings,
            onPressed: () async {
              final view = bg.queueConfig(q.key);
              if (view == null) return;
              final result = await showTaskConfigDialog(
                context,
                info: view.info,
                current: view.step.params,
                ctx: view.ctx,
                autoContinue: view.step.autoContinue,
                // 神汪卡操作面板：点按钮立刻发包（纯运行态，不落配置）。
                double11DogOps: Double11DogOps.online(
                  ref.read(runtimeProvider).registry,
                  view.account.id,
                ),
              );
              if (result == null) return;
              await bg.updateQueueConfig(
                q.key,
                params: result.params,
                autoContinue: result.autoContinue,
              );
            },
          ),
          const SizedBox(width: Gaps.iconGroup),
          zm5IconButton(
            key: ValueKey<String>('bg-queue-remove-${q.key}'),
            tooltip: '删除后台继续',
            icon: Icons.delete_outline,
            color: context.zc.danger,
            onPressed: () {
              bg.removeQueueItem(q.key);
              showTopToast(context, '已删除后台继续');
            },
          ),
        ],
      ),
    );
  }

  String _scheduleDetail(ScheduleEntryState s) {
    final status = switch (s.phase) {
      BackgroundPhase.invalid => '配置失效',
      BackgroundPhase.paused => '已暂停',
      BackgroundPhase.running => '运行中',
      BackgroundPhase.queued => '排队中',
      _ => '等待中',
    };
    final next = s.nextAt == null ? '' : ' · 下次 ${_clock(s.nextAt!)}';
    final last = s.lastRunAt == null
        ? ''
        : ' · 上次 ${_clock(s.lastRunAt!)} ${s.lastOk == false ? '失败' : '成功'}';
    return '$status$next$last';
  }

  /// 点 ⓘ：在图标下方弹出进度详情（与日常页同一个弹层）。
  void _showDetailPopup(BuildContext btnCtx, TaskDetail detail) {
    final box = btnCtx.findRenderObject();
    final at = box is RenderBox
        ? box.localToGlobal(Offset(box.size.width / 2, box.size.height))
        : const Offset(160, 160);
    showTaskDetailPopup(btnCtx, at, detail);
  }

  String _queueDetail(TaskQueueItem q) {
    final status = switch (q.phase) {
      BackgroundPhase.invalid => '配置失效',
      BackgroundPhase.paused => '已暂停',
      BackgroundPhase.running => '运行中',
      BackgroundPhase.waitingLogin => '等待登录',
      BackgroundPhase.waitingCondition => '等待条件',
      _ => '等待中',
    };
    final next = q.nextAt == null ? '' : ' · 下次 ${_clock(q.nextAt!)}';
    final msg = q.message.isEmpty ? '' : ' · ${q.message}';
    return '$status$next$msg';
  }

  Color _statusColor(BuildContext context, BackgroundPhase p) => switch (p) {
    BackgroundPhase.paused || BackgroundPhase.invalid => context.zc.danger,
    BackgroundPhase.running => context.zc.info,
    BackgroundPhase.waitingLogin => context.zc.warn,
    _ => context.zc.muted,
  };

  /// 到秒：秒级定时下「下次 10:00:30」才有意义（`formatClock` 单一写法）。
  static String _clock(DateTime t) => formatClock(t);
}

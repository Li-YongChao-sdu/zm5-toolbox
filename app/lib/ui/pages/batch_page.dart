import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../domain/account.dart';
import '../../domain/job.dart';
import '../../domain/multiplayer.dart';
import '../../domain/run.dart';
import '../nav.dart';
import '../state/batch_page_controller.dart';
import '../theme.dart';
import '../tokens.dart';
import '../widgets/adaptive_split.dart';
import '../widgets/batch/batch_footer.dart';
import '../widgets/batch/job_config_dialog.dart';
import '../widgets/batch/job_list.dart';
import '../widgets/batch/job_targets_view.dart';
import '../widgets/batch/name_dialog.dart';
import '../widgets/batch/trigger_dialog.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/toast.dart';
import '../widgets/zm5_button.dart';
import '../widgets/zm5_dropdown.dart';

/// 「一键」页：**一键方案(Job) 的只读视图 + 配置对话框 + 运行**。
///
/// - 页面只读展示：这份一键方案选了哪些「账号·档·日常方案」。
/// - 用「配置…」对话框**扁平勾选**已有方案（两层：账号·档 ▸ 方案）。
/// - **执行 / 停止在左栏每一行上**（▶ / ⏹，四态由 `RunControl` 判定）：
///   一份方案跑不跑看它自己那一行，底部条只报触发摘要与进度。
/// - 目标间同账号串行、跨账号并发（`RunService.Scheduler`）。
/// - 触发一期只有「手动」；定时 / 监控 / 联动为二期（模型已留口子）。
///
/// 本文件是**页面壳**：左栏列表 / 右栏目标视图 / 底部条 / 两个对话框拆到
/// `widgets/batch/` 子目录。
///
/// **数据 + 编排**（选中方案 / 忙态 / 目标解析 / 运行 · 停止 / 方案增删改 / 引擎
/// 事件订阅）都在 [BatchPageController]（`state/batch_page_controller.dart`）里；
/// widget 只 `ref.watch` 它自动重建。**需要 `context` 的弹框与轻提示留在本类**
/// （UI 弹框拿结果，控制器改状态 / 跑动作）。仅剩的 `setState` 都是**纯界面态**
/// （`_narrowDetail` 布局开关）；选中方案靠 `batchJobIdProvider` 跨页保留。
class BatchPage extends ConsumerStatefulWidget {
  const BatchPage({super.key});

  @override
  ConsumerState<BatchPage> createState() => _BatchPageState();
}

class _BatchPageState extends ConsumerState<BatchPage> {
  /// 窄屏（<840dp）下是否已点进详情。宽屏时忽略，两栏始终并排。**纯界面态**。
  bool _narrowDetail = false;

  /// 控制器（改数据 / 跑动作都经它）。`ref.read` 取 notifier：值稳定，build 内外都能用。
  BatchPageController get _c => ref.read(batchPageControllerProvider.notifier);

  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    final progress = ref.watch(runProgressProvider);
    // 订阅控制器状态：选中方案变了 → 整页重建（值经 `_c.currentJob` 取，
    // 这里不直接读字段）。
    ref.watch(batchPageControllerProvider);

    final jobs = _c.jobs();
    final job = _c.currentJob(jobs);

    final resolved = _c.resolved(accounts, job);

    if (accounts.isEmpty) {
      return Card(
        child: EmptyState(
          message: '还没有账号',
          icon: Icons.people_outline,
          action: Zm5Button(
            label: '去添加账号',
            icon: Icons.people_outline,
            kind: Zm5ButtonKind.primary,
            onPressed: () => ref.read(navIndexProvider.notifier).state = 0,
          ),
        ),
      );
    }
    if (job == null) {
      return Card(
        child: EmptyState(
          message: '还没有一键方案',
          icon: Icons.rocket_launch_outlined,
          action: Zm5Button(
            label: '新建一键方案',
            icon: Icons.add,
            kind: Zm5ButtonKind.primary,
            onPressed: () => unawaited(_newJob(accounts)),
          ),
        ),
      );
    }

    return ListenableBuilder(
      listenable: Listenable.merge([
        ref.read(runtimeProvider).runs.trace,
        ref.read(runtimeProvider).multiplayer,
      ]),
      // Material 3 list-detail：宽屏 260px 方案列表 + 右栏执行区；
      // 窄屏（<840dp）一次只显示一个，点方案进详情 —— 见 adaptive_split.dart。
      //
      // **`control` 必须在这里面读**：它是 `RunService` 的派生值，trace 在任意页面
      // 启动 / 结束 / 停止时都会 `notifyListeners`。把读取放进 builder，trace 一 ping
      // 就拿到最新 `control` —— 否则闭包捕获的是外层 build 的旧值，别的页面在跑时
      // 这一页的 ▶ 不会置灰（2026-10-30 用户报的 bug 根因）。
      builder: (context, _) {
        // **执行按钮的唯一判定源**（`RunService.control`）：不看本页自己的忙态 ——
        // 日常页 / 后台正在跑时，这里的 ▶ 也必须置灰（否则点了会被引擎直接忽略，
        // 看着像「点了没反应」）。
        final control = ref.read(runtimeProvider).runs.control;
        final multiControl = ref.read(runtimeProvider).multiplayer.control;
        final multiRunning = ref.read(runtimeProvider).multiplayer.running;
        // 「这一次一键执行」在跑（含后台定时触发的那一趟）= 总方案级 + 引擎在跑。
        // 只有它才锁住左栏的配置 / 改名 / 删除（别的页面跑单个任务时不必锁）。
        final batchRunning =
            (control.running && control.origin?.level == RunLevel.totalPlan) ||
                multiRunning;
        return AdaptiveSplit(
        list: JobList(
          jobs: jobs,
          selectedJobId: job.id,
          controlOf: (j) => j.kind == JobKind.multiplayer ? multiControl : control,
          running: batchRunning,
          hasRunnable: _c.hasRunnable,
          // 窄屏：点一下既选中、又进详情（list-detail 的标准手势）；
          // 宽屏：只选中，两栏并排不需要「进入」这一步。
          onSelect: (j) {
            ref.read(batchJobIdProvider.notifier).state = j.id;
            _c.selectJob(j.id);
            setState(() => _narrowDetail = true);
          },
          onNewJob: () => unawaited(_newJob(accounts)),
          // 执行 / 停止都在行上：这一行 ▶ 变红 ⏹ 后再点就是停（原来底部条的
          // 「一键日常 / 停止」两个按钮已删，2026-10-30 用户点定）。
          onRun: (j) => unawaited(_runJob(j)),
          onStop: (j) => unawaited(_stop(j)),
          onConfigure: (j) => unawaited(_configure(accounts, j)),
          onRename: (j) => unawaited(_renameJob(j)),
          onDelete: (j) => unawaited(_deleteJob(j)),
          triggerLabelOf: triggerBadgeOf,
        ),
        detail: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: job.kind == JobKind.multiplayer
                  ? _MultiplayerSummary(
                      job: job,
                      onConfigure: () => unawaited(_configure(accounts, job)),
                    )
                  : JobTargetsView(
                      job: job,
                      resolved: resolved,
                      running: batchRunning,
                      onConfigure: () => unawaited(_configure(accounts, job)),
                      onStepMenu: _planMenu,
                    ),
            ),
            const SizedBox(height: Gaps.sm),
            BatchFooter(
              running: batchRunning,
              stopping: (job.kind == JobKind.multiplayer ? multiControl : control)
                  .stopping,
              progress: job.kind == JobKind.multiplayer
                  ? ref.read(runtimeProvider).multiplayer.phase
                  : progress,
              triggerLabel: triggerSummaryOf(job),
              onTriggerTap: () => unawaited(_triggerSettings(job)),
            ),
          ],
        ),
        showDetail: _narrowDetail,
        onBack: () => setState(() => _narrowDetail = false),
        detailTitle: job.name,
        twoPaneListWidth: 260,
      );
      },
    );
  }

  // ------------------------------------------------------------------
  // 执行
  // ------------------------------------------------------------------

  /// 跑**某一份**一键方案（左栏行上的 ▶）：目标 = 它自己勾选的那些账号 · 档 · 方案。
  Future<void> _runJob(Job job) async {
    if (job.kind == JobKind.multiplayer) {
      if (!kMultiplayerEnabled) {
        _snack('多人暂未开放（等待抓包回放验证）');
        return;
      }
      final r = await ref.read(runtimeProvider).multiplayer.runJob(job);
      if (mounted) _snack(r.ok ? r.message : '失败：${r.message}');
      return;
    }
    final targets = _c.runnableTargetsOf(job);
    if (targets.isEmpty) {
      _snack('这份方案没有可运行的日常清单');
      return;
    }
    if (ref.read(runtimeProvider).multiplayer.running) {
      _snack('多人任务正在执行，稍后再试');
      return;
    }
    if (!await _dangerOk(targets)) return;
    if (!mounted) return;
    if (!_c.launch(targets, jobId: job.id)) {
      _snack(
        ref.read(runtimeProvider).runs.running ? '已有执行在进行中' : '没有可执行的目标',
      );
    }
  }

  /// 跑前危险步骤总确认（命中 guard.json 时弹）—— 需要 `context`，留在 UI。
  Future<bool> _dangerOk(List<RunTarget> targets) async {
    final rt = ref.read(runtimeProvider);
    if (!rt.settings.confirmDanger) return true;
    final hits = dangerHitsOfSteps(
      [for (final t in targets) ...t.steps.map((s) => s.taskType)],
      spendTicket: rt.guard.spendTicket,
      irreversible: rt.guard.irreversible,
    );
    if (hits.isEmpty) return true;
    return confirmDangerSteps(context, hits: hits, action: '本次执行');
  }

  Future<void> _stop(Job job) async {
    // 多人方案停的是多人执行器；日常方案停的是日常引擎（左栏行不再共用同一个回调）。
    if (job.kind == JobKind.multiplayer) {
      await ref.read(runtimeProvider).multiplayer.stop();
    } else {
      await _c.stop();
    }
    // 停止已受理 → 左栏那一行的 ⏹ 立刻变灰（`stopRequested` 为真），避免重复点。
    if (mounted) setState(() {});
    _snack('已请求停止');
  }

  // ------------------------------------------------------------------
  // 一键方案 增删改 / 配置
  // ------------------------------------------------------------------

  Future<void> _newJob(List<Account> accounts) async {
    final job = await _c.newJob();
    if (!mounted) return;
    ref.read(batchJobIdProvider.notifier).state = job.id;
    await _configure(accounts, job);
  }

  Future<void> _renameJob(Job job) async {
    // controller 交给对话框自己持有/销毁：`await showDialog` 返回后立刻 dispose
    // 外部创建的 controller，安卓上会必现卡死/白屏（见 `account_editor.dart` 同款修复）。
    final name = await showDialog<String>(
      context: context,
      builder: (_) => NameDialog(title: '重命名一键方案', initial: job.name),
    );
    if (name == null || name.isEmpty) return;
    await _c.renameJob(job, name);
  }

  Future<void> _deleteJob(Job job) async {
    final ok = await confirm(
      context,
      title: '删除一键方案「${job.name}」？',
      message: '只删除这份选择配置，不影响账号与日常方案。',
      okLabel: '删除',
    );
    if (!ok) return;
    await _c.deleteJob(job);
    if (!mounted) return;
    ref.read(batchJobIdProvider.notifier).state = null;
  }

  /// 「触发设置…」：只改触发方式与时间，目标仍是左栏「配置…」的事。
  Future<void> _triggerSettings(Job job) async {
    final r = await showDialog<TriggerResult>(
      context: context,
      builder: (_) => TriggerDialog(
        job: job,
      ),
    );
    if (r == null) return;
    job.trigger = r.trigger;
    job.triggerConfig = r.config;
    job.triggerEnabled = true;
    await _c.saveJob(job);
  }

  Future<void> _configure(List<Account> accounts, Job job) async {
    // 多人方案的配置在「多人」页（同一份 Job 数据）—— 那页现在不给入口，
    // 所以这里不能再往它跳（跳过去也看不到），直接说明暂未开放。
    if (job.kind == JobKind.multiplayer) {
      _snack('多人暂未开放（等待抓包回放验证）');
      return;
    }
    final picked = await showDialog<List<JobTarget>>(
      context: context,
      builder: (_) => JobConfigDialog(accounts: accounts, initial: job.targets),
    );
    if (picked == null) return;
    job.targets = picked;
    await _c.saveJob(job);
  }

  // ------------------------------------------------------------------
  // 右键菜单
  // ------------------------------------------------------------------

  Future<void> _planMenu(TapDownDetails d, BatchRes r) async {
    final item = await showMenu<String>(
      context: context,
      position: _pos(d),
      items: [zm5MenuItem(value: 'run', label: '单独运行')],
    );
    if (!mounted) return;
    switch (item) {
      case 'run':
        await _runTargets(_c.toRunTargets([r]));
    }
  }

  Future<void> _runTargets(List<RunTarget> targets) async {
    if (targets.isEmpty) {
      _snack('没有可运行的日常清单');
      return;
    }
    if (!await _dangerOk(targets)) return;
    if (!mounted) return;
    // 「单独运行」跑的是**这份一键方案里的一个目标**：仍记在它名下 ——
    // 左栏那一行照样变 ⏹，可以停，不会「跑起来了但没有地方点停止」。
    final jobId = _c.currentJob(_c.jobs())?.id ?? '';
    if (!_c.launch(targets, jobId: jobId)) {
      _snack(
        ref.read(runtimeProvider).runs.running ? '已有执行在进行中' : '没有可执行的目标',
      );
    }
  }

  RelativeRect _pos(TapDownDetails d) => RelativeRect.fromRect(
    d.globalPosition & Size.zero,
    Offset.zero & MediaQuery.sizeOf(context),
  );

  void _snack(String msg) {
    if (!mounted) return;
    showTopToast(context, msg);
  }
}

/// 批量页右栏的多人方案摘要（只读；配置统一去「多人」页改）。
class _MultiplayerSummary extends ConsumerWidget {
  const _MultiplayerSummary({required this.job, required this.onConfigure});

  final Job job;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rt = ref.watch(runtimeProvider);
    final accounts = ref.watch(accountsProvider);
    final cfg = job.multiplayer;
    if (cfg == null) {
      return Card(
        child: EmptyState(
          message: '这份多人方案还没有配置',
          icon: Icons.groups_outlined,
          action: Zm5Button(
            label: '去配置…',
            icon: Zm5Icons.settings,
            kind: Zm5ButtonKind.primary,
            onPressed: onConfigure,
          ),
        ),
      );
    }
    final names = <String, String>{for (final a in accounts) a.id: a.label};
    final slots = cfg.slots.where((s) => s.accountId.isNotEmpty);
    final power = rt.multiplayer.levelMinPower(cfg.dungeonId);
    return Card(
      child: ListView(
        padding: const EdgeInsets.all(Gaps.md),
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.groups, size: 18),
              const SizedBox(width: Gaps.sm),
              Text(
                '${cfg.mode.label} · ${rt.multiplayer.levelName(cfg.dungeonId)}',
                style: const TextStyle(
                  fontSize: Zm5Text.body,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: Gaps.sm),
              if (power != null)
                Text(
                  '最低战力 ${_w(power)}',
                  style: TextStyle(fontSize: Zm5Text.caption, color: context.zc.muted),
                ),
              const Spacer(),
              Zm5Button(
                label: '去配置…',
                icon: Zm5Icons.settings,
                kind: Zm5ButtonKind.ghost,
                onPressed: onConfigure,
              ),
            ],
          ),
          const Divider(height: 1),
          if (slots.isEmpty)
            const SizedBox(
              height: 140,
              child: EmptyState(
                message: '还没有选账号',
                icon: Icons.person_off_outlined,
              ),
            )
          else
            for (final (i, s) in slots.indexed)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Text(
                  '${i + 1}',
                  style: TextStyle(
                    fontSize: Zm5Text.body,
                    fontWeight: FontWeight.w500,
                    color: context.zc.muted,
                  ),
                ),
                title: Text(
                  names[s.accountId] ?? s.accountId,
                  style: const TextStyle(fontSize: Zm5Text.body),
                ),
                trailing: Text(
                  '档${s.slot + 1}',
                  style: TextStyle(fontSize: Zm5Text.bodySm, color: context.zc.muted),
                ),
              ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Gaps.sm),
            child: Text(
              '${cfg.claimReward ? '领奖' : '只打不领'} · '
              '${slots.length == 1 && cfg.soloMultiReward ? '单人领多人奖励 · ' : ''}'
              '${cfg.runs} 局 · 每局 ${cfg.secondsPerRun} 秒'
              '${kMultiplayerEnabled ? '' : ' · 暂未开放'}',
              style: TextStyle(fontSize: Zm5Text.bodySm, color: context.zc.muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// 战力按“万”显示（与日常文案统一：`需 75w`）。
String _w(int v) {
  if (v >= 10000) {
    final w = v / 10000.0;
    return '${w.toStringAsFixed(w >= 100 ? 0 : 1)}w';
  }
  return '$v';
}

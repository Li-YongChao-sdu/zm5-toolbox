import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../core/util.dart';
import '../../domain/account.dart';
import '../../domain/job.dart';
import '../../domain/plan.dart';
import '../../domain/run.dart';
import '../../domain/run_events.dart';
import '../nav.dart';

/// 一个已解析的目标：账号 · 存档 · 日常方案。
typedef BatchRes = ({Account account, SlotInfo slot, SlotPlan plan});

/// 「一键」页里**要跨部件共享的状态**：当前选中一键方案 + 忙态。
///
/// `_narrowDetail`（窄屏布局开关）这类**纯界面态**仍留在页面 `State`（P3）。
/// 不可变 + 手写 [copyWith]，不引 codegen、不加依赖。
class BatchPageState {
  const BatchPageState({this.jobId, this.busy = false});

  /// 当前选中一键方案 id（不在列表里时由 [BatchPageController.currentJob]
  /// 回落到第一个）。
  final String? jobId;

  /// 忙态：**本页触发的那一次**一键执行已进入引擎（进度文案据此显示）。
  ///
  /// 「按钮要不要置灰」不看它 —— 那看 `runs.control`（全局唯一真源：日常页 /
  /// 后台正在跑也算），否则「别的页面在跑时这里的 ▶ 还能点」（2026-10-30 报的 bug）。
  final bool busy;

  BatchPageState copyWith({String? jobId, bool? busy}) => BatchPageState(
        jobId: jobId ?? this.jobId,
        busy: busy ?? this.busy,
      );
}

/// 「一键」页控制器：把原来挂在 `_BatchPageState` 上的「数据 + 编排」收进来 ——
/// widget 只 `ref.watch` 它自动重建。
///
/// 只依赖 `lib/services/` 与 `lib/domain/`（A7）；业务能力一律走既有 service
/// （`JsonRepos` 的方案增删改 / `RunService` 的执行与停止），不另建缓存（P4）。
/// 需要 `context` 的弹框（配置 / 重命名 / 删除确认 / 危险确认 / 右键菜单 / 轻提示）
/// 留在页面 UI：UI 弹框拿结果，这里改状态 / 跑动作。
///
/// 运行进度是**全局**状态（`runProgressProvider`，跨页共享），不搬进本控制器；
/// 本控制器只在触发 / 收尾时把文案写进去（经注入的 [onProgress]），并在构造时
/// 与引擎**当前**状态对齐（否则「跑起来后切走」会让按钮永久置灰）。
class BatchPageController extends StateNotifier<BatchPageState> {
  BatchPageController({
    required this.rt,
    required this.onProgress,
    required String? initialJobId,
  }) : super(BatchPageState(jobId: initialJobId)) {
    _sub = rt.events.stream.listen(_onEvent);
    onProgress(rt.runs.running ? rt.runs.progress : '');
  }

  /// 运行时（服务对象集合）：方案仓库 / 执行服务 / 引擎事件都走它。
  final AppRuntime rt;

  /// 把进度文案写进全局 `runProgressProvider`（UI 注入）。
  final void Function(String) onProgress;

  StreamSubscription<EngineEvent>? _sub;

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------ 选中

  /// 选中某方案。
  void selectJob(String id) => state = state.copyWith(jobId: id);

  /// 全部方案（`JsonRepos` 现读）。
  List<Job> jobs() => rt.repos.jobs();

  /// 当前方案：选中不在列表里 → 回落到第一个；空 → null。
  Job? currentJob(List<Job> jobs) {
    if (jobs.isEmpty) return null;
    for (final j in jobs) {
      if (j.id == state.jobId) return j;
    }
    return jobs.first;
  }

  // ------------------------------------------------------------ 解析

  /// 把一份方案的勾选目标解析成「账号 · 档 ▸ 方案」（跳过账号/槽/方案已不存在的）。
  List<BatchRes> resolved(List<Account> accounts, Job? job) {
    if (job == null) return const <BatchRes>[];
    final out = <BatchRes>[];
    for (final t in job.targets) {
      Account? a;
      for (final x in accounts) {
        if (x.id == t.accountId) a = x;
      }
      if (a == null) continue;
      final s = a.slotOrNull(t.slot);
      if (s == null || s.status == 0) continue;
      SlotPlan? p;
      for (final x in s.plans) {
        if (x.id == t.planId) p = x;
      }
      if (p == null) continue;
      out.add((account: a, slot: s, plan: p));
    }
    return out;
  }

  /// 真正能跑的目标 = 有步骤且非空槽。
  List<BatchRes> runnable(List<BatchRes> resolved) => [
        for (final r in resolved)
          if (r.plan.steps.isNotEmpty) r,
      ];

  /// 解析结果 → 引擎执行目标。
  List<RunTarget> toRunTargets(List<BatchRes> resolved) => [
        for (final r in resolved)
          RunTarget(
            account: r.account,
            slot: r.slot.index,
            planId: r.plan.id,
            planName: r.plan.name,
            steps: r.plan.steps,
          ),
      ];

  /// 当前这份方案里**所有可运行**的执行目标。
  List<RunTarget> runnableTargets() =>
      runnableTargetsOf(currentJob(jobs()));

  /// **某一份**一键方案里所有可运行的目标（左栏每一行的 ▶ 按它判「有没有可跑的」）。
  List<RunTarget> runnableTargetsOf(Job? job) =>
      toRunTargets(runnable(resolved(rt.accounts.list(), job)));

  /// 这一份一键方案有没有可执行的目标（空 → 行内 ▶ 置灰并说明原因）。
  ///
  /// 多人方案看自己的配置是否完整（槽位 / 关卡 / 次数），不看日常清单。
  bool hasRunnable(Job job) {
    if (job.kind == JobKind.multiplayer) {
      return job.multiplayer?.validate() == null;
    }
    return runnableTargetsOf(job).isNotEmpty;
  }

  // ------------------------------------------------------------ 执行

  /// 触发「一键日常」（**某一份**一键方案）：置忙 + 进度归零 + 交给引擎
  /// （同账号串行、跨账号并发）。
  ///
  /// 返回 `false` = 这一次根本没跑起来（已有执行在进行 / 目标为空）。此时**不能**
  /// 把忙态挂上去：引擎不会发 `runFinish`，`busy` 会永远挂着、列表永久置灰。
  bool launch(List<RunTarget> targets, {String jobId = ''}) {
    if (targets.isEmpty) return false;
    // 全局唯一真源：别的页面（日常页单个任务 / 后台自动跑）正在执行时，
    // 引擎会直接忽略本次请求（`runMany` 里 `if (running)`），别让它看起来成功了。
    if (rt.runs.running || rt.multiplayer.running) return false;
    // **总方案级**：日志打「开始一键日常 / 一键日常结束」框 + `账号[X] [i/N]` 前缀。
    // `jobId` 让一键页左栏那一行认出「是我在跑」，从而把 ▶ 换成 ⏹。
    final future = rt.runs.runMany(
      targets: targets,
      level: RunLevel.totalPlan,
      jobId: jobId,
    );
    state = state.copyWith(busy: true);
    onProgress('0 / ${targets.length}');
    unawaited(future);
    return true;
  }

  /// 请求停止（当前账号跑完这一步后不再继续）。
  Future<void> stop() => rt.runs.stop();

  // ------------------------------------------------------------ 方案增删改

  /// 新建一键方案（默认名按现有数量），并选中它。返回新方案（UI 随后弹配置框）。
  Future<Job> newJob() async {
    final job = Job(id: genId('job'), name: '一键方案 ${rt.repos.jobs().length + 1}');
    await rt.repos.putJob(job);
    if (!mounted) return job;
    state = state.copyWith(jobId: job.id);
    return job;
  }

  /// 删除一键方案（确认框在 UI）。
  Future<void> deleteJob(Job job) async {
    await rt.repos.removeJob(job.id);
    if (!mounted) return;
    state = BatchPageState(busy: state.busy);
  }

  /// 保存一键方案（改名 / 改配置后落盘并刷新左栏列表）。
  Future<void> saveJob(Job job) async {
    await rt.repos.putJob(job);
    if (!mounted) return;
    state = state.copyWith();
  }

  /// 重命名（名称对话框在 UI，UI 把结果传进来）。
  Future<void> renameJob(Job job, String name) async {
    job.name = name;
    await saveJob(job);
  }

  // ------------------------------------------------------------ 内部

  /// 引擎事件：账号跑完 → 刷新进度文案；整次收尾 → 清进度 + 落忙态。
  void _onEvent(EngineEvent e) {
    if (!mounted) return;
    if (e.phase == RunPhase.accountFinish) {
      onProgress(rt.runs.progress);
    } else if (e.phase == RunPhase.runFinish) {
      onProgress('');
      state = state.copyWith(busy: false);
    }
  }
}

/// 「一键」页控制器 provider。
///
/// **autoDispose 是硬要求**：页面 `State` dispose → 无人监听 → 状态回收
/// （离开一键页再回来，忙态清空，与旧 `State.dispose()` 一致；选中方案本身靠
/// `batchJobIdProvider` 跨页保留 —— 构造时读回、切换时由页面写回）。
/// 非 autoDispose 会让状态**跨页面残留** —— 那是行为改变。
final batchPageControllerProvider = StateNotifierProvider.autoDispose<
    BatchPageController, BatchPageState>((ref) {
  return BatchPageController(
    rt: ref.read(runtimeProvider),
    // 初始选中读跨页保留的 `batchJobIdProvider`（构造期读，不在 widget 生命周期里改它）。
    initialJobId: ref.read(batchJobIdProvider),
    onProgress: (v) => ref.read(runProgressProvider.notifier).state = v,
  );
});

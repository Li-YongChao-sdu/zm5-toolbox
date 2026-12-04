import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../core/util.dart';
import '../../domain/account.dart';
import '../../domain/plan.dart';
import '../../domain/run.dart';
import '../../domain/schedule.dart';
import '../../services/forum_signin_service.dart';
import '../../tasks/task.dart';
import '../nav.dart';

/// 日常页里**要跨部件共享的状态**：搜索 / 当前方案 / 跳转序号。
///
/// 只有「数据 + 行为」在这儿；纯界面态（输入框 `TextEditingController`、滚动、
/// `TabController`，以及需要 `context` 的弹框与 `_snack`）仍留在 widget ——
/// 见 `pages/daily_page.dart` 的 `_DailyPageState`（P3）。
/// 不可变 + 手写 [copyWith]，不引 codegen、不加依赖。
class DailyPageState {
  const DailyPageState({
    this.search = '',
    this.searchOpen = false,
    this.jump,
    this.planId = '',
  });

  /// 搜索关键词（搜索展开时**跨分栏**过滤 / 结果浮层用）。
  ///
  /// 输入框的 `TextEditingController` 由 widget 自己持有；这里存同一份供过滤。
  final String search;

  /// 搜索入口是否展开（默认只显示一个小图标，不占垂直高度）。
  final bool searchOpen;

  /// 搜索选中的任务 + 一次递增的序号。
  ///
  /// 序号进 `DefaultTabController` 的 key：**连点同一个分栏**也要真的切过去
  /// （key 不变的话 `initialIndex` 的改动会被忽略，用户会以为点了没反应）。
  final ({String type, int seq})? jump;

  /// 当前所选方案 id（空 = 跟随槽的首个方案）。
  final String planId;

  DailyPageState copyWith({
    String? search,
    bool? searchOpen,
    ({String type, int seq})? jump,
    String? planId,
  }) => DailyPageState(
    search: search ?? this.search,
    searchOpen: searchOpen ?? this.searchOpen,
    jump: jump ?? this.jump,
    planId: planId ?? this.planId,
  );
}

/// 日常页控制器：把原来挂在 `_DailyPageState` 上的「数据 + 行为」收进来 ——
/// widget 只 `ref.watch` 它自动重建，**不再需要 `setState`**。
///
/// 业务动作**不另建缓存**（P4）：一律转调既有的服务 / 门面（`services/`、
/// `domain/`），并落盘走 `runtime.accounts.put`。
///
/// **需要 `context` 的一律留在 widget**：参数弹层 / 方案对话框 / 危险确认 / 轻提示，
/// 约定是「UI 弹框拿结果 → 控制器改状态 / 跑动作」（见 `pages/daily_page.dart`）。
class DailyPageController extends StateNotifier<DailyPageState> {
  DailyPageController(
    this._ref, {
    required String planId,
    required String search,
  }) : super(
         DailyPageState(
           planId: planId,
           search: search,
           // 恢复过来的关键词非空 → 直接展开，别让用户再点一次图标。
           searchOpen: search.trim().isNotEmpty,
         ),
       );

  final Ref _ref;

  AppRuntime get _rt => _ref.read(runtimeProvider);

  // ------------------------------------------------------------ 搜索

  /// 关键词变了（输入框 `onChanged`）。
  void setSearch(String v) {
    _ref.read(dailySearchProvider.notifier).state = v;
    state = state.copyWith(search: v);
  }

  /// 展开 / 收起搜索入口。
  void setSearchOpen(bool v) => state = state.copyWith(searchOpen: v);

  /// 跳到某任务所在的**分栏**（刷图 / 活动副本 / 杂项），并收掉搜索结果。
  ///
  /// 输入框文本由 widget 自己 `clear()` 补一刀（`TextEditingController` 在 widget 侧）。
  void jumpToTask(DailyTaskInfo info) {
    _ref.read(dailySearchProvider.notifier).state = '';
    state = state.copyWith(
      search: '',
      // 跳完收掉搜索入口，把 tab 行的空间还回去。
      searchOpen: false,
      jump: (type: info.type, seq: (state.jump?.seq ?? 0) + 1),
    );
  }

  // ------------------------------------------------------------ 方案解析

  /// 当前所选方案（下拉切槽后按 [DailyPageState.planId] 解析，落不到就回首个）。
  ///
  /// **纯读**：不在这里建方案 —— `build` 期间不许改数据（否则「默认方案」会
  /// 随重建时序时有时无）。没有方案就返回 null。
  SlotPlan? planOf(SlotInfo s) {
    for (final p in s.plans) {
      if (p.id == state.planId) return p;
    }
    return s.plans.isEmpty ? null : s.plans.first;
  }

  /// 确保槽里至少有一个方案（**显式动作**里调，不在 `build` 里调）。
  SlotPlan ensurePlan(SlotInfo s) {
    if (s.plans.isEmpty) {
      s.plans.add(
        Plan(id: SlotInfo.defaultPlanId, name: '默认方案', steps: <PlanStep>[]),
      );
    }
    return planOf(s)!;
  }

  /// 切换当前方案（下拉 `onChanged`）。
  void selectPlan(String id) {
    _ref.read(dailyPlanIdProvider.notifier).state = id;
    state = state.copyWith(planId: id);
  }

  // ------------------------------------------------------------ 方案增删改

  /// 新建方案并切到它（对话框由 UI 弹，[name] 已去空白且非空）。
  Future<void> newPlan(Account a, SlotInfo s, String name) async {
    final p = Plan(id: genId('plan'), name: name, steps: <PlanStep>[]);
    s.plans.add(p);
    if (mounted) {
      _ref.read(dailyPlanIdProvider.notifier).state = p.id;
      state = state.copyWith(planId: p.id);
    }
    await _rt.accounts.put(a);
  }

  /// 重命名方案（对话框由 UI 弹，[name] 已非空且与旧名不同）。
  Future<void> renamePlan(Account a, SlotPlan plan, String name) async {
    plan.name = name;
    state = state.copyWith();
    await _rt.accounts.put(a);
  }

  /// 保存方案级定时（只决定启动时间；任务是否后台继续在步骤配置里）。
  Future<void> setPlanSchedule(
    Account a,
    SlotPlan plan,
    ScheduleConfig cfg,
  ) async {
    plan.schedule = cfg;
    state = state.copyWith();
    await _rt.accounts.put(a);
  }

  /// 删除方案（确认框由 UI 弹）—— 允许删到 0 个。
  Future<void> deletePlan(Account a, SlotInfo s, SlotPlan plan) async {
    final cur = planOf(s);
    s.plans.remove(plan);
    if (cur?.id == plan.id) {
      _ref.read(dailyPlanIdProvider.notifier).state = '';
      state = state.copyWith(planId: '');
    }
    // 删到 0 个方案时界面要立刻回落到空状态（不能等落盘通知）。
    if (mounted) state = state.copyWith();
    await _rt.accounts.put(a);
  }

  // ------------------------------------------------------------ 清单增删改

  /// 加入一步（任务 → 当前方案；有配置项时 [params] 由 UI 的参数弹窗给）。
  Future<void> addStep(
    Account a,
    SlotPlan plan,
    DailyTaskInfo info,
    Map<String, Object?> params, {
    bool autoContinue = true,
  }) async {
    final step = PlanStep(
      taskType: info.type,
      params: params,
      autoContinue: autoContinue,
    );
    plan.steps.add(step);
    // 执行中增删步骤也同步进度长度，否则 trace 的旧长度会让拖拽换算越界。
    _rt.runs.trace.syncPlanLength(a.id, plan.id, plan.steps.length);
    state = state.copyWith();
    // 加入方案时**不提前入后台队列**：即使勾了「后台继续」，也要等方案执行到这一步、
    // 没跑完时才由 _onStepSettled 入队（用户 2026-11-05）。
    await _rt.accounts.put(a);
  }

  /// 移除某一步。
  Future<void> removeStep(Account a, SlotInfo s, int index) async {
    final plan = ensurePlan(s);
    if (index < 0 || index >= plan.steps.length) return;
    plan.steps.removeAt(index);
    _rt.runs.trace.planOf(a.id, s.index, plan.id)?.removeAt(index);
    state = state.copyWith();
    await _rt.accounts.put(a);
  }

  /// 清空方案清单（确认框由 UI 弹）。
  Future<void> clearSteps(Account a, SlotPlan plan) async {
    plan.steps.clear();
    _rt.runs.trace.clearPlan(a.id, plan.id);
    state = state.copyWith();
    await _rt.accounts.put(a);
  }

  /// 拖动排序：把第 [oldIndex] 步移到 [newIndex]。
  Future<void> reorderSteps(
    Account a,
    SlotInfo slot,
    SlotPlan plan,
    int oldIndex,
    int newIndex,
  ) async {
    // 拖拽回调可能在清单已被清空/删除后才到（异步），越界直接忽略，
    // 不在这里抛 RangeError（用户 2026-11-11 的未捕获异常）。
    if (oldIndex < 0 || oldIndex >= plan.steps.length) return;
    if (newIndex < 0 || newIndex >= plan.steps.length) return;
    if (oldIndex == newIndex) return;
    final item = plan.steps.removeAt(oldIndex);
    plan.steps.insert(newIndex, item);
    // 执行进度按位置存，同步移动，否则新拖到该位置的任务会读到旧任务的红色。
    _rt.runs.trace.planOf(a.id, slot.index, plan.id)?.reorder(
      oldIndex,
      newIndex,
      length: plan.steps.length,
    );
    state = state.copyWith();
    await _rt.accounts.put(a);
  }

  /// 把方案模板里的任务**追加**到当前方案末尾（不覆盖原步骤），返回新增条数。
  ///
  /// 参数按模板原样拷贝；同样不提前入队，等方案执行到对应步骤时再入后台。
  Future<int> appendPlanTemplate(
    Account a,
    SlotInfo s,
    SlotPlan plan,
    String templateId,
  ) async {
    final oldCount = plan.steps.length;
    final merged = _rt.templates.appendPlanTemplate(templateId, plan);
    plan.steps
      ..clear()
      ..addAll(merged.steps);
    _rt.runs.trace.syncPlanLength(a.id, plan.id, plan.steps.length);
    state = state.copyWith();
    await _rt.accounts.put(a);
    return plan.steps.length - oldCount;
  }

  /// 写回某一步的参数（参数弹窗的返回值由 UI 拿）。
  Future<void> setStepParams(
    Account a,
    SlotInfo s,
    int index,
    Map<String, Object?> params,
  ) async {
    ensurePlan(s).steps[index].params = params;
    state = state.copyWith();
    await _rt.accounts.put(a);
  }

  // ------------------------------------------------------------ 运行

  /// 发起一次执行（空清单提示 / 危险确认 / 轻提示都由 UI 处理）。
  ///
  /// 返回给 UI 的「已开始」提示文案（与旧实现同一句）。
  String runSteps(
    Account a,
    int slot,
    List<PlanStep> steps, {
    String planId = '',
    String planName = '',
    RunLevel level = RunLevel.accountPlan,
  }) {
    unawaited(
      _rt.runs.runOne(
        RunTarget(
          account: a,
          slot: slot,
          planId: planId,
          planName: planName,
          steps: steps,
        ),
        level: level,
      ),
    );
    return '已开始：${a.label}·档$slot${planName.isEmpty ? '' : '「$planName」'}'
        '（${steps.length} 项）';
  }

  // ------------------------------------------------------------ 签到记录

  /// 进日常页时**只读**查一次「论坛群组签到今天签没签」（不触发签到、不代替用户动作）。
  ///
  /// 只在「账号在线 + 有 4399 网页登录态」时发；按当日缓存（当天已记 → 跳过）。
  /// 查不到 / 没签 → 什么都不做（**不猜**）。查到已签 → 写当日记录再重建，
  /// 状态芯片随即显示「已完成 · 连续 N 天」。
  Future<void> refreshForumSignin() async {
    final a = _ref.read(currentAccountProvider);
    final rec = _ref.read(forumSigninRecordProvider);
    if (a == null || rec == null) return;
    final rt = _rt;
    if (!rt.registry.isOnline(a.id) || a.webCookies.isEmpty) return;
    final wrote = await refreshForumSigninRecord(
      record: rec,
      accountId: a.id,
      date: rt.clock.now(),
      webCookies: a.webCookies,
    );
    if (wrote && mounted) state = state.copyWith();
  }
}

/// 日常页控制器 provider。
///
/// **autoDispose 是硬要求**：状态跟随页面生灭 —— 离开日常页再回来，
/// 搜索展开态 / 跳转序号都不残留（与旧 `State.dispose()` 清空一致）；关键词 /
/// 选中方案按原口径继续由 `dailySearchProvider` / `dailyPlanIdProvider` 跨页保留。
final dailyPageControllerProvider =
    StateNotifierProvider.autoDispose<DailyPageController, DailyPageState>((
      ref,
    ) {
      final q = ref.read(dailySearchProvider);
      return DailyPageController(
        ref,
        planId: ref.read(dailyPlanIdProvider),
        search: q,
      );
    });

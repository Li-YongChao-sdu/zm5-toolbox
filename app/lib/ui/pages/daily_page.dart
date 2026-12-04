import 'dart:async';
import 'dart:convert' show jsonEncode;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../domain/account.dart';
import '../../domain/gameinfo.dart';
import '../../domain/plan.dart';
import '../../domain/run.dart' show RunLevel;
import '../../services/double11_dog_ops.dart';
import '../../services/garden_ops.dart';
import '../../services/pet_collect_ops.dart';
import '../../tasks/registry.dart';
import '../../tasks/task.dart';
import '../nav.dart';
import '../state/daily_page_controller.dart';
import '../widgets/adaptive_stack.dart';
import '../widgets/daily/content.dart';
import '../widgets/daily/list_pane.dart';
import '../widgets/daily/plan_dialog.dart';
import '../widgets/daily/schedule_dialog.dart';
import '../widgets/daily/step_list.dart';
import '../widgets/daily/task_detail_popup.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/toast.dart';
import '../widgets/zm5_button.dart';

// 页面壳对外仍暴露这几件（测试 `test/ui/daily_page_test.dart`、
// `task_detail_popup_test.dart`、`daily_search_sort_test.dart` 直接 import 本页面文件）。
export '../widgets/daily/search.dart';
export '../widgets/daily/status_chip.dart';
export '../widgets/daily/task_detail_popup.dart';

/// 「增加」到方案前的重复校验（用户 2026-11-04）。
///
/// 每类任务一条；**主线（`dungeon_main`）、消耗品使用（`consumable_use`）与
/// 道具出售（`bag_sell_items`）例外** —— 同一类型下不同关卡 / 不同道具清单分开配，
/// 可以加多个步骤。返回非空 = 拦下并把这句话提示给用户。
String? dailyTaskAddBlocked(List<PlanStep> steps, DailyTaskInfo info) {
  if (info.type == 'dungeon_main' ||
      info.type == 'consumable_use' ||
      info.type == 'bag_sell_items') {
    return null;
  }
  if (steps.any((e) => e.taskType == info.type)) {
    return '清单里已有「${info.title}」—— 每类任务跑一次就够';
  }
  return null;
}

/// 日常页 · 三栏：左 = 账号▸槽树（编辑目标），中 = 该槽所选方案的清单 +
/// 运行本方案，右 = Tab 结构（任务列表表格 + 预留扩展 Tab）。
///
/// 「按状态排序」「搜索匹配」两个纯函数已拆到 `widgets/daily/search.dart`；各栏部件
/// （任务行 / 任务列表 / 步骤行 / 状态芯片 / 详情弹层 / 方案对话框）拆到
/// `widgets/daily/`；三栏本身也拆成**子控件** —— 中栏 [DailyListPane]、
/// 右栏「任务库」[DailyTaskLibrary]（`widgets/daily/content.dart`，自带取数缓存与
/// 刷图档位编辑器）、步骤清单 [DailyStepList]。本文件只保留页面壳 + 需要 `context`
/// 的弹框 / 轻提示。
///
/// **数据 + 行为**（搜索状态 / 所选方案 / 方案与清单的增删改 / 运行编排 / 签到记录刷新）
/// 在控制器 [DailyPageController]（`lib/ui/state/daily_page_controller.dart`）。
/// 本页**只订阅「所选方案 id」**：搜索 / 展开 / 跳转只影响右栏，由 [DailyTaskLibrary]
/// 自己订阅 —— 输入框每敲一个字不再重建整页。
/// 自己订阅 —— 输入框每敲一个字不再重建整页。
class DailyPage extends ConsumerStatefulWidget {
  const DailyPage({super.key});

  @override
  ConsumerState<DailyPage> createState() => _DailyPageState();
}

class _DailyPageState extends ConsumerState<DailyPage>
    with SingleTickerProviderStateMixin {
  /// 搜索框里的关键词（输入框本身也要它；**关键词**同步进控制器供过滤）。
  final TextEditingController _search = TextEditingController();

  /// 步骤上下文缓存：镜像版本没变就复用，执行进度（trace）触发重建时不重算。
  final _StepContextCache _stepCtxCache = _StepContextCache();

  /// 执行期冻结左栏版本号（与右栏任务库同一套判据）。
  ///
  /// 刷图时每 500ms 就有一条回包推版本号；左栏若照单全收，会把方案里每一步
  /// 重新展开参数 + 跑全套规则（用户 2026-11-11 报刷图 CPU 10%+）。跑起来时
  /// 用开跑那一刻的版本号，跑完再按最新版本重算一次。
  final DailyTaskLibraryFreeze _paneFreeze = DailyTaskLibraryFreeze();

  /// 上一次冻结用的运行时：运行时整体换掉时，冻结的版本号属于旧运行时。
  AppRuntime? _freezeRuntime;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // 切页回来时恢复输入框文本（控制器在构造时已从 `dailySearchProvider` 恢复同一份）。
    _search.text = ref.read(dailySearchProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 进日常页时**只读**刷一次论坛签到当日记录（fire-and-forget）。
      unawaited(
        ref.read(dailyPageControllerProvider.notifier).refreshForumSignin(),
      );
    });
  }

  /// 控制器（改数据 / 行为都经它）。`ref.read` 取 notifier：值稳定，build 内外都能用。
  DailyPageController get _c => ref.read(dailyPageControllerProvider.notifier);

  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // 只订阅「所选方案 id」：切方案时左栏要跟着换。搜索 / 展开 / 跳转只影响右栏，
    // 由 `DailyTaskLibrary` 自己订阅 —— 不再整页跟着重建。
    ref.watch(dailyPageControllerProvider.select((st) => st.planId));
    // 控制器换了新状态且**搜索态没变** = 清单增删改 / 改名 / 排序 / 定时 → 左栏要重画。
    // 搜索 / 展开 / 跳转只影响右栏，这里不跟着重建（否则敲一个字又把左栏重画一遍）。
    // 切方案由上面的 select 负责，这里跳过。
    ref.listen(dailyPageControllerProvider, (prev, next) {
      if (prev == null) return;
      if (prev.planId != next.planId) return;
      if (prev.search != next.search) return;
      if (prev.searchOpen != next.searchOpen) return;
      if (prev.jump?.seq != next.jump?.seq) return;
      if (!mounted) return;
      setState(() {});
    });

    final accounts = ref.watch(accountsProvider);
    final acc = ref.watch(currentAccountProvider);
    final slot = ref.watch(currentSlotProvider);
    // 注意：镜像 / 状态 / 配置三个版本号**不在页面壳订阅** —— 跑图时镜像每秒变
    // 好几次，整页（三栏）跟着重建是卡顿的来源之一。订阅下沉到左栏 Consumer 与
    // 右栏 DailyTaskLibrary（它自己已订阅），页面壳只管账号 / 档切换。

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
    if (acc == null || slot == null) {
      return const Card(
        child: EmptyState(
          message: '还没有选择账号和存档',
          icon: Icons.account_tree_outlined,
        ),
      );
    }

    // 闭包内不会保留类型提升 —— 先固定成非空局部量（空状态的新建入口也要用）。
    final curAcc = acc;
    final curSlot = slot;

    // 配置门：hotTables 未就绪（首次启动还在下载 / 失败）时显示加载中或重试，
    // 不渲染任务库（状态评估依赖配置，会误判）。顶部导航仍可切到其他页。
    final gi = ref.read(runtimeProvider).gameInfo;
    return ListenableBuilder(
      listenable: Listenable.merge([gi.hotTablesReady, gi.update]),
      builder: (context, _) {
        if (!gi.hotTablesReady.value) {
          return _configPane(
            gi.update,
            gi.refresh,
          );
        }
        return _buildPlanContent(curAcc, curSlot);
      },
    );
  }

  /// 配置加载中 / 失败重试面板。
  /// 只收 ui 层可见的类型（GameInfoUpdate 在 domain），不 import gameinfo（A7）。
  Widget _configPane(
    ValueNotifier<GameInfoUpdate> update,
    VoidCallback onRetry,
  ) {
    final u = update.value;
    if (u.failed) {
      return Card(
        child: EmptyState(
          message: '配置加载失败${u.error == null ? '' : '：${u.error}'}',
          icon: Icons.cloud_off_outlined,
          action: Zm5Button(
            label: '重试',
            icon: Icons.refresh,
            kind: Zm5ButtonKind.primary,
            onPressed: onRetry,
          ),
        ),
      );
    }
    return Card(
      child: EmptyState(
        message: u.busy ? '正在加载配置… ${u.detail}'.trim() : '正在加载配置…',
        icon: Icons.hourglass_top_outlined,
      ),
    );
  }

  Widget _buildPlanContent(Account curAcc, SlotInfo curSlot) {
    // 解析所选方案（切槽 / 方案被删时自动落回首个方案）。
    final plan = _c.planOf(curSlot);

    if (plan == null) {
      // 方案被删光了：**左栏**给「还没有方案」空状态（保留「新建方案」入口），
      // **右栏照常渲染** —— 用户仍能单独挑任务跑，不必先有方案（用户报的 bug）。
      return ListenableBuilder(
        listenable: ref.read(runtimeProvider).runs.trace,
        builder: (context, _) => AdaptiveStack(
          list: _emptyPlanPane(curAcc, curSlot),
          detail: _taskLibrary(curAcc, curSlot, null),
        ),
      );
    }

    final curPlan = plan;

    return ListenableBuilder(
      listenable: ref.read(runtimeProvider).runs.trace,
      // Material 3 supporting pane：清单与任务区**都要看**，所以窄屏不是
      // 「一次只显示一个」，而是重排成上下堆叠（比例仍是 2:3）。
      //
      // 搜索入口嵌在右栏的 tab 行里（用户 2026-10-14：原来挂最上面太占地方），
      // 结果列表在右栏内用 `Stack` **浮在**内容上，而不是把下面的面板顶下去。
      builder: (context, _) => AdaptiveStack(
        // 左栏单独订阅版本号：镜像变化只重建左栏，不重建整页。
        // **执行期冻结**：跑图时每 500ms 一条回包，左栏只需在开跑那一刻判一次。
        list: Consumer(
          builder: (context, ref, _) {
            final runtime = ref.read(runtimeProvider);
            if (!identical(runtime, _freezeRuntime)) {
              _freezeRuntime = runtime;
              _paneFreeze.reset();
              _stepCtxCache.reset();
            }
            final versions = _paneFreeze.apply(
              running: runtime.runs.trace.running,
              mirrorRevision: ref.watch(mirrorRevisionProvider),
              catalogRevision: ref.watch(catalogRevisionProvider),
              stateRevision: ref.watch(stateRevisionProvider),
            );
            return _listPane(curAcc, curSlot, curPlan, versions);
          },
        ),
        detail: _taskLibrary(curAcc, curSlot, curPlan),
      ),
    );
  }

  // ------------------------------------------------------------------

  /// 中栏子控件：把当前方案清单要的数据 + 动作装配成 [DailyListPane]。
  ///
  /// [versions] 是**这次重建该用的版本号**（执行期是冻结值，见 [_paneFreeze]）。
  Widget _listPane(
    Account a,
    SlotInfo s,
    SlotPlan plan,
    ({int mirror, int catalog, String state}) versions,
  ) => DailyListPane(
    account: a,
    slot: s,
    plan: plan,
    engine: ref.watch(executabilityEngineProvider),
    runtime: ref.read(runtimeProvider),
    // 步骤清单行缓存的失效判据（存档 | 活动配置 | 签到记录任一变化都重算）。
    revision: versions.state,
    // **方案清单的四态不读配置**（用户 2026-11-07 拍板：四态本来是还没配置任务时
    // 的显示，配置不存在，从何读起）：上下文一律**不带步骤参数**。配置只影响 run
    // —— 跑前检查与日志按 `step.params` 判（`engine/pipeline.dart`）。
    // 唯一例外：「时光能量换次数」开关会改变四态（免费次数用完但还能兑换 →
    // 可执行），所以只把这一项透传进去（用户 2026-11-11）。
    // 按镜像版本缓存：版本没变（如只是执行进度刷新）直接复用，不重算。
    contextForStep: (params) {
      return _stepCtxCache.get(
        '${a.id}|${s.index}|${versions.mirror}',
        params,
        () => _taskContext(s, account: a, stepParams: _buySwitchOnly(params)),
      );
    },
    onSelectPlan: _c.selectPlan,
    onNewPlan: () => _newPlan(a, s),
    onRenamePlan: (p) => _renamePlan(a, s, p),
    onDeletePlan: (p) => _deletePlan(a, s, p),
    onSchedulePlan: () => _schedulePlan(a, s, plan),
    onRunPlan: () => _runPlan(a, s, plan),
    onClearPlan: () => _clearDailies(a, s, plan),
    onSaveAsTemplate: () => _savePlanAsTemplate(plan),
    onAppendTemplate: () => _appendPlanTemplate(a, s, plan),
    onReorder: (oldIndex, newIndex) =>
        _c.reorderSteps(a, s, plan, oldIndex, newIndex),
    onRemoveStep: (i) => _c.removeStep(a, s, i),
    onOpenParamDialog: (i) => _paramDialog(a, s, index: i),
  );

  /// 右栏子控件：任务库容器（取数 / 缓存都在它里面）。
  Widget _taskLibrary(Account a, SlotInfo? s, SlotPlan? plan) =>
      DailyTaskLibrary(
        account: a,
        slot: s,
        plan: plan,
        searchController: _search,
        onAdd: (info) => _addTask(a, s, plan, info),
        onRun: (info) => _runTask(a, s, info),
        onDetail: _showDetailPopup,
      );

  /// 方案删光后的**左栏空状态**（右栏照常可用）：保留「新建方案」入口，
  /// 别把入口一起藏掉，也别把要单独跑任务的右栏一起清掉。
  Widget _emptyPlanPane(Account a, SlotInfo s) => Card(
    child: EmptyState(
      message: '这个存档还没有方案',
      icon: Icons.inbox_outlined,
      action: Zm5Button(
        label: '新建方案',
        icon: Icons.add,
        kind: Zm5ButtonKind.primary,
        onPressed: () => _newPlan(a, s),
      ),
    ),
  );

  /// 点 ⓘ：在图标下方弹出**进度详情**小弹层（只有活跃度有）。
  void _showDetailPopup(BuildContext btnCtx, TaskDetail detail) {
    final box = btnCtx.findRenderObject();
    final at = box is RenderBox
        ? box.localToGlobal(Offset(box.size.width / 2, box.size.height))
        : const Offset(160, 160);
    showTaskDetailPopup(btnCtx, at, detail);
  }

  /// 可执行性上下文：唯一实现在 `content.dart`（与右栏共用同一份「单一账本」口径）。
  DailyContext _taskContext(
    SlotInfo? slot, {
    Account? account,
    Map<String, Object?> stepParams = const <String, Object?>{},
    Map<String, Map<String, Object?>> stepParamsByType =
        const <String, Map<String, Object?>>{},
    bool taskCatalog = false,
  }) => buildDailyTaskContext(
    ref,
    slot,
    account: account,
    stepParams: stepParams,
    stepParamsByType: stepParamsByType,
    taskCatalog: taskCatalog,
  );

  /// （`_paramsByType` 已随「四态不读配置」收口删除：方案清单的上下文不再带参数。）
  ///
  /// 唯一透传的是「时光能量换次数」（换几次 / 换满，它会改变四态）；普通任务
  /// 在顶层键，刷图项在 `cfg` 里 —— 只把这一项搬到一份最小参数里。刷图项再带上
  /// `mode`：兑换只在部分模式生效（`dungeonItemModeAllowsExchange`），丢了模式就判不准。
  Map<String, Object?> _buySwitchOnly(Map<String, Object?> params) {
    final out = <String, Object?>{};
    final full = params['exchangeFull'] == true;
    final times = params['exchangeTimes'];
    if (full || (times is num && times > 0)) {
      out['exchangeFull'] = full;
      if (times is num) out['exchangeTimes'] = times.toInt();
    }
    final cfg = params['cfg'];
    if (cfg is Map) {
      final cfgTimes = cfg['exchangeTimes'];
      final active =
          cfg['exchangeFull'] == true || (cfgTimes is num && cfgTimes > 0);
      if (active) {
        out['cfg'] = <String, Object?>{
          'exchangeFull': cfg['exchangeFull'] == true,
          if (cfgTimes is num) 'exchangeTimes': cfgTimes.toInt(),
          if (cfg['exchangeMid'] != null) 'exchangeMid': cfg['exchangeMid'],
          if (cfg['mode'] != null) 'mode': cfg['mode'],
        };
      }
    }
    return out;
  }

  /// 右侧「增加」：可选配置（有参数才弹窗）→ 写进当前方案。
  ///
  /// 校验（先选存档 / 每类一条）与参数弹窗留在 UI（要有 `context` + `_snack`）；
  /// 写状态走控制器。
  Future<void> _addTask(
    Account a,
    SlotInfo? slot,
    SlotPlan? plan,
    DailyTaskInfo info,
  ) async {
    if (slot == null || plan == null) {
      _snack('先选一个存档档');
      return;
    }
    // 每类任务一条（刷图项也是一条：模式 + 关卡表 + 材料都在一份配置里）。
    // **主线例外**（用户 2026-11-04）：可以加多次 —— 不同主线关卡分开配。
    final blocked = dailyTaskAddBlocked(plan.steps, info);
    if (blocked != null) {
      _snack(blocked);
      return;
    }
    var params = <String, Object?>{};
    var autoContinue = true;
    final ctx = _taskContext(slot, account: a);
    // **新增任务**路径：按当前启用的默认值模板（没启用就是内置「稳如老狗」）
    // 取这一分类这一关的初值 —— 模板是唯一来源，没有其它根默认值。
    final tinfo = resolveTaskInfo(
      info.toTaskInfo(),
      ctx,
      defaultsFor: (c, l) => ref.read(runtimeProvider).templates.defaultsFor(c, l),
    );
    if (taskNeedsConfig(tinfo)) {
      final r = await showTaskConfigDialog(
        context,
        info: tinfo,
        mode: ParamDialogMode.add,
        ctx: ctx,
        // 加入方案用任务默认值；不读取方案里已有的设定。
        // 后台开关默认关：加入方案不等于直接进后台，需要后台得用户在弹窗里手动打开
        //（用户 2026-11-05）。
        current: const <String, Object?>{},
        autoContinue: false,
        // 灵宠采集在对话框里能单独召回 / 领取 / 采集（用户手动触发）。
        petCollectOps: PetCollectOps.online(
          ref.read(runtimeProvider).registry,
          a.id,
        ),
        // 药园在对话框里能单独种植 / 收获 / 铲除 / 浇琼浆（用户手动触发）。
        gardenOps: GardenOps.online(ref.read(runtimeProvider).registry, a.id),
        // 神汪卡操作面板：点按钮立刻发包（纯运行态，不落配置）。
        double11DogOps: Double11DogOps.online(
          ref.read(runtimeProvider).registry,
          a.id,
        ),
        // 灵宠采集弹窗跟随全局每分钟刷新，不再自己起 30 秒定时器。
        refresh: ref.read(runtimeProvider).runs.trace,
        // 弹窗里换关卡时联动填的默认值也走模板（不读游戏现算值）。
        levelDefaults: (c, l) =>
            ref.read(runtimeProvider).templates.defaultsFor(c, l),
      );
      if (r == null) return;
      params = r.params;
      autoContinue = r.autoContinue;
    }
    await _c.addStep(
      a,
      plan,
      info,
      params,
      autoContinue: autoContinue,
    );
    _snack('已加入「${info.title}」');
  }

  /// 右侧「运行」：可选配置（有参数才弹窗）→ **只跑一次**，不写进方案。
  Future<void> _runTask(Account a, SlotInfo? slot, DailyTaskInfo info) async {
    if (slot == null || slot.status == 0) {
      _snack('这个存档还没有角色数据');
      return;
    }
    var params = <String, Object?>{};
    var autoContinue = true;
    final ctx = _taskContext(slot, account: a);
    // **启动新任务**路径与「新增任务」同一口径：初值只从当前启用模板取。
    final tinfo = resolveTaskInfo(
      info.toTaskInfo(),
      ctx,
      defaultsFor: (c, l) => ref.read(runtimeProvider).templates.defaultsFor(c, l),
    );
    // 支持后台继续的任务（候领 / 循环）**总要先问一次**：此刻能领也好、待完成也好，
    // 这一趟都未必领得完（周末在线后面还有档位要到时间、灵宠采集采完还能再开）。
    // 弹框里只有「后台等候领取 / 后台循环领取」开关，默认打开。
    if (taskNeedsConfig(tinfo)) {
      final r = await showTaskConfigDialog(
        context,
        info: tinfo,
        mode: ParamDialogMode.run,
        ctx: ctx,
        // 直接运行用任务默认值；不读取方案里已有的设定。
        // 后台开关的默认位置由任务自报（药园默认关：仅收菜模式与后台互斥）。
        current: const <String, Object?>{},
        autoContinue: tinfo.backgroundDefault,
        petCollectOps: PetCollectOps.online(
          ref.read(runtimeProvider).registry,
          a.id,
        ),
        // 药园在对话框里能单独种植 / 收获 / 铲除 / 浇琼浆（用户手动触发）。
        gardenOps: GardenOps.online(ref.read(runtimeProvider).registry, a.id),
        // 神汪卡操作面板：点按钮立刻发包（纯运行态，不落配置）。
        double11DogOps: Double11DogOps.online(
          ref.read(runtimeProvider).registry,
          a.id,
        ),
        // 灵宠采集弹窗跟随全局每分钟刷新，不再自己起 30 秒定时器。
        refresh: ref.read(runtimeProvider).runs.trace,
        // 弹窗里换关卡时联动填的默认值也走模板。
        levelDefaults: (c, l) =>
            ref.read(runtimeProvider).templates.defaultsFor(c, l),
      );
      if (r == null) return;
      params = r.params;
      autoContinue = r.autoContinue;
    }
    await _runSteps(a, slot.index, [
      PlanStep(taskType: info.type, params: params, autoContinue: autoContinue),
    ], level: RunLevel.direct);
  }

  // ------------------------------------------------------------------
  // 方案 / 清单操作
  // ------------------------------------------------------------------

  /// 新建方案：对话框（`NewPlanDialog`）留在 UI 取名字，控制器负责建 + 切 + 落盘。
  ///
  /// controller 的生命周期交给对话框自己管（见 NewPlanDialog）——
  /// 不能在 showDialog 返回后立刻 dispose，否则安卓上必现崩溃。
  Future<void> _newPlan(Account a, SlotInfo s) async {
    final name = await showDialog<String>(
      context: context,
      builder: (c) => const NewPlanDialog(),
    );
    final n = name ?? '';
    if (n.isEmpty) return;
    await _c.newPlan(a, s, n);
    _snack('已新建方案「$n」');
  }

  /// 重命名方案：对话框留在 UI，控制器负责改 + 落盘。
  Future<void> _renamePlan(Account a, SlotInfo s, SlotPlan plan) async {
    final name = await showDialog<String>(
      context: context,
      builder: (c) =>
          NewPlanDialog(title: '重命名方案', initial: plan.name, okLabel: '保存'),
    );
    final n = name ?? '';
    if (n.isEmpty || n == plan.name) return;
    await _c.renamePlan(a, plan, n);
    _snack('已重命名为「$n」');
  }

  /// 删除方案：确认框留在 UI，控制器负责删 + 落盘（允许删到 0 个方案）。
  Future<void> _deletePlan(Account a, SlotInfo s, SlotPlan plan) async {
    final ok = await confirm(
      context,
      title: '删除方案「${plan.name}」？',
      message: '将移除该方案的 ${plan.steps.length} 项日常配置，槽的勾选状态不受影响。',
      okLabel: '删除',
    );
    if (!ok) return;
    await _c.deletePlan(a, s, plan);
  }

  Future<void> _runPlan(Account a, SlotInfo s, SlotPlan plan) =>
      _runSteps(a, s.index, plan.steps, planId: plan.id, planName: plan.name);

  /// 把当前方案保存成「方案模板」（模板只编辑、不可执行）。
  Future<void> _savePlanAsTemplate(SlotPlan plan) async {
    final name = await showDialog<String>(
      context: context,
      builder: (c) => NewPlanDialog(
        title: '保存为方案模板',
        initial: plan.name,
        okLabel: '保存',
        labelText: '模板名',
        hintText: '例如：日常全流程 / 只刷材料',
      ),
    );
    final n = (name ?? '').trim();
    if (n.isEmpty || !mounted) return;
    final t = await ref
        .read(runtimeProvider)
        .templates
        .savePlanTemplate(n, plan);
    _snack('已保存方案模板「${t.name}」（可在模板页继续编辑）');
  }

  /// 从方案模板**追加**任务到当前方案（不覆盖原步骤）。
  Future<void> _appendPlanTemplate(
    Account a,
    SlotInfo s,
    SlotPlan plan,
  ) async {
    final svc = ref.read(runtimeProvider).templates;
    final templates = svc.planTemplates();
    if (templates.isEmpty) {
      _snack('还没有方案模板 —— 先到「高级」页新建或导入');
      return;
    }
    final id = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('追加到「${plan.name}」'),
        children: <Widget>[
          for (final t in templates)
            SimpleDialogOption(
              key: Key('append-template-${t.id}'),
              onPressed: () => Navigator.pop(c, t.id),
              child: Text('${t.name}（${t.steps.length} 个任务）'),
            ),
        ],
      ),
    );
    if (id == null || !mounted) return;
    final added = await _c.appendPlanTemplate(a, s, plan, id);
    _snack(added == 0 ? '这个模板里没有任务' : '已追加 $added 个任务到「${plan.name}」');
  }

  /// 清空清单：确认框留在 UI，控制器负责清 + 落盘。
  Future<void> _clearDailies(Account a, SlotInfo s, SlotPlan plan) async {
    final ok = await confirm(
      context,
      title: '清空 ${a.label}·档${s.index}「${plan.name}」？',
      message: '将移除这 ${plan.steps.length} 项日常，勾选状态不受影响。',
      okLabel: '清空',
    );
    if (!ok) return;
    await _c.clearSteps(a, plan);
  }

  // ------------------------------------------------------------------
  // 参数 / 单跑 / 危险
  // ------------------------------------------------------------------

  /// 写回步骤参数走控制器。
  Future<void> _schedulePlan(Account a, SlotInfo s, SlotPlan plan) async {
    final cfg = await showScheduleDialog(
      context,
      current: plan.schedule,
      title: '方案定时 · ${plan.name}',
    );
    if (cfg == null) return;
    await _c.setPlanSchedule(a, plan, cfg);
    _snack(
      cfg.enabled
          ? '已设置定时：${cfg.times.isEmpty ? '08:00' : cfg.times.first}'
          : '已关闭方案定时（仍可直接运行）',
    );
  }

  Future<void> _paramDialog(Account a, SlotInfo s, {int? index}) async {
    if (index == null) return;
    final plan = _c.ensurePlan(s);
    final existing = plan.steps[index];
    // 和右侧任务表共用同一份 TaskInfo（DailyTaskInfo.toTaskInfo），
    // 避免方案配置和加入/运行拿到的 schema 不是同一套。
    final info =
        getDailyTaskInfo(existing.taskType)?.toTaskInfo() ??
        buildTask(existing.taskType)?.info;
    if (info == null) return;
    // **方案编辑 = 落盘值**：把这一步保存的完整参数喂进上下文 —— 刷图的「今日次数」
    // 置灰规则按所选关卡判，其余按参数判的规则（镇妖塔层数 / 选宠 / 噩梦开关）同理。
    final ctx = _taskContext(s, account: a, stepParams: existing.params);

    final result = await showTaskConfigDialog(
      context,
      info: resolveTaskInfo(info, ctx),
      mode: ParamDialogMode.edit,
      current: existing.params,
      ctx: ctx,
      petCollectOps: PetCollectOps.online(
        ref.read(runtimeProvider).registry,
        a.id,
      ),
      gardenOps: GardenOps.online(ref.read(runtimeProvider).registry, a.id),
      // 神汪卡操作面板：点按钮立刻发包（纯运行态，不落配置）。
      double11DogOps: Double11DogOps.online(
        ref.read(runtimeProvider).registry,
        a.id,
      ),
      // 灵宠采集弹窗跟随全局每分钟刷新，不再自己起 30 秒定时器。
      refresh: ref.read(runtimeProvider).runs.trace,
      // 方案配置用已保存的设定值。
      autoContinue: existing.autoContinue,
    );
    if (result == null) return;
    await _c.setStepParams(a, s, index, result.params);
    if (result.autoContinue != existing.autoContinue) {
      await ref
          .read(runtimeProvider)
          .background
          .setStepAutoContinue(
            accountId: a.id,
            slot: s.index,
            planId: plan.id,
            stepIndex: index,
            enabled: result.autoContinue,
          );
    }
  }

  /// 发起一次执行：空清单 / 危险确认 / 轻提示都在 UI（要有 `context`），
  /// 真正发包 + 编排走控制器。
  Future<void> _runSteps(
    Account a,
    int slot,
    List<PlanStep> steps, {
    String planId = '',
    String planName = '',

    /// 日志层级：**单个任务**直跑 → `direct`（不加前缀）；**整份清单** → `accountPlan`。
    RunLevel level = RunLevel.accountPlan,
  }) async {
    if (steps.isEmpty) {
      _snack('清单为空');
      return;
    }
    final rt = ref.read(runtimeProvider);
    if (rt.settings.confirmDanger) {
      final hits = dangerHitsOfSteps(
        steps.map((e) => e.taskType),
        spendTicket: rt.guard.spendTicket,
        irreversible: rt.guard.irreversible,
      );
      if (hits.isNotEmpty &&
          !await confirmDangerSteps(context, hits: hits, action: '这次执行')) {
        return;
      }
    }
    _snack(
      _c.runSteps(
        a,
        slot,
        steps,
        planId: planId,
        planName: planName,
        level: level,
      ),
    );
  }

  // ------------------------------------------------------------------

  /// 轻提示：走**顶部** toast（底部的 SnackBar 会盖住日志面板）。
  void _snack(String msg) {
    if (!mounted) return;
    showTopToast(context, msg);
  }
}

/// 步骤上下文缓存：key = 账号 · 档 · 镜像版本 + 步骤参数。
///
/// 版本一变就清空（旧上下文肯定过期）；版本没变时（trace 执行进度刷新、
/// 同帧多次重建），同参数的步骤直接复用，不再跑 buildContext。账号 / 档也要进
/// key —— 执行期冻结的是版本号，切账号 / 切档时不能拿上一个档的上下文顶替。
class _StepContextCache {
  String? _rev;
  final Map<String, DailyContext> _byParams = <String, DailyContext>{};

  DailyContext get(
    String rev,
    Map<String, Object?> params,
    DailyContext Function() build,
  ) {
    if (_rev != rev) {
      _rev = rev;
      _byParams.clear();
    }
    final key = jsonEncode(params);
    final existing = _byParams[key];
    if (existing != null) return existing;
    final ctx = build();
    _byParams[key] = ctx;
    return ctx;
  }

  /// 运行时被换掉：key 里没有运行时标识，清空以免复用旧运行时的上下文。
  void reset() {
    _rev = null;
    _byParams.clear();
  }
}

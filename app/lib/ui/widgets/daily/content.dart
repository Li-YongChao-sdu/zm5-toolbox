import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../bootstrap.dart';
import '../../../domain/account.dart';
import '../../../domain/bag.dart';
import '../../../domain/plan.dart';
import '../../../services/props_catalog.dart';
import '../../../services/save_state.dart';
import '../../../services/task_catalog.dart';
import '../../../tasks/task.dart';
import '../../state/daily_page_controller.dart';
import 'right_pane.dart';

/// 右侧任务库用到的**一份取数快照**：任务清单 / 可执行性上下文 / 引擎。
///
/// 这些值都从「账号 · 存档 · 方案 + 存档镜像 / 配置版本」现算，与**搜索词无关** ——
/// 敲字只影响显示哪几行，不该把这一份重算一遍。
@visibleForTesting
class DailyTaskLibrarySnapshot {
  const DailyTaskLibrarySnapshot({
    required this.infos,
    required this.ctx,
    required this.engine,
  });

  final List<DailyTaskInfo> infos;
  final DailyContext ctx;

  final ExecutabilityEngine engine;
}

/// 「这一份快照还能不能用」的小缓存：key 没变就复用上一份，变了才重算。
///
/// key = `账号 id | 档 index | 档 status | 方案 id | 镜像版本 | 配置版本 | taskCatalog
/// | 徒弟关系 | 网页登录态`。
/// **搜索词不在 key 里** —— 输入框每敲一个字只重建界面，不重跑这些重活。
@visibleForTesting
class DailyTaskLibraryCache {
  String? _key;
  DailyTaskLibrarySnapshot? _snapshot;

  DailyTaskLibrarySnapshot resolve({
    required String accountId,
    required int slotIndex,
    required int slotStatus,
    required String planId,
    required int mirrorRevision,
    required int catalogRevision,
    String stateRevision = '',
    required bool taskCatalog,
    bool hasStudent = false,
    bool hasWebLogin = false,
    required DailyTaskLibrarySnapshot Function() build,
  }) {
    final key =
        '$accountId|$slotIndex|$slotStatus|$planId|'
        '$mirrorRevision|$catalogRevision|$stateRevision|$taskCatalog|'
        '$hasStudent|$hasWebLogin';
    if (key == _key && _snapshot != null) return _snapshot!;
    final snapshot = build();
    _key = key;
    _snapshot = snapshot;
    return snapshot;
  }

  /// 丢掉现有快照（运行时被整体替换时调用：旧快照里的上下文 / 引擎都属于旧运行时）。
  void reset() {
    _key = null;
    _snapshot = null;
  }
}

/// 执行期间**冻结**方案清单 / 任务库快照的版本号（用户 2026-11-11 报「任务切换卡顿」）。
/// 执行期每成功一包都会推一次镜像版本 / 状态版本；右栏任务库与左栏方案清单若
/// 照单全收，就会每 500ms 把几十条任务重新取数 + 重新判定一遍 —— 刷图 CPU
/// 占用高、任务切换卡顿都来自这里。跑起来时用**开跑那一刻**的版本号，跑完
/// （`running` 变 false）再用最新版本重算一次（页面订阅了 `trace`，会触发重建）。
class DailyTaskLibraryFreeze {
  bool _frozen = false;
  int _mirror = 0;
  int _catalog = 0;
  String _state = '';

  ({int mirror, int catalog, String state}) apply({
    required bool running,
    required int mirrorRevision,
    required int catalogRevision,
    required String stateRevision,
  }) {
    if (running && !_frozen) {
      _frozen = true;
      _mirror = mirrorRevision;
      _catalog = catalogRevision;
      _state = stateRevision;
    } else if (!running) {
      _frozen = false;
    }
    return _frozen
        ? (mirror: _mirror, catalog: _catalog, state: _state)
        : (
            mirror: mirrorRevision,
            catalog: catalogRevision,
            state: stateRevision,
          );
  }

  /// 运行时被换掉：冻结的版本号属于旧运行时，一并作废。
  void reset() {
    _frozen = false;
    _mirror = 0;
    _catalog = 0;
    _state = '';
  }
}

/// 右侧「任务库」整块容器：取数（任务清单 / 上下文 / 引擎）+ 渲染 [DailyRightPane]。
///
/// 与页面壳**分开订阅**：搜索 / 展开 / 跳转状态由本控件自己 `ref.watch` ——
/// 搜索框每敲一个字只重建这一块，左栏清单不再跟着重画；取数的重活另按
/// [DailyTaskLibraryCache] 的 key 缓存，搜索时直接复用上一份快照。
///
/// 需要 `context` 的弹框 / 轻提示（加入 / 运行 / 详情）仍**留在页面**，由回调上抛。
/// 2026-11-03 重构：「副本」组不再有档位二级 tab 与专用刷图编辑器 ——
/// 每个刷图项就是一条普通任务行，配置走参数弹窗（`editor: 'dungeonItem'`）。
class DailyTaskLibrary extends ConsumerStatefulWidget {
  const DailyTaskLibrary({
    super.key,
    required this.account,
    required this.slot,
    required this.plan,
    required this.searchController,
    required this.onAdd,
    required this.onRun,
    required this.onDetail,
  });

  final Account account;

  /// 当前档（null = 还没选档）：右栏任务表据此判「加 / 运行能不能点」。
  final SlotInfo? slot;

  /// 当前方案（null = 方案被删光了；右栏照常可用，只是不能「加入方案」）。
  final SlotPlan? plan;

  /// 搜索输入框（`TextEditingController` 由页面持有）。
  final TextEditingController searchController;

  final ValueChanged<DailyTaskInfo> onAdd;
  final ValueChanged<DailyTaskInfo> onRun;
  final void Function(BuildContext buttonContext, TaskDetail detail) onDetail;

  @override
  ConsumerState<DailyTaskLibrary> createState() => _DailyTaskLibraryState();
}

class _DailyTaskLibraryState extends ConsumerState<DailyTaskLibrary> {
  /// 重活快照的缓存（key 不变就复用；见 [DailyTaskLibraryCache]）。
  final DailyTaskLibraryCache _cache = DailyTaskLibraryCache();

  /// 执行期冻结版本号（见 [DailyTaskLibraryFreeze]）。
  final DailyTaskLibraryFreeze _freeze = DailyTaskLibraryFreeze();

  /// 上一次构建用的运行时：运行时被整体换掉时，旧快照里的上下文 / 引擎都作废。
  AppRuntime? _runtime;

  /// 控制器（改搜索 / 跳转状态都经它）。
  DailyPageController get _c => ref.read(dailyPageControllerProvider.notifier);

  @override
  Widget build(BuildContext context) {
    // 运行时换了（测试里换一份 `ProviderScope` / 理论上应用内重建）→ 旧快照作废，
    // 不能拿旧运行时的上下文与引擎继续判。
    final runtime = ref.watch(runtimeProvider);
    if (!identical(runtime, _runtime)) {
      _runtime = runtime;
      _cache.reset();
      _freeze.reset();
    }

    // 搜索 / 展开 / 跳转：本块自己订阅 —— 输入框每敲一个字只重建右栏。
    final st = ref.watch(dailyPageControllerProvider);
    // 快照的失效来源：存档镜像变了 / 活动配置更新了 / 本地记录变了才重算重活。
    final mirrorRevision = ref.watch(mirrorRevisionProvider);
    final catalogRevision = ref.watch(catalogRevisionProvider);
    final stateRevision = ref.watch(stateRevisionProvider);
    // 执行期每次回包都会推版本号：冻结在开跑那一刻，别让右栏跟着重算
    // （任务库判的是「有什么任务」，不需要逐包刷新）；跑完再按最新版本重算。
    final versions = _freeze.apply(
      running: runtime.runs.trace.running,
      mirrorRevision: mirrorRevision,
      catalogRevision: catalogRevision,
      stateRevision: stateRevision,
    );

    final account = widget.account;
    final slot = widget.slot;
    final plan = widget.plan;

    final snapshot = _cache.resolve(
      accountId: account.id,
      slotIndex: slot?.index ?? -1,
      slotStatus: slot?.status ?? 0,
      planId: plan?.id ?? '',
      mirrorRevision: versions.mirror,
      catalogRevision: versions.catalog,
      stateRevision: versions.state,
      taskCatalog: true,
      // 账号元数据里的两个判据（徒弟关系 / 网页登录态）也会进上下文；它们随
      // `accountsProvider` 变，不随存档镜像变，所以单独进 key。
      hasStudent: slot?.hasStudent ?? false,
      hasWebLogin: account.webCookies.isNotEmpty,
      build: () {
        final infos = allDailyTaskInfos();
        // **任务库 = 默认值**：右栏是任务库 / 模板，不是方案里的实际步骤 —— 一律不读
        // 方案里保存的 `stepParams` / `stepParamsByType`，规则只看任务默认值 + 存档事实。
        // （参数弹窗 `_paramDialog` 才用落盘值。）
        final ctx = buildDailyTaskContext(
          ref,
          slot,
          account: account,
          // 右栏是任务库 / 模板，不是方案里的实际步骤：规则不要读方案配置。
          taskCatalog: true,
        );
        return DailyTaskLibrarySnapshot(
          infos: infos,
          ctx: ctx,
          engine: ref.read(executabilityEngineProvider),
        );
      },
    );

    return DailyRightPane(
      slot: slot,
      infos: snapshot.infos,
      engine: snapshot.engine,
      ctx: snapshot.ctx,
      st: st,
      searchController: widget.searchController,
      onSearchChanged: _c.setSearch,
      onSearchOpenChanged: _c.setSearchOpen,
      // 输入框文本由页面清（控制器只管状态）。
      onSearchJump: (info) {
        widget.searchController.clear();
        _c.jumpToTask(info);
      },
      onAdd: widget.onAdd,
      onRun: widget.onRun,
      // 停止走全局那一个口子（`RunService.stop`）：本次执行无论是方案还是单个任务，
      // 停止语义都是「这一轮跑完就停；普通关立刻退地图」，不需要分家。
      onStop: () => ref.read(runtimeProvider).runs.stop(),
      control: ref.read(runtimeProvider).runs.control,
      onDetail: widget.onDetail,
    );
  }

}

/// 构造可执行性上下文（账号 · 档 · 方案参数 → 规则判定用的那一份事实）。
///
/// **单一账本**：不论在线与否，一律读会话**实时镜像**（`SaveState`，存档内容的
/// 唯一权威源 §0.3）构造上下文 —— 与引擎侧（`pipeline` 每步 `save.buildContext`）
/// 同源。原先在线读镜像、离线退回**槽副本** `slot.info`（所以「服务端推了新状态、
/// 页面看不到，必须重登才对」）；副本已删（2026-10-17 收口），未进档时镜像里没有
/// 整档 → `info` 为 null，任务照「未知」提示，不再有第二份数据可退。
DailyContext buildDailyTaskContext(
  WidgetRef ref,
  SlotInfo? slot, {
  Account? account,
  Map<String, Object?> stepParams = const <String, Object?>{},
  Map<String, Map<String, Object?>> stepParamsByType =
      const <String, Map<String, Object?>>{},
  bool taskCatalog = false,
}) {
  final catalog = ref.read(functionOpenCatalogProvider);
  final rt = ref.read(runtimeProvider);
  final save = account == null
      ? SaveState(rt.clock)
      : rt.registry.saveState(account.id);
  String? itemName(String id) => rewardItemName(
    id,
    tables: rt.gameInfo.table,
    propName: PropsCatalog.instance.nameOf,
  );
  return save.buildContext(
    slotInfo: slot ?? SlotInfo(index: 0),
    catalog: catalog,
    hasStudent: slot?.hasStudent ?? false,
    tables: rt.gameInfo.table,
    // 「进入关卡要消耗道具」的本地判定（官方 getHasEnoughConsume）：
    // 数量从会话存档镜像的 `info.bag.item` 现读，道具名走 PropsCatalog + BuffScene。
    itemName: itemName,
    bagCount: save.entered ? (id) => bagItemCount(save.info, id) : (_) => null,
    // 论坛签到的当日记录按「账号 id」区分；网页登录态看账号的 webCookies。
    accountId: account?.id,
    hasWebLogin: account != null && account.webCookies.isNotEmpty,
    forumSigninRecord: ref.read(forumSigninRecordProvider),
    // 「按参数才判得了」的规则要读**当前方案里这一步的参数**（刷图今日次数）。
    stepParams: stepParams,
    // 看清单 / 任务列表时是一整个方案：按任务类型查「许愿池那一步配了什么优先级」。
    stepParamsByType: stepParamsByType,
    taskCatalog: taskCatalog,
  );
}

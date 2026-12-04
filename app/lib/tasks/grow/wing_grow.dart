/// 翅膀养成任务族 —— **一步一条 + 选择目标翅膀**（2026-11-07 晚改版）：
///
/// * `wing_unlock` 翅膀解锁 —— **多选**，逐只花材料激活（官方回包 `level==1` 即「激活」）；
/// * `wing_wear` 翅膀穿戴 —— 单选一只已拥有的穿上；
/// * `wing_advance` 翅膀进阶 —— **多选**，逐只连续进阶（走材料，不用门票）；
/// * `wing_feather_inlay` 羽毛镶嵌 —— 单选一只已拥有的，逐孔装战力最高的羽毛。
///
/// **多选与单选的边界**（用户 2026-11-08）：解锁 / 进阶是「能做的都做掉」的养成
/// 动作，一次挑好几只很自然；穿戴 / 镶嵌是「现在是哪一只」的状态动作 ——
/// 只能穿一只、羽毛只镶身上那只，多选没有意义。
///
/// 选择值统一由 `domain/wing.dart::pickedWingIdsOf` 读（int 与 List 都认），
/// 所以老方案里的单选配置照旧能跑。
///
/// **2026-11-07 修复「翅膀不存在」**：旧实现把 `Wing` 表的行键
/// （`翅膀id_等级`，如 `150050001_6`）当成了翅膀 id —— 发包
/// `wingId=150050001_6` 服务端自然报「翅膀不存在」。真翅膀 id 在 `WingId`
/// 表（12 只、带 `order`），解析收口到 `domain/wing.dart`。
///
/// **解锁与进阶是同一条路由**：官方 `WingProxy.upgradeBack` 对回包
/// `level==1` 提示「激活成功」、否则「进阶成功」——所以两条任务都发
/// `scene.wingHandler.upgrade {wingId: originalWingId}`（`WingControl.as:169`）。
/// 旧实现进阶发 `feathterAdvance` 是**羽毛**的进阶（`FeatherAdvanceVo`），
/// 参数口径完全不同，已纠正。
///
/// 选择器与法宝一致：表格 + 单选 / 多选（`ui/widgets/grow/list_picker.dart`），
/// 加入（加号）列**全部翅膀**，执行（本次运行）列**现在能操作的**
/// —— 解锁 = 未拥有；进阶 / 镶嵌 / 穿戴 = 已拥有（用户 2026-11-07 拍板）。
library;

import '../../domain/bag.dart';
import '../../domain/consume_recipe.dart' show ItemNeed;
import '../../domain/feather.dart'
    show
        inlaidFeatherNodesOf,
        nextGlobalFeatherInlayStep,
        ownedFeathersOf;
import '../../domain/mechanics/power.dart';
import '../../domain/spend_decl.dart'
    show SpendSpec, activeSpendCatalog, resolveSpendRule;
import '../../domain/wing.dart';
import '../bag_warehouse_helper.dart';
import '../equip_ops.dart' show requestOk;
import '../task.dart';
import 'grow_config.dart';

// 翅膀的纯解析收口在 domain/wing.dart；规则（rules/grow.dart）仍从本文件取，
// 这里按名转出保持旧引用不动。
export '../../domain/wing.dart' show WingOption, wingOptionsOf, wingOwnedOf;

/// 解锁 / 进阶共用（官方 WingProxy.upgrade，回包 level==1 = 激活）。
const String kWingGrowUpgradeRoute = 'scene.wingHandler.upgrade';
const String kWingGrowPutOnRoute = 'scene.characterHandler.putOnEquip';
const String kWingGrowInlayRoute = 'scene.wingHandler.inlay';
const String kWingGrowUninlayRoute = 'scene.wingHandler.uninlay';

const List<String> kWingGrowRoutes = <String>[
  kWingGrowUpgradeRoute,
  kWingGrowPutOnRoute,
  kWingGrowInlayRoute,
  kWingGrowUninlayRoute,
];

/// 羽毛对齐最多处理多少轮（每轮 = 一个孔，含跨孔卸下）。
const int kWingGrowRuneRounds = 40;

const String kWingScopeWorn = 'worn';
const String kWingScopePick = 'pick';

/// 步骤声明（runner 内部用：键稳定，改了会丢老配置）。
const GrowStep kWingStepUnlock = GrowStep(key: 'unlock', label: '解锁', def: false);
const GrowStep kWingStepWear = GrowStep(key: 'wear', label: '穿戴', def: false);
const GrowStep kWingStepAdvance = GrowStep(key: 'advance', label: '进阶', def: true);
const GrowStep kWingStepInlay = GrowStep(
  key: 'featherInlay',
  label: '羽毛镶嵌',
  def: true,
);

/// 配置对话框参数：列表选择翅膀（`editor: 'wingPicker'`），
/// 选择值存 `cfg['series']`（翅膀 id 的 int 形；多选时是 `List<int>`）+ `cfg['name']`。
List<TaskParam> wingPickerParams(DailyContext ctx) => <TaskParam>[
  TaskParam(
    key: 'cfg',
    label: '目标翅膀',
    kind: TaskParamKind.custom,
    editor: 'wingPicker',
    def: const <String, Object?>{},
    validator: (v) => pickedWingIdsOf(_asMap(v['cfg'])).isEmpty ? '请选择翅膀' : null,
  ),
];

/// 步骤摘要：一只写名字，多只写「燕之翼 等 3 只」（多选后必读）。
///
/// `cfg['name']` 是编辑器按**列表顺序**写的第一只名字；缺失时退回 id，
/// 绝不拿第二只的名字冒充（那会让摘要点错名）。
String wingPickSummaryOf(Object? cfg) {
  final ids = pickedWingIdsOf(cfg);
  if (ids.isEmpty) return '未选择翅膀';
  final name = '${_asMap(cfg)['name'] ?? ''}'.trim();
  final first = name.isEmpty ? '${ids.first}' : name;
  return ids.length == 1 ? first : '$first 等 ${ids.length} 只';
}

// ---------------------------------------------------------------------------
// 四条任务
// ---------------------------------------------------------------------------

/// 翅膀解锁：选中一只或多只没解锁的翅膀，逐只花材料激活。
class WingUnlockTask implements Task {
  const WingUnlockTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'wing_unlock',
    title: '翅膀解锁',
    description: '选一只或多只没解锁的翅膀，逐只花材料激活',
    group: '操作',
    sub: '翅膀养成',
    hideInAll: true,
    routes: const <String>[kWingGrowUpgradeRoute],
    bagRewards: BagRewards.none(),
    // **逐只取料**（2026-11-08 改多选时一并收口）：消耗行按
    // `Wing` 表 `翅膀id_(当前等级+1)` 取，多选时每只翅膀的行都不一样，引擎
    // 跑前那一次（`arg.cfg.series` 只有一个值）表达不了 —— 所以声明成
    // `runtime()`，由 `_unlock` 每只调 `ensureItemNeeds`（同一条取料通道，
    // 背包 + 仓库都能取）。与 `wing_advance` 完全同构。
    spends: const SpendSpec.runtime(),
    paramsFor: wingPickerParams,
    summarize: (params) => wingPickSummaryOf(params['cfg']),
    statusCopy: TaskStatusCopy(ready: '可解锁', done: '都已解锁', blocked: '材料不足'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runWingStep(ctx, step: kWingStepUnlock.key);
}

/// 翅膀穿戴：单选一只已拥有的翅膀穿上。
class WingWearTask implements Task {
  const WingWearTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'wing_wear',
    title: '翅膀穿戴',
    description: '选择一只已拥有的翅膀穿到身上',
    group: '操作',
    sub: '翅膀养成',
    hideInAll: true,
    routes: const <String>[kWingGrowPutOnRoute],
    bagRewards: BagRewards.none(),
    paramsFor: wingPickerParams,
    summarize: (params) => wingPickSummaryOf(params['cfg']),
    statusCopy: TaskStatusCopy(ready: '可穿戴', done: '已穿戴', blocked: '没有翅膀'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runWingStep(ctx, step: kWingStepWear.key);
}

/// 翅膀进阶：选中一只或多只已拥有的翅膀，逐只连续进阶（走材料）。
class WingAdvanceTask implements Task {
  const WingAdvanceTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'wing_advance',
    title: '翅膀进阶',
    description: '选一只或多只已拥有的翅膀连续进阶，材料不够自动停',
    group: '操作',
    sub: '翅膀养成',
    hideInAll: true,
    routes: const <String>[kWingGrowUpgradeRoute],
    bagRewards: BagRewards.none(),
    // **逐级取料**：进阶一次要花「当前等级 + 1」那一行的材料，而一次 run 能连升
    // 好几级 —— 引擎只在跑前按当时等级取一次（够升一级），所以这里声明成
    // `runtime()`，由 `_advance` 每级调 `ensureItemNeeds`（同一条取料通道）。
    // 多选时每只的消耗行都不同，也靠这一层逐只取（同 `wing_unlock`）。
    spends: const SpendSpec.runtime(),
    paramsFor: wingPickerParams,
    summarize: (params) => wingPickSummaryOf(params['cfg']),
    statusCopy: TaskStatusCopy(ready: '可进阶', done: '已到顶', blocked: '没有翅膀'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runWingStep(ctx, step: kWingStepAdvance.key);
}

/// 羽毛镶嵌：把战力最高的羽毛装到**角色1当前穿戴的翅膀**上。
///
/// 目标不再让用户选翅膀（用户 2026-11-10）：候选来自所有翅膀上已镶嵌的羽毛 +
/// 背包散装羽毛，缺的从别的翅膀拆过来。
class WingFeatherInlayTask implements Task {
  const WingFeatherInlayTask();

  @override
  TaskInfo get info => TaskInfo(
    type: 'wing_feather_inlay',
    title: '羽毛镶嵌',
    description: '把战力最高的羽毛装到角色1当前穿戴的翅膀上（会从别的翅膀拆）',
    group: '操作',
    sub: '翅膀养成',
    hideInAll: true,
    routes: const <String>[kWingGrowInlayRoute, kWingGrowUninlayRoute],
    bagRewards: BagRewards.none(),
    // 目标固定为角色1当前穿戴的翅膀，没有可配参数（老方案的 cfg 直接忽略）。
    paramsFor: (_) => const <TaskParam>[],
    summarize: (_) => '角色1当前翅膀',
    statusCopy: TaskStatusCopy(ready: '可镶嵌', done: '已是最优', blocked: '没有翅膀'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runWingStep(ctx, step: kWingStepInlay.key);
}

// ---------------------------------------------------------------------------
// 共享执行体
// ---------------------------------------------------------------------------

/// 合并时代入口（导出给单测；[cfg] 缺省 = 读 `ctx.params['cfg']`）。
Future<TaskResult> runWingGrow(TaskContext ctx, {GrowConfig? cfg}) async {
  final tables = ctx.tables;
  if (tables == null) return const TaskResult.fail('缺少配置表');

  final config = cfg ?? GrowConfig.fromJson(ctx.params['cfg']);
  final log = GrowLog(ctx);

  final wingId = targetWingId(ctx, config);
  if (wingId.isEmpty) {
    log.stop('未选择翅膀');
  } else {
    if (config.does(kWingStepUnlock)) await _unlock(ctx, wingId, log);
    if (config.does(kWingStepWear)) await _wearOwnIfBare(ctx, log, prefer: wingId);
    if (config.does(kWingStepAdvance)) await _advance(ctx, wingId, log);
  }
  if (config.does(kWingStepInlay)) await _inlayFeathers(ctx, tables, log);

  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('${log.build(fallback: '翅膀已到顶')}；${ctx.summarize()}');
  }
  return TaskResult.ok(log.build(fallback: '翅膀已到顶'));
}

/// 拆分后的执行入口：[step] = 一步（`unlock` / `wear` / `advance` /
/// `featherInlay`）。目标翅膀 = `ctx.params['cfg']['series']`（**解锁 / 进阶
/// 可多选**，穿戴 / 镶嵌取第一只）；老配置没有 `cfg` 时回退到旧口径
/// （下一只未解锁的 / 当前穿着的）。
Future<TaskResult> runWingStep(TaskContext ctx, {required String step}) async {
  final tables = ctx.tables;
  if (tables == null) return const TaskResult.fail('缺少配置表');
  final log = GrowLog(ctx);

  final cfg = _asMap(ctx.params['cfg']);
  // 多选 / 单选同一条读数口径（`pickedWingIdsOf`）：老方案的 int 也能读。
  final picked = <String>[
    for (final id in pickedWingIdsOf(cfg)) '$id',
  ];
  final pickedId = picked.isEmpty ? '' : picked.first;
  // 每只翅膀执行前都重新取一次镜像：上一只的回包会改 `bag.wing` / 穿着槽，
  // 用循环外那份快照判「解没解锁」会连着判错（多选才有的坑）。
  Object? currentInfo() => ctx.saveInfo?.call() ?? ctx.daily?.rawInfo;

  switch (step) {
    case 'unlock':
      var targets = picked;
      if (targets.isEmpty) {
        final next = _nextLockedWingId(ctx);
        if (next.isEmpty) return const TaskResult.ok('翅膀都已解锁');
        targets = <String>[next];
      }
      for (final wingId in targets) {
        if (wingOwnedOf(currentInfo(), wingId)) {
          // 单只：照旧回执「已解锁」；多只：静默跳过（一串"已解锁"只会淹掉
          // 真正做成的那几条）。
          if (targets.length == 1) {
            return TaskResult.ok('「${_wingLabel(cfg, wingId, ctx)}」已解锁');
          }
          continue;
        }
        await _unlock(ctx, wingId, log);
      }
    case 'wear':
      await _wearPicked(ctx, cfg, pickedId, log);
    case 'advance':
      var targets = picked;
      if (targets.isEmpty) {
        final wornId = '${_wornWing(ctx)['id'] ?? ''}';
        if (wornId.isEmpty) return const TaskResult.ok('未选择翅膀，未执行');
        targets = <String>[wornId];
      }
      for (final wingId in targets) {
        if (!wingOwnedOf(currentInfo(), wingId)) {
          final why = '「${_wingLabel(cfg, wingId, ctx)}」还没解锁，先进阶不了';
          if (targets.length == 1) return TaskResult.fail(why);
          // 多选里某只没解锁不该把整步标红：记下原因，继续下一只。
          log.stop(why);
          continue;
        }
        await _advance(ctx, wingId, log);
      }
    case 'featherInlay':
      await _inlayFeathers(ctx, tables, log);
  }

  // 兜底句按步骤给：解锁失败说「翅膀已到顶」是错的（用户 2026-11-07 报过），
  // 穿戴/镶嵌同理 —— 那两步本来就没有"到顶"这回事（用户 2026-11-08 又撞见）。
  final fallback = switch (step) {
    'unlock' => '未解锁',
    'wear' => '未穿戴',
    'featherInlay' => '未镶嵌',
    _ => '未进阶',
  };
  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail('${log.build(fallback: fallback)}；${ctx.summarize()}');
  }
  return TaskResult.ok(log.build(fallback: fallback));
}

/// 翅膀的显示名：**先查 `Wing` 表**，查不到才退到选择器存的名字。
///
/// 顺序不能反（2026-11-08 多选后修）：`cfg['name']` 只有**第一只**的名字，
/// 拿它给第二只贴标签会报出「「燕之翼」还没解锁」—— 而实际没解锁的是青雀凝华。
String _wingLabel(Map<String, Object?> cfg, String wingId, TaskContext ctx) {
  final table = ctx.tables?.call('Wing');
  if (table is Map) {
    final row = table['${wingId}_1'];
    final n = '${row is Map ? row['name'] ?? '' : ''}'.trim();
    if (n.isNotEmpty) return n;
  }
  // 表里没有这只（缺表 / 新翅膀还没进表）→ 选择器存的名字，再不行用 id。
  final fallback = '${cfg['name'] ?? ''}'.trim();
  return fallback.isNotEmpty ? fallback : wingId;
}

/// 本次要练的翅膀 id：`当前穿的那只` 或 `用户指定的那只`（合并时代口径）。
String targetWingId(TaskContext ctx, GrowConfig cfg) {
  final scope = cfg.scope.isEmpty ? kWingScopeWorn : cfg.scope;
  if (scope == kWingScopePick) {
    final picked = cfg.list('wing');
    return picked.isEmpty ? '' : picked.first;
  }
  return '${_wornWing(ctx)['id'] ?? ''}';
}

/// 按 `WingId` 表顺序找下一只没解锁（没拥有）的翅膀 id；都拥有 → ''。
String _nextLockedWingId(TaskContext ctx) {
  final info = ctx.saveInfo?.call() ?? ctx.daily?.rawInfo;
  for (final opt in wingOptionsOf(
    info,
    ctx.tables?.call('WingId'),
    ctx.tables?.call('Wing'),
  )) {
    if (!opt.owned) return opt.id;
  }
  return '';
}

/// 穿戴（单选口径）：选中的翅膀没穿 → 穿上（已穿着 = 不动）。
/// 老配置（无 `cfg`）回退：槽空时穿配置顺序最后一只已拥有的。
Future<void> _wearPicked(
  TaskContext ctx,
  Map<String, Object?> cfg,
  String pickedId,
  GrowLog log,
) async {
  if (pickedId.isNotEmpty) {
    final info = ctx.saveInfo?.call();
    if (!wingOwnedOf(info, pickedId)) {
      log.stop('「${_wingLabel(cfg, pickedId, ctx)}」还没解锁，穿不了');
      return;
    }
    final worn = _wornWing(ctx);
    if ('${worn['id'] ?? ''}' == pickedId) return; // 已经穿着
    await _wear(ctx, pickedId, log);
    return;
  }
  await _wearOwnIfBare(ctx, log);
}

/// 槽空 → 穿上背包里配置顺序最后一只（= 最新的）翅膀；槽里有 → 不动。
Future<void> _wearOwnIfBare(TaskContext ctx, GrowLog log, {String? prefer}) async {
  final worn = _wornWing(ctx);
  if (worn.isNotEmpty) return; // 已穿着，换穿没有比较依据。
  final daily = ctx.daily;
  final info = ctx.saveInfo?.call() ?? daily?.rawInfo;
  String pick = '';
  for (final opt in wingOptionsOf(
    info,
    ctx.tables?.call('WingId'),
    ctx.tables?.call('Wing'),
  )) {
    if (opt.owned && (prefer == null || prefer.isEmpty || opt.id == prefer)) {
      pick = opt.id;
      if (prefer != null && prefer.isNotEmpty) break;
    }
  }
  if (pick.isEmpty) {
    log.stop('背包里没有翅膀');
    return;
  }
  await _wear(ctx, pick, log);
}

/// 解锁 = 升级路由的第 1 级（官方 `upgradeBack`：回包 `level==1` 提示「激活成功」）。
///
/// **先取料再发包**（2026-11-08 改多选时把这一层搬进任务内）：解锁的消耗行是
/// `Wing` 表 `翅膀id_1`，多选时每只都不同 —— 引擎跑前那一次只能表达一只，
/// 所以由这里逐只调 `ensureItemNeeds`（背包 + 仓库都能取，同一条通道）。
/// 不足就干净停下，不裸发给服务端换一句「道具数量不足」。
Future<void> _unlock(TaskContext ctx, String wingId, GrowLog log) async {
  if (_wingEntityId(ctx, wingId) != null) return; // 已激活
  // 前置任务没完成 → 官方本地拦截不发包（WingControl.as:157-162）。
  final preBlock = wingPreTaskBlock(
    wingTable: ctx.tables?.call('Wing'),
    taskTypeTable: ctx.tables?.call('TaskType'),
    questMap: ctx.daily?.questMap.cast<int, Object?>() ?? const <int, Object?>{},
    wingId: wingId,
    level: 0,
  );
  if (preBlock != null) {
    log.stop(preBlock);
    return;
  }
  final needs = _nextLevelNeeds(ctx, wingId);
  if (needs == null) {
    log.stop('激活材料读不出来');
    return;
  }
  if (needs.isNotEmpty && !await ctx.ensureItemNeeds(needs)) {
    log.stop('激活材料不足');
    return;
  }
  final up = await safeRequest(ctx, kWingGrowUpgradeRoute, <String, Object?>{
    'wingId': wingId,
  });
  if (!requestOk(up)) {
    // 老实现一律说「解锁失败」，用户看不到到底缺什么（2026-11-07 报的就是这句）。
    log.stop('解锁失败：${serverError(up) ?? '服务端拒绝'}');
    return;
  }
  log.done('解锁', 1, '只');
}

Future<void> _wear(TaskContext ctx, String wingId, GrowLog log) async {
  final entityId = _wingEntityId(ctx, wingId);
  if (entityId == null) {
    log.stop('翅膀未解锁，跳过穿戴');
    return;
  }
  final worn = _wornWing(ctx);
  if ('${worn['entityId'] ?? ''}' == entityId) return; // 已经穿着
  // 槽里已经有别的翅膀 → 这是「换掉」，调用方决定；共享 runner 只在槽空时进来。
  final on = await safeRequest(ctx, kWingGrowPutOnRoute, <String, Object?>{
    'entityId': entityId,
    'type': 'wing',
    'index': 0,
  });
  if (!requestOk(on)) {
    // 服务端原话要带上：`翅膀不存在` 和 `背包已满` 是两种完全不同的处置
    // （用户 2026-11-08 的日志里只有一句「穿戴失败」，白丢一条线索）。
    log.stop('穿戴失败：${serverError(on) ?? '服务端拒绝'}');
    return;
  }
  log.done('穿戴', 1, '次');
}

/// 进阶 = 解锁同一条路由（官方 `WingProxy.upgrade`），**每级先取料**再发包。
///
/// 为什么不靠引擎跑前取一次（2026-11-08 修）：引擎按 `spendVars` 只知道
/// **当前等级**那一行，取的是「升一级」的量；循环第二次要的是下一级材料，
/// 没取 → 服务端「道具数量不足」→ 任务报失败（而这一级明明升成功了）。
/// 所以 `wing_advance` 声明 [SpendSpec.runtime]，由这里逐级走同一条
/// `ensureItemNeeds`（背包 + 仓库都能取），材料不够就干净停下。
Future<void> _advance(TaskContext ctx, String wingId, GrowLog log) async {
  // 满阶就别再算材料了：`Wing` 表没有「当前等级 + 1」那一行，`_nextLevelNeeds`
  // 会返回 null（老口径报「进阶材料读不出来」，等于把"到顶了"说成"读不出"）。
  final top = wingMaxLevelOf(ctx.tables?.call('Wing'), wingId);
  if (top > 0 && wingLevelOf(ctx.saveInfo?.call(), wingId) >= top) {
    log.stop('已到满阶（$top 级）');
    return;
  }
  for (var i = 0; i < kGrowMaxOpsPerStep; i++) {
    if (ctx.shouldStop?.call() ?? false) break;
    // 每级发包前先查前置任务（用当前等级对应的下一级行），没完成不发包。
    final curLevel = wingLevelOf(ctx.saveInfo?.call(), wingId);
    final preBlock = wingPreTaskBlock(
      wingTable: ctx.tables?.call('Wing'),
      taskTypeTable: ctx.tables?.call('TaskType'),
      questMap: ctx.daily?.questMap.cast<int, Object?>() ?? const <int, Object?>{},
      wingId: wingId,
      level: curLevel,
    );
    if (preBlock != null) {
      log.stop(preBlock);
      break;
    }
    // ① 取料：按**当前等级**算下一级要什么（口径 = `spend.json` 那一行模板）。
    final needs = _nextLevelNeeds(ctx, wingId);
    if (needs == null) {
      log.stop('进阶材料读不出来');
      break;
    }
    if (needs.isNotEmpty && !await ctx.ensureItemNeeds(needs)) {
      log.stop(i == 0 ? '进阶材料不足' : '进阶材料用完');
      break;
    }
    // ② 发包（回包把 level +1 写回镜像 → 下一轮的「当前等级」自动往后走）。
    final resp = await safeRequest(ctx, kWingGrowUpgradeRoute, <String, Object?>{
      'wingId': wingId,
    });
    if (!requestOk(resp)) break;
    log.done('进阶', 1, '次');
  }
}

/// 下一级（`当前等级 + 1`）需要的材料；读不出消耗行 → null（不猜）。
///
/// `args` 里的 `cfg.series` **只放这一只翅膀的 id**（不是 `ctx.params['cfg']`）：
/// 多选时那里是 List，行模板 `${arg.cfg.series}_…` 求值不出来；四态规则
/// （`WingUnlockRule` / `WingAdvanceRule`）构造 args 用的也是这个形状。
List<ItemNeed>? _nextLevelNeeds(TaskContext ctx, String wingId) {
  final rule = activeSpendCatalog.ruleOf(kWingGrowUpgradeRoute);
  if (rule == null) return null;
  final tables = ctx.tables;
  if (tables == null) return null;
  final info = ctx.saveInfo?.call();
  final res = resolveSpendRule(
    rule: rule,
    tables: tables,
    args: <String, Object?>{
      'cfg': <String, Object?>{'series': int.tryParse(wingId) ?? wingId},
    },
    itemVars: <String, Object?>{
      'level': wingLevelOf(info, wingId),
      'name': wingNameOf(tables('Wing'), wingId),
    },
    info: info,
  );
  if (res.reason != null) return null;
  return res.needs;
}

// ---------------------------------------------------------------------------
// 羽毛镶嵌（原 `feather_max_power`）：目标固定为角色1当前穿戴的翅膀
// ---------------------------------------------------------------------------

/// 羽毛镶嵌。目标固定是**角色1当前穿戴的翅膀**（用户 2026-11-10 取消翅膀选择）。
///
/// 候选池 = 所有翅膀（p1/p2/背包）上已镶嵌的羽毛 + 背包散装羽毛；缺的最强羽毛
/// 会从别的翅膀拆过来（先对来源翅膀 `uninlay`，再镶到目标孔）。
///
/// **每一轮做一件**，然后重新读镜像再算 —— `inlay` / `uninlay` 的回包会改孔位，
/// 照着旧快照连着发包就是在猜。「做什么」与四态规则共用
/// [nextGlobalFeatherInlayStep]。
///
/// **不做也要说原因**（2026-11-08）：孔数读不出 / 没有候选 / 每孔都已是强者，
/// 都要写进日志，不能只剩一句「未镶嵌（0ms）」。
Future<void> _inlayFeathers(
  TaskContext ctx,
  Object? Function(String table) tables,
  GrowLog log,
) async {
  final calc = PowerCalculator(powerAttrTable: tables('PowerAttribute'));

  for (var round = 0; round < kWingGrowRuneRounds; round++) {
    if (ctx.shouldStop?.call() ?? false) break;
    final info = ctx.saveInfo?.call();
    if (info is! Map) {
      log.stop('读不到存档镜像');
      return;
    }

    // 目标 = 角色1当前穿着的翅膀；不换穿、不认方案里的 cfg。
    final wing = _wornWing(ctx);
    if (wing.isEmpty) {
      log.stop('角色1未装备翅膀，跳过羽毛镶嵌');
      return;
    }
    final wingEntityId = '${wing['entityId'] ?? ''}';
    if (wingEntityId.isEmpty) {
      log.stop('翅膀读不出实例编号，跳过羽毛镶嵌');
      return;
    }

    final hole = wingHoleOf(tables('Wing'), wing);
    final bag = bagEntriesOfBucket(_asMap(info['bag'])['feather']);
    final inlaid = inlaidFeatherNodesOf(wing);
    ctx.log.debug(
      'task',
      '羽毛镶嵌 · ${_wingLabel(_asMap(ctx.params['cfg']), '${wing['id'] ?? ''}', ctx)}：'
          '$hole 孔 / 已镶 ${inlaid.length} / 背包羽毛 ${bag?.length ?? '读不出'}'
          ' / 背包桶 ${bag == null ? '认不出' : '认得出'}',
    );
    if (hole <= 0) {
      log.stop('翅膀配置没有羽毛孔（Wing 表 hole 读不出）');
      return;
    }
    if (bag == null) {
      log.stop('背包羽毛读不出来');
      return;
    }

    final step = nextGlobalFeatherInlayStep(
      info: info,
      hole: hole,
      powerOf: calc.powerOfItem,
      featherTable: tables('Feather'),
    );
    if (step == null) {
      // 没有任何候选（背包 + 所有翅膀都没有羽毛）→ 明说没得镶；
      // 有候选但每个孔都已经是最强的 → 已是最优。
      final hasCandidate =
          inlaid.isNotEmpty ||
          bag.isNotEmpty ||
          ownedFeathersOf(info).feathers.isNotEmpty;
      log.stop(
        hasCandidate
            ? '羽毛孔已满，没有更强的羽毛'
            : '没有可镶嵌的羽毛（背包和其他翅膀上都没有）',
      );
      return;
    }

    // 拆下来的羽毛必须先回背包，背包满就拆不动 —— 这不是任务坏了，只是今天
    // 腾不出位置。先按空格预检（读不出来就交给服务端判），能不发就不发。
    // 腾位由天树王的「自动出售低战力羽毛」开关负责（用户 2026-11-18）。
    final needFree =
        (step.sourceWingEntityId.isNotEmpty ? 1 : 0) + (step.evicts ? 1 : 0);
    final free = ctx.bagFree?.call()?.feather;
    if (free != null && free < needFree) {
      log.stop('羽毛背包满了，暂时不换更强的羽毛'
          '（差 ${needFree - free} 格，可在天树王设置里开「自动出售低战力羽毛」）');
      return;
    }

    // 1) 候选在别的翅膀上 → 先从来源孔卸下（回背包，回包会写回镜像）。
    if (step.sourceWingEntityId.isNotEmpty) {
      final before = ctx.failures.length;
      final r = await safeRequest(ctx, kWingGrowUninlayRoute, <String, Object?>{
        'entityId': step.sourceWingEntityId,
        'i': step.sourcePos,
      });
      if (!requestOk(r)) {
        if (_absorbFeatherBagFull(ctx, r, before)) {
          log.stop('羽毛背包满了，暂时不换更强的羽毛');
          return;
        }
        log.stop('从其他翅膀拆羽毛失败：${serverError(r) ?? '服务端拒绝'}');
        return;
      }
    }
    // 2) 目标孔原有更弱的羽毛 → 先卸下（回到背包）。
    if (step.evicts) {
      final before = ctx.failures.length;
      final r = await safeRequest(ctx, kWingGrowUninlayRoute, <String, Object?>{
        'entityId': wingEntityId,
        'i': step.pos,
      });
      if (!requestOk(r)) {
        if (_absorbFeatherBagFull(ctx, r, before)) {
          log.stop('羽毛背包满了，暂时不换更强的羽毛');
          return;
        }
        log.stop('腾出羽毛孔失败：${serverError(r) ?? '服务端拒绝'}');
        return;
      }
    }
    // 3) 镶嵌。
    final r = await safeRequest(ctx, kWingGrowInlayRoute, <String, Object?>{
      'entityId': wingEntityId,
      'featherEntityId': step.featherEntityId,
      'i': step.pos,
    });
    if (!requestOk(r)) {
      log.stop('羽毛镶嵌失败：${serverError(r) ?? '服务端拒绝'}');
      return;
    }
    log.done('羽毛镶嵌', 1, '个');
  }
}

/// 拆羽毛被「背包满」拒掉 → 吞掉这次失败，按**正常结束**收场。
///
/// [request] 把背包满当成环境不满足：记一条失败并置 `aborted`。但这里背包满
/// 只意味着「这次换不了更强的羽毛」，不是任务出错 —— 撤掉刚记的失败与中止
/// 标记，让整步保持成功，用户只看到一句「暂时不换」。
bool _absorbFeatherBagFull(TaskContext ctx, Object? resp, int failuresBefore) {
  if (!isBagFullError(resp)) return false;
  if (ctx.failures.length > failuresBefore) {
    ctx.failures.removeRange(failuresBefore, ctx.failures.length);
  }
  ctx.aborted = false;
  ctx.abortReason = '';
  return true;
}

/// 当前穿着的翅膀节点（每次重新读存档）。
Map<String, Object?> _wornWing(TaskContext ctx) => _wornWingOf(ctx.saveInfo?.call());

/// 只读导出：存档里当前穿着的翅膀节点（四态规则用）。
Map<String, Object?> wornWingOfInfo(Object? info) => _wornWingOf(info);

Map<String, Object?> _wornWingOf(Object? info) {
  if (info is! Map) return const <String, Object?>{};
  final p1 = info['p1'];
  final equips = p1 is Map ? p1['equipments'] : null;
  final wing = equips is Map ? equips['wing'] : null;
  return wing is Map ? wing.cast<String, Object?>() : const <String, Object?>{};
}

/// 从翅膀背包桶（`bag.wing`）找配置 id 为 [wingId] 的实例 entityId。
String? _wingEntityId(TaskContext ctx, String wingId) {
  final info = ctx.saveInfo?.call();
  if (info is! Map) return null;
  final bag = info['bag'];
  if (bag is! Map) return null;
  for (final e in bagNodesOfBucket(bag['wing']) ?? const <Map>[]) {
    if ('${e['id'] ?? ''}' == wingId) {
      final entityId = '${e['entityId'] ?? ''}';
      return entityId.isEmpty ? null : entityId;
    }
  }
  // 已穿戴的翅膀可能不在背包桶里，直接看当前穿戴。
  final worn = _wornWingOf(info);
  if ('${worn['id'] ?? ''}' == wingId) {
    final entityId = '${worn['entityId'] ?? ''}';
    return entityId.isEmpty ? null : entityId;
  }
  return null;
}

/// 翅膀当前等级下的孔数：`Wing` 表键 `wingId_level` 的 `hole`。
/// 孔数：口径收口在 `domain/wing.dart::wingHoleOf`（四态规则也用同一份）。
int _wingHoleOf(Object? Function(String table) tables, Map<String, Object?> wing) =>
    wingHoleOf(tables('Wing'), wing);

/// 只读导出：当前翅膀的孔数（四态规则用）。
int wingHoleOfInfo(
  Object? Function(String table) tables,
  Map<String, Object?> wing,
) => _wingHoleOf(tables, wing);

Map<String, Object?> _asMap(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const <String, Object?>{};

/// 全部翅膀 + 顺序（四态规则用；`WingId` 表顺序 = 解锁顺序）。
List<({String id, String label})> wingGrowOptions(DailyContext ctx) => <({String id, String label})>[
  for (final o in wingOptionsOf(
    ctx.rawInfo,
    ctx.tables?.call('WingId'),
    ctx.tables?.call('Wing'),
  ))
    (id: o.id, label: o.name),
];

/// 「炼丹炉 · 服用丹药」—— 把**没吃满**的丹药自动吃满
/// （用户 2026-11-07 拍板：从「自动合成丹药」里拆出来，独立一条）。
///
/// 官方依据：
/// * 服用 `scene.characterHandler.useMedical {medicalId}` —— `HeartMedicalProxy.as:30-34`；
/// * **`medicalId` 必须是 `Medical` 表的 9 位键**（如 101008001），不是行内 8 位
///   `id`（50503937）。发 8 位服务端回「心法不存在」（2026-11-11 探针实测：
///   9 位 → 200；8 位 → 500）；
/// * 吃满判据 `Medical.numMax`，角色已吃颗数在 `p1.medical[<9位表键>]`
///   —— 落地 `domain/mechanics/medical_catalog.dart::isFull`（纯函数，不发包）；
/// * **心法门槛**：官方 `MedicalView.as` 点击时先问
///   `HeartMedicalManager.hasFullHeartOne(heartId)` —— `p1.heart` 里要有这门
///   心法且已满级，否则只弹提示、不发包。我们照此先筛（次要防线，不是本次
///   报错的根因）。
///
/// **不叫「服用消耗品」**：这条只管丹药，跟背包里的其他消耗品无关。
library;

import '../../domain/mechanics/medical_catalog.dart';
import '../../domain/spend_decl.dart' show SpendSpec;
import '../bag_warehouse_helper.dart';
import '../equip_ops.dart' show requestOk;
import '../task.dart';
import 'grow_config.dart' show GrowLog, kGrowMaxOpsPerStep;

const String kPillUseRoute = 'scene.characterHandler.useMedical';

class PillUseTask implements Task {
  const PillUseTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'pill_use',
    title: '服用丹药',
    description: '把没吃满的丹药吃到上限（仓库里的也会自动取出来），吃满的不再发包',
    group: '操作',
    sub: '心法养成',
    hideInAll: true,
    routes: <String>[kPillUseRoute],
    bagRewards: BagRewards.none(),
    // 吃的是背包里的丹药；开了背包-仓库后，仓库里没吃满的先取到背包 ——
    // 数量只能在 run 里算，所以声明为 runtime（与「消耗品使用」同一口径）。
    spends: SpendSpec.runtime(),
    statusCopy: TaskStatusCopy(
      ready: '可服用',
      done: '都已吃满',
      blocked: '没有可吃的丹药',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runPillUse(ctx);
}

/// 执行入口（导出给单测）。清单过滤已随拆分移除：丹药全吃（吃满的跳过）。
Future<TaskResult> runPillUse(TaskContext ctx) async {
  final tables = ctx.tables;
  if (tables == null) return const TaskResult.fail('缺少配置表');
  final catalog = MedicalCatalog.fromTable(tables('Medical'));
  final all = catalog.all;
  if (all.isEmpty) return const TaskResult.fail('Medical 表未加载');

  final log = GrowLog(ctx);
  final heartTable = tables('Heart');
  // 一颗都没吃成时说什么：优先说「心法没满级」——那才是真正卡住的原因。
  var fallback = '都已吃满';

  for (var round = 0; round < kGrowMaxOpsPerStep; round++) {
    if (ctx.shouldStop?.call() ?? false) break;
    final raw = ctx.saveInfo?.call();
    if (raw is! Map) break;
    final p1 = raw['p1'];
    if (p1 is! Map) return const TaskResult.fail('没有角色1数据');
    final role = p1.cast<String, Object?>();

    final next = _nextPill(ctx, catalog, all, role, heartTable);
    final pick = next.pick;
    if (pick == null) {
      if (next.heartBlocked) fallback = '心法没满级，暂时不能吃';
      break;
    }

    // 背包-仓库算法：`useMedical` 只认背包，先把仓库里的取到背包。
    // 开关关着时 `ensureInBag` 直接放行，行为与原来一致。
    final total = ctx.stock.count(pick.key, ctx.spendScope).known;
    if (total != null && total > 0) {
      if (!await ctx.ensureInBag(pick.key, total)) {
        log.stop('${pick.name}取不到背包');
        break;
      }
    }

    final resp = await safeRequest(ctx, kPillUseRoute, <String, Object?>{
      'medicalId': pick.key,
    });
    if (!requestOk(resp)) {
      log.stop('${pick.name}服用失败');
      break;
    }
    log.done(pick.name, 1, '颗');
  }

  if (ctx.failures.isNotEmpty) {
    return TaskResult.fail(
      '${log.build(fallback: fallback)}；${ctx.summarize()}',
    );
  }
  return TaskResult.ok(log.build(fallback: fallback));
}

/// 下一颗可以吃的丹药：背包或仓库里有、还没吃满、**对应心法已满级**。
///
/// 心法没满级的先跳过（官方点了也只会弹提示）；[heartBlocked] 告诉调用方
/// 「确实有丹药，只是心法卡着」，收尾日志好照实说。
({MedicalInfo? pick, bool heartBlocked}) _nextPill(
  TaskContext ctx,
  MedicalCatalog catalog,
  List<MedicalInfo> all,
  Map<String, Object?> role,
  Object? heartTable,
) {
  var heartBlocked = false;
  for (final info in all) {
    if (catalog.isFull(role, info)) continue;
    // 唯一库存口径：背包 + 仓库（开关关着时自动只看背包）。
    final count = ctx.stock.count(info.key, ctx.spendScope);
    // 读不到（单测 / 探针）时不去猜，交给服务端裁决。
    if (count.known != null && count.known! <= 0 && count.complete) continue;
    // 心法读不出来（没给表 / 存档没 heart）也不猜，照常交给服务端。
    if (heartReadyOf(role, info, heartTable: heartTable) == false) {
      heartBlocked = true;
      continue;
    }
    return (pick: info, heartBlocked: heartBlocked);
  }
  return (pick: null, heartBlocked: heartBlocked);
}

/// 面板「指定…」清单：全部丹药 + 已吃 / 上限。
List<({String id, String key, String label, int used, int max})> pillUseOptions(
  DailyContext ctx,
) {
  final catalog = MedicalCatalog.fromTable(ctx.tables?.call('Medical'));
  final raw = ctx.rawInfo;
  final p1 = raw is Map ? raw['p1'] : null;
  final role = p1 is Map
      ? p1.cast<String, Object?>()
      : const <String, Object?>{};
  return <({String id, String key, String label, int used, int max})>[
    for (final info in catalog.all)
      (
        id: info.id,
        key: info.key,
        label: info.name,
        used: catalog.usedCount(role, info),
        max: info.numMax,
      ),
  ];
}

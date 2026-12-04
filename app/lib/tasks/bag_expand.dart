import '../core/util.dart';
import '../domain/bag_manage.dart';
import '../domain/spend_decl.dart' show SpendSpec;
import '../domain/stock.dart' show Stock, StockScope, kBagWarehouseScope;
import 'bag_warehouse_helper.dart';
import 'task.dart';

/// 「背包扩容」—— 把材料背包 / 材料仓库**能开的格子全部开完**。
///
/// 官方依据：
/// * 开格路由：`BagView.as:256-385` → `BackpackProxy.bagExtend` →
///   `scene.recordHandler.openPack {type, count}`；
/// * `type` 映射：`BagModelManager.updateBagItemMax`（`:689-724`）——
///   **2 = 材料背包**、**5 = 材料仓库**；
/// * 成本：`OpenPack` 表第 `2000+N` / `5000+N` 行（`consume_subType` + `consume_count`），
///   容量上限取 `Common.packMaxNum` / `Common.wareHouseMaxNum`（见 `domain/bag_manage.dart`）。
const List<String> bagExpandRoutes = <String>['scene.recordHandler.openPack'];

/// 单次任务最多开多少格 —— 防止「服务端没更新上限」时无限循环。
const int kBagExpandMaxOpens = 1000;

class BagExpandTask implements Task {
  const BagExpandTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'bag_expand',
    title: '背包扩容',
    description: '',
    group: '操作',
    sub: '背包',
    hideInAll: true,
    routes: bagExpandRoutes,
    bagRewards: BagRewards.none(),
    // 开格要花仙织革，行号（2000+N / 5000+N）取决于当前容量 → 任务内取料。
    spends: SpendSpec.runtime(),
    params: <TaskParam>[],
    statusCopy: TaskStatusCopy(
      ready: '',
      done: '已开满',
      blocked: '仙织革不足',
    ),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final tables = ctx.tables;
    final saveInfo = ctx.saveInfo;
    // **执行期库存**（镜像 + 本次搬运账本），与四态判定同一口径。
    final stock = ctx.runStock;
    if (tables == null || saveInfo == null || stock == null) {
      return const TaskResult.fail('读不到背包或配置，无法扩容');
    }

    var plan = bagExpandPlanOfLive(saveInfo(), tables, stock);
    if (!plan.canOpen) return _noOpenResult(plan, ctx);

    final startOwned = plan.owned;
    final costItem = _costItemOf(plan);
    final endMax = <int, int>{};
    final caps = <int, int>{};
    final opened = <int, int>{};
    var openedCount = 0;
    String? stopReason;

    while (true) {
      if (ctx.stopBeforeNextRound('背包扩容', done: openedCount)) break;
      if (openedCount >= kBagExpandMaxOpens) {
        ctx.log.warn('task', '已达单次上限 $kBagExpandMaxOpens 格，停止');
        stopReason = '已达单次上限';
        break;
      }
      // 每开一格的**消耗**由服务端扣，镜像回包会更新背包；重读库存再判下一格。
      final fresh = ctx.runStock;
      if (fresh == null) {
        stopReason = '读不到背包';
        break;
      }
      plan = bagExpandPlanOfLive(saveInfo(), tables, fresh);
      if (!plan.canOpen) break;

      final choice = plan.choice!;
      // 背包-仓库算法：仙织革在仓库就先取到背包（成本来自 OpenPack 行，
      // 8 位真 id 由 `ensureInBag` 内部换成 9 位存档键）。
      if (!await ctx.ensureInBag(choice.costItemId, choice.cost)) {
        stopReason = '仙织革不足';
        break;
      }
      final before = choice.currentMax;
      final resp = await ctx.request(
        bagExpandRoutes.single,
        <String, Object?>{'type': choice.type, 'count': 1},
      );
      final err = serverError(resp);
      if (err != null) {
        stopReason = '开格被拒：$err';
        break;
      }

      // 服务端回包会把新上限并回会话镜像；这里立刻重读上限，没变就说明开格未生效，
      // 继续循环只会白开 1000 次。不重算 plan：最后开到上限那一格之后，
      // `OpenPack` 没有 cap+1 行，plan 会把两边都判成「缺配置」。
      final after = _currentMaxOf(saveInfo(), choice.type) ?? before;
      if (after <= before) {
        ctx.log.warn('task', '开格未生效，停止');
        stopReason = '开格未生效';
        break;
      }

      openedCount++;
      endMax[choice.type] = after;
      caps[choice.type] = choice.cap;
      opened[choice.type] = (opened[choice.type] ?? 0) + 1;
      // 每开一格留一行 info（不超过 40 字）。
      ctx.log.info('task', '${choice.label}开到 $after 格');
    }

    final ownedNow = costItem.isEmpty
        ? startOwned
        : (ctx.runStock?.count(costItem, kBagWarehouseScope).known ?? startOwned);
    final parts = <String>[
      for (final type in const <int>[2, 5])
        if (opened.containsKey(type))
          '${type == 2 ? '材料背包' : '材料仓库'}开到 ${endMax[type]} 格，'
              '共 ${caps[type] ?? 0} 格',
    ];
    if (parts.isEmpty) {
      if (stopReason != null) return TaskResult.ok('已停止（$stopReason）');
      return _noOpenResult(
        bagExpandPlanOfLive(saveInfo(), tables, ctx.runStock ?? stock),
        ctx,
      );
    }
    final leather = costItem.isEmpty ? '' : '（仙织革 $startOwned→$ownedNow）';
    final message = '${parts.join('；')}$leather${stopReason == null ? '' : '；$stopReason'}';
    return ctx.failures.isEmpty
        ? TaskResult.ok(message)
        : TaskResult.fail(message);
  }

  /// 一格都没开时给一句结果：两边满 / 仙织革不够 → 正常结束；判不了 / 配置问题 → 失败。
  TaskResult _noOpenResult(BagExpandPlan plan, TaskContext ctx) {
    final reason = plan.reason;
    if (ctx.stopped) return const TaskResult.ok('已停止');
    if (reason == '两边都开满了') return const TaskResult.ok('两边都已开满');
    if (plan.isShort) return TaskResult.ok(reason ?? '仙织革不足');
    if (plan.isUnknown) return TaskResult.fail(reason ?? '数据未就绪：读不到仙织革');
    if (reason != null) return TaskResult.fail(reason);
    return const TaskResult.ok('没有可开的格子');
  }
}

/// `domain/bag_manage.dart::bagExpandPlanOf` 的直通入口。
///
/// 保留这个名字只是为了让任务 / 规则共用同一个调用点；真正的「开满时不再查
/// 上限+1 行」的修正已经收进 domain（唯一实现）。
BagExpandPlan bagExpandPlanOfLive(
  Object? info,
  Object? Function(String table) tables,
  Stock stock, {
  StockScope scope = kBagWarehouseScope,
}) =>
    bagExpandPlanOf(info, tables, stock, scope: scope);

String _costItemOf(BagExpandPlan plan) {
  final bag = plan.bag?.costItemId ?? '';
  if (bag.isNotEmpty) return bag;
  return plan.warehouse?.costItemId ?? '';
}

/// 存档里某一边的当前容量上限（`info.bag.itemBagMax` / `itemWarehouseMax`）；
/// 读不到 → null。
int? _currentMaxOf(Object? info, int type) {
  if (info is! Map) return null;
  final bag = info['bag'];
  if (bag is! Map) return null;
  final v = bag[type == 2 ? 'itemBagMax' : 'itemWarehouseMax'];
  return v == null ? null : asInt(v, orElse: -1);
}

import '../domain/bag.dart' show bagClassOf;
import '../domain/inventory_ops.dart';
import '../domain/spend_decl.dart' show altIdResolver, resolveArchiveId;
import '../domain/spend_plan.dart';
import '../domain/stock.dart' show Stock, StockScope;
import 'task.dart';

/// 背包-仓库算法的**任务侧唯一辅助**（2026-11-08 重写）。
///
/// ## 算法只有三句（用户 2026-11-08 拍板）
///
/// 1. **存**（[makeRoom]）：背包满了 → 一键入库（合并同种）→ 再把背包里的东西
///    **全部**存进仓库，直到仓库存满；
/// 2. **取**（[ensureItemNeeds] / [applyPlan]）：用材料时背包 + 仓库同查，
///    仓库有就按 id 精确取差额；
/// 3. **白名单**（[keepFor]）：本次要用的 + 本次已经取过的，不主动往仓库里存。
///
/// 动作全部在 `domain/inventory_ops.dart`（一个方向一个函数）；本文件只负责
/// 把 `TaskContext` 的能力（发包 / 库存 / 账本 / 配置表）接上去。
///
/// 老实现把"取"放在这里、"存"放在 `domain/bag_room.dart`，还各有一份"够不够"
/// 的判断 —— 那是「芯片说可执行、跑起来说材料不足」的根因。现在判定只有
/// [planSpend]（经 [planFor]），搬运动作只有 [inventory_ops]。
///
/// 官方路由依据见 `services/bag_ops.dart`：
/// * 取出 `scene.recordHandler.warehouseToBag {itemId, count}`；
/// * 存入 `scene.recordHandler.bagToWarehouse {itemId, count}`；
/// * 一键 `scene.recordHandler.syncBagAndWarehouse {operateType}`（只合并同种）。
extension BagWarehouseHelper on TaskContext {
  /// **执行期库存**：等价于 [TaskContext.stock]，只有"连一份可读来源都没有"时 null。
  Stock? get runStock {
    if (saveInfo?.call() is Map || bagCount != null) return stock;
    return null;
  }

  /// **过渡适配器**：执行期库存包成老式 `int? Function(String)`（读不到 → null）。
  int? Function(String itemId) counterOf([StockScope scope = StockScope.bag]) =>
      (itemId) => stock.count(itemId, scope).known;

  /// **唯一求值入口**：与四态判定同一份口径（库存 + 范围 + 备选 + 账本）。
  SpendPlan planFor(
    List<ItemNeed> needs, {
    int times = 1,
    Map<String, int> coins = const <String, int>{},
    bool Function(ItemNeed need)? exchangeCovers,
    int Function(String itemId)? extra,
    String shortLabel = '材料不足',
  }) => planSpendTimes(
    stock,
    needs,
    times,
    scope: spendScope,
    nameOf: itemName,
    coins: coins,
    exchangeCovers: exchangeCovers,
    extra: extra,
    shortLabel: shortLabel,
  );

  /// **唯一执行入口**：按 [plan] 把料从仓库搬进背包，并记账。
  ///
  /// 返回 false = 搬不动（背包没格 / 仓库不足 / 服务端拒绝），调用方按
  /// 「材料不足」处理。开关关闭 → 不干预，直接 true。
  ///
  /// `mirrored: true`：`ctx.request` 是同步 `await` 回包的，`applyWarehouseDelta`
  /// 在回包到达时已经改好镜像；账本这里只记「本次取过」，**不许再给背包加一遍**
  /// （2026-11-08 装备进阶「取了料却说道具数量不足」的根因）。
  Future<bool> applyPlan(SpendPlan plan) async {
    if (!bagWarehouseEnabled) return true;
    if (plan.moves.isEmpty) return true;
    final out = await takeFromWarehouse(
      request: request,
      plan: _withArchiveIds(plan),
      onMoved: (id, n) => ledger.recordMove(id, n, mirrored: true),
      nameOf: itemName,
      log: (m) => log.info('task', m),
    );
    if (!out.ok) {
      log.warn('task', '取料失败：${out.reason ?? '服务端拒绝'}');
      return false;
    }
    return true;
  }

  /// 保证背包里有 [need] 个 [itemId]（单件版，老调用方用）。
  ///
  /// 内部就是 [ensureItemNeeds]；保留这个名字只为少改调用点。
  Future<bool> ensureInBag(String itemId, int need) =>
      ensureItemNeeds(<ItemNeed>[(alternatives: <String>[itemId], count: need)]);

  /// 保证一组材料需求都在背包里（**唯一取料入口**）。
  ///
  /// 判断「够不够 / 要搬几件 / 用哪个备选」全部交给 [planFor]；搬运动作交给
  /// [applyPlan]。背包 + 仓库都凑不齐任一条 → false，调用方按「材料不足」处理。
  Future<bool> ensureItemNeeds(List<ItemNeed> needs) async {
    if (!bagWarehouseEnabled) return true;
    if (needs.isEmpty) return true;
    final prop = tables?.call('Prop');
    final out = await takeNeeds(
      request: request,
      stock: stock,
      needs: needs,
      scope: spendScope,
      nameOf: itemName,
      onMoved: (id, n) => ledger.recordMove(id, n, mirrored: true),
      archiveId: (id) => resolveArchiveId(prop, id) ?? id,
      log: (m) => log.info('task', m),
    );
    if (!out.ok) log.warn('task', '取料失败：${out.reason ?? '服务端拒绝'}');
    return out.ok;
  }

  /// **腾位**：背包放不下了 → 一键入库 + 全量存，直到仓库存满。
  ///
  /// [needs] = 本步要用的材料（它们的 id 会进白名单，不会被这次搬走）。
  /// 返回的 [StoreOutcome.stored] 是实际存进仓库的条目数，日志直接用。
  ///
  /// **只在"背包真放不下"时调**（引擎在每步开始前判），不要每步无条件清空 ——
  /// 那会把上一步刚取出来的材料又搬回去（白名单能兜住，但没必要）。
  Future<StoreOutcome> makeRoom({
    List<ItemNeed> needs = const <ItemNeed>[],
  }) async {
    final info = saveInfo?.call();
    if (!bagWarehouseEnabled) {
      return const StoreOutcome(stop: StoreStop.disabled);
    }
    final prop = tables?.call('Prop');
    final out = await storeAllToWarehouse(
      request: request,
      info: info,
      classOf: (itemId) => bagClassOf(prop, itemId),
      keep: keepFor(needs),
      altOf: altIdResolver(prop),
      enabled: bagWarehouseEnabled,
      onStored: (id, n) => ledger.recordStore(id, n, mirrored: true),
      log: (m) => log.info('task', m),
    );
    if (out.stored > 0) {
      // 回包已落地（`mirrored: true`），这里只记「本次存过」，不再反向补库存。
      // [out.stored] 是条目数，只用来写日志；白名单按逐条 `onStored` 的 id 收。
      log.info('task', '背包放不下，全量存 ${out.stored} 条进仓库'
          '${out.stop == StoreStop.warehouseFull ? '（仓库已满）' : ''}');
    } else if (!out.ok) {
      log.warn('task', '腾位失败：${out.reason ?? out.stop.name}');
    }
    return out;
  }

  /// 白名单：本次要用的 + 本次已经取过的（**只有这一份**，不再分三层）。
  ///
  /// 8 位 / 9 位两种写法都收进去：`spends` 里是 9 位，配置里可能给 8 位。
  Set<String> keepFor(List<ItemNeed> needs) => keepSetOf(needs, ledger);

  /// 把计划里的道具 id 换成**存档里的键**（9 位）再发包。
  ///
  /// `Wing.consume_subType = 50515057` 是 8 位真 id，存档键是 9 位
  /// `101030001` —— 直接把配置里的数字发出去，服务端只认"没有这件道具"。
  SpendPlan _withArchiveIds(SpendPlan plan) {
    if (plan.moves.isEmpty) return plan;
    final prop = tables?.call('Prop');
    return mapPlanIds(plan, (id) => resolveArchiveId(prop, id) ?? id);
  }
}

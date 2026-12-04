import '../domain/exchange_index.dart' show PropExchangeIndex;
import '../domain/exchange_plan.dart';
import '../domain/spend_plan.dart'
    show ItemNeed, SpendPlan, SpendRequest, planSpend;
import '../domain/stock.dart' show StockScope;
import 'bag_warehouse_helper.dart' show BagWarehouseHelper;
import 'equip_ops.dart' show requestOk;
import 'task.dart';

/// 「高换低」的**唯一执行入口**（2026-11-08 架构收口）。
///
/// 判定侧在 `domain/exchange_plan.dart::planExchange`（纯函数），执行侧只有这里：
/// 1. **先取料**：`propExchange` 只认背包，源材料在仓库的按 id 精确取到背包
///    （走 `ensureItemNeeds` 同一条取料通道 + 记账，不自己发搬运包）；
/// 2. **再复核**：发兑换包之前，按**真实背包量**再算一次「每笔 num 都够吗」。
///    不够就再取一次；还差就**整单取消，一个兑换包都不发** —— 绝不让服务端
///    回「道具数量不足」当裁判（2026-11-08 真服连吃两次的那两个包）；
/// 3. **最后兑换**：逐笔发 `{tId, sId, num}`，一失败就停（不带着半截状态继续），
///    并把服务端黑话换成一句人话。
///
/// 取料失败 = 整步按「材料不足」处理，不裸发。
typedef ExchangeOutcome = ({bool ok, int count, String? reason});

/// 按 [plan] 兑换；[route] = 兑换路由（统一是 `scene.itemHandler.propExchange`）。
///
/// 返回 [ExchangeOutcome.count] = 实际换到的数量（部分成功也照实报）。
Future<ExchangeOutcome> runExchangePlan(
  TaskContext ctx,
  ExchangePlan plan, {
  required String route,
}) async {
  if (plan.isEmpty) {
    return (ok: true, count: 0, reason: null);
  }
  // 手写 ExchangePlan 的调用点不保证 actions 保序：发包前按源材料 level 升序
  // 稳定排序一次，默认先动低阶材料（与 planExchange ③ 同源）。
  final ordered = _stableBySourceLevel(plan, ctx);
  final needs = ordered.sourceNeeds;

  // ① 源材料先进背包（仓库里的也要取 —— 这是「背包-仓库算法」在兑换上的落点）。
  if (!await ctx.ensureItemNeeds(needs)) {
    return (
      ok: false,
      count: 0,
      reason: '源材料取不到背包，整单已取消（没动的装备一个材料都没花）',
    );
  }

  // ② 发兑换包**之前**的最后一道闸：只认 `Stock` 的背包口径。
  //    账本已修成「回包落地即冲销」，这里读到的就是服务端实有数。
  if (!await _ensureSourcesInBag(ctx, needs)) {
    return (
      ok: false,
      count: 0,
      reason: '源材料没进背包，整单已取消（没动的装备一个材料都没花）',
    );
  }

  // ③ 逐笔兑换：任何一笔失败，后面的笔数一笔都不发。
  var done = 0;
  for (final a in ordered.actions) {
    final resp = await safeRequest(ctx, route, <String, Object?>{
      'tId': a.tId,
      'sId': a.sId,
      'num': a.num,
    });
    if (!requestOk(resp)) {
      const human = '兑换没成功，整单已停（没动的装备一个材料都没花）';
      _softenFailure(ctx, human);
      return (ok: false, count: done, reason: human);
    }
    done += a.num;
    ctx.log.info(
      'task',
      '换材料 ${_nameOf(ctx, a.sId)} → ${_nameOf(ctx, a.tId)} ×${a.num}',
    );
  }
  return (ok: true, count: done, reason: null);
}

/// 按**背包口径**复核每笔兑换的 num 够不够（`propExchange` 只认背包）。
///
/// 取料后仍差 = 上一次取的料被消耗了 / 回包没落地 / 仓库其实不够 ——
/// 再补取一次；还差就返回 false，由调用方整单取消。
/// 「判不了」（桶读不到）按架构口径不拦，交回原有流程。
Future<bool> _ensureSourcesInBag(TaskContext ctx, List<ItemNeed> needs) async {
  SpendPlan planOf() =>
      planSpend(ctx.stock, SpendRequest(items: needs, scope: StockScope.bag));
  var plan = planOf();
  if (plan.isUnknown || plan.affordable) return true;

  if (!await ctx.ensureItemNeeds(needs)) return false;
  plan = planOf();
  if (plan.isUnknown) return true;
  return plan.affordable;
}

/// 服务端拒绝时把最后一条「路由 → 原文」换成一句人话：
/// 用户看不懂 `道具数量不足` 这种回包黑话，也看不出「已经停了、没白花钱」。
void _softenFailure(TaskContext ctx, String human) {
  if (ctx.failures.isNotEmpty) ctx.failures.removeLast();
  ctx.failures.add(human);
  ctx.log.warn('task', human);
}

/// 道具名（读不到就只写编号 —— 用户 2026-11-08 要求日志点名到具体道具）。
String _nameOf(TaskContext ctx, int id) {
  final n = ctx.itemName?.call('$id');
  return (n == null || n.trim().isEmpty) ? '$id' : n;
}

/// 按源材料 level 升序做一次**稳定**排序（相同 level 保持原顺序）。
///
/// 为什么在这里兜：`planExchange` 本来就按 level 升序出，但手写 `ExchangePlan`
/// 的调用点（模板 / 单测 / 旧计划）不保序，而发包顺序决定「先花低阶还是高阶」。
/// 只改这一处，不动 `magic_weapon_grow.dart` 等调用方。兑换表读不到时原样返回，
/// 不猜 level。
ExchangePlan _stableBySourceLevel(ExchangePlan plan, TaskContext ctx) {
  final index = PropExchangeIndex.fromTables(ctx.tables);
  if (index.isEmpty) return plan;
  int levelOf(int sub) => index.entryOf(sub)?.level ?? 1 << 30;
  final actions = plan.actions;
  final order = <int>[for (var i = 0; i < actions.length; i++) i];
  order.sort((int a, int b) {
    final c = levelOf(actions[a].sId).compareTo(levelOf(actions[b].sId));
    return c != 0 ? c : a.compareTo(b);
  });
  return ExchangePlan(
    actions: <ExchangeAction>[for (final i in order) actions[i]],
    shortTargets: plan.shortTargets,
    unknown: plan.unknown,
  );
}

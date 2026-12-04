/// **背包 ↔ 仓库的唯一能力层**（2026-11-08 重构）。
///
/// ## 语义（用户 2026-11-08 拍板，只有三句）
///
/// 1. 背包满了 → 先一键入库（合并同种），再把背包里的东西**全部**存进仓库，
///    直到仓库存满；
/// 2. 用物品时 → 背包 + 仓库同时查，在仓库就按 id 精确取出来；
/// 3. 一个白名单：本次要用的 / 本次已经取过的，不主动往里存。
///
/// ## 为什么只有这一个文件能发搬运包
///
/// 老实现把「取」放在 `tasks/bag_warehouse_helper.dart`、「存」放在
/// `domain/bag_room.dart`，两边各有一份"够不够"的判断，于是出现
/// 「芯片说可执行、跑起来说材料不足」。现在：
/// * **判定**统一走 `planSpend`（`spend_plan.dart`）；
/// * **动作**统一走本文件（取 / 存各一个函数）；
/// * 任务与引擎都不许直接发 `bagToWarehouse` / `warehouseToBag` /
///   `syncBagAndWarehouse`（`arch_test` 守着）。
///
/// ## 官方依据
///
/// * 单条：`scene.recordHandler.bagToWarehouse {itemId,count}` /
///   `warehouseToBag {itemId,count}`（`WarehouseProxy.as:63-95`）；
/// * 一键：`scene.recordHandler.syncBagAndWarehouse {operateType}`，
///   `1` = 入仓、`2` = 入包 —— **它只合并"仓库里已有同种"的道具**
///   （`Tips` 表 1282：「确定将背包中相同的道具（包含材料和消耗品）合并至仓库中吗?」
///   + `startSyncBack` 里 `moved` 为空时提示「无相同道具」）。
///   所以它搬不动"仓库里没有的种类"，必须靠逐条存补上。
library;

import '../core/util.dart';
import 'bag.dart';
import 'run_ledger.dart';
import 'server_code.dart';
import 'spend_plan.dart';
import 'stock.dart';

/// 单次「全量存」最多发多少个 `bagToWarehouse`（**安全阀**，不是策略）。
///
/// 正常情况下仓满就是天然上限（仓库最多 250 格），跑到这个数只可能是配置读错
/// （容量字段成天文数字）—— 触发就停并记一条日志，绝不静默跑到底。
const int kStoreMaxPackets = 300;

/// 一键入库最多发几次（合并同种；正常一次就够，多留两次给回包只列了一部分）。
const int kMaxMergeSyncs = 3;

/// 「全量存」为什么停下来。
enum StoreStop {
  /// 背包里没有可存的了（全部存完）。
  done,

  /// 仓库（材料袋或消耗品袋）满了。
  warehouseFull,

  /// 服务端拒绝（不是满仓原因）。
  refused,

  /// 触到 [kStoreMaxPackets] 安全阀。
  budget,

  /// 开关关着（存档没启用背包-仓库算法）。
  disabled,

  /// 读不到背包 / 仓库桶（判不了，什么都不做）。
  unreadable,
}

/// 一次「全量存」的结果。
class StoreOutcome {
  const StoreOutcome({
    required this.stop,
    this.stored = 0,
    this.attempted = 0,
    this.reason,
  });

  final StoreStop stop;

  /// 实际存进仓库的**条目数**。
  final int stored;

  /// 实际发出去的存包数（含被拒的那一条）。
  final int attempted;

  /// 给人看的一句话（失败/停止原因；`done` 时为空）。
  final String? reason;

  /// 事情做完了（不论是否仓满）—— 调用方可以继续跑。
  bool get ok =>
      stop == StoreStop.done ||
      stop == StoreStop.warehouseFull ||
      stop == StoreStop.budget ||
      stop == StoreStop.disabled;

  @override
  String toString() => 'StoreOutcome(${stop.name}'
      '${stored > 0 ? ' · 存 $stored 条' : ''}'
      '${reason == null ? '' : ' · $reason'})';
}

/// 一次「取料」的结果。
class TakeOutcome {
  const TakeOutcome({required this.ok, this.moved = 0, this.reason});

  final bool ok;

  /// 实际从仓库搬进背包的**数量**（不是条目数）。
  final int moved;

  final String? reason;

  @override
  String toString() =>
      'TakeOutcome(${ok ? 'ok' : 'fail'} · 取 $moved${reason == null ? '' : ' · $reason'})';
}

// ---------------------------------------------------------------------------
// 存：背包 → 仓库
// ---------------------------------------------------------------------------

/// **全量存**：一键入库（合并同种）→ 仍放不下就逐条把背包里的东西全存进仓库。
///
/// [info] = 存档镜像（读 `bag.item` / `bag.warehouseItem` 与容量字段）。
/// [classOf] = 认不出条目归属时的兜底（通常传 `Prop` 表查 `isConsume`）。
/// [keep] = 白名单（**不许主动存**的 id；8/9 位两种写法都认）。本次要用的、
/// 本次已经取过的都由调用方并进这个集合 —— 只有这一份，不再分三层。
/// **白名单非空时跳过一键入库**（整批合并排不掉单品，会把刚取出的材料搬回去）。
/// [altOf] = 8 位 ↔ 9 位换算（白名单匹配用；`null` = 只按原样比）。
///
/// 返回的 [StoreOutcome.stored] 是**条目数**，调用方据此记日志，不要自己再数。
Future<StoreOutcome> storeAllToWarehouse({
  required Future<Object?> Function(String route, Object? body) request,
  required Object? info,
  required BagClass? Function(String itemId) classOf,
  Set<String> keep = const <String>{},
  String? Function(String itemId)? altOf,
  bool enabled = true,
  bool mergeFirst = true,
  int maxPackets = kStoreMaxPackets,
  void Function(String itemId, int count)? onStored,
  void Function(String message)? log,
}) async {
  if (!enabled) {
    return const StoreOutcome(stop: StoreStop.disabled);
  }
  final entries = bagEntries(info);
  final ware = warehouseEntries(info);

  // ① 一键入库：一个包把「仓库已有同种」的全部合并过去（官方整批，不能排除单品）。
  //
  // **有白名单时跳过它**：整批合并排不掉白名单里的 id，而白名单里装的正是
  // "本次要用的 / 本次刚取出来的" —— 刚取出来的材料会被整批合并原路搬回仓库，
  // 这正是老 `makeRoom()` 的坏法。逐条存（②）对同种也是并入已有堆，所以跳过
  // 合并不损失能力，只多一点包。
  String? mergeError;
  if (mergeFirst && keep.isEmpty) {
    for (var i = 0; i < kMaxMergeSyncs; i++) {
      final resp = await request(kRouteSyncBagWarehouse, const <String, Object?>{
        'operateType': 1,
      });
      final err = serverError(resp);
      if (err != null) {
        mergeError = err; // 仓库满 / 别的拒绝：逐条存也是同一个答案，别再发
        break;
      }
      if (movedKindsOf(resp) == 0) break; // 无相同道具 → 没得合并了
    }
    if (mergeError != null) {
      return StoreOutcome(stop: StoreStop.refused, reason: mergeError);
    }
    // 合并后重新读一次：镜像已由回包增量更新（`applyWarehouseDelta`）。
    final after = bagEntries(info);
    if (after != null && entries != null) {
      entries
        ..clear()
        ..addAll(after);
    }
  }

  // 读不到桶 → 判不了，到此为止（一键入库那一包已经发过了）。
  if (entries == null || ware == null) {
    return const StoreOutcome(stop: StoreStop.unreadable, reason: '读不到背包或仓库');
  }

  // ② 逐条全量存。
  final cap = _capsOf(info);
  final sides = <BagClass, _Side>{
    BagClass.material: _Side(used: 0, max: cap.material),
    BagClass.consume: _Side(used: 0, max: cap.consume),
  };
  final inWarehouse = <String>{};
  for (final e in ware) {
    final id = '${e['id'] ?? ''}';
    if (id.isEmpty) continue;
    inWarehouse.add(id);
    final cls = bagClassOfEntry(e, id, fallback: classOf);
    // 仓库只有材料 / 消耗品两袋（官方 `warehouseCommons` / `warehouseUses`；
    // `initItemBag` 是「非消耗品就进 commons」）→ 卡牌道具按材料计，别让它变成
    // 一个不存在的第三袋（`sides[cls]` 会为 null）。
    if (cls == BagClass.card) {
      sides[BagClass.material]!.used++;
    } else if (cls != null) {
      sides[cls]!.used++;
    }
  }

  var stored = 0;
  var attempted = 0;
  var skippedFull = 0;
  String? refusedReason;
  final fullSides = <BagClass>{};
  for (final e in entries) {
    if (attempted >= maxPackets) {
      return StoreOutcome(
        stop: StoreStop.budget,
        stored: stored,
        attempted: attempted,
        reason: '单次搬运已达上限 $maxPackets 条（安全阀）',
      );
    }
    final id = '${e['id'] ?? ''}';
    if (id.isEmpty) continue;
    if (_kept(keep, id, altOf)) continue;
    final count = asInt(e['count'], orElse: 0);
    if (count <= 0) continue;
    final cls = bagClassOfEntry(e, id, fallback: classOf);
    if (cls == null) continue; // 认不出归属 → 不猜，留给服务端
    // **卡牌道具永不入库**：官方仓库只收 `item common` / `item use`
    // （`WarehouseModule.as:144`），客户端根本点不到「存入仓库」；发这条包就是
    // 「客户端不会发的包」（2026-11-09 用户报：藏宝洞卡牌奖励能被存进仓库）。
    if (cls == BagClass.card) continue;
    final side = sides[cls]!;
    final stacked = inWarehouse.contains(id); // 仓库已有同种 → 叠加，不占新格
    if (!stacked && side.full) {
      fullSides.add(cls);
      skippedFull++;
      continue;
    }
    attempted++;
    final resp = await request(kRouteBagToWarehouse, <String, Object?>{
      'itemId': id,
      'count': count,
    });
    final err = serverError(resp);
    if (err != null) {
      if (_isWarehouseFull(err)) {
        fullSides.add(cls);
        side.used = side.max; // 这一袋满了，后面同类不再试
        skippedFull++;
        continue;
      }
      refusedReason = err;
      break;
    }
    stored++;
    if (!stacked) {
      inWarehouse.add(id);
      side.used++;
    }
    onStored?.call(id, count);
  }

  if (refusedReason != null) {
    return StoreOutcome(
      stop: StoreStop.refused,
      stored: stored,
      attempted: attempted,
      reason: refusedReason,
    );
  }
  if (skippedFull > 0) {
    return StoreOutcome(
      stop: StoreStop.warehouseFull,
      stored: stored,
      attempted: attempted,
      reason: fullSides.length == sides.length ? '仓库已满' : '仓库该袋已满',
    );
  }
  log?.call('全量存完成：$stored 条');
  return StoreOutcome(stop: StoreStop.done, stored: stored, attempted: attempted);
}

/// 只发一键入库（入仓方向），不逐条补 —— 给"只想合并同种"的调用方用。
Future<bool> mergeSameKindToWarehouse({
  required Future<Object?> Function(String route, Object? body) request,
  int times = 1,
}) async {
  var ok = false;
  for (var i = 0; i < times; i++) {
    final resp = await request(kRouteSyncBagWarehouse, const <String, Object?>{
      'operateType': 1,
    });
    if (serverError(resp) != null) return ok;
    ok = true;
    if (movedKindsOf(resp) == 0) break; // 无相同道具 → 再发也是同一个答案
  }
  return ok;
}

/// 一键同步回包 `moved` → `{道具 id: 数量}`；形状认不出 → 空表。
///
/// 回包形如 `{code:200, moved:[{id, count}, …]}`（`WarehouseProxy.as:146-224`）。
Map<String, int> movedItemsOf(Object? resp) {
  if (resp is! Map) return const <String, int>{};
  final body = resp['data'] ?? resp;
  if (body is! Map) return const <String, int>{};
  final moved = body['moved'];
  if (moved is! List) return const <String, int>{};
  final out = <String, int>{};
  for (final e in moved) {
    if (e is! Map) continue;
    final id = '${e['id'] ?? ''}';
    final count = asInt(e['count'], orElse: 0);
    if (id.isEmpty || count <= 0) continue;
    out[id] = (out[id] ?? 0) + count;
  }
  return out;
}

/// 一键同步回包 `moved` 的条目数（实际搬动了几种）；形状认不出 → 0。
int movedKindsOf(Object? resp) => movedItemsOf(resp).length;

// ---------------------------------------------------------------------------
// 取：仓库 → 背包
// ---------------------------------------------------------------------------

/// **一次完整的取料**（唯一实现）：`planSpendTimes` 求值 + [takeFromWarehouse] 执行。
///
/// 引擎（每步开始前按声明取料）与任务（运行时按选中值取料）都走这个函数 ——
/// 两处共用同一份「够不够」与同一份搬运，不可能再分叉。
///
/// 三态：
/// * `ok: true, reason: null` —— 背包已经有 / 已取够 / **读不到库存**（不干预，
///   交给服务端裁决，绝不把"判不了"说成"不足"）；
/// * `ok: false, reason: …` —— 确实不够，调用方按「材料不足」跳过；
/// * `ok: false, reason: 服务端拒绝原因` —— 搬不动（背包没格 / 仓库不足）。
Future<TakeOutcome> takeNeeds({
  required Future<Object?> Function(String route, Object? body) request,
  required Stock stock,
  required List<ItemNeed> needs,
  StockScope scope = StockScope.bagAndWarehouse,
  String? Function(String itemId)? nameOf,
  required void Function(String itemId, int count) onMoved,
  int times = 1,
  String shortLabel = '材料不足',
  String Function(String itemId)? archiveId,
  void Function(String)? log,
}) async {
  if (needs.isEmpty) return const TakeOutcome(ok: true);
  final plan = planSpendTimes(
    stock,
    needs,
    times,
    scope: scope,
    nameOf: nameOf,
    shortLabel: shortLabel,
  );
  if (plan.isUnknown) return const TakeOutcome(ok: true); // 判不了 → 不干预
  if (!plan.affordable && !plan.canStart) {
    return TakeOutcome(ok: false, reason: plan.reason ?? shortLabel);
  }
  final out = await takeFromWarehouse(
    request: request,
    plan: archiveId == null ? plan : mapPlanIds(plan, archiveId),
    onMoved: onMoved,
    nameOf: nameOf,
    log: log,
  );
  return out;
}

/// 把计划里的道具 id 换成**存档里的键**（8 位真 id → 9 位配置 id）再发包。
///
/// 只改 id，不改数量与顺序：换完还是一份 [SpendPlan]，记账/日志口径不变。
SpendPlan mapPlanIds(SpendPlan plan, String Function(String itemId) idOf) {
  if (plan.moves.isEmpty) return plan;
  return SpendPlan(
    verdict: plan.verdict,
    moves: <SpendMove>[
      for (final m in plan.moves)
        SpendMove(
          itemId: idOf(m.itemId),
          count: m.count,
          fromWarehouse: m.fromWarehouse,
        ),
    ],
    shortages: plan.shortages,
    reason: plan.reason,
    timesAsked: plan.timesAsked,
    timesCovered: plan.timesCovered,
  );
}

/// **白名单**：本次要用的 + 本次已经取过的（只有这一份）。
///
/// 存的时候跳过它们：既不会把"这就要用"的材料搬走，也不会把"刚取出来"的
/// 又搬回仓库（老 `makeRoom()` 就是这么坏掉的）。
Set<String> keepSetOf(List<ItemNeed> needs, [RunLedger? ledger]) {
  final out = <String>{};
  for (final n in needs) {
    out.addAll(n.alternatives.where((e) => e.isNotEmpty));
  }
  final book = ledger;
  if (book != null) {
    for (final e in book.moved.entries) {
      if (e.value > 0) out.add(e.key);
    }
  }
  return out;
}

/// **按计划取料**：把 [plan] 排好的搬运逐条发出去，成功一条记一条账。
///
/// [plan] 必须来自 `planSpend` / `planSpendTimes`（唯一口径）；本函数**不做**
/// 第二次"够不够"的判断 —— 那正是老代码分叉的来源。
///
/// [onMoved] = 记账回调（`RunLedger.recordMove(..., mirrored: true)`）。
/// 只在回包成功后调；生产链路的镜像此时已是新的，所以账本只留「本次取过」
/// 给白名单/日志，不再给背包补数（补了就是双计，见 `run_ledger.dart`）。
Future<TakeOutcome> takeFromWarehouse({
  required Future<Object?> Function(String route, Object? body) request,
  required SpendPlan plan,
  required void Function(String itemId, int count) onMoved,
  String? Function(String itemId)? nameOf,
  void Function(String)? log,
}) async {
  var moved = 0;
  for (final move in plan.moves) {
    if (move.count <= 0) continue;
    final resp = await request(kRouteWarehouseToBag, <String, Object?>{
      'itemId': move.itemId,
      'count': move.count,
    });
    final err = serverError(resp);
    if (err != null) {
      return TakeOutcome(ok: false, moved: moved, reason: err);
    }
    onMoved(move.itemId, move.count);
    moved += move.count;
    log?.call('从仓库取 ${_itemLabel(move.itemId, nameOf)}×${move.count}');
  }
  return TakeOutcome(ok: true, moved: moved);
}

// ---------------------------------------------------------------------------
// 内部
// ---------------------------------------------------------------------------

/// 日志里的道具写法：**名字（编号）**。
///
/// 查得到名字也保留编号 —— 这一整套 bug（8 位 / 9 位、同号不同名）都是
/// 靠那串数字定位的，日志只剩名字反而查不动；名字查不到就只打编号。
String _itemLabel(String itemId, String? Function(String itemId)? nameOf) {
  final name = nameOf?.call(itemId);
  if (name == null || name.isEmpty || name == itemId) return itemId;
  return '$name（$itemId）';
}

/// 仓库两袋的容量上限（`itemWarehouseMax` / `consumablesWarehouseMax`）；
/// 读不到 → 0（= 不按容量拦，交给服务端拒绝兜底）。
({int material, int consume}) _capsOf(Object? info) {
  if (info is! Map) return (material: 0, consume: 0);
  final bag = info['bag'];
  if (bag is! Map) return (material: 0, consume: 0);
  return (
    material: asInt(bag['itemWarehouseMax'], orElse: 0),
    consume: asInt(bag['consumablesWarehouseMax'], orElse: 0),
  );
}

bool _kept(Set<String> keep, String id, String? Function(String)? altOf) {
  if (keep.isEmpty) return false;
  if (keep.contains(id)) return true;
  final alt = altOf?.call(id);
  return alt != null && keep.contains(alt);
}

/// 回执是不是「仓库满」（真服文案：`仓库已满` / `仓库空间不足` / `仓库不足`）。
bool _isWarehouseFull(String err) =>
    err.contains('仓') && (err.contains('满') || err.contains('不足'));

class _Side {
  _Side({required this.used, required this.max});

  int used;
  final int max;

  bool get full => max > 0 && used >= max;
}

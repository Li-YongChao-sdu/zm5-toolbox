/// **装备进阶的「整单先算后换」预演**（2026-11-08 用户拍板）。
///
/// 老 `_advance` 是逐件装备「先临时算一份高换低 → 换出去 → 再复核能不能进阶」。
/// 两个致命后果（真服 2026-11-08 19:00 日志实证）：
///
/// * 每件各自 `planExchange`，`busy`（源材料占用）不跨件共享 —— 同一批高阶石
///   被好几件重复计入，芯片说「N 件可高换低」，实际只够 1 件；
/// * 兑换是**不可逆**的，等复核发现"还是不够"时，高阶材料已经换出去了；
///   失败后只 break 内层循环、接着换下一件，于是连吃两个「道具数量不足」。
///
/// 从这里开始，**判定（四态）与执行（run）共用这一份整单预演**：
/// 一次性把在穿装备按序排完，在一份「虚拟库存」上连续模拟
/// 「兑换进账 → 复核材料 → 进阶扣料」，只把**确定能成**的件放进 [entries]。
/// 清单外的件一笔兑换都不发；清单里的件按序执行，任一步失败整单停。
///
/// 预演是纯函数：只读 [Stock] 与兑换表，不改镜像、不发一个包。
library;

import 'exchange_index.dart' show PropExchangeIndex;
import 'exchange_plan.dart' show ExchangePlan, planExchange;
import 'spend_plan.dart' show ItemNeed, SpendPlan, SpendRequest, planSpend;
import 'stock.dart' show Stock, StockScope, kBagWarehouseScope;

/// 一件候选：稳定标识（在穿装备的 `entityId`）、名字、下一阶配方需求。
typedef AdvanceCandidate = ({String key, String label, List<ItemNeed> needs});

/// 通用名：进阶 / 洗练共用同一件候选（形状与 [AdvanceCandidate] 一致）。
/// 抽出来是为了让「整单先算后换」不再只像进阶专用（TASK-FACES §12）。
typedef BatchCandidate = AdvanceCandidate;

/// 清单里的一件：确定能进阶，附它要执行的兑换计划（空 = 直接材料就够）。
class AdvanceBatchEntry {
  const AdvanceBatchEntry({
    required this.key,
    required this.label,
    required this.needs,
    required this.exchange,
  });

  final String key;
  final String label;
  final List<ItemNeed> needs;

  /// `ExchangePlan.none` = 不用兑换；非空 = 执行前先按这份计划高换低。
  final ExchangePlan exchange;

  bool get needsExchange => !exchange.isEmpty;
}

/// 整单预演结论。
class AdvanceBatchPlan {
  const AdvanceBatchPlan({
    this.entries = const <AdvanceBatchEntry>[],
    this.direct = 0,
    this.byExchange = 0,
    this.skipped = 0,
    this.candidates = 0,
    this.unknown = false,
    this.firstFailure,
  });

  /// **允许动手的件**（按执行顺序）。补不齐的一笔都不在这份清单里。
  final List<AdvanceBatchEntry> entries;

  /// 直接材料就够的件数（四态「N 件可进阶」）。
  final int direct;

  /// 靠高换低才够的件数（四态「M 件可高换低」）。
  final int byExchange;

  /// 没进清单的件数（材料补不齐 / 判不了 / 开关关着）。
  final int skipped;

  /// 参与预演的候选件数。
  final int candidates;

  /// 有来源读不到（判不了，不许当「不足」）。
  final bool unknown;

  /// 第一条确实不足的计划（四态详情用）。
  final SpendPlan? firstFailure;

  bool get isEmpty => entries.isEmpty;
  int get ready => entries.length;

  static const AdvanceBatchPlan none = AdvanceBatchPlan();
}

/// **通用整单预演**：一份虚拟库存，按序模拟「兑换进账 → 复核 → 扣料」。
///
/// 进阶（`EquipAdvanceRule` / `_advance`）与洗练（`EquipWashRule` / `_wash`）
/// 调的是**同一个函数**，所以「芯片说能干几件」与「真跑能干几件」不会分叉
/// （TASK-FACES §12）。每次 `planExchange` 都基于已经扣过前几件的虚拟库存，
/// busy 天然跨件共享 —— 同一批高阶材料不会被两件重复计入（洗练重复计数的根因）。
///
/// [scope] 取任务的 `spendScope`（预演内部折成一袋）；[exchangeDown] = 高换低
/// 开关，关着时直接材料不够的件一律不进清单。
AdvanceBatchPlan planBatch({
  required List<BatchCandidate> candidates,
  required Stock stock,
  required PropExchangeIndex index,
  StockScope scope = kBagWarehouseScope,
  bool exchangeDown = true,
}) {
  if (candidates.isEmpty) return AdvanceBatchPlan.none;

  // 一份虚拟库存 + 一份可变的模拟增减；循环里改 delta，读到的就是最新状态。
  final delta = <String, int>{};
  final sim = stock.projected(scope).withBagDelta(delta);
  const bagOnly = StockScope.bag;

  final entries = <AdvanceBatchEntry>[];
  var direct = 0;
  var byExchange = 0;
  var skipped = 0;
  var unknown = false;
  SpendPlan? firstFailure;

  SpendPlan spendOf(List<ItemNeed> needs) =>
      planSpend(sim, SpendRequest(items: needs, scope: bagOnly));

  for (final c in candidates) {
    var plan = spendOf(c.needs);
    if (plan.isUnknown) {
      unknown = true; // 判不了 ≠ 不足，不动这件也不连累别的件
      skipped++;
      continue;
    }

    var ex = ExchangePlan.none;
    if (!plan.affordable) {
      firstFailure ??= plan;
      if (!exchangeDown) {
        skipped++;
        continue;
      }
      ex = planExchange(
        needs: c.needs,
        stock: sim,
        index: index,
        scope: bagOnly,
      );
      if (ex.unknown) {
        unknown = true;
        skipped++;
        continue;
      }
      if (!ex.enough || ex.isEmpty) {
        skipped++;
        continue;
      }
      // 先把兑换结果记进虚拟库存，再复核"兑换后是否真的够进阶"。
      _applyExchange(delta, ex, 1);
      plan = spendOf(c.needs);
      if (plan.isUnknown || !plan.affordable) {
        _applyExchange(delta, ex, -1); // 撤销半截模拟账，不污染后面的件
        if (plan.isUnknown) unknown = true;
        skipped++;
        continue;
      }
    }

    // 这一步真的会进阶 → 把配方材料从虚拟库存扣掉，后面的件共享剩余量。
    _consume(delta, sim, c.needs);
    entries.add(
      AdvanceBatchEntry(
        key: c.key,
        label: c.label,
        needs: c.needs,
        exchange: ex,
      ),
    );
    if (ex.isEmpty) {
      direct++;
    } else {
      byExchange++;
    }
  }

  return AdvanceBatchPlan(
    entries: entries,
    direct: direct,
    byExchange: byExchange,
    skipped: skipped,
    candidates: candidates.length,
    unknown: unknown,
    firstFailure: firstFailure,
  );
}

/// **进阶专用别名**：老名字保留，改动只发生在 [planBatch] 一处。
///
/// `EquipAdvanceRule` / `_advance` 与 `equip_advance_test.dart` 的既有整单回归
/// 都调这个名字；洗练改用通用名 [planBatch]，两者落到**同一个预演函数**，
/// 所以「芯片说几件」与「真跑几件」不会再分叉（TASK-FACES §12）。
AdvanceBatchPlan planAdvanceBatch({
  required List<AdvanceCandidate> candidates,
  required Stock stock,
  required PropExchangeIndex index,
  StockScope scope = kBagWarehouseScope,
  bool exchangeDown = true,
}) => planBatch(
      candidates: candidates,
      stock: stock,
      index: index,
      scope: scope,
      exchangeDown: exchangeDown,
    );

/// 两份配方需求是否一致（执行前核对存档没在预演后变卦；不一致就整单停）。
bool sameNeeds(List<ItemNeed> a, List<ItemNeed> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].count != b[i].count) return false;
    final x = a[i].alternatives;
    final y = b[i].alternatives;
    if (x.length != y.length) return false;
    for (var j = 0; j < x.length; j++) {
      if (x[j] != y[j]) return false;
    }
  }
  return true;
}

/// 模拟一次兑换：源 −num、目标 +num；[sign] = -1 用来撤销。
void _applyExchange(Map<String, int> delta, ExchangePlan ex, int sign) {
  for (final a in ex.actions) {
    final s = '${a.sId}';
    final t = '${a.tId}';
    delta[s] = (delta[s] ?? 0) - sign * a.num;
    delta[t] = (delta[t] ?? 0) + sign * a.num;
  }
}

/// 模拟这件装备进阶吃掉配方材料（按 `planSpend` 同一套「选够的那条备选」）。
void _consume(Map<String, int> delta, Stock sim, List<ItemNeed> needs) {
  for (final need in needs) {
    if (need.count <= 0 || need.alternatives.isEmpty) continue;
    var chosen = need.alternatives.first;
    for (final id in need.alternatives) {
      final have = sim.count(id, StockScope.bag).known;
      if (have != null && have >= need.count) {
        chosen = id;
        break;
      }
    }
    delta[chosen] = (delta[chosen] ?? 0) - need.count;
  }
}

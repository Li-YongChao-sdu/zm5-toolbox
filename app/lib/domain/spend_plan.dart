/// **"够不够 / 要搬几件 / 为什么不够"的唯一实现**（2026-11-06 架构收口）。
///
/// 收口之前，这件事有 7 份实现：`consumptionShortage`、`StoveCatalog.hasEnoughMaterials`、
/// `equipOps` 里的自写求和、`advanceMaterialsStateOf`、`equResetShortageOf`、
/// `bag_warehouse_helper.ensureInBag` 的 `take < missing` 截断、以及各规则里的 `?? 0`。
/// 它们的**取数范围**（只看背包 / 背包 + 仓库）、**备选语义**（`+`）、
/// **判不了时的默认值**（当 0 还是当够）各不相同 —— 这就是"材料消耗算不准"的来源。
///
/// 从这里开始：规则、任务、执行层**都只调 [planSpend]**，不许再自己比大小。
library;

import 'consume_recipe.dart';
import 'stock.dart';

export 'consume_recipe.dart' show ItemNeed;

/// 一条道具需求：要 [count] 个，候选 id 列表 [alternatives]（配置里的 `a+b` = 二选一）。
///
/// 类型定义在 `consume_recipe.dart`（解析层与计划层共用），这里只做转出。

/// 一件需要挪动的道具。
class SpendMove {
  const SpendMove({
    required this.itemId,
    required this.count,
    this.fromWarehouse = true,
  });

  final String itemId;
  final int count;

  /// `true` = 从仓库取到背包；`false` = 背包本来就有（不会出现在 [SpendPlan.moves] 里，
  /// 保留字段是给"背包 → 仓库"方向留的口子）。
  final bool fromWarehouse;

  @override
  String toString() => '$itemId×$count${fromWarehouse ? '(仓)' : ''}';
}

/// 一条补不齐的需求。
///
/// [judged] 是关键：`false` = **判不了**（有来源读不到），不是"确实没有"。
/// 四态据此显示「数据未就绪」而不是「材料不足」—— 用户 2026-11-06 拍板：
/// **判不了要显示成红色，但不许说成"不足"**。
class SpendShortage {
  const SpendShortage({
    required this.itemId,
    required this.need,
    required this.have,
    this.judged = true,
  });

  final String itemId;
  final int need;
  final int have;
  final bool judged;

  @override
  String toString() => '$itemId 需$need/有$have${judged ? '' : '(判不了)'}';
}

/// 计划结论：三值，**没有"大概够"**。
enum SpendVerdict {
  /// 够（背包已有，或背包 + 仓库凑得齐且已排出搬运动作）。
  affordable,

  /// 确实不够（所有来源都读到了，就是少）。
  short,

  /// 判不了（有来源读不到）—— 不许报成 [short]。
  unknown,
}

/// 一次消耗计划。
class SpendPlan {
  const SpendPlan({
    required this.verdict,
    this.moves = const <SpendMove>[],
    this.shortages = const <SpendShortage>[],
    this.reason,
    this.timesAsked = 0,
    this.timesCovered,
  });

  final SpendVerdict verdict;

  /// 为了让需求凑齐，需要执行层按顺序做的搬运（仓库 → 背包）。
  final List<SpendMove> moves;

  final List<SpendShortage> shortages;

  /// 一句人话（给四态后缀 / 跳过日志 / 详情）。`null` = 没问题。
  final String? reason;

  /// 本次**想做几次**（0 / 1 = 调用方不关心次数）。
  final int timesAsked;

  /// **这批料够做几次**（`null` = 判不了）。
  ///
  /// 判定侧与执行侧**都读它**：界面后缀写「可洗 3/10 次」，任务循环也跑 3 次。
  /// 以前两边各自算（一边按"一次够"判绿、一边 while 到服务端拒绝），于是
  /// 「显示可执行、日志说材料不足」—— 2026-11-07 用户报的装备洗练就是这个。
  final int? timesCovered;

  bool get affordable => verdict == SpendVerdict.affordable;
  bool get isShort => verdict == SpendVerdict.short;
  bool get isUnknown => verdict == SpendVerdict.unknown;

  /// 能不能**至少做一次**（部分可执行）。
  ///
  /// 够 10 次要绿，只够 3 次也是绿（能做），但后缀要标「3/10 次」——
  /// 这样"绿色"从来不说谎，用户点开也知道会停在哪。
  bool get canStart => timesAsked <= 1 ? affordable : (timesCovered ?? 0) > 0;

  /// 本次实际会执行几次（判不了 → `null`，调用方按"交给服务端裁决"处理）。
  int? get executableTimes => timesAsked <= 1
      ? (affordable ? 1 : 0)
      : timesCovered;

  SpendPlan withTimes({required int asked, required int? covered}) => SpendPlan(
    verdict: verdict,
    moves: moves,
    shortages: shortages,
    reason: reason,
    timesAsked: asked,
    timesCovered: covered,
  );

  /// 合并两份计划（同一个任务有多组消耗时用；任一不够就整体不够）。
  SpendPlan merge(SpendPlan other) {
    final verdict = switch ((this.verdict, other.verdict)) {
      (SpendVerdict.short, _) || (_, SpendVerdict.short) => SpendVerdict.short,
      (SpendVerdict.unknown, _) || (_, SpendVerdict.unknown) =>
        SpendVerdict.unknown,
      _ => SpendVerdict.affordable,
    };
    final reasons = <String>[
      if (reason != null && reason!.isNotEmpty) reason!,
      if (other.reason != null && other.reason!.isNotEmpty) other.reason!,
    ];
    return SpendPlan(
      verdict: verdict,
      moves: <SpendMove>[...moves, ...other.moves],
      shortages: <SpendShortage>[...shortages, ...other.shortages],
      reason: reasons.isEmpty ? null : reasons.join('；'),
    );
  }
}

/// 一次消耗的声明：**要花什么 + 能从哪扣**。
class SpendRequest {
  const SpendRequest({
    this.items = const <ItemNeed>[],
    this.coins = const <String, int>{},
    this.scope = StockScope.bagAndWarehouse,
    this.exchangeCovers,
    this.extra,
  });

  /// 道具需求（数量已是**本次总量**，乘次数由调用方先乘好）。
  final List<ItemNeed> items;

  /// 货币需求（`subType → 数量`，如 `{'spirit': 120}`）。
  final Map<String, int> coins;

  /// 从哪扣。判定与执行**都读这一个字段**。
  final StockScope scope;

  /// 「高换低」能不能补齐这条需求（1:1 无损兑换，用户 2026-11-04 要求）。
  ///
  /// 先以回调注入：兑换本身仍由任务按 `PropExchange` 表执行；等 `Stock` 能读
  /// 兑换比之后再并进来。传 `null` = 不兑换。
  final bool Function(ItemNeed need)? exchangeCovers;

  /// **背包口径的额外可用量**（如免费复活次数可当还魂丹用，见
  /// `freeResurrectRemaining`）。只加在"背包已有"上——它当场就能用，不进仓库。
  final int Function(String itemId)? extra;

  bool get isEmpty => items.isEmpty && coins.isEmpty;
}

/// **唯一**的计划函数：给定库存与需求，算出「够不够 / 搬几件 / 为什么不够」。
///
/// 三个判定要点（都是老代码踩过的坑）：
/// 1. **备选按"够"的顺序挑**：先挑背包里已经够的那条（不动仓库），再挑合计够的；
/// 2. **租借不完整就不判不足**：`complete == false` 的来源（仓库桶认不出 / 没进档）
///    只能得出 [SpendVerdict.unknown]，绝不报 [SpendVerdict.short]；
/// 3. **搬运量取实际差额**：不再"差 2 个只搬 1 个还返回 false"。
///
/// [shortLabel] 只是「不足」那句话的**名词**（刷图喝药说「道具不足」，
/// 强化合成说「材料不足」），判定与格式完全一致 —— 不许调用方自己拼这句。
SpendPlan planSpend(
  Stock stock,
  SpendRequest req, {
  String? Function(String itemId)? nameOf,
  String shortLabel = '材料不足',
}) {
  if (req.isEmpty) {
    return const SpendPlan(verdict: SpendVerdict.affordable);
  }
  String name(String id) => nameOf?.call(id) ?? id;

  // 「背包口径的额外可用量」（免费复活次数当还魂丹）只加在数量上，不改完整性。
  StockCount bagOf(String id) {
    final c = stock.count(id, StockScope.bag);
    final ex = req.extra?.call(id) ?? 0;
    if (ex == 0 || c.known == null) return c;
    return StockCount(c.known! + ex, complete: c.complete);
  }

  StockCount totalOf(String id) {
    final c = stock.count(id, req.scope);
    final ex = req.extra?.call(id) ?? 0;
    if (ex == 0 || c.known == null) return c;
    return StockCount(c.known! + ex, complete: c.complete);
  }

  final moves = <SpendMove>[];
  final shortages = <SpendShortage>[];
  final shortLines = <String>[];
  final unknownLines = <String>[];

  for (final need in req.items) {
    if (need.count <= 0) continue;
    final alternatives = need.alternatives.where((e) => e.isNotEmpty).toList();
    if (alternatives.isEmpty) continue;

    // ① 背包已经够的备选：不动仓库。
    var satisfied = false;
    for (final id in alternatives) {
      final bag = bagOf(id);
      if (bag.known != null && bag.known! >= need.count) {
        satisfied = true;
        break;
      }
    }
    if (satisfied) continue;

    // ② 背包 + 仓库（按请求的 scope）够的备选：排一条搬运。
    for (final id in alternatives) {
      final total = totalOf(id);
      if (total.known == null || total.known! < need.count) continue;
      // 只有"合计够"还不够：来源必须完整，否则差额算不准，宁可判不了。
      if (!total.complete) continue;
      final bag = bagOf(id);
      final fromWh = need.count - (bag.known ?? 0);
      if (fromWh > 0) {
        // 同一件道具可能被多条需求共用 → 累加，执行层按总量搬一次。
        final i = moves.indexWhere((m) => m.itemId == id);
        if (i >= 0) {
          moves[i] = SpendMove(
            itemId: id,
            count: moves[i].count + fromWh,
            fromWarehouse: true,
          );
        } else {
          moves.add(SpendMove(itemId: id, count: fromWh, fromWarehouse: true));
        }
      }
      satisfied = true;
      break;
    }
    if (satisfied) continue;

    // ③ 高换低能不能补（用户 2026-11-04 的 1:1 兑换）。
    if (req.exchangeCovers?.call(need) == true) continue;

    // ④ 确实补不齐：区分「不够」和「判不了」。
    final primary = alternatives.first;
    final total = totalOf(primary);
    if (total.known == null || !total.complete) {
      shortages.add(SpendShortage(
        itemId: primary,
        need: need.count,
        have: total.floor,
        judged: false,
      ));
      unknownLines.add('${name(primary)} 数量读不到');
    } else {
      shortages.add(SpendShortage(
        itemId: primary,
        need: need.count,
        have: total.known!,
      ));
      shortLines.add('${name(primary)} 需 ${need.count}，现有 ${total.known}');
    }
  }

  for (final e in req.coins.entries) {
    if (e.value <= 0) continue;
    final c = stock.count(e.key, StockScope.wallet);
    if (c.known == null || !c.complete) {
      shortages.add(SpendShortage(
        itemId: e.key,
        need: e.value,
        have: c.floor,
        judged: false,
      ));
      unknownLines.add('${name(e.key)} 余额读不到');
    } else if (c.known! < e.value) {
      shortages.add(SpendShortage(
        itemId: e.key,
        need: e.value,
        have: c.known!,
      ));
      shortLines.add('${name(e.key)} 需 ${e.value}，现有 ${c.known}');
    }
  }

  // ⑤ 合成结论：**"确实不够"压过"判不了"**（能说清就说清），但两者都不可执行。
  if (shortLines.isNotEmpty) {
    return SpendPlan(
      verdict: SpendVerdict.short,
      moves: moves,
      shortages: shortages,
      reason: '$shortLabel：${shortLines.join('；')}',
    );
  }
  if (unknownLines.isNotEmpty) {
    return SpendPlan(
      verdict: SpendVerdict.unknown,
      moves: moves,
      shortages: shortages,
      reason: '数据未就绪：${unknownLines.join('；')}',
    );
  }
  return SpendPlan(
    verdict: SpendVerdict.affordable,
    moves: moves,
  );
}

/// **带次数的求值**：这批料够做几次（判定与执行共用同一个数）。
///
/// 语义分层（这是"绿了却跑不满"的解法）：
/// * [SpendPlan.verdict] 仍按 **`times` 次的总需求**判 —— 做不满就是 `short`；
/// * [SpendPlan.timesCovered] 回答"实际能做几次"，[SpendPlan.canStart] 据此判绿。
///
/// 所以"够 3 次、要 10 次"的答案是：**可执行（绿）+ `3/10`**，而不是含糊的
/// "可执行"然后跑到断料才说"材料不足"。
///
/// 为什么用二分：`够 k 次` 对 k 单调（需求随 k 线性增长），二分 O(log n) 就能
/// 定位最大可执行次数，不比循环 200 次慢，也不会因为 `times=200` 抖起来。
///
/// 返回的 `moves` 是**够做 best 次**的搬运量（不是 `times` 次的），执行层照搬即可。
SpendPlan planSpendTimes(
  Stock stock,
  List<ItemNeed> perRun,
  int times, {
  StockScope scope = StockScope.bagAndWarehouse,
  String? Function(String itemId)? nameOf,
  String shortLabel = '材料不足',
  bool Function(ItemNeed need)? exchangeCovers,
  int Function(String itemId)? extra,
  Map<String, int> coins = const <String, int>{},
}) {
  final asked = times < 1 ? 1 : times;
  SpendPlan at(int k) => planSpend(
    stock,
    SpendRequest(
      items: scaleNeeds(perRun, k),
      // 货币不随次数放大 —— 调用方传进来的就是**这批**的总额（强化一次一级）。
      coins: coins,
      scope: scope,
      exchangeCovers: exchangeCovers,
      extra: extra,
    ),
    nameOf: nameOf,
    shortLabel: shortLabel,
  );

  final full = at(asked);
  if (full.affordable) return full.withTimes(asked: asked, covered: asked);
  // 读不到 → 不猜次数（说"能洗 0 次"就是把判不了说成没有）。
  if (full.isUnknown) return full.withTimes(asked: asked, covered: null);

  // 二分找最大的"够"的次数。
  var lo = 1;
  var hi = asked - 1;
  var best = 0;
  while (lo <= hi) {
    final mid = (lo + hi) ~/ 2;
    if (at(mid).affordable) {
      best = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  // 一次都不够：用一次的量给"材料不足"的准确缺口。
  if (best == 0) return at(1).withTimes(asked: asked, covered: 0);
  // 能做几次：搬运量取 best 次，但结论仍是"做不满"，reason 用做满时的缺口。
  final partial = at(best);
  return SpendPlan(
    verdict: SpendVerdict.short,
    moves: partial.moves,
    shortages: full.shortages,
    reason: full.reason,
    timesAsked: asked,
    timesCovered: best,
  );
}


///
/// `times` = 本次要跑几轮 / 做几次（数量按它放大）。
List<ItemNeed> scaleNeeds(
  Iterable<ItemNeed> needs,
  int times,
) {
  if (times <= 1) return needs.toList(growable: false);
  return <ItemNeed>[
    for (final n in needs)
      if (n.count > 0) (alternatives: n.alternatives, count: n.count * times),
  ];
}

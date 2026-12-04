import '../core/util.dart';
import '../domain/spend_plan.dart';
import '../domain/stock.dart' show Stock, kBagOnlyScope;

/// 一条「道具消耗」（**独立功能**：定时用道具；刷图只是它的一个使用者）。
///
/// * [itemId]：道具 id（背包里的键，如回元露 `101009001`）。
/// * [target]：使用位置；普通多图任务 = 关卡顺序 `"1"/"2"…`，
///   镇妖塔 = 图类型（`DungeonTower.mode`）。空 = 不再执行（不兼容旧配置）。
/// * [count]：数量（基准）。
/// * [atPct]：**在选中那张图自己的时长里**的百分之几消耗。
/// * [atJitterPct]：消耗时间抖动（±%，作用于 [atPct]）。
/// * `countJitterPct`：**已废弃**（2026-10-25）。道具用完就进 CD，抖数量没有意义，
///   还会把"最坏用量"算大导致误判道具不足。旧配置里的这个键**读入即忽略**，不再写出。
class Consumption {
  const Consumption({
    required this.itemId,
    this.target = '',
    this.count = 1,
    this.atPct = 0,
    this.atJitterPct = 0,
    this.countJitterPct = 0, // 已废弃：仅兼容旧 JSON，恒按 0 处理
  });

  final String itemId;
  final String target;
  final int count;
  final int atPct;
  final int atJitterPct;
  final int countJitterPct;

  factory Consumption.fromJson(Object? v) {
    final m = v is Map ? v : const <Object?, Object?>{};
    return Consumption(
      itemId: '${m['itemId'] ?? ''}',
      target: '${m['target'] ?? ''}',
      count: asInt(m['count'], orElse: 1),
      atPct: asInt(m['atPct']),
      atJitterPct: asInt(m['atJitterPct']),
      countJitterPct: asInt(m['countJitterPct']),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'itemId': itemId,
        'target': target,
        'count': count,
        'atPct': atPct,
        'atJitterPct': atJitterPct,
      };

  /// 实际消耗数量 = [count]（**不再抖动**）。
  ///
  /// 道具一用就进 CD，"这一轮用几个"本来就是你配的确定值；抖数量只会让用户对不上账，
  /// 还会让 [maxCountOf] 把需求算大（明明够却判"道具不足"）。参数 [r] 保留是为了不动调用点。
  int actualCount(double r) => count < 0 ? 0 : count;
}

/// 把一串 [Consumption] 解析出来（`PlanStep.params` 里是 `List`）。
List<Consumption> consumptionsOf(Object? raw) {
  if (raw is! List) return const <Consumption>[];
  return <Consumption>[
    for (final e in raw)
      if (e is Map && '${e['itemId'] ?? ''}'.isNotEmpty) Consumption.fromJson(e),
  ];
}

/// 只取目标位置为 [target] 的消耗（顺序不变）。
///
/// 普通多图任务传 `"1"/"2"`；镇妖塔传 `DungeonTower.mode`。
List<Consumption> consumptionsForTarget(
  List<Consumption> list,
  String target,
) =>
    <Consumption>[
      for (final c in list)
        if (c.target == target) c,
    ];

/// 这一条**一局最多**要用几个 = [Consumption.count]（数量抖动已废弃，不再有"最坏用量"）。
int maxCountOf(Consumption c) => c.count <= 0 ? 0 : c.count;

/// 跑 [times] 局，一张"道具消耗"表**每种道具最多**要用掉多少（键 = 道具 id）。
///
/// 用途 = 开跑前的**本地数量校验**：不够就别开（否则两段式副本会白扣次数）。
/// `times <= 0` / 表为空 → 空表（不表态）。
Map<String, int> consumptionNeeds(List<Consumption> list, int times) {
  if (times <= 0 || list.isEmpty) return const <String, int>{};
  final need = <String, int>{};
  for (final c in list) {
    final n = maxCountOf(c);
    if (n <= 0) continue;
    need[c.itemId] = (need[c.itemId] ?? 0) + n * times;
  }
  return need;
}

/// 本地数量校验：按背包（[bagCount]）看够不够跑 [times] 局。
///
/// [extra] = **额外可用量**（如免费复活次数可当还魂丹用；不计入背包）。
/// 默认不传 = 旧行为不变。
///
/// * 返回 `null` = **够 / 判不了**（没配消耗、`times<=0`、或拿不到背包）；
/// * 返回一句**人话** = 不够（如 `道具不足：一品回元露 需 12，现有 5`）——
///   调用方据此**不允许刷图**（可执行性规则 / 开跑前拦截）。
///
/// **2026-11-06 收口**：这句人话不再由本函数拼，而是 `planSpend` 的统一结果
/// （`shortLabel: '道具不足'`）；本函数退化成「老签名 + 只看背包」的适配层，
/// 新代码请直接用 `planSpend(ctx.stock, SpendRequest(...))`。
String? consumptionShortage(
  List<Consumption> list,
  int times,
  int? Function(String itemId)? bagCount,
  String? Function(String propId)? itemName, {
  int Function(String itemId)? extra,
}) {
  if (bagCount == null) return null;
  final needs = consumptionItemNeedsOf(list, times);
  if (needs.isEmpty) return null;
  final plan = planSpend(
    Stock.of(null, bagCount: bagCount),
    SpendRequest(items: needs, scope: kBagOnlyScope, extra: extra),
    nameOf: itemName,
    shortLabel: '道具不足',
  );
  // 老签名只有两种答案：不够 → 一句话；够 / 判不了 → null（不表态）。
  return plan.isShort ? plan.reason : null;
}

/// 跑 [times] 局要用的道具 → `ItemNeed` 列表（给 `planSpend` 用）。
///
/// 与 [consumptionNeeds] 同一口径（同道具累加、`count<=0` 跳过），
/// 只是换成统一的需求结构，不再各层各写一遍。
List<ItemNeed> consumptionItemNeedsOf(List<Consumption> list, int times) {
  final need = consumptionNeeds(list, times);
  if (need.isEmpty) return const <ItemNeed>[];
  return <ItemNeed>[
    for (final e in need.entries)
      (alternatives: <String>[e.key], count: e.value),
  ];
}

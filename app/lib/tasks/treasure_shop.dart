import 'dart:math' as math;

import '../domain/mirror.dart' show successBodyOf;
import '../domain/spend_decl.dart' show SpendSpec;
import '../domain/spend_plan.dart' show ItemNeed;
import '../domain/stock.dart' show kBagWarehouseScope, StockScope;
import '../domain/treasure_shop.dart';
import 'bag_warehouse_helper.dart';
import 'task.dart';

export '../domain/treasure_shop.dart';

/// 藏宝洞商店（官方名「藏宝商店」：`ShopMore[15]`，`Shop` 表 `type==8`，入口「藏宝洞」）。
///
/// 机制与数据口径见 [domain/treasure_shop.dart]；本任务只负责「按用户勾选逐条兑换」：
/// * 只碰 `item`（乾金玉）与 `coin` 的 `spirit` / `fairyMoney`；`ticket` / `yuanbao`
///   一律跳过（不自动花钱）；
/// * 买前按配置 + 实时存档复核：上架时间 / 等级 / 副本进度 / 限购 / 余额；
/// * 每条最多买到用户填的数量和剩余限购；买一次读一次实时存档；
/// * 某条被服务端拒绝只停这一条，继续下一条；
/// * 成功判据 = 回包 `code 200`（回包没有 `give`/`consume` 也算成功，不谎报）。
const String _buyRoute = 'scene.shopHandler.buy';

const List<String> _routes = <String>[_buyRoute];

/// 配置键：`TaskParam.key`。
const String kTreasureShopConfigKey = 'entries';

class TreasureShopTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
    type: 'treasure_shop',
    title: '藏宝洞商店',
    description: '',
    // 与黑市 / 神秘商店 / 限时抢购同属「每日 · 商店」，不单开一级 tab。
    group: '每日',
    sub: '商店',
    routes: _routes,
    // 买到的道具由每条购买回包的 give 决定（单包原子：拒了 = 什么都没花）。
    bagRewards: BagRewards.deferred(),
    // 只花配置里写的乾金玉 / 灵魂 / 仙魄；具体数额运行时才知道。
    spends: SpendSpec.runtime(),
    statusCopy: TaskStatusCopy(
      done: '今日已换完',
      blocked: '没有可换的',
    ),
    params: <TaskParam>[
      TaskParam(
        key: kTreasureShopConfigKey,
        label: '兑换项',
        shortLabel: '兑换',
        kind: TaskParamKind.custom,
        editor: 'treasureShop',
        def: <String, Object?>{},
        wide: false,
      ),
    ],
  );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final picked = treasureShopEntriesOf(ctx.params);
    if (picked.isEmpty) return const TaskResult.ok('还没有选择兑换项');

    final now = ctx.daily?.serverTime ?? DateTime.now();
    Object? live() => ctx.saveInfo?.call() ?? ctx.daily?.rawInfo;
    Map<int, TreasureShopOffer> offersOf(Object? info) =>
        <int, TreasureShopOffer>{
          for (final o in treasureShopOffers(
            tables: (t) => ctx.tables?.call(t),
            info: info,
            now: now,
            passedLevels: ctx.daily?.passedLevels,
            roleLevel: ctx.daily?.effectiveRoleLevel ?? 0,
            // 乾金玉在仓库里也算余额（开了背包-仓库算法时取到背包再买）。
            bagCount: (id) => ctx.stock.count(id, kBagWarehouseScope).known,
          ))
            o.id: o,
        };

    if (offersOf(live()).isEmpty) return const TaskResult.ok('没有可换的');

    final bought = <int, int>{};
    final sold = <String, int>{};
    final stopReason = <int, String>{};

    for (final id in picked) {
      if (ctx.aborted || ctx.stopped) break;
      final offer = offersOf(live())[id];
      if (offer == null) {
        ctx.log.debug('task', '跳过 $id：现在看不到这件商品');
        continue;
      }
      // 剩余限购：不限购时给大数，后面用余额收口。
      final remainLimit = offer.remaining;
      if (remainLimit <= 0) {
        stopReason[id] = '今日已换完';
        continue;
      }
      final balance = offer.balance;
      if (balance == null) {
        stopReason[id] = '余额读不到';
        continue;
      }
      if (balance < offer.consumeCount) {
        stopReason[id] = '余额不足';
        continue;
      }
      // 余额能承受的次数，与剩余限购取较小者 → 一次批量购买的数量。
      final byBalance = balance ~/ offer.consumeCount;
      final qty = remainLimit >= kTreasureShopUnlimited
          ? byBalance
          : math.min(remainLimit, byBalance);
      if (qty <= 0) {
        stopReason[id] = '余额不足';
        continue;
      }
      // 乾金玉是道具：仓库里的先取够到背包，否则 `buy` 只认背包。
      if (offer.consumeType == 'item' && ctx.bagWarehouseEnabled) {
        final need = qty * offer.consumeCount;
        final inBag = ctx.stock
            .count(offer.consumeSubType, StockScope.bag)
            .floor;
        if (inBag < need) {
          final moved = await ctx.ensureItemNeeds(
            <ItemNeed>[
              (
                alternatives: <String>[offer.consumeSubType],
                count: need - inBag,
              ),
            ],
          );
          if (!moved) {
            stopReason[id] = '取料失败';
            continue;
          }
        }
      }

      // 一次批量购买（同一个 buy 路由，count=qty）：单次请求不触发服务端连发 CD。
      final resp = await call(ctx, _buyRoute, <String, Object?>{
        'shopId': id,
        'count': qty,
      });
      // 成功判据：服务端 200。回包没有 give/consume 也认（不能因为没奖励就谎报失败）。
      if (successBodyOf(resp) == null) {
        ctx.failures.add(
          '兑换「${offer.name}」没成功：${serverError(resp) ?? '没拿到有效回复'}',
        );
        stopReason[id] = '被拒绝';
        continue;
      }
      bought[id] = qty;
      final name = offer.sellName((t) => ctx.tables?.call(t));
      sold[name] = (sold[name] ?? 0) + qty * offer.sellCount;
    }

    final total = bought.values.fold<int>(0, (a, b) => a + b);
    if (total == 0) {
      if (ctx.failures.isNotEmpty) return TaskResult.fail(ctx.summarize());
      return TaskResult.ok(_noopReason(picked, offersOf(live()), stopReason));
    }
    final items = <String>[
      for (final e in sold.entries) '${e.key}×${e.value}',
    ];
    final head = '兑换 $total 次：${items.join('、')}';
    if (ctx.failures.isNotEmpty) {
      return TaskResult.fail('${ctx.summarize()} · $head');
    }
    return TaskResult.ok(head);
  }
}

/// 一次都没换时给用户看的原因（按当前勾选 + 实时状态推断，不编）。
String _noopReason(
  Set<int> picked,
  Map<int, TreasureShopOffer> offers,
  Map<int, String> stopReason,
) {
  if (offers.isEmpty) return '没有可换的';
  final selected = <TreasureShopOffer>[
    for (final id in picked)
      if (offers[id] != null) offers[id]!,
  ];
  if (selected.isEmpty) return '没有可换的';
  if (selected.every((o) => o.exhausted)) return '今日已换完';
  final affordable = selected.any((o) => o.affordable == true);
  if (!affordable) {
    final open = selected
        .where((o) => !o.exhausted && o.consumeCount > 0)
        .toList(growable: false);
    if (open.isNotEmpty) {
      final cheapest =
          open.map((o) => o.consumeCount).reduce((a, b) => a < b ? a : b);
      final offer = open.firstWhere((o) => o.consumeCount == cheapest);
      return '${treasureShopCurrencyName(offer)}不足（需 $cheapest）';
    }
  }
  final reasons = stopReason.values.toSet();
  if (reasons.isNotEmpty) return reasons.first;
  return '没有可换的';
}

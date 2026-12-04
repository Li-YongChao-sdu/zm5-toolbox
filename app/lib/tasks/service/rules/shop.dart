import '../../../core/util.dart';
import '../../../domain/panel_facts.dart';
import '../../daily_task.dart';
import '../../mystery_shop.dart';

/// 商店类玩法（黑市 / 限时抢购）的可执行性规则（按领域归位，
/// 本目录 `lib/tasks/service/rules/`）。

/// 黑市：跑前按**启动查询到的摊位**判。
/// * 有买得起的灵魂档 → 可执行（后缀「N项可买」；还有免费刷新时接
///   「 · M次免费刷新」，没有就只留前半段）；
/// * 有灵魂档但灵魂不够 → **待完成（黄）「灵魂不足（需 N）」**（用户 2026-10-19
///   拍板：与限时抢购一致，不再红色「不可执行」）；
/// * 没得买：还有免费刷新 → 可执行（后缀「M次免费刷新」，**不写「0项可买」**）；
///   没有免费刷新 → **不可执行：无货且无免费刷新**。
///
/// 注：「今日已买完」（已完成）**目前没有判据**（服务端摊位随刷新整批替换、
/// 存档里没有可靠的「今天买满」计数），如实保持不可达，**不编**。
class BlackMarketGateRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final s = _bmState(ctx);
    if (s == null) return null;
    if (s.buyable) return null;
    // 灵魂不足不是「做不了」→ 交给 pending（黄）。只有真的没货、又没免费刷新
    // 才是红色不可执行。
    if (s.insufficient) return null;
    if (s.freeRefresh <= 0) return '无货且无免费刷新';
    return null;
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    final s = _bmState(ctx);
    if (s == null || s.buyable || !s.insufficient) return null;
    return '灵魂不足（需 ${s.cheapest}）';
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = _bmState(ctx);
    if (s == null) return null;
    // 两段各自只在「有内容」时才出现：0 项可买不值得占字，没免费刷新也不提。
    final parts = <String>[
      if (s.buyableCount > 0) '${s.buyableCount}项可买',
      if (s.freeRefresh > 0) '${s.freeRefresh}次免费刷新',
    ];
    // 两段都空 = 没货又没免费刷新，由 check() 报「无货且无免费刷新」，这里不重复。
    if (parts.isEmpty) return null;
    return parts.join(' · ');
  }
}

/// 黑市跑前状态（从**进档快照** + 配置 + 存档算）。
({bool buyable, int buyableCount, bool insufficient, int cheapest, int freeRefresh})?
    _bmState(DailyContext ctx) {
  final panel = ctx.panel;
  final body = panel?.blackMarket;
  if (panel == null || body == null) return null;

  final active = panel.blackMarketIsActivity;
  final table = ctx.tables?.call(active ? 'BlackMarket_activity' : 'BlackMarket');
  if (table is! Map) return null;

  final bm = body['blackMarket'];
  final data = bm is Map ? bm['data'] : null;
  if (data is! Map) return null;

  var buyable = false;
  var buyableCount = 0;
  var insufficient = false;
  var cheapest = 0;
  for (final e in data.entries) {
    if (asInt(e.value) != 0) continue; // 已买
    final cfg = _cfgOf(table, e.key);
    if (cfg == null || '${cfg['consume_subType']}' != 'spirit') continue;
    final cost = asInt(cfg['consume_count']);
    if (ctx.spirit >= cost) {
      buyable = true;
      buyableCount++;
    } else {
      insufficient = true;
      if (cheapest == 0 || cost < cheapest) cheapest = cost;
    }
  }

  final vip = ctx.tables?.call('VIP');
  final row = vip is Map ? (vip['${ctx.vipLevel}'] ?? vip[ctx.vipLevel]) : null;
  final allow = row is Map ? asInt(row['freeblackMarketNum']) : 0;
  // 官方键名是**小写 b** 的 `freeblackMarketNum[_activity]`
  // （`VipModelManager.setVipCount` → `setData(param1, "freeblackMarketNum")`）。
  // 原来写成大写 B 永远读不到 → 恒当「0 次已用」→ 芯片谎报「还有 N 次免费刷新」，
  // 真去刷新时服务端说你没免费次数了。
  final used = asInt(
      ctx.everyDay[active ? 'freeblackMarketNum_activity' : 'freeblackMarketNum']);

  return (
    buyable: buyable,
    buyableCount: buyableCount,
    insufficient: insufficient,
    cheapest: cheapest,
    freeRefresh: allow - used,
  );
}

Map<Object?, Object?>? _cfgOf(Map table, Object? key) {
  final v = table['$key'] ?? table[key];
  return v is Map ? v.cast<Object?, Object?>() : null;
}

/// 神秘商店（`MysteryShop`）：跑前按**进档快照的格子 + 今日已买次数**判。
///
/// * 额度用完（`count ≥ Common.mysteryShopNum[VIP]`）→ **已完成**「今日已买完」；
/// * 格子里一件灵魂档都没有 → **不可执行：今日无货**（买走就没了，这玩法没有刷新）；
/// * 有货但**一档都买不起** → **待完成（黄）「灵魂不足（需 N）」**（与黑市 / 限时抢购同口径）；
/// * 数据读不到（没进档 / 缺表 / 缺上限）→ **不拦**：判不了就别拦。
///
/// 官方依据：`count` = 今日已购买次数、`stall` = 还在售的格子
/// （`ShopProxy.as:245-253`）；上限 `VipModelManager.getCountByLevel`
/// （`VipModelManager.as:101-108`）；灵魂不足客户端本地拦（`MysteryItem.as:68-85`）。
class MysteryShopGateRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final s = _mysteryShopState(ctx);
    if (s == null) return null;
    if (s.stock == 0) return '今日无货';
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final s = _mysteryShopState(ctx);
    // `_mysteryShopState` 已经要求「上限 > 0 且 count 读得到」，这里只判额度。
    return s != null && s.remain <= 0;
  }

  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    final s = _mysteryShopState(ctx);
    if (s == null || s.stock == 0 || s.buyable > 0) return null;
    // 灵魂值没读到 → 不能报「买不起」（`spiritKnown` 与黑市 / 限时抢购同口径）。
    if (!ctx.spiritKnown || s.cheapest <= 0) return null;
    return '灵魂不足（需 ${compactWan(s.cheapest)}）';
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = _mysteryShopState(ctx);
    if (s == null) return null;
    // 两段各自只在有内容时出现：0 格可买不值得占字，额度用完也不提「剩 0 次」。
    final parts = <String>[
      if (s.buyable > 0) '${s.buyable}格可买',
      if (s.remain > 0) '剩 ${s.remain} 次',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// 神秘商店跑前状态（进档快照 + `MysteryShop` 配置）。
/// null = 判不了（没进档 / 缺表 / 缺上限 / 回包里没有 `count`）。
({int remain, int stock, int buyable, int cheapest})? _mysteryShopState(
  DailyContext ctx,
) {
  final body = ctx.panel?.mysteryShop;
  if (body == null) return null;
  final used = mysteryShopBoughtOf(body);
  final table = ctx.tables?.call('MysteryShop');
  if (used == null || table is! Map) return null;
  final limit = mysteryShopLimit(ctx.tables?.call('Common'), ctx.vipLevel);
  if (limit <= 0) return null;
  final stalls = mysteryShopStalls(
    stall: mysteryShopStallOf(body),
    cfg: table.cast<Object?, Object?>(),
  );
  var buyable = 0;
  var cheapest = 0;
  for (final s in stalls) {
    if (cheapest == 0 || s.cost < cheapest) cheapest = s.cost;
    if (ctx.spiritKnown && ctx.spirit >= s.cost) buyable++;
  }
  return (
    remain: limit - used,
    stock: stalls.length,
    buyable: buyable,
    cheapest: cheapest,
  );
}

/// 限时抢购 / 快速养成·灵魂礼包（`GlobalBuy`）。
/// * 窗口内**没有上架的（灵魂档）道具** → **不可执行：今日无货**；
/// * 买满 → **已完成**；买了一些 → 可执行，后缀「已买 M/N 档」；
/// * 已开卖还有剩余、但灵魂**一档都买不起** → **待完成（黄）「灵魂不足（需 N）」**
///   （用户 2026-10-19 拍板）；
/// * 部分买得起 → 可执行，后缀「已买 M/N 档 · 可买 K 档」。
///
/// 官方把限购次数记进存档：`ShopMallManager.getLimitNumById` 读
/// `EveryWeekSetting.shopBuyCount[id].buyCount`（周档，其次 `everyDaySetting.
/// shopBuyCount`），上限取 `GlobalBuy` 行的 `weekPurchaseMaxNum` / `purchaseMaxNum` /
/// `dayPurchaseMaxNum`；`getLimitCount` = 上限 − 已买（`Double11Proxy` / `SDProxy`）。
///
/// **不猜**：配置表或购买次数都取不到、任一上架灵魂档**没有上限**（判不了）→ 视为
/// 「判不出来」（`isCompleted=false`，`inlineDetail=null`），绝不谎报「已完成」。
/// 注意服务端的角色/等级门控（`remain==0`）本地看不到，这类摊位可能显示可买。
class LimitShopRule extends ExecutabilityRule {
  @override
  String? check(DailyContext ctx, DailyTaskInfo task) {
    final s = globalBuyState(ctx, task.type);
    if (s == null) return null; // 判不了（缺表 / 有无上限的档）→ 不拦
    if (s.total == 0) return '今日无货';
    return null;
  }

  @override
  bool isCompleted(DailyContext ctx, DailyTaskInfo task) {
    final s = globalBuyState(ctx, task.type);
    if (s == null || s.total == 0) return false;
    return s.bought >= s.total;
  }

  /// 已开卖、还有剩余、但灵魂一档都买不起 → 待完成（黄）。
  @override
  String? pending(DailyContext ctx, DailyTaskInfo task) {
    final s = globalBuyState(ctx, task.type);
    if (s == null) return null;
    if (s.remain <= 0 || s.affordable > 0 || !s.spiritKnown) return null;
    if (s.cheapest <= 0) return null;
    return '灵魂不足（需 ${s.cheapest}）';
  }

  @override
  String? inlineDetail(DailyContext ctx, DailyTaskInfo task) {
    final s = globalBuyState(ctx, task.type);
    if (s == null || s.total == 0) return null;
    if (s.affordable > 0 && s.affordable < s.remain) {
      return '已买 ${s.bought}/${s.total} 档 · 可买 ${s.affordable} 档';
    }
    return '已买 ${s.bought}/${s.total} 档';
  }
}

/// 当前窗口内的灵魂档购买进度（`limit_shop` → type 1，`speed_grow_shop` → type 2）。
/// 见 [LimitShopRule]；判不了（表/存档缺、或有无上限的档）→ null。
///
/// * [total] / [bought] 口径保持不变（窗口内所有灵魂档 / 其中已买满的）；
/// * [remain] / [affordable] / [cheapest] **只统计已开卖且未买满**的档：
///   `remain` = 还有剩余的档数，`affordable` = 其中灵魂够的档数，
///   `cheapest` = 其中最低的 `consume_count`（预告期不参与）。
/// * [spiritKnown] = 存档里有没有 `spirit`（没有 → 不能报「买不起」）。
({int total, int bought, int remain, int cheapest, int affordable, bool spiritKnown})?
    globalBuyState(DailyContext ctx, String type) {
  final cfg = ctx.tables?.call('GlobalBuy');
  if (cfg is! Map) return null;
  final shopType =
      type == 'limit_shop' ? 1 : (type == 'speed_grow_shop' ? 2 : 0);
  if (shopType == 0) return null;
  final now = ctx.serverTime;
  final week = _shopBuyCounts(ctx.everyWeek['shopBuyCount']);
  final day = _shopBuyCounts(ctx.everyDay['shopBuyCount']);
  // 官方 `ShopMallManager.getShopLimitNumById` 是**三级取**：week → day → forever
  // （`info.shop[id].buyCount`）。实测（2026-10-14 真服）限时档的已购次数**只在**
  // `info.shop` 里（`90003972` → `{buyCount:1}`），week/day 两个桶是空的 ——
  // 只读 week/day 会恒判「没买过」→ 状态永远「可执行」。
  final forever = _shopBuyCounts(ctx.shopBuy);

  var total = 0;
  var bought = 0;
  var remain = 0;
  var cheapest = 0;
  var affordable = 0;
  var hasShelf = false; // 窗口内是否存在任何（灵魂档）上架行
  for (final e in cfg.entries) {
    final r = e.value;
    if (r is! Map) continue;
    if (asInt(r['type']) != shopType) continue;
    if ('${r['consume_subType']}' != 'spirit') continue; // 只买灵魂档
    if (!_inShelfWindow(r, now)) continue;
    hasShelf = true;
    final limit = _purchaseLimit(r);
    if (limit <= 0) return null; // 无上限 → 判不了，别谎报
    total++;
    // 服务端的商品 id = **配置表的键**（真服探针定案，见 `limit_shop.dart` 文件头），
    // 存档的已购次数也按这个 id 记（`shopBuyCount[表键].buyCount`）—— **不是行内的 `id`**。
    final id = int.tryParse('${e.key}') ?? 0;
    final used = id <= 0
        ? 0
        : _maxOf3(week[id] ?? 0, day[id] ?? 0, forever[id] ?? 0);
    if (used >= limit) {
      bought++;
      continue;
    }
    // 只统计**已开卖**、还有剩余（未买满）的档；预告期不参与“买不起”报价。
    if (!_onSale(r, now)) continue;
    remain++;
    final cost = asInt(r['consume_count']);
    if (cheapest == 0 || cost < cheapest) cheapest = cost;
    if (ctx.spirit >= cost) affordable++;
  }
  // 窗口内一个（灵魂档）上架行都没有 → total 保持 0，调用方据此判「当前没有上架的道具」。
  if (!hasShelf) {
    return (
      total: 0,
      bought: 0,
      remain: 0,
      cheapest: 0,
      affordable: 0,
      spiritKnown: ctx.spiritKnown,
    );
  }
  return (
    total: total,
    bought: bought,
    remain: remain,
    cheapest: cheapest,
    affordable: affordable,
    spiritKnown: ctx.spiritKnown,
  );
}

int _maxOf(int a, int b) => a > b ? a : b;

int _maxOf3(int a, int b, int c) => _maxOf(_maxOf(a, b), c);

/// `GlobalBuy` 的限购上限：`weekPurchaseMaxNum` → `purchaseMaxNum` → `dayPurchaseMaxNum`
/// （官方 `ShopMallManager.getLimitCount` 的取值顺序）；都没有 → 0（无上限）。
int _purchaseLimit(Map r) {
  for (final k in <String>[
    'weekPurchaseMaxNum',
    'purchaseMaxNum',
    'dayPurchaseMaxNum',
  ]) {
    final v = asInt(r[k]);
    if (v > 0) return v;
  }
  return 0;
}

/// `{shopId: {buyCount: N}}`（或 `{shopId: N}`）→ `{shopId: N}`（只留正数）。
Map<int, int> _shopBuyCounts(Object? v) {
  if (v is! Map) return const <int, int>{};
  final out = <int, int>{};
  for (final e in v.entries) {
    final id = int.tryParse('${e.key}');
    if (id == null) continue;
    final x = e.value;
    final c = x is Map ? asInt(x['buyCount']) : asInt(x);
    if (c > 0) out[id] = c;
  }
  return out;
}

/// `GlobalBuy` 上架窗口：`previewTime` → `underTime`（官方 `Double11Proxy` 与
/// `limit_shop.dart` 用的是这两个；日期时间以 `-` 分隔、月/日不补零）。
bool _inShelfWindow(Map r, DateTime now) {
  final s = _parseBuyTime('${r['previewTime']}');
  final e = _parseBuyTime('${r['underTime']}');
  if (s == null || e == null) return false;
  return !now.isBefore(s) && !now.isAfter(e);
}

/// 是否**真的开卖**（`shelfTime..underTime`；`shelfTime` 缺失/-1 = 不限开始时间）。
/// 与 `limit_shop.dart::_within` 同口径：预告期（previewTime..shelfTime）只是可见，不能买。
bool _onSale(Map r, DateTime now) {
  final end = _parseBuyTime('${r['underTime']}');
  if (end == null) return false;
  final s = '${r['shelfTime']}';
  if (s.isEmpty || s == 'null' || s == '-1') return !now.isAfter(end);
  final start = _parseBuyTime(s);
  return start != null && !now.isBefore(start) && !now.isAfter(end);
}

DateTime? _parseBuyTime(String s) {
  if (s.isEmpty || s == 'null') return null;
  try {
    final sep = s.contains(' ') ? ' ' : '-';
    final parts = s.split(sep);
    if (parts.length != 2) return null;
    final d = parts[0].split('/').map(int.parse).toList();
    final t = parts[1].split(':').map(int.parse).toList();
    if (d.length != 3 || t.length < 2) return null;
    return DateTime(d[0], d[1], d[2], t[0], t[1], t.length > 2 ? t[2] : 0);
  } catch (_) {
    return null;
  }
}

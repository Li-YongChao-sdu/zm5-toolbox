import '../core/util.dart';
import '../domain/mirror.dart';
import 'gain_log.dart';
import 'task.dart';

/// 限时折扣商店（官方 `GlobalBuy` 配置表，按 `type` 分两个壳）—— 只买灵魂档。
///
/// 官方调用链（路由名/字段全部从反编译源码取，**行号对 `swf/decompiled` v4750**）：
/// * 打开商店 = `Double11Proxy.getDiscountData(type)`
///   （`modules/double11/model/Double11Proxy.as:25-55`）：
///   筛 `GlobalBuy` 里 `type==本档` 且 `previewTime<=现在<=underTime`、
///   且 `roleConditions` 通过的行，把它们的 **id** 攒进数组发
///   `scene.shopHandler.getLimitShopInfo {shopIds:[...]}`；
///   回包 `data{shopId: 剩余库存}`（`:57-94` 的 `getDiscountDataBack` 把
///   `data` 的值塞进 `GlobalBuyVo.globalBuyCount`，视图里显示「剩余库存」，
///   见 `modules/speedDevelop/view/SDShopView.as:215-223`）。
///   - **限时抢购**壳 = type 1：`Double11DiscountMediator.as:49` 调 `getDiscountData(1)`。
///   - **快速养成**壳 = type 2：`SDShopMediator.as:52` 调 `getDiscountData(2)`；
///     `SDProxy extends Double11Proxy` 未覆写购买逻辑（`SDProxy.as`）。
/// * 购买 = 点某一格的按钮 → `ConsumeManager.checkNodeEnough(vo)` **本地判余额**，
///   不足弹提示、**不发事件**；够则发
///   `scene.shopHandler.buyGlobalLimitShop {shopId,count:1}`
///   （`modules/shop/view/ShopItem.as:180-186`、`Double11Proxy.as:121-143`）。
///   回包 `buyLimitBack` 用 `shopId` + `remain` 更新库存
///   （`Double11Proxy.as:145-153`），**这就是「这笔买成功了」的判据**。
///
/// ## 为什么 `shopId` 用「**配置表的键**」（2026-10-14 真服探针定案）
///
/// `GlobalBuy` 表**键 ≠ 行内的 `id` 字段**（键 `90003xxx`/`91000xxx`，`id` 是
/// `45001xxx`/`45500xxx`）。2026-10-14 用只读探针在真服各打一发
/// （`app/tool/probe_limit_shop.dart`）：
/// * `{shopIds:[45001988]}`（行内 id）→ `code 500 商品不存在,无法购买!`
/// * `{shopIds:[90003972]}`（**表键**）→ `code 200` + `data{"90003972": 剩余库存}`
///
/// ⇒ **服务端的商品 id = 配置表的键**。这与客户端一致：`ItemVoManager.createVo`
/// 就是**按字典键**取行（`models/vo/module/ItemVoManager.as:580-625`
/// `_jsonSource[表][id]`），`Double11Proxy.as:45` 推的 `_loc4_.id` 因此等于表键。
/// （2026-10-14 早些时候一度改发「行内的 id」→ 真服实测被拒，那是**错的**，已改回。）
///
/// ## 其它对齐点
///
/// * 只买 **`consume_subType=="spirit"`（灵魂）** 的行；`ticket`/`yuanbao` 是付费货币，
///   一律不碰。灵魂不足**本地不发包**（对齐 `checkNodeEnough`，`ShopItem.as:180`）。
/// * **开卖时间**看 `shelfTime..underTime`（`SDShopView.as:236-242`：没到上架时间
///   按钮是灰的）；`previewTime..underTime` 只是「预告可见」。
///   两者都进 `shopIds`（官方 `getDiscountData` 就是这么筛的），但只有开卖中的才下单。
/// * **一格一格独立**：官方每格一个按钮，一格被拒不影响别格
///   （`SDShopView.as:37-51` + `ShopItem.as:180-186`），所以某档被拒**继续买下一档**。
/// * 角色/等级门控（`roleConditions`，`Double11Proxy.as:42`）需要 `Unify.checkRole`，
///   客户端本地算不了、交给服务端过滤：服务端不回这条 id，我们就当它没有货。
/// * **个人限购次数**（`purchaseMaxNum` / `weekPurchaseMaxNum` / `dayPurchaseMaxNum`
///   → `ShopMallManager.getLimitCount`，`ShopMallManager.as:98-113`）存在存档的
///   `info.shop[id].buyCount` / `everyDaySetting.shopBuyCount` / `everyWeekSetting.shopBuyCount`，
///   **我们的进档上下文里没有这些字段**，所以这里不本地判（不去为它多拉一次服务端）；
///   万一超了，服务端会拒这一格，我们只记一句原因并继续下一格。

const List<String> _routes = <String>[
  'scene.shopHandler.getLimitShopInfo',
  'scene.shopHandler.buyGlobalLimitShop',
];

/// 跑一档（[shopType]：1=限时抢购，2=快速养成·养成礼包）。
Future<TaskResult> _run(TaskContext ctx, int shopType) async {
  final cfg = ctx.tables?.call('GlobalBuy');
  if (cfg is! Map) {
    return TaskResult.fail('拿不到限时折扣商店的商品清单（配置没加载），这次先不跑');
  }
  final now = ctx.daily?.serverTime ?? DateTime.now();

  final rows = _candidates(cfg, shopType, now);
  if (rows.isEmpty) return const TaskResult.ok('当前没有上架的道具礼包');

  // 官方 getDiscountData：预告中的也一起问（问的是同一批 id，一个请求）。
  final ids = rows.map((r) => r.id).toList()..sort();

  // 取服务端剩余库存（角色/等级门控由服务端过滤：没回这条 id = 这档没货）。
  final body = successBodyOf(await call(
      ctx, 'scene.shopHandler.getLimitShopInfo', {'shopIds': ids}));
  if (body == null) return TaskResult.fail('限时折扣商店数据获取失败');
  final remain = <int, int>{};
  final data = body['data'];
  if (data is Map) {
    for (final e in data.entries) {
      final id = int.tryParse('${e.key}');
      if (id != null) remain[id] = asInt(e.value);
    }
  }

  var spirit = ctx.daily?.spirit ?? 0;
  final bought = <String>[];
  final tooPoor = <_Row>[];
  var buys = 0;
  for (final r in rows) {
    if ((remain[r.id] ?? 0) <= 0) continue; // 售罄 / 门控，服务端说了算
    if (!r.onSale) continue; // 还没开卖（官方按钮是灰的）
    if (spirit < r.cost) {
      // 已开卖、有剩余、但灵魂不够 → 记账（不参与“未开卖”的报价）。
      tooPoor.add(r);
      continue;
    }
    final raw = await call(ctx, 'scene.shopHandler.buyGlobalLimitShop',
        {'shopId': r.id, 'count': 1});
    final rb = successBodyOf(raw);
    // 成功判据：官方 buyLimitBack 靠回包的 shopId/remain 更新库存（Double11Proxy.as:145-153）。
    // 对不上 = 认不出这笔购买 → **不谎报成功**，记一句继续下一档。
    if (rb == null) {
      ctx.failures.add('买「${_label(r, ctx)}」没买到：${serverError(raw) ?? '没拿到有效回复'}');
      continue;
    }
    if (asInt(rb['shopId']) != r.id) {
      ctx.failures.add('买「${_label(r, ctx)}」没买到：服务端的回复里认不出这笔购买');
      continue;
    }
    spirit -= r.cost;
    buys++;
    final nr = rb['remain'];
    if (nr != null) remain[r.id] = asInt(nr);
    final gained = gainsOfResponse(rb, itemName: ctx.itemName) ??
        '${ctx.itemName?.call(r.sell) ?? r.sell}×${r.sellCount}';
    bought.add(gained);
  }

  final skipped = ctx.failures.length;
  if (buys == 0) {
    if (skipped > 0) return TaskResult.fail(ctx.summarize());
    final alive = rows.where((r) => (remain[r.id] ?? 0) > 0).toList();
    final onSaleAlive = alive.where((r) => r.onSale).toList();
    // 已开卖、有剩余，但一档都买不起 → 说清「最便宜的一档要多少灵魂」。
    if (onSaleAlive.isNotEmpty && tooPoor.length == onSaleAlive.length) {
      final cheapest =
          onSaleAlive.map((r) => r.cost).reduce((a, b) => a < b ? a : b);
      return TaskResult.ok('暂时没买到：灵魂不足（需 $cheapest）');
    }
    final notYet = alive.where((r) => !r.onSale).toList();
    if (notYet.isNotEmpty) {
      return TaskResult.ok('暂时没买到：${notYet.length} 个礼包还没到开卖时间');
    }
    if (alive.isEmpty) {
      return const TaskResult.ok('暂时没有可买的：礼包都已经抢光或下架了');
    }
    final cheapest = alive.map((r) => r.cost).reduce((a, b) => a < b ? a : b);
    return TaskResult.ok('暂时没买到：灵魂不足（需 $cheapest）');
  }
  final tails = <String>[
    if (tooPoor.isNotEmpty) '另有 ${tooPoor.length} 档灵魂不足',
    if (skipped > 0) '另有 $skipped 档没买到',
  ];
  final tail = tails.isEmpty ? '' : '（${tails.join('；')}）';
  return TaskResult.ok('买到 $buys 档：${bought.join('、')}$tail');
}

/// 一档候选礼包（`GlobalBuy` 表里 `type` 对得上、消耗灵魂、在预告窗口内、
/// 且**认得出行的 `id`** 的行）。见文件头「为什么必须用行里的 id」。
List<_Row> _candidates(Object cfg, int shopType, DateTime now) {
  final out = <_Row>[];
  if (cfg is! Map) return out;
  for (final e in cfg.entries) {
    final r = e.value;
    if (r is! Map) continue;
    if (asInt(r['type']) != shopType) continue;
    if ('${r['consume_subType']}' != 'spirit') continue; // 只买灵魂，跳过点券/元宝
    // 服务端的商品 id = **配置表的键**（真服探针定案，见文件头）。
    final id = int.tryParse('${e.key}') ?? -1;
    if (id <= 0) continue;
    final start = _parseTime('${r['previewTime']}');
    final end = _parseTime('${r['underTime']}');
    if (start == null || end == null) continue;
    if (now.isBefore(start) || now.isAfter(end)) continue;
    out.add(_Row(
      id: id,
      cost: asInt(r['consume_count']),
      sell: '${r['sell_subType'] ?? ''}',
      sellCount: asInt(r['sell_count'], orElse: 1),
      name: '${r['name'] ?? ''}',
      // 真正开卖看 shelfTime（SDShopView.as:236-242）。
      onSale: _within('${r['shelfTime']}', end, now),
    ));
  }
  out.sort((a, b) => a.id.compareTo(b.id));
  return out;
}

/// 跑前状态（**纯本地**：只读配置表 + 存档余额，一个包都不发）。
///
/// ⚠️ **它没有被生产代码调用**（2026-10-15 审计确认）：可执行性规则用的是
/// `rules/shop.dart` 里**另写的一份** `globalBuyState`（按存档里
/// `shopBuyCount` / `info.shop` 的**已购计数**判「买满没」）。这里这份只按
/// 「配置行在不在窗口内 / 开没开卖」给 UI 侧的候选统计，**只有测试在用**。
/// 两份判据口径不同（窗口函数 `_candidates` vs `_inShelfWindow`），
/// 留着是因为 `limit_shop_test.dart` 覆盖了它；**新增功能一律走 `globalBuyState`**，
/// 别在这里再叠一层（同一件事两份实现 = 必然会漂）。
LimitShopState? limitShopStateOf({
  required Object? table,
  required int shopType,
  required DateTime now,
  required int spirit,
}) {
  if (table is! Map) return null;
  final rows = _candidates(table, shopType, now);
  var onSale = 0;
  var previewing = 0;
  var affordable = 0;
  var cheapest = 0;
  for (final r in rows) {
    if (!r.onSale) {
      previewing++;
      continue;
    }
    onSale++;
    if (cheapest == 0 || r.cost < cheapest) cheapest = r.cost;
    if (spirit >= r.cost) affordable++;
  }
  return LimitShopState(
    onSale: onSale,
    previewing: previewing,
    affordable: affordable,
    cheapest: cheapest,
  );
}

/// [limitShopStateOf] 的结果。
class LimitShopState {
  const LimitShopState({
    required this.onSale,
    required this.previewing,
    required this.affordable,
    required this.cheapest,
  });

  /// 当前开卖中的灵魂档数。
  final int onSale;

  /// 已预告、还没到开卖时间的档数。
  final int previewing;

  /// 开卖中且灵魂买得起的档数。
  final int affordable;

  /// 开卖中最便宜的一档要多少灵魂（[onSale] 为 0 时无意义）。
  final int cheapest;
}

class _Row {
  const _Row({
    required this.id,
    required this.cost,
    required this.sell,
    required this.sellCount,
    required this.name,
    required this.onSale,
  });

  /// 服务端的商品 id = **配置表的键** —— 发包的 `shopId`（见文件头探针定案）。
  final int id;

  /// 灵魂售价（`consume_count`）。
  final int cost;

  /// 卖出的道具 id（`sell_subType`）。
  final String sell;

  /// 卖出的道具数量（`sell_count`，配置里是字符串）。
  final int sellCount;

  /// 配置里的礼包名（`name`）。
  final String name;

  /// 是否已到开卖时间（`shelfTime..underTime`）。
  final bool onSale;
}

String _label(_Row r, TaskContext ctx) =>
    r.name.isNotEmpty ? r.name : (ctx.itemName?.call(r.sell) ?? r.sell);

/// [start] 空/`-1`/解析不了 = 不限开始时间（官方 `shelfTime == "-1"` 不显示时间条，
/// `ShopItem.as:340-343`）。[end] 是必填的上架截止时间。
bool _within(String start, DateTime end, DateTime now) {
  if (start.isEmpty || start == '-1' || start == 'null') return !now.isAfter(end);
  final s = _parseTime(start);
  return s != null && !now.isBefore(s) && !now.isAfter(end);
}

/// `GlobalBuy` 时间串形如 `2026/9/22-00:00:00`（日期与时间之间是 `-`，月/日不补零）。
/// Dart 的 `DateTime.parse` 不吃非补零格式，这里手动切分。
///
/// **按本地时区解析**，与官方 `isTimeWithin`（`DateModelManager.as:299-315`：
/// `"2026/9/22" + " " + "00:00:00"` 交给 `new Date()` = 本地时区）一致。
DateTime? _parseTime(String s) {
  if (s.isEmpty || s == 'null' || s == '-1') return null;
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

/// 限时抢购（type=1）：只买灵魂档。
class LimitShopTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'limit_shop',
        title: '限时抢购',
        description: '只买灵魂档（不碰点券/元宝）；灵魂够且未售罄的都买',
        group: '每日',
        sub: '商店',
        routes: _routes,
        // 买到的道具随上架包轮换、服务端回包才知道 → deferred（单包原子：拒了=什么都没花）。
        bagRewards: BagRewards.deferred(),
        // 没有可调参数：**有多少买多少**（灵魂够且未售罄的都买 —— 用户 2026-10-14 拍板）。
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => _run(ctx, 1);
}

/// 快速养成 → 养成礼包每周轮换的灵魂道具（type=2）：只买灵魂档。
class SpeedGrowShopTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'speed_grow_shop',
        title: '快速养成·灵魂礼包',
        description: '只买灵魂档（不碰点券/元宝）；灵魂够且未售罄的都买',
        group: '每日',
        sub: '商店',
        routes: _routes,
        bagRewards: BagRewards.deferred(),
        // 没有可调参数：**有多少买多少**（灵魂够且未售罄的都买）。
      );

  @override
  Future<TaskResult> run(TaskContext ctx) => _run(ctx, 2);
}
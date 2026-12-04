import '../core/util.dart';
import '../domain/function_open.dart';
import '../domain/mirror.dart';
import 'task.dart';

/// 黑市：**买下所有「灵魂档」摊位 + 只用免费刷新**（`docs/archive/DAILY-PLAN.md` §6.3）。
///
/// 官方 `BlackMarketMediator` / `BlackMarketModule`：
/// * `isActive = isTimeWithinByActivityId(Common.blackMarketActivityId)`
///   （`BlackMarketModule.as:33`）→ 路由与配置表带 `_activity` 后缀（`:179-201`）；
/// * 取数据 `scene.shopHandler.getBlackMarket[_activity]`，回包
///   `blackMarket.data{shopId → num}`（`num==0` 才可买，`:145-177`）；
/// * 买灵魂档 `scene.shopHandler.buyBlackMarket[_activity] {shopId}`（`:66`），
///   余额不足**客户端本地拦**（`:51-73`，"灵魂不足"）；
/// * 免费刷新 = `VIP[vipLevel].freeblackMarketNum − everyDaySetting.freeblackMarketNum[_activity]`
///   （`VipModelManager.getFreeblackMarketCount`，`:162-169`）；
///   **刷新会整批替换摊位** → 顺序必须「先买 → 再刷」；
/// * **永不发付费 `forceRefreshBlackMarket`**（`ticketNum` 那条，`:203-207`）。
const List<String> _routes = <String>[
  'scene.shopHandler.getBlackMarket',
  'scene.shopHandler.getBlackMarket_activity',
  'scene.shopHandler.buyBlackMarket',
  'scene.shopHandler.buyBlackMarket_activity',
  'scene.shopHandler.freeForceRefreshBlackMarket',
  'scene.shopHandler.freeForceRefreshBlackMarket_activity',
];

class BlackMarketTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'black_market',
        title: '黑市',
        description: '只买灵魂档（不碰点券/元宝）；先买买得起的；有买不起的灵魂档就不刷新；只用免费刷新，次数用完即停',
        group: '每日',
        sub: '商店',
        routes: _routes,
        // 买到的道具在回包里（单包原子：拒了 = 什么都没发生）。
        bagRewards: BagRewards.deferred(),
        statusCopy: TaskStatusCopy(
          // 可执行后缀（`N项可买` / `N次免费刷新`，两段都有就 ` · ` 连）由门槛规则给。
          // done 文案目前**不可达**（没有「今天买满」的判据），保留但不谎报。
          done: '今日已买完',
          blocked: '无货且无免费刷新',
        ),
        params: <TaskParam>[],
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    // `Common` 表是 `{"1": {...}}` —— 字段在 `"1"` 那一行里（官方
    // `CommonConfig.blackMarketActivityId` 就是从那一行读的）。
    // 2026-10-31 修：以前直接从树顶读 → 恒 -1 → 活动判定永远 false
    // （今天活动已过期，恰好和正确结果一致；返场就会一直用错表和错路由）。
    final common = singleRowOf(ctx.tables?.call('Common'));
    final marketId = asInt(common?['blackMarketActivityId'], orElse: -1);
    final serverTime = ctx.daily?.serverTime ?? DateTime.now();
    final guessed = blackMarketActivityActive(ctx, serverTime, marketId);

    // 判据可能和服务器差一次（活动刚开/刚关、配置表没跟上）→ 那边不认就换另一套。
    final pick = await _pickMarket(ctx, marketId, guessed);
    if (pick == null) {
      return TaskResult.fail('黑市数据获取失败（常驻与活动两条路由都不通）');
    }
    if (pick.active != guessed) {
      ctx.log.warn(
          'task',
          '黑市：按配置判「${guessed ? '活动' : '常驻'}」，'
              '服务器认「${pick.active ? '活动' : '常驻'}」→ 已按服务器口径执行');
    }
    final isActive = pick.active;
    final cfg = pick.cfg;
    final suffix = isActive ? '_activity' : '';
    final allowance = _vipFreeRefresh(ctx.tables?.call('VIP'), ctx.daily?.vipLevel ?? 0);

    final buyRoute = 'scene.shopHandler.buyBlackMarket$suffix';
    final freeRoute = 'scene.shopHandler.freeForceRefreshBlackMarket$suffix';

    var spirit = ctx.daily?.spirit ?? 0;

    var data = stallData(pick.body);
    var freeUsed = freeRefreshUsed(pick.body, isActive) ?? 0;

    final bought = <int>{};
    final boughtItems = <String>[];
    var buys = 0;
    var refreshes = 0;
    while (true) {
      final id = nextAffordableSpiritStall(
        data: data,
        cfg: cfg,
        spirit: spirit,
        skip: bought,
      );
      if (id != null) {
        final c = cfgOf(cfg, id);
        final cost = asInt(c?['consume_count']);
        final raw = await call(ctx, buyRoute, <String, Object?>{'shopId': id});
        final rb = successBodyOf(raw);
        if (rb == null) {
          // 买失败（被拒）→ **立刻停手**：不计已买、不扣灵魂、也不再往下买/刷新。
          ctx.failures.add(
              '$buyRoute(shopId=$id) → ${serverError(raw) ?? '无有效回包'}');
          break;
        }
        spirit -= cost;
        bought.add(id);
        buys++;
        data = stallData(rb);
        freeUsed = freeRefreshUsed(rb, isActive) ?? freeUsed;
        // 报「买了什么」：用摊位配置（`sell_subType/sell_count`），名字查道具表。
        final sub = '${c?['sell_subType'] ?? ''}';
        if (sub.isNotEmpty) {
          final n = asInt(c?['sell_count'], orElse: 1);
          final name = ctx.itemName?.call(sub) ?? sub;
          boughtItems.add(n > 1 ? '$name×$n' : name);
        }
        continue;
      }
      // 有买不起的灵魂档 → 提示并**跳过刷新**（刷新会把它换掉，不再有机会）。
      if (hasUnaffordableSpiritStall(data, cfg, spirit, skip: bought)) break;
      if (allowance - freeUsed <= 0) break; // 免费次数用尽
      final before = freeUsed;
      final rb = successBodyOf(await call(ctx, freeRoute));
      if (rb == null) break;
      data = stallData(rb);
      freeUsed = freeRefreshUsed(rb, isActive) ?? freeUsed;
      refreshes++;
      if (freeUsed <= before) break; // 刷新没推进（防死循环）
    }

    if (ctx.failures.isNotEmpty) return TaskResult.fail(ctx.summarize());
    if (buys == 0 && refreshes == 0) return const TaskResult.ok('无可买摊位');
    final detail = boughtItems.isEmpty ? '' : '：${boughtItems.join('、')}';
    return TaskResult.ok('买 $buys 档$detail / 免费刷新 $refreshes 次');
  }
}

/// 官方 `DateModelManager.isTimeWithinByActivityId`（`DateModelManager.as:326-330`）
/// 的等价判定：**只比时间窗口**，不看 `weekDay`。
///
/// 2026-10-31 修：之前用 `ActivityEntry.isActive`（= 时间窗 **且** 今天是
/// `weekDay` 里的星期）。`weekDay` 是「活动内每日玩法开在哪几天」，**不是活动
/// 开关** —— 官方黑市只调 `isTimeWithinByActivityId`。活动若配了限定星期，
/// 工作日就会被判成"不在活动期"，从而一直用常驻表和常驻路由。
bool blackMarketActivityActive(TaskContext ctx, DateTime now, int marketId) {
  if (marketId <= 0) return false;
  return _activityEntryOf(ctx, marketId)?.inDateWindow(now) ?? false;
}

/// 先问已加载的 catalog；没有就从 `Activity` 表现搭一个（与官方同源、同字段口径）。
ActivityEntry? _activityEntryOf(TaskContext ctx, int id) {
  final cached = ctx.daily?.catalog.getActivity(id);
  if (cached != null) return cached;
  final t = ctx.tables?.call('Activity');
  if (t is! Map) return null;
  final raw = t['$id'] ?? t[id];
  if (raw is! Map) return null;
  final row = raw.cast<Object?, Object?>();
  return ActivityEntry(
    id: id,
    name: '${row['name'] ?? ''}',
    shelfTime: '${row['shelfTime'] ?? ''}',
    underTime: '${row['underTime'] ?? ''}',
    showShelfTime: '${row['showShelfTime'] ?? ''}',
    showUnderTime: '${row['showUnderTime'] ?? ''}',
    weekDay: '${row['weekDay'] ?? '0;1;2;3;4;5;6'}',
    posName: '${row['posName'] ?? ''}',
  );
}

/// 发一条只读请求，**失败不记 `ctx.failures`** —— 探测用，这里失败是预期分支。
///
/// 必须绕开 [TaskContext.request]：那个方法会把 `serverError` 写进 `failures`，
/// 而任务末尾「有 failure 就算失败」会让**自愈成功后仍然报失败**。
/// 真服实测：活动已结束时服务器回 `code=200` + `error=黑市折扣活动已结束，
/// 请重新打开`（不是 500），所以判据要读 `error` 而不是只看 code。
Future<Map<String, Object?>?> _probe(TaskContext ctx, String route) async {
  if (ctx.aborted || ctx.stopped) return null;
  try {
    final resp = await ctx.onRequest(route, const <String, Object?>{});
    final err = serverError(resp);
    if (err != null) {
      ctx.log.debug('task', '$route → $err（这套不认，换另一套）');
      return null;
    }
    return successBodyOf(resp);
  } on Object catch (e) {
    ctx.log.debug('task', '$route 探测失败：$e');
    return null;
  }
}

/// 选出「服务器真认」的那一套：表 + 路由 + 回包。
///
/// 顺序 = 先按配置判出来的那套，再试反过来的那套（活动刚开 / 刚关、配置表没
/// 跟上时，判据和服务器会差一次）。**能拿到摊位才算数**：`code=200` 但
/// `blackMarket.data` 空 = 服务器把这套关了，不能当成功。
/// 两套都通但都没货 → 返回第一套，让任务如实报「无可买摊位」（不发任何买/刷）。
Future<({bool active, Map<Object?, Object?> cfg, Map<String, Object?> body})?>
    _pickMarket(TaskContext ctx, int marketId, bool guessed) async {
  ({bool active, Map<Object?, Object?> cfg, Map<String, Object?> body})?
      fallback;
  final order = marketId > 0 ? <bool>[guessed, !guessed] : <bool>[false];
  for (final active in order) {
    final rawCfg =
        ctx.tables?.call(active ? 'BlackMarket_activity' : 'BlackMarket');
    if (rawCfg is! Map) continue; // 这套表缺 → 用不了
    final body = await _probe(
        ctx, 'scene.shopHandler.getBlackMarket${active ? '_activity' : ''}');
    if (body == null) continue; // 路由不通 → 换另一套
    final picked = (
      active: active,
      cfg: rawCfg.cast<Object?, Object?>(),
      body: body,
    );
    if (stallData(body).isNotEmpty) return picked; // 有货 → 就是这套
    fallback ??= picked; // 通了但没货 → 留作兜底
  }
  return fallback;
}

/// 回包 `blackMarket.data{shopId → num}`（键统一成字符串）。
Map<String, Object?> stallData(Map<String, Object?> body) {
  final bm = body['blackMarket'];
  final d = bm is Map ? bm['data'] : null;
  if (d is! Map) return const <String, Object?>{};
  return <String, Object?>{for (final e in d.entries) '${e.key}': e.value};
}

/// `everyDaySetting.freeblackMarketNum[_activity]`（官方 `VipModelManager.setVipCount`）。
/// 回包**没带**该字段 → null（调用方保留旧值，别当成 0）。
int? freeRefreshUsed(Map<String, Object?> body, bool isActive) {
  final ed = body['everyDaySetting'];
  if (ed is! Map) return null;
  final key = isActive ? 'freeblackMarketNum_activity' : 'freeblackMarketNum';
  return ed.containsKey(key) ? asInt(ed[key]) : null;
}

/// 摊位配置行（[cfg] 是 `BlackMarket[_activity]` 表，键为 shopId）。
Map<Object?, Object?>? cfgOf(Map<Object?, Object?> cfg, int id) {
  final v = cfg['$id'] ?? cfg[id];
  return v is Map ? v.cast<Object?, Object?>() : null;
}

int _vipFreeRefresh(Object? vip, int vipLevel) {
  if (vip is! Map) return 0;
  final row = vip['$vipLevel'] ?? vip[vipLevel];
  return row is Map ? asInt(row['freeblackMarketNum']) : 0;
}

/// 下一个「灵魂档、未买、买得起」的摊位（按 shopId 升序）。null = 没有。
int? nextAffordableSpiritStall({
  required Map<String, Object?> data,
  required Map<Object?, Object?> cfg,
  required int spirit,
  required Set<int> skip,
}) {
  for (final id in _unboughtSpiritStalls(data, cfg, skip)) {
    if (spirit >= asInt(cfgOf(cfg, id)?['consume_count'])) return id;
  }
  return null;
}

/// 是否存在「灵魂档、未买、买不起」的摊位（有 → 灵魂不足，不刷新）。
bool hasUnaffordableSpiritStall(
  Map<String, Object?> data,
  Map<Object?, Object?> cfg,
  int spirit, {
  required Set<int> skip,
}) {
  for (final id in _unboughtSpiritStalls(data, cfg, skip)) {
    if (spirit < asInt(cfgOf(cfg, id)?['consume_count'])) return true;
  }
  return false;
}

/// 「未买（num==0）、灵魂档、有配置」的摊位 id（升序）。
List<int> _unboughtSpiritStalls(
  Map<String, Object?> data,
  Map<Object?, Object?> cfg,
  Set<int> skip,
) {
  final out = <int>[];
  for (final e in data.entries) {
    final id = int.tryParse(e.key);
    if (id == null || skip.contains(id)) continue;
    if (asInt(e.value) != 0) continue; // 已买
    final c = cfgOf(cfg, id);
    if (c == null || '${c['consume_subType']}' != 'spirit') continue;
    out.add(id);
  }
  out.sort();
  return out;
}

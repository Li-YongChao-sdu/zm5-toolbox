import '../core/util.dart';
import '../domain/mirror.dart';
import '../domain/panel_facts.dart';
import 'task.dart';

/// 神秘商店（客户端里写成「神密商店」）：**用尽每日免费购买额度，按格位从高到低买**。
///
/// 官方依据：
/// * 读 `scene.shopHandler.getMysteryShop`（空 body）→ `{mysteryShop:{count, time, stall}}`
///   （`ShopProxy.as:225-258`）；**进档就会拉这一条**（`StartRequestDataCmd.as:35`），
///   所以日常页拿得到 `PanelFacts.mysteryShop` 快照，不必再读。
/// * 买 `scene.shopHandler.buyMysteryShop {stallNum}`（`ShopProxy.as:260-263`）：
///   `stallNum` 取**配置行自己的 `stallNum`**（官方按钮也是这么发的，`MysteryItem.as:72`；
///   回包同样是整份 `mysteryShop`，`ShopProxy.as:265-271`，买完就地替换格子）。
/// * `count` = **今日已购买次数**（`ShopProxy.as:245`）；上限 =
///   `Common['1'].mysteryShopNum.split(';')[vipLevel]`（`VipModelManager.as:101-108`）。
///   这玩法**没有刷新**，格子买走就从 `stall` 消失。
/// * 买次数 `scene.shopHandler.buyMysteryShopCount`（100 点券换 5 次）**永不发**
///   （`ShopProxy.as:273-292`）：那是付费点券，不属日常自动化。
/// * 配置 `MysteryShop` 按 `stallNum` 1..5 分格（1–3 批量材料、4/5 单件稀有）；
///   当前表全部 `consume_type=coin` + `consume_subType=spirit`（**全花灵魂**），
///   仍按这两个字段过滤，换表后混进点券/道具档也不会误买。
const String _getRoute = 'scene.shopHandler.getMysteryShop';
const String _buyRoute = 'scene.shopHandler.buyMysteryShop';

const List<String> _routes = <String>[_getRoute, _buyRoute];

/// 一格在售摊位（`stall` 的槽位 + 关联到的 `MysteryShop` 配置行）。
typedef MysteryStall = ({
  int stallNum,
  int id,
  int cost,
  Map<Object?, Object?> cfg,
});

class MysteryShopTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'mystery_shop',
        title: '神秘商店',
        // 芯片已说清「几格可买 / 剩几次」，机制不用再补一句（问号只给需要的任务）。
        description: '',
        group: '每日',
        sub: '商店',
        routes: _routes,
        // 买到的道具由回包 `give` 决定（单包原子：被拒 = 什么都没发生）。
        bagRewards: BagRewards.deferred(),
        statusCopy: TaskStatusCopy(done: '今日已买完', blocked: '今日无货'),
        params: <TaskParam>[],
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    final cfg = ctx.tables?.call('MysteryShop');
    if (cfg is! Map) return TaskResult.fail('缺 MysteryShop 配置表');
    final table = cfg.cast<Object?, Object?>();
    final limit = mysteryShopLimit(
      ctx.tables?.call('Common'),
      ctx.daily?.vipLevel ?? 0,
    );
    if (limit <= 0) return TaskResult.fail('缺每日购买次数配置');

    // 进档快照优先（官方进档就拉）；节点或 `count` 缺失才补发一次读，
    // 避免「凭空多读服务端」。
    var body = ctx.daily?.panel?.mysteryShop;
    if (mysteryShopOf(body) == null || mysteryShopBoughtOf(body) == null) {
      body = successBodyOf(await call(ctx, _getRoute));
      if (mysteryShopOf(body) == null) return TaskResult.fail('神秘商店数据获取失败');
    }

    var stall = mysteryShopStallOf(body);
    var used = mysteryShopBoughtOf(body) ?? 0;
    var remain = limit - used;
    if (remain <= 0) return const TaskResult.ok('今日购买次数已用完');

    // `ctx.daily.spirit` 是**进档快照**，买完不会自己变（回包增量不进这个对象），
    // 只能本地扣 —— 与黑市同一写法（`black_market.dart:68,97`）。
    var spirit = ctx.daily?.spirit ?? 0;
    final boughtItems = <String>[];
    var buys = 0;
    String? stopReason;

    while (remain > 0) {
      final stalls = mysteryShopStalls(stall: stall, cfg: table);
      if (stalls.isEmpty) {
        stopReason = '今日无货';
        break;
      }
      // 格位从高到低已经排好 → 第一个买得起的就是「当前可买的最高级格子」。
      MysteryStall? pick;
      var cheapest = stalls.first.cost;
      for (final s in stalls) {
        if (s.cost < cheapest) cheapest = s.cost;
        if (pick == null && s.cost <= spirit) pick = s;
      }
      if (pick == null) {
        // 用户拍板：不加金额上限，只按灵魂够不够判；买不起就停手（不再往下找更便宜的）。
        stopReason = '灵魂不足（需 ${compactWan(cheapest)}）';
        break;
      }
      final picked = pick;

      final raw = await call(
        ctx,
        _buyRoute,
        <String, Object?>{'stallNum': picked.stallNum},
      );
      final rb = successBodyOf(raw);
      if (rb == null) {
        // 被拒：`ctx.request` 已把原因记进 `ctx.failures`（单点收口，不重复记）。
        // 不算买成、不扣灵魂，**立刻停手**（P1：不重试）。
        break;
      }

      spirit -= picked.cost;
      buys++;
      // 名字用配置行的 `name`（官方 UI 显示的就是它，`MysteryItem.as:90`）。
      final name = '${picked.cfg['name'] ?? ''}';
      final sellCount = asInt(picked.cfg['sell_count'], orElse: 1);
      if (name.isNotEmpty) {
        boughtItems.add(sellCount > 1 ? '$name×$sellCount' : name);
      }

      // 回包就是整份 `mysteryShop`（`ShopProxy.as:265-271`）→ 就地替换格子与已买次数，
      // 并写回进档快照：同一会话里再跑一次不会拿旧 count 重复买。
      ctx.daily?.panel?.mysteryShop = rb;
      final nextStall = mysteryShopStallOf(rb);
      stall = nextStall.isNotEmpty
          ? nextStall
          // 回包没带 stall（异常 / 精简）→ 至少摘掉刚买的这格，别在同一格上打转。
          : (<String, int>{...stall}
            ..removeWhere((_, id) => id == picked.id));
      final prevUsed = used;
      final newUsed = mysteryShopBoughtOf(rb);
      used = newUsed ?? (prevUsed + 1);
      remain = limit - used;

      // 防死循环：次数没按 +1 推进 = 服务端没真扣次数 / 回包不是这次买的；
      // 继续发只会白刷同一格（这玩法没有自然结束条件）。
      if (newUsed != null && newUsed != prevUsed + 1) {
        ctx.log.debug(
          'task',
          '神秘商店购买次数未推进（$prevUsed → $newUsed），停手',
        );
        break;
      }
    }

    if (ctx.failures.isNotEmpty) return TaskResult.fail(ctx.summarize());
    if (buys == 0) return TaskResult.ok(stopReason ?? '无可买摊位');
    final detail = boughtItems.isEmpty ? '' : '：${boughtItems.join('、')}';
    final tail = stopReason == null ? '' : '（$stopReason）';
    return TaskResult.ok('买 $buys 格$detail$tail');
  }
}

/// 每日免费购买额度：`Common['1'].mysteryShopNum` 按 VIP 等级取第 N 段。
///
/// 官方 `VipModelManager.getCountByLevel` 就是 `param1.split(";")[vipLevel]`
/// （`VipModelManager.as:101-108`；实测 `"5;10;10;10;10;10;10;10;10"` → VIP0=5）。
/// 等级超出表长时取最后一段：官方取到 undefined 会算成 NaN（界面显示 0 次），
/// 我们按最高档兜底 —— 宁可多试一次让服务端拒，也不把「读不到」当「没额度」。
int mysteryShopLimit(Object? common, int vipLevel) {
  if (common is! Map) return 0;
  final row = common['1'] ?? common[1];
  final raw = row is Map ? '${row['mysteryShopNum'] ?? ''}' : '';
  if (raw.isEmpty) return 0;
  final parts = raw.split(';');
  final i = vipLevel <= 0
      ? 0
      : (vipLevel < parts.length ? vipLevel : parts.length - 1);
  return asInt(parts[i]);
}

/// 当前 `stall` 里**能买的灵魂档**（已按「格位降序 → 价格降序 → id 降序」排好）。
///
/// `stall` 是 `槽位 → 配置表键`；只留 `consume_type=coin` + `consume_subType=spirit`
/// （官方按钮判据同源，`MysteryItem.as:68-85`）。
List<MysteryStall> mysteryShopStalls({
  required Map<String, int> stall,
  required Map<Object?, Object?> cfg,
}) {
  final out = <MysteryStall>[];
  for (final e in stall.entries) {
    final id = e.value;
    final row = cfg['$id'] ?? cfg[id];
    if (row is! Map) continue;
    final c = row.cast<Object?, Object?>();
    if ('${c['consume_type']}' != 'coin') continue;
    if ('${c['consume_subType']}' != 'spirit') continue;
    out.add((
      stallNum: asInt(c['stallNum'], orElse: asInt(e.key)),
      id: id,
      cost: asInt(c['consume_count']),
      cfg: c,
    ));
  }
  // 用户拍板「买当前可买的最高级的格子」：4/5 号是单件稀有，优先买它们。
  out.sort((a, b) {
    final bySlot = b.stallNum.compareTo(a.stallNum);
    if (bySlot != 0) return bySlot;
    final byCost = b.cost.compareTo(a.cost);
    if (byCost != 0) return byCost;
    return b.id.compareTo(a.id);
  });
  return out;
}

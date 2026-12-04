/// 会话级「面板事实」—— 进档之后补拉的一批数据。
///
/// 官方依据（`docs/archive/DAILY-PLAN.md` §6.2 / §8.8）：
/// * `controllers/scene/EnterRecordCmd.as:180` 在**进入存档之后**发
///   `CMD_START_REQUEST_DATA`（`controllers/item/StartRequestDataCmd.as`），一次拉：
///   邮件 / 神秘商店 / 双十一 / 师徒简单数据（**官方 4 条**；数组里虽有 `wishPool`，
///   但循环里没有它的分支 → 官方不在这里拉许愿池）。
/// * `ServerPushMessageCmd.as:274`：收到 `onNewMail` 推送时再触发一次（拉那 5 条）。
/// * 黑市**官方不在进档时拉**（打开黑市面板才 `getBlackMarket[_activity]`）。
///   我们为了让 UI **跑前**能判黑市状态，**进档多拉 1 条**（按活动窗口选 `_activity` 或普通；
///   P0 偏差，已登记 §8.8）。之后黑市/邮件状态一律**用回包更新本地**（官方 `backData`/
///   `MailManager.removeData`），不再重拉。
/// * 许愿池**官方打开面板才拉**；我们进档多拉 1 条（`kWishPoolRoute`），让日常页
///   打开就能看到「还能许愿几次 / 昨日奖励能不能领」（P0 偏差 #14；只读、不落盘）。
/// * 天树王翼链**官方打开面板才拉**；我们进档多拉 1 条（`kDungeonWingRoute`），让
///   日常页打开就能看到「本周剩 N 次 / 已用尽」（P0 偏差 #15；只读、不落盘）。
/// * 竞技场 / 斗宠大会**官方不在进档时拉**（`ArenaProxy.getHome`：打开面板才发
///   `scene.arenaHandler.getArenaInfo`，斗宠同一路由名、由 `isArena` 换成 `petArenaHandler`）。
///   我们**不补读**（2026-10-15 真服实测定案）：「本周已打场次」在**进档整档**
///   `info.everyWeekSetting.arenaSetting.week` 里就有（`SaveState` 镜像现算，
///   见 `tasks/arena.dart` 的 `arenaSettingSource`）；而 `getArenaInfo` 回包**不带**
///   `arenaSetting`（只带 `arenaWinNumCurr/Total`），补读它拿不到任何需要的东西 ——
///   补读属「凭空多读服务端」（P0 红线②），已撤销。
library;

import '../core/clock.dart';
import '../core/logger.dart';
import '../core/util.dart';
import '../domain/mirror.dart';
import '../domain/panel_facts.dart';
import 'function_open_catalog.dart';

/// 纯类型（`PanelFacts`）已迁到 `domain/panel_facts.dart`（tasks 只认 domain，
/// 不再反向依赖 services）。**re-export** 保持原有
/// `import '.../services/panel_facts.dart'` 的调用方不变。
export '../domain/panel_facts.dart';

/// 一次面板请求（注入以便测试；生产传 `session.request`）。
typedef PanelRequester = Future<Object?> Function(String route);

/// 官方那 4 条路由（顺序即 `StartRequestDataCmd` 分支的顺序，body 全空）。
const List<String> kStartRequestRoutes = <String>[
  'scene.mailHandler.getAllMail',
  'scene.shopHandler.getMysteryShop',
  kDouble11DataRoute,
  'scene.apprenticeshipHandler.getApprenticeshipSimpleData',
];

/// 黑市两条路由（按活动窗口二选一）。
const String kBlackMarketRoute = 'scene.shopHandler.getBlackMarket';
const String kBlackMarketActivityRoute =
    'scene.shopHandler.getBlackMarket_activity';

/// 许愿池状态（官方打开面板时读；我们进档补拉一次，用于日常页状态）。
const String kWishPoolRoute = 'scene.activityHandler.getWishPoolInfo';

/// 天树王翼链状态（官方**打开面板 / 打赢结算**时才发）。
const String kDungeonWingRoute = 'scene.copyHandler.getDungeonWingId';

/// 联盟药园状态（官方**打开药园面板**时才发；我们进档补拉一次，见 DEVIATIONS #19）。
const String kGardenRoute = 'scene.gardenHandler.getGardenInfo';

/// 黑市当前是不是「活动黑市」（`Common.blackMarketActivityId` 的活动在窗口内）。
///
/// `Common` 表是 `{"1": {...}}`，字段在 `"1"` 那一行里 —— 必须走 [singleRowOf]，
/// 否则 `blackMarketActivityId` 恒读成 -1、永远判 false（2026-10-31 修）。
bool blackMarketIsActivity(
  Object? Function(String table)? tables,
  DateTime serverTime,
) {
  final row = singleRowOf(tables?.call('Common'));
  final id = asInt(row?['blackMarketActivityId'], orElse: -1);
  if (id < 0) return false;
  return FunctionOpenCatalog().getActivity(id)?.isActive(serverTime) ?? false;
}

/// 补拉面板数据：官方 4 条 + 黑市 1 条（按活动窗口选后缀）。
///
/// **并发发、逐条容错**：某条失败（活动未开 / 无权限 / 未解锁）只记 debug 日志，
/// 不影响进档，也不影响其它条。
///
/// [onResponse] 对**成功**回包逐条回调（拿到原始回包，用于把回包并进会话镜像，
/// 复用 `SaveState.applyResponse` 的单点收口 —— 见 `account_service.enterSlot`）。
Future<PanelFacts> fetchPanelFacts(
  PanelRequester request,
  Logger log, {
  Object? Function(String table)? tables,
  DateTime? serverTime,
  void Function(String route, Object? resp)? onResponse,

  /// **时钟**：`serverTime` 没给时用它取「现在」（单测可注入假时钟）。
  Clock clock = const SystemClock(),
}) async {
  final facts = PanelFacts();

  Future<void> one(
    String route,
    void Function(Map<String, Object?>) set,
  ) async {
    try {
      final raw = await request(route);
      final body = successBodyOf(raw);
      if (body != null) {
        onResponse?.call(route, raw);
        set(body);
      }
    } on Object catch (e) {
      log.debug('panel', '补拉 $route 失败（活动未开/无权限，忽略）：$e');
    }
  }

  final active = blackMarketIsActivity(tables, serverTime ?? clock.now());
  final bmRoute = active ? kBlackMarketActivityRoute : kBlackMarketRoute;

  await Future.wait(<Future<void>>[
    one(kStartRequestRoutes[0], (m) => facts.mail = m),
    one(kStartRequestRoutes[1], (m) => facts.mysteryShop = m),
    one(kStartRequestRoutes[2], (m) => facts.double11 = m),
    one(kStartRequestRoutes[3], (m) => facts.apprentice = m),
    // 黑市：官方进档不拉 → 我们多 1 条（P0 偏差，§8.8）。
    () async {
      await one(bmRoute, (m) {
        facts.blackMarket = m;
        facts.blackMarketIsActivity = active;
      });
    }(),
    // 许愿池：官方打开面板才拉 → 我们进档多 1 条，让日常页打开就能看到
    // 「今天还能不能许愿 / 昨日奖励能不能领」（只读；偏差见 DEVIATIONS #14）。
    one(kWishPoolRoute, (m) => facts.wishPool = m),
    // 天树王翼链：官方打开面板才拉 → 我们进档多 1 条，让日常页打开就能看到
    // 「本周剩 N 次」（用尽 → 已完成；只读；偏差见 DEVIATIONS #15）。
    one(kDungeonWingRoute, (m) => facts.dungeonWing = m),
    // 联盟药园：官方打开药园面板才拉 → 我们进档多 1 条，让日常页打开就能看到
    // 「可收 N 块 / 还剩 N 分钟」（只读；偏差见 DEVIATIONS #19）。
    one(kGardenRoute, (m) => facts.garden = m),
  ]);
  facts.fetchedAt = clock.now();
  return facts;
}

/// 背包 / 仓库操作服务 —— **P0 同构 + P4 单点收口**。
///
/// 每个操作 = 「一条官方路由 + 回包一处消费」：
/// 1. 取**在线会话**（`registry.online`）—— 未登录 → 返回「请先登录该账号」，不发包；
/// 2. `session.request(route, body)`（body 按官方源码构造，见各方法注释）；
/// 3. 成功（`code == 200`）→ `registry.saveState(id).applyResponse(...)`
///    更新会话存档镜像（增量一处消费，P4）；失败 → **不伪造成功、不动镜像**；
/// 4. 回包只进会话镜像（存档的唯一权威源；镜像变更自己发通知，UI 单点订阅重算 ——
///    不再有「投影回账号槽」这一步，2026-10-17 收口）。
///
/// 路由依据（`swf/decompiled/scripts`）：
/// * 出售 `scene.itemHandler.sellObject` —— `controllers/item/SellItemCmd.as:49-54`
/// * 锁定 `scene.equipHandler.lock` —— `modules/utils/Unify.as:2230-2234`,
///   `modules/backpack/view/BagMediator.as:85-95`
/// * 使用 `scene.itemHandler.useItem` —— `controllers/item/UseItemCmd.as:130-143`
/// * 批量使用 `scene.itemHandler.batchUseItem` —— `modules/backpack/model/BackpackProxy.as:269-272`
/// * 仓库互转 `scene.recordHandler.bagToWarehouse` / `warehouseToBag` /
///   `syncBagAndWarehouse` —— `modules/warehouse/model/WarehouseProxy.as:57-224`
///   （超级仓库那两条路由官方也有，我们**不提供这个功能**、不发）
///
/// 本文件属 `services/` 层，**不 import Flutter**（只依赖 dart:async + core/domain/game/services）。
library;

import '../battle/item_use.dart' show kUseItemRoute;
import '../core/clock.dart';
import '../core/util.dart';
import '../data/repos.dart';
import '../domain/bag.dart';
import '../domain/mirror.dart';
import '../domain/server_code.dart';
import '../game/session.dart';
import 'session_registry.dart';

/// 锁定 / 解锁 —— 官方 `Unify.lock` 最终发 `scene.equipHandler.lock`
/// （`models/proxys/RequestProxy.as` 的 `lock`）。
const String kLockRoute = 'scene.equipHandler.lock';

/// 出售单件 —— 官方 `controllers/item/SellItemCmd.as:54`。
/// 字面量单一事实源在 `mirror.dart` 的 [kSellObjectRoute]（镜像增量同用）。
const String kSellRoute = kSellObjectRoute;

/// 批量使用 —— 官方 `modules/backpack/model/BackpackProxy.as:271`。
const String kBatchUseRoute = 'scene.itemHandler.batchUseItem';

/// 存入仓库 / 取出仓库 / 一键同步 —— 官方 `WarehouseProxy.as`。
/// 字面量本体在 `domain/bag.dart`（唯一定义）—— 这里只是给 UI / 服务层留的别名。
const String kBagToWarehouseRoute = kRouteBagToWarehouse;
const String kWarehouseToBagRoute = kRouteWarehouseToBag;
const String kSyncBagWarehouseRoute = kRouteSyncBagWarehouse;

/// 一次批量出售里的一项（`type` = 官方 `ItemVo.type`，`entry` = 存档条目）。
typedef BagSellItem = ({String type, Map<String, Object?> entry, int count});

/// 一次背包 / 仓库操作的结果。
class BagOpResult {
  const BagOpResult({required this.ok, required this.message, this.response});

  /// 是否成功（服务端 `code == 200`）。
  final bool ok;

  /// 给用户看的一句话（成功 / 失败原因）。
  final String message;

  /// 原始回包（调试 / 上层取字段用）。
  final Object? response;
}

/// 背包 / 仓库操作服务（注入 registry/repos/clock，便于单测）。
class BagOps {
  BagOps({
    required this.registry,
    required this.repos,
    this.clock = const SystemClock(),
  });

  final SessionRegistry registry;
  final JsonRepos repos;
  final Clock clock;

  // ------------------------------------------------------------------ 背包

  /// 锁定 / 解锁 —— 同一路由，服务端按条目当前态切换
  /// （官方 `BagMediator.as:85-95` 一个 `Unify.lock` 回调 `checkLock`）。
  Future<BagOpResult> lock(
    String accountId, {
    required int slot,
    required String type,
    required Map<String, Object?> entry,
  }) =>
      _send(accountId, slot, kLockRoute, lockBody(type, entry),
          okMessage: '已切换锁定状态');

  /// 解锁 = 同一条官方路由（服务端切换），保留语义清晰的入口。
  Future<BagOpResult> unlock(
    String accountId, {
    required int slot,
    required String type,
    required Map<String, Object?> entry,
  }) =>
      lock(accountId, slot: slot, type: type, entry: entry);

  /// 出售单件 —— 官方 `SellItemCmd.as:49-54`（body `{count, type, id}`）。
  Future<BagOpResult> sell(
    String accountId, {
    required int slot,
    required String type,
    required Map<String, Object?> entry,
    int count = 1,
  }) =>
      _send(accountId, slot, kSellRoute, sellBody(type, entry, count),
          okMessage: '已出售');

  /// 批量出售 = **循环逐个 `sellObject`**（官方同构 + 保守选择）：
  /// 官方批量路由 `scene.itemHandler.batchSellEquip` 的请求 body 在反编译里
  /// **查不到**（`BackpackProxy.as:35-46` 只登记回调、无发包，属死代码），
  /// 无法确认字段，故不用它；逐个 `sellObject` 正是官方「点一次出售一件」
  /// 的真实动作（`SellItemCmd.as:54`），服务端语义确定。
  /// 官方批量为串行，这里也串行（P1：不发并发）。
  Future<BagOpResult> batchSell(
    String accountId, {
    required int slot,
    required List<BagSellItem> items,
  }) async {
    if (items.isEmpty) {
      return const BagOpResult(ok: false, message: '没有选中要出售的道具');
    }
    var ok = 0;
    final failures = <String>[];
    for (final it in items) {
      final r = await sell(accountId,
          slot: slot, type: it.type, entry: it.entry, count: it.count);
      if (r.ok) {
        ok++;
      } else {
        failures.add(r.message);
      }
    }
    if (failures.isEmpty) {
      return BagOpResult(ok: true, message: '已出售 $ok 件');
    }
    return BagOpResult(
      ok: ok > 0,
      message: '成功 $ok 件，失败 ${failures.length} 件：${failures.first}',
    );
  }

  /// 使用 / 打开 —— 官方 `UseItemCmd.as:130-143`（body `{index, count, id}`）。
  /// 「打开宝箱」官方最终也走这条（`BagMediator.as:66-80` 的 isOpenBox 分支
  /// → `proxy.useItem`），所以 [open] 是它的别名。
  Future<BagOpResult> use(
    String accountId, {
    required int slot,
    required String itemId,
    int count = 1,
    int index = 0,
  }) =>
      _send(accountId, slot, kUseItemRoute, <String, Object?>{
        'index': index,
        'count': count,
        'id': itemId,
      }, okMessage: '已使用');

  /// 打开（宝箱等）—— 与 [use] 同源（官方 `UseItemCmd` / `selectPropBox`）。
  Future<BagOpResult> open(
    String accountId, {
    required int slot,
    required String itemId,
    int count = 1,
    int index = 0,
  }) =>
      use(accountId, slot: slot, itemId: itemId, count: count, index: index);

  /// 批量使用（「全部使用」）—— 官方 `BackpackProxy.as:269-272`
  /// （body `{id, count}`）。
  Future<BagOpResult> batchUse(
    String accountId, {
    required int slot,
    required String itemId,
    required int count,
  }) =>
      _send(accountId, slot, kBatchUseRoute, <String, Object?>{
        'id': itemId,
        'count': count,
      }, okMessage: '已使用');

  // ------------------------------------------------------------------ 仓库

  /// 存入仓库 —— 官方 `WarehouseProxy.as:57-61`（body `{itemId, count}`）。
  Future<BagOpResult> bagToWarehouse(
    String accountId, {
    required int slot,
    required Object itemId,
    required int count,
  }) =>
      _send(accountId, slot, kBagToWarehouseRoute,
          <String, Object?>{'itemId': itemId, 'count': count},
          okMessage: '已存入仓库');

  /// 取出仓库 —— 官方 `WarehouseProxy.as:77-81`。
  Future<BagOpResult> warehouseToBag(
    String accountId, {
    required int slot,
    required Object itemId,
    required int count,
  }) =>
      _send(accountId, slot, kWarehouseToBagRoute,
          <String, Object?>{'itemId': itemId, 'count': count},
          okMessage: '已取出到背包');

  /// 一键同步 —— 官方 `WarehouseProxy.as:141-224`（body `{operateType}`）：
  /// **1 = 一键入库（背包→仓库）**，**2 = 一键入包（仓库→背包）**。
  Future<BagOpResult> syncBagAndWarehouse(
    String accountId, {
    required int slot,
    required int operateType,
  }) =>
      _send(accountId, slot, kSyncBagWarehouseRoute,
          <String, Object?>{'operateType': operateType},
          okMessage: operateType == 1 ? '已一键入库' : '已一键入包');

  // ------------------------------------------------------------------ 内部

  /// 统一发送：取在线会话 → 发包 → 回包**一处消费**（写进会话存档镜像）。
  ///
  /// `slot` 仍由调用方带上（操作的**目标档** = 在场档；镜像按账号一份），
  /// 但发送与消费都不再按槽位分叉。
  Future<BagOpResult> _send(
    String accountId,
    int slot,
    String route,
    Map<String, Object?> body, {
    String okMessage = '操作成功',
  }) async {
    final GameSession? session = registry.online(accountId);
    if (session == null) {
      return const BagOpResult(ok: false, message: '请先登录该账号');
    }
    Object? resp;
    try {
      resp = await session.request(route, body);
    } on Object catch (e) {
      // P1：不重试；如实把原因交给上层。
      return BagOpResult(ok: false, message: '$e');
    }
    final code = (resp is Map) ? asInt(resp['code'], orElse: -1) : -1;
    if (code != 200) {
      // 失败：不伪造成功、不动镜像（与 `SaveState` 的中央总闸一致）。
      return BagOpResult(ok: false, message: _errorText(resp, code), response: resp);
    }
    // 回包增量写进**会话存档镜像**（存档的唯一权威源 §0.3）：镜像内容真变了自己
    // 发通知（`SaveState.onChanged` → `registry.mirrorChanges` → UI 重算）——
    // 不再把它抄进 `SlotInfo` 再落盘凑通知（2026-10-17 收口）。
    registry.saveState(accountId).applyResponse(route, resp, request: body);
    return BagOpResult(ok: true, message: okMessage, response: resp);
  }

  /// 失败回包的原因文案。
  ///
  /// 官方只读回包的 **`error`** 字段（`RequestServerCmd.as:92-98`
  /// `createAutoWarnBar(param1.error)`）—— 我们原来读 `message`/`msg`，
  /// 读不到就只吐「操作失败（code=502）」，这正是用户「摸不着头脑」的根源。
  /// 现在：服务端文案优先（[serverFailureText]），没有才用中文码语义兜底
  /// （502 = 二级密码不对/未解锁，并指路去「账号」页解锁）。
  ///
  /// 502 时的「清掉解锁状态」不在这里做 —— 那是**会话层**的官方行为，
  /// `GameSession.request` 已经统一处理（`RequestProxy.as:104`）。
  String _errorText(Object? resp, int code) {
    final msg = serverMessageOf(resp);
    return msg ?? serverCodeText(code);
  }
}

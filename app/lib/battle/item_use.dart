/// 「用一次道具」—— **独立的最底层动作**（就一条路由），不属于任何玩法。
///
/// 官方 `controllers/item/UseItemCmd.as:137/141`：
/// `scene.itemHandler.useItem {index, count, id}`（`id` = 背包里的道具 id）。
library;

const String kUseItemRoute = 'scene.itemHandler.useItem';

/// 用 [count] 个 [itemId]（`index` 是背包格子，默认 0）。
Future<Object?> useItem(
  Future<Object?> Function(String route, Object? body) request,
  String itemId,
  int count, {
  int index = 0,
}) =>
    request(kUseItemRoute, <String, Object?>{
      'index': index,
      'count': count,
      'id': itemId,
    });

/// 还魂丹（`Prop.propType == 1001` = `PropType.YAO_LIVE`）—— **死亡复活**用的药。
///
/// 它**不是**道具栏药、**不走** `useItem`，而是 `scene.copyHandler.resurrect {num}`。
/// **客户端不发道具 id** —— 是**服务端自己扣**（`RevivePlayerCmd.as:119-127` 的
/// `CMD_CONSUME_ITEM`）。
const String kReviveItemId = '101001001';

/// **还魂丹（死亡复活）走的是另一条路由**，不是 `useItem`：
/// `controllers/battle/RevivePlayerCmd.as:46-47` → `scene.copyHandler.resurrect {num}`
/// （`num` = 这一次复活几个玩家，单人恒 1）。
///
/// 2026-10-18 真服实测：`resurrect {num:1}` 回包
/// `consume: [{type:"item", subType:101001001, count:1}]`，连 刷图关 与 活动 boss 普通关 都 200。
const String kResurrectRoute = 'scene.copyHandler.resurrect';

/// 免费复活：官方 `RevivePlayerCmd.as:66`（`scene.copyHandler.freeResurrect`，
/// body `{"num":1}`）。付费/还魂丹才走 [kResurrectRoute]；免费次数来自
/// `VIP[level].resurrectionNum − everyDaySetting.freeResurrectCnt`
/// （`ModelManager.as:398-410` `getFreeResurrection`）。
const String kFreeResurrectRoute = 'scene.copyHandler.freeResurrect';

/// 复活一次（消耗服务端 1 个还魂丹 `101001001`）。
Future<Object?> revivePlayer(
  Future<Object?> Function(String route, Object? body) request, {
  int num = 1,
}) =>
    request(kResurrectRoute, <String, Object?>{'num': num});

/// 免费复活一次（官方 `RevivePlayerCmd.as:66`，body 固定 `{"num":1}`）。
Future<Object?> freeRevivePlayer(
  Future<Object?> Function(String route, Object? body) request, {
  int num = 1,
}) =>
    request(kFreeResurrectRoute, <String, Object?>{'num': num});

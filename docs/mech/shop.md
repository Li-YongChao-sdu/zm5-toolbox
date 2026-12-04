# 机制 · 商店

> 自 `GAME-REF.md` §6 迁出（2026-10-16）。

## 黑市

**黑市**（`modules/blackMarket`）：摊位 = `blackMarket.data{shopId → num}`（`num==0` 才可买，无批量路由）；
灵魂档判定 `consume_subType == "spirit"`，价格 `consume_count`；灵魂不足**客户端本地拦不发包**；
免费刷新 = `VIP.freeBlackMarketNum − everyDaySetting.freeBlackMarketNum[_activity]`；
**刷新会整批替换摊位**（未买的会消失）→ 顺序必须「先买 → 再刷」；付费刷新 `forceRefreshBlackMarket` 永不自动发。

* **活动开关只有一条判据**：`BlackMarketModule.as:33` 的
  `isActive = isTimeWithinByActivityId(Common['1'].blackMarketActivityId)`；
  `DateModelManager.as:326-330` **只比** `Activity.showShelfTime / showUnderTime`，
  **不看 `weekDay`**（`weekDay` 是活动内每日玩法开在哪几天）。它同时决定三样：
  读 `BlackMarket` 还是 `BlackMarket_activity`、路由带不带 `_activity` 后缀、
  免刷次数记在 `everyDaySetting.freeblackMarketNum` 还是 `_activity`。
* **2026-10-31 真服实证**（白龙号）：活动 1951「装备宝石养成」窗口 2026/5/18→10/19，
  `getBlackMarket` → `code=200`、6 个摊位；`getBlackMarket_activity` → **`code=500`**。
  两套内容几乎一样（同样 12 个灵魂档、id 平移 1200000），所以**选错表从前看不出差别**。
* **自愈**：按配置判出来的那套拿不到摊位（路由报错 / `data` 空）就换另一套再试一次
  （`tasks/black_market.dart::_pickMarket`），并记一条 `warn` —— 活动刚开 / 刚关、
  配置表没跟上时不会一直用错表。

## 神秘商店

**神秘商店**（`modules/shop` 第二页签，源码里写成「神密商店」；`ShopConst.MYSTERY = 100`）：
* 只有 3 条路由：读 `scene.shopHandler.getMysteryShop`（空 body）→ `{code, mysteryShop:{count, time, stall}}`；
  买 `scene.shopHandler.buyMysteryShop {stallNum: 1..5}` → **同形状整份回包** + `consume/give`；
  买次数 `scene.shopHandler.buyMysteryShopCount`（100 点券换 5 次）—— **我们永不发**。
* `count` = **今日已购买次数**（不是刷新、也不是剩余）；上限 =
  `Common['1'].mysteryShopNum.split(';')[vipLevel]`（`VipModelManager.getCountByLevel`，
  实测 `"5;10;10;10;10;10;10;10;10"`：VIP0=5、VIP1..8=10），剩余 = `max(0, 上限 − count)`。
  这玩法**没有刷新**：格子一天一换，买走就从 `stall` 里消失。
* `stall` = `{"槽位": MysteryShop 表键}`（槽位 1..5，表键也是行内 `id`）；
  **不在 `stall` 里 = 已买 / 未开放**。
* 配置 `MysteryShop`：`stallNum` 1..5（81/81/81/15/15 行），1–3 是批量材料、4/5 是单件稀有；
  当前表全部 `consume_type=coin` + `consume_subType=spirit`（**全花灵魂**）。
* 落地 `app/lib/tasks/mystery_shop.dart`：用尽每日免费购买额度，**按格位从高到低**买灵魂档；
  买不起就停（**不加金额上限**，只按灵魂够不够判）；**只花灵魂、永不买次数**。
  依据：`ShopProxy.as:225-292`、`StartRequestDataCmd.as:35`、`MysteryItem.as:68-85`、
  `ShopMysteryView.as:87-123`。

## 限时折扣商店 / 快速养成灵魂礼包

**限时折扣商店 / 快速养成灵魂礼包**（`GlobalBuy` 表，两个壳同一条链路，2026-10-14 挖出，
落地 `app/lib/tasks/limit_shop.dart`）：
* **两个壳 = 同一张 `GlobalBuy` 表按 `type` 分**：`type=1` 限时抢购（`Double11DiscountMediator.as:49`
  调 `getDiscountData(1)`）、`type=2` 快速养成·养成礼包（`SDShopMediator.as:52` 调 `getDiscountData(2)`，
  `SDProxy extends Double11Proxy` 未覆写购买逻辑）。客户端里**没有「限时抢购」「每周」这两个词**，
  那是我们自己的叫法。
* 查库存 `scene.shopHandler.getLimitShopInfo {shopIds:[…]}` → 回包 `data{shopId → 剩余库存}`
  （`Double11Proxy.as:25-55` 发、`:57-94` 收，收进 `GlobalBuyVo.globalBuyCount`）。
* 购买 `scene.shopHandler.buyGlobalLimitShop {shopId, count:1}`；**成功判据 = 回包的 `shopId`
  与请求一致**（`buyLimitBack` 靠 `shopId`/`remain` 更新库存，`Double11Proxy.as:145-153`）。
* ⚠️ **`GlobalBuy` 表的键 ≠ 行内的 `id`**（实测 1059 行全不同：键 `90003xxx`/`91000xxx`，
  `id` 是 `45001xxx`/`45500xxx`）。但**服务端的商品 id = 配置表的键**：客户端按**字典键**取行
  （`ItemVoManager.createVo` → `_jsonSource[表][id]`），`Double11Proxy.as:45` 推的 `vo.id` 因此就等于表键。
  2026-10-14 真服探针（`app/tool/probe_limit_shop.dart`）定案：
  `{shopIds:[45001988]}`（**行内的 id**）→ `code 500 商品不存在,无法购买!`；
  `{shopIds:[90003972]}`（**配置表的键**）→ `code 200` + `data{"90003972": 剩余库存}`。
  ⇒ 发包的 `shopId` 用**表键**，用行内 `id` 等于发了一堆不存在的 id。
* **预告 vs 开卖是两个时间**：`previewTime` 只是提前露出（进 `shopIds` 的筛选），
  真正能下单看 `shelfTime..underTime`（`SDShopView.as:236-242` 没到时间按钮是灰的）。
* **一格一格独立**：每格一个按钮，某格被拒不影响别格（`SDShopView.as:37-51` + `ShopItem.as:180-186`）。
* **角色/等级门控** `roleConditions` 客户端用 `Unify.checkRole` 判（`Double11Proxy.as:42`），
  判不过的**压根不发**；我们算不了，交给服务端过滤（服务端不回这条 id = 没货）。
* **个人限购** `purchaseMaxNum`/`weekPurchaseMaxNum`/`dayPurchaseMaxNum`
  （`ShopMallManager.as:98-113`）的已购次数，官方 `ShopMallManager.getShopLimitNumById` 是
  **week → day → forever 三级取**：`everyWeekSetting.shopBuyCount[id]` →
  `everyDaySetting.shopBuyCount[id]` → `info.shop[id]`（这里的 `id` **即配置表的键**，不是行内的 `id`）。
  **2026-10-14 真服实测**（`app/tool/probe_limit_shop.dart` dump 进档 info）：限时档的已购次数
  **只在 `info.shop[id].buyCount`**（如 `90003972`/`91000659` → `{buyCount:1}`），
  `everyDaySetting.shopBuyCount` 是 `null`、`everyWeekSetting.shopBuyCount` 是 `{}` ——
  **只读 week/day 会恒判「没买过」→ 状态永远「可执行」**。我们进档上下文已暴露 `info.shop`
  （`ExecContext.shopBuy`），`globalBuyState` 取三级里**最大**的 `used` 判「买满没」。

## 月卡

**月卡**（`modules/monthCard`）：领奖 `scene.activityHandler.getMonthCardReward`（**空 body**，服务端挑可领的卡）；
状态来自 entry `info.monthCard`，判有没有卡用 `JudgmentManager.getHasCard(data,id) = data[id] || data[id+"_"+rid]`；
购买是付费（`shopHandler.buyMonthCard`）→ 不做。

* **领取回包会整块替换月卡数据**：`MonthCardProxy.getRewardBack` 就是 `monthCardData = param1.monthCard`
  （`MonthCardProxy.as:39-45`）—— 不按卡 id 合并。客户端「今天领没领」的判据读的是替换后那份的
  `history[getFullDate()]`（`JudgmentManager.checkYuanbaoData`，`JudgmentManager.as:699-727`；
  同日字符串见 `DateModelManager.as:152-156`，`yyyy/M/d` **不补零**）。
  ⇒ 不回并这条回包 = 本地那份永远停在进档快照（历史里没有今天）→ 领完仍显示「未领取」（2026-10-22 修的 bug）。
* `expiredTime` 是**毫秒**时间戳（`getRemainDay = (expiredTime − serverTime)/1000/86400`，两边都是毫秒）。

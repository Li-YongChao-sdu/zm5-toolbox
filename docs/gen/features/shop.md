# 商店与充值

> 商城、黑市、神密商店、月卡、充值与返利。涉及 `shop` / `shopHandler` / `mall` / `blackMarket` / `recharge` / `monthCard`。

返回：[主页](../README.md) · [路由总表](../ROUTES.md)

## 商城购买

| code | 路由 | 中文名 |
|---:|---|---|
| 685 | `scene.shopHandler.buyMall` | 购买商城商品 |
| 679 | `scene.shopHandler.batchBuyMall` | 批量购买商城商品 |
| 683 | `scene.shopHandler.buyBuff` | 购买BUFF |

## 神密商店

| code | 路由 | 中文名 |
|---:|---|---|
| 697 | `scene.shopHandler.getMysteryShop` | 拉取神密商店信息 |
| 687 | `scene.shopHandler.buyMysteryShop` | 购买神密商店商品 |
| 688 | `scene.shopHandler.buyMysteryShopCount` | 购买神密商店次数 |

## 黑市

| code | 路由 | 中文名 |
|---:|---|---|
| 694 | `scene.shopHandler.getBlackMarket` | 拉取黑市信息 |
| 681 | `scene.shopHandler.buyBlackMarket` | 购买黑市商品 |
| 690 | `scene.shopHandler.forceRefreshBlackMarket` | 强制刷新黑市 |
| 692 | `scene.shopHandler.freeForceRefreshBlackMarket` | 免费强制刷新黑市 |

## 黑市·活动商店

| code | 路由 | 中文名 |
|---:|---|---|
| 695 | `scene.shopHandler.getBlackMarket_activity` | 拉取黑市活动商店信息 † |
| 682 | `scene.shopHandler.buyBlackMarket_activity` | 购买黑市活动商品 † |
| 691 | `scene.shopHandler.forceRefreshBlackMarket_activity` | 强制刷新黑市活动商店 † |
| 693 | `scene.shopHandler.freeForceRefreshBlackMarket_activity` | 免费强制刷新黑市活动商店 † |

## 月卡

| code | 路由 | 中文名 |
|---:|---|---|
| 686 | `scene.shopHandler.buyMonthCard` | 购买月卡 |
| 159 | `scene.activityHandler.getMonthCardReward` | 领取月卡奖励 |

## 充值与返利

| code | 路由 | 中文名 |
|---:|---|---|
| 680 | `scene.shopHandler.buy` | 充值下单 |
| 115 | `scene.activityHandler.drawRechagreDay` | 领取充值日返 |
| 222 | `scene.activityHandler.useRechargePoint` | 使用充值积分 |
| 174 | `scene.activityHandler.getSmallRechargeReward` | 领取小额充值奖励 |
| 137 | `scene.activityHandler.getConsumeGift` | 领取消费礼包 |

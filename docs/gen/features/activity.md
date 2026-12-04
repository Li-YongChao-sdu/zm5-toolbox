# 活动与休闲

> 节日活动、签到体系、休闲玩法（药园 / 采集 / 派遣 / 炼丹）。涉及 `activityHandler` 及 30 多个活动模块；大部分活动都是「开始 → 结束 → 领奖」三段式。

返回：[主页](../README.md) · [路由总表](../ROUTES.md)

## 活动通用奖励

| code | 路由 | 中文名 |
|---:|---|---|
| 124 | `scene.activityHandler.getActivityReward` | 领取活动奖励 |
| 170 | `scene.activityHandler.getResetActivityReward` | 领取重置活动奖励 |
| 129 | `scene.activityHandler.getArgotReward` | 领取神秘暗号奖励 |
| 108 | `scene.activityHandler.checkCDKeyIsUsed` | 校验兑换码是否已使用 |
| 207 | `scene.activityHandler.setActivityClose` | 关闭活动 |

## 充值活动奖励

| code | 路由 | 中文名 |
|---:|---|---|
| 167 | `scene.activityHandler.getRechargeActivityReward` | 领取充值活动奖励 |
| 168 | `scene.activityHandler.getRechargeLandingReward` | 领取充值每日奖励 |

## 贺卡BUFF

| code | 路由 | 中文名 |
|---:|---|---|
| 146 | `scene.activityHandler.getGreetCard2Buff` | 领取贺卡BUFF(2) |
| 147 | `scene.activityHandler.getGreetCardBuff` | 领取贺卡BUFF |

## 双11活动数据

| code | 路由 | 中文名 |
|---:|---|---|
| 138 | `scene.activityHandler.getDouble11Data` | 拉取双11数据 |

## 好友种树数据

| code | 路由 | 中文名 |
|---:|---|---|
| 180 | `scene.activityHandler.getTreePlantingData_other` | 拉取好友种树数据 † |

## 云梯

**时序**：挑战 → 点券续 → 领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 109 | `scene.activityHandler.cloudLadder` | 云梯挑战 |
| 110 | `scene.activityHandler.cloudLadderWithTicket` | 点券云梯挑战 |
| 136 | `scene.activityHandler.getCloudLadderReward` | 领取云梯奖励 |

## 红包

| code | 路由 | 中文名 |
|---:|---|---|
| 169 | `scene.activityHandler.getRedPacketReward` | 领取红包奖励 |

## 每日日历签到

| code | 路由 | 中文名 |
|---:|---|---|
| 107 | `scene.activityHandler.calendarSignIn` | 日历签到 |
| 105 | `scene.activityHandler.calendarAheadSignIn` | 提前签到 |
| 106 | `scene.activityHandler.calendarReSignIn` | 日历补签 |
| 131 | `scene.activityHandler.getCalendarSignInAccumulativeReward` | 领取签到累计奖励 |

## 月度签到

| code | 路由 | 中文名 |
|---:|---|---|
| 172 | `scene.activityHandler.getSigninMonthDayReward` | 领取月度签到日奖励 |
| 173 | `scene.activityHandler.getSigninMonthTotalReward` | 领取月度签到总奖励 |
| 204 | `scene.activityHandler.resigninMonthDayReward` | 月度补签 |
| 199 | `scene.activityHandler.openSigninMonthZhizun` | 开通至尊月签 |

## 登录奖励

| code | 路由 | 中文名 |
|---:|---|---|
| 153 | `scene.activityHandler.getLandingReward` | 领取登录奖励 |
| 154 | `scene.activityHandler.getLandingRewardOther` | 补领登录奖励 |
| 155 | `scene.activityHandler.getLandingRewardOtherUser` | 领取他人登录奖励 |
| 156 | `scene.activityHandler.getLandingRewardOtherUser_ticket` | 点券领取他人登录奖励 |
| 157 | `scene.activityHandler.getLandingRewardOther_ticket` | 点券补领登录奖励 |
| 144 | `scene.activityHandler.getExtraActivityReward` | 领取额外活动奖励 |

## 夏日15天登录

| code | 路由 | 中文名 |
|---:|---|---|
| 176 | `scene.activityHandler.getSummerLoginReward` | 领取夏日登录奖励 |
| 177 | `scene.activityHandler.getSummerLoginRewards` | 批量领取夏日登录奖励 |
| 200 | `scene.activityHandler.openSummerHighLvLogin` | 开通高级登录奖励 |

## 双11活动

| code | 路由 | 中文名 |
|---:|---|---|
| 696 | `scene.shopHandler.getLimitShopInfo` | 拉取限时商店信息 |
| 684 | `scene.shopHandler.buyGlobalLimitShop` | 购买限时限购商品 |
| 139 | `scene.activityHandler.getDouble11LoadingReward` | 领取双11登录奖励 |

## 双11抽奖(2018)

**时序**：激活 → 抽奖 → 拆分 / 兑换

| code | 路由 | 中文名 |
|---:|---|---|
| 84 | `scene.activityHandler.activeDouble11Dog` | 激活双11抽奖 |
| 114 | `scene.activityHandler.double11Lottery` | 双11抽奖 |
| 97 | `scene.activityHandler.bisectDouble11Reward` | 拆分双11奖励 |
| 112 | `scene.activityHandler.double11Code2Dog` | 兑换码换抽奖券 |
| 113 | `scene.activityHandler.double11Dog2Code` | 抽奖券换兑换码 |
| 689 | `scene.shopHandler.double11Buy` | 双11购买 |

## 五一除害

**时序**：开始 → 结束 → 排行领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 93 | `scene.activityHandler.beginKillPest` | 开始除害 |
| 94 | `scene.activityHandler.beginKillPestWithTicket` | 点券开始除害 |
| 120 | `scene.activityHandler.endKillPest` | 结束除害 |
| 151 | `scene.activityHandler.getKillPestRank` | 拉取除害排行 |
| 152 | `scene.activityHandler.getKillPestRankReward` | 领取除害排行奖励 |
| 188 | `scene.activityHandler.getWorksMoneyReward` | 领取劳动奖金 |

## 情人节

| code | 路由 | 中文名 |
|---:|---|---|
| 182 | `scene.activityHandler.getValentineDayActiveCode` | 获取情人节激活码 |
| 104 | `scene.activityHandler.buyValentineDayCode` | 购买情人节兑换码 |
| 223 | `scene.activityHandler.useValentineDayCode` | 使用情人节兑换码 |
| 202 | `scene.activityHandler.refreshValentineDayCodeStatus` | 刷新情人节兑换码状态 |
| 183 | `scene.activityHandler.getValentineDayDailyReward` | 领取情人节每日奖励 |
| 184 | `scene.activityHandler.getValentineDayLandingReward` | 领取情人节登录奖励 |

## 元宵灯谜

**时序**：拉灯谜 → 作答 → 领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 191 | `scene.activityHandler.getYuanxiaoQuest` | 拉取元宵灯谜 |
| 225 | `scene.activityHandler.yuanxiaoAnswer` | 元宵灯谜作答 |
| 189 | `scene.activityHandler.getYUanxiaoReward` | 领取元宵奖励 |

## 端午赛龙舟

**时序**：开始 → 结束 → 领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 89 | `scene.activityHandler.beginDragonBoat` | 开始赛龙舟 |
| 90 | `scene.activityHandler.beginDragonBoatWithTicket` | 点券开始赛龙舟 |
| 118 | `scene.activityHandler.endDragonBoat` | 结束赛龙舟 |
| 140 | `scene.activityHandler.getDragonData` | 拉取龙舟数据 |
| 141 | `scene.activityHandler.getDragonReward` | 领取龙舟奖励 |

## 国庆签到

| code | 路由 | 中文名 |
|---:|---|---|
| 164 | `scene.activityHandler.getNationalDaySignInInfo` | 拉取国庆签到信息 |
| 197 | `scene.activityHandler.nationalDaySignIn` | 国庆签到 |
| 196 | `scene.activityHandler.nationalDayReSignIn` | 国庆补签 |
| 163 | `scene.activityHandler.getNationDayAccumulativeReward` | 领取国庆累登奖励 |

## 愚人节

| code | 路由 | 中文名 |
|---:|---|---|
| 127 | `scene.activityHandler.getAprilFoolInfo` | 拉取愚人节信息 |
| 128 | `scene.activityHandler.getAprilFoolReward` | 领取愚人节奖励 |
| 185 | `scene.activityHandler.getWelfare` | 领取活动福利 |
| 205 | `scene.activityHandler.restAprilFoolInfo` | 重置愚人节信息 |

## 教师节答题

**时序**：开始 → 结束

| code | 路由 | 中文名 |
|---:|---|---|
| 85 | `scene.activityHandler.beginAnswerTeach` | 开始教师节答题 |
| 86 | `scene.activityHandler.beginAnswerTeachWithTicket` | 点券开始教师节答题 |
| 116 | `scene.activityHandler.endAnswerTeach` | 结束教师节答题 |

## 七夕跳一跳

**时序**：开始 → 结束

| code | 路由 | 中文名 |
|---:|---|---|
| 91 | `scene.activityHandler.beginJump` | 开始跳一跳 |
| 92 | `scene.activityHandler.beginJumpWithTicket` | 点券开始跳一跳 |
| 119 | `scene.activityHandler.endJump` | 结束跳一跳 |

## 重阳登高

**时序**：开始 → 结束 → 排行

| code | 路由 | 中文名 |
|---:|---|---|
| 87 | `scene.activityHandler.beginClimbHigh` | 开始登高 |
| 88 | `scene.activityHandler.beginClimbHighWithTicket` | 点券开始登高 |
| 117 | `scene.activityHandler.endClimbHigh` | 结束登高 |
| 135 | `scene.activityHandler.getClimbHighRank` | 拉取登高排行 |
| 160 | `scene.activityHandler.getMyClimbHighRank` | 拉取我的登高排行 |

## 中秋博饼

| code | 路由 | 中文名 |
|---:|---|---|
| 195 | `scene.activityHandler.midBoCake` | 中秋博饼 |
| 158 | `scene.activityHandler.getMidBoCakeLog` | 拉取博饼日志 |

## 中秋拼图

**时序**：开始 → 结束

| code | 路由 | 中文名 |
|---:|---|---|
| 95 | `scene.activityHandler.beginPuzzle` | 开始中秋拼图 |
| 121 | `scene.activityHandler.endPuzzle` | 结束中秋拼图 |

## 三打白骨精

**时序**：开始 → 用道具 → 领奖 → 排行

| code | 路由 | 中文名 |
|---:|---|---|
| 208 | `scene.activityHandler.startEliminate` | 开始消除赛 |
| 221 | `scene.activityHandler.useBallEliminate` | 使用消除道具 |
| 143 | `scene.activityHandler.getEliminateReward` | 领取消除赛奖励 |
| 142 | `scene.activityHandler.getEliminateActRank` | 拉取消除赛排行 |
| 161 | `scene.activityHandler.getMyRankEliminate` | 拉取我的消除排行 |

## 节日福利

| code | 路由 | 中文名 |
|---:|---|---|
| 149 | `scene.activityHandler.getHolidayWelfare` | 领取节日福利 |
| 102 | `scene.activityHandler.buyHolidayWelfare` | 购买节日福利 |
| 101 | `scene.activityHandler.buyHolidayMoney` | 购买节日奖金 |

## 做月饼

| code | 路由 | 中文名 |
|---:|---|---|
| 194 | `scene.activityHandler.makeCake` | 制作月饼 |
| 130 | `scene.activityHandler.getCakeReward` | 领取做饼奖励 |

## 游戏45度

| code | 路由 | 中文名 |
|---:|---|---|
| 332 | `scene.dragonTreasureHandler.goNext` | 进入下一题 |
| 333 | `scene.dragonTreasureHandler.guessChoose` | 选择猜测答案 |

## 贺卡

| code | 路由 | 中文名 |
|---:|---|---|
| 220 | `scene.activityHandler.upgradeGreetCard` | 升级贺卡 |

## 老玩家回归

| code | 路由 | 中文名 |
|---:|---|---|
| 165 | `scene.activityHandler.getOldPlayerLandingReward` | 领取回归登录奖励 |
| 166 | `scene.activityHandler.getOldPlayerReturnReward` | 领取回归奖励 |

## 回归积分与邀请

| code | 路由 | 中文名 |
|---:|---|---|
| 125 | `scene.activityHandler.getAllMyInvite` | 拉取我的邀请列表 |
| 198 | `scene.activityHandler.oldRecordInvite` | 老玩家邀请领奖 |
| 150 | `scene.activityHandler.getInviteReward` | 领取邀请奖励 |
| 171 | `scene.activityHandler.getReturnPointReward` | 领取回归积分奖励 |
| 203 | `scene.activityHandler.removeInvitee` | 移除被邀请人 |

## 周年庆

| code | 路由 | 中文名 |
|---:|---|---|
| 190 | `scene.activityHandler.getYearReward` | 领取周年奖励 |

## 新角色投票

| code | 路由 | 中文名 |
|---:|---|---|
| 733 | `scene.userHandler.getNewRoleVote` | 拉取新角色投票信息 |
| 735 | `scene.userHandler.newRoleVote` | 新角色投票 |

## 玩家投票

| code | 路由 | 中文名 |
|---:|---|---|
| 734 | `scene.userHandler.getVote` | 拉取投票信息 |
| 739 | `scene.userHandler.vote` | 投票 |

## 许愿池

| code | 路由 | 中文名 |
|---:|---|---|
| 186 | `scene.activityHandler.getWishPoolInfo` | 拉取许愿池信息 |
| 224 | `scene.activityHandler.wish` | 许愿 |
| 187 | `scene.activityHandler.getWishReward` | 领取许愿奖励 |

## 遗迹寻宝

**时序**：开始 → 结束

| code | 路由 | 中文名 |
|---:|---|---|
| 96 | `scene.activityHandler.beginRelicTreasure` | 开始遗迹寻宝 |
| 122 | `scene.activityHandler.endRelicTreasure` | 结束遗迹寻宝 |

## 成长挑战

| code | 路由 | 中文名 |
|---:|---|---|
| 148 | `scene.activityHandler.getGrowthChallenge` | 领取成长挑战奖励 |
| 100 | `scene.activityHandler.buyGrowthChallenge` | 购买成长挑战 |

## 快速成长礼包

| code | 路由 | 中文名 |
|---:|---|---|
| 123 | `scene.activityHandler.getActFreeGift` | 领取免费成长礼包 |

## 助威GM

| code | 路由 | 中文名 |
|---:|---|---|
| 162 | `scene.activityHandler.getNPCCheerData` | 拉取NPC助威数据 |
| 192 | `scene.activityHandler.gmCheer` | 免费助威 |
| 193 | `scene.activityHandler.gmCheerWithTicket` | 点券助威 |
| 145 | `scene.activityHandler.getGmCheerReward` | 领取助威奖励 |

## 时光船

| code | 路由 | 中文名 |
|---:|---|---|
| 178 | `scene.activityHandler.getTimeGift` | 领取时光礼包 |
| 98 | `scene.activityHandler.buyDemonTowerCnt` | 购买镇妖塔次数(时光船) |
| 99 | `scene.activityHandler.buyDungeonTreasureCnt` | 购买关卡宝箱次数(时光船) |
| 103 | `scene.activityHandler.buyLandformChallengeCnt` | 购买关卡挑战次数(时光船) |
| 111 | `scene.activityHandler.copyBuyCountByEnergy` | 体力购买副本次数 |

## 药园·种植与收获

**时序**：播种 → 浇水 / 施肥 → 催熟 → 采摘

| code | 路由 | 中文名 |
|---:|---|---|
| 385 | `scene.gardenHandler.getGardenInfo` | 拉取药园信息 |
| 389 | `scene.gardenHandler.sow` | 药园播种 |
| 391 | `scene.gardenHandler.water` | 药园浇水 |
| 382 | `scene.gardenHandler.fertilization` | 药园施肥 |
| 387 | `scene.gardenHandler.matureWithTicket` | 点券催熟 |
| 388 | `scene.gardenHandler.pick` | 采摘 |
| 390 | `scene.gardenHandler.uproot` | 铲除植物 |
| 381 | `scene.gardenHandler.activeSoil` | 激活药园土壤 |

## 药园·好友与防护

| code | 路由 | 中文名 |
|---:|---|---|
| 384 | `scene.gardenHandler.getFriendGardenInfo` | 查看好友药园 |
| 383 | `scene.gardenHandler.gardenProtect` | 设置药园防护 |
| 386 | `scene.gardenHandler.getGardenSimpleInfo` | 拉取药园简要信息 |
| 17 | `garden.gardenLog.getLog` | 拉取药园日志 |

## 采集玩法

| code | 路由 | 中文名 |
|---:|---|---|
| 574 | `scene.petHandler.collect` | 开始采集 |
| 575 | `scene.petHandler.collectFinishWithTicket` | 点券完成采集 |
| 584 | `scene.petHandler.getCollectReward` | 领取采集奖励 |
| 583 | `scene.petHandler.getCollectPhotoReward` | 领取图鉴奖励 |
| 597 | `scene.petHandler.removePetAlbum` | 移除宠物相册 |
| 599 | `scene.petHandler.resetCollect` | 重置采集数据 |

## 幻兽派遣

**时序**：开始 → 刷新 / 完成 → 领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 357 | `scene.fairyHandler.collect` | 开始派遣 |
| 358 | `scene.fairyHandler.complete` | 完成派遣 |
| 363 | `scene.fairyHandler.refreshCollectTask` | 刷新派遣任务 |
| 362 | `scene.fairyHandler.getCollectReward` | 领取派遣奖励 |
| 356 | `scene.fairyHandler.buyCollectCount` | 购买派遣次数 |
| 364 | `scene.fairyHandler.reset` | 重置派遣 |

## 植树节

**时序**：播种 → 浇水 → 小游戏 → 领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 216 | `scene.activityHandler.treePlantingSowing` | 播种(种树) |
| 218 | `scene.activityHandler.treePlantingWater_self` | 给自己浇水 |
| 217 | `scene.activityHandler.treePlantingWater_other` | 给好友浇水 |
| 214 | `scene.activityHandler.treePlantingGameBegin` | 开始种树小游戏 |
| 215 | `scene.activityHandler.treePlantingGameEnd` | 结束种树小游戏 |
| 179 | `scene.activityHandler.getTreePlantingData` | 拉取种树数据 |
| 181 | `scene.activityHandler.getTreePlantingReward` | 领取种树奖励 |
| 213 | `scene.activityHandler.treePlantingExpLog` | 拉取种树日志 |

## 丹方炼制

| code | 路由 | 中文名 |
|---:|---|---|
| 175 | `scene.activityHandler.getStove` | 拉取炼丹信息 |
| 209 | `scene.activityHandler.stoveRefine` | 炼制丹方 |
| 211 | `scene.activityHandler.stoveRefine_ticket` | 点券炼制丹方 |
| 210 | `scene.activityHandler.stoveRefineCancelCD` | 取消炼制冷却 |
| 212 | `scene.activityHandler.stoveUpgrade` | 升级炼丹炉 |
| 126 | `scene.activityHandler.getAllStoveFirstUser` | 拉取炼丹排行榜 |

## 炼丹炉合成

| code | 路由 | 中文名 |
|---:|---|---|
| 469 | `scene.itemHandler.compose` | 合成道具 |
| 470 | `scene.itemHandler.composeAll` | 一键合成道具 |
| 473 | `scene.itemHandler.updateComposeByTicket` | 点券加速合成 |

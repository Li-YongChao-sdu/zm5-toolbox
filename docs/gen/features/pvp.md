# PVP与竞技

> 竞技场、跨服PVP匹配（两代）、阵营对抗。涉及 `arena` / `arenaHandler` / `pvpMatch` / `pvp2Match` / `pvpHandler` / `pvp2Handler` / `campAgainst`。

返回：[主页](../README.md) · [路由总表](../ROUTES.md)

## 竞技场·信息与排行

| code | 路由 | 中文名 |
|---:|---|---|
| 250 | `scene.arenaHandler.getArenaInfo` | 拉取竞技场信息 |
| 251 | `scene.arenaHandler.getArenaRank` | 拉取竞技场排行 |
| 249 | `scene.arenaHandler.getArenaBattleLog` | 拉取竞技场战报 |
| 253 | `scene.arenaHandler.getArenaUserData` | 拉取我的竞技场数据 |

## 竞技场·挑战

**时序**：拉对手 → 开始战斗 → 结束 → 更新战力

| code | 路由 | 中文名 |
|---:|---|---|
| 252 | `scene.arenaHandler.getArenaTargetInfo` | 拉取竞技场对手信息 |
| 245 | `scene.arenaHandler.beginArenaBattle` | 开始竞技场战斗 |
| 246 | `scene.arenaHandler.beginArenaBattleWithTicket` | 点券开始竞技场战斗 |
| 552 | `scene.petArenaHandler.beginArenaBattle` | 开始组队竞技场战斗 |
| 248 | `scene.arenaHandler.endArenaBattle` | 结束竞技场战斗 |
| 244 | `scene.arenaHandler.applyFor` | 竞技场报名 |
| 256 | `scene.arenaHandler.updateArenaFightPower` | 更新竞技场战力 |

## 竞技场·奖励与扫荡

| code | 路由 | 中文名 |
|---:|---|---|
| 254 | `scene.arenaHandler.getReward` | 领取竞技场奖励 |
| 255 | `scene.arenaHandler.sweep` | 竞技场扫荡 |
| 562 | `scene.petArenaHandler.sweep` | 竞技场宠物扫荡 |
| 247 | `scene.arenaHandler.buyArenaCount` | 刷新竞技场对手 |
| 561 | `scene.petArenaHandler.savePetTeam` | 保存竞技场宠物阵容 |

## PVP匹配（一代）

**时序**：匹配 → 取消 / 结算 → 领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 648 | `scene.pvpHandler.matchStart` | 发起PVP匹配 |
| 647 | `scene.pvpHandler.matchCancel` | 取消PVP匹配 |
| 645 | `scene.pvpHandler.getPVPRank` | 查询PVP排行 |
| 644 | `scene.pvpHandler.getMyPVPRank` | 查询我的PVP排行 |
| 646 | `scene.pvpHandler.getPvpReward` | 领取PVP奖励 |
| 649 | `scene.pvpHandler.robotPVPFinish` | PVP机器人战斗结束 |

## PVP匹配（二代·单人/组队）

**时序**：单人 / 组队匹配 → 取消 / 结算 → 领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 642 | `scene.pvp2Handler.singleMatchStart` | 单人PVP2匹配开始 |
| 643 | `scene.pvp2Handler.teamMatchStar` | 组队PVP2匹配开始 |
| 640 | `scene.pvp2Handler.matchCancel` | 取消PVP2匹配 |
| 638 | `scene.pvp2Handler.getPVP2Rank` | 查询PVP2排行 |
| 637 | `scene.pvp2Handler.getMyPVP2Rank` | 查询我的PVP2排行 |
| 639 | `scene.pvp2Handler.getPvp2Reward` | 领取PVP2奖励 |
| 641 | `scene.pvp2Handler.robotPVPFinish` | PVP2机器人战斗结束 † |

## 阵营对抗

| code | 路由 | 中文名 |
|---:|---|---|
| 206 | `scene.activityHandler.selectCampAgainstCamp` | 选择阵营 |
| 219 | `scene.activityHandler.turnCampAgainst` | 阵营对抗轮换 |
| 132 | `scene.activityHandler.getCampAgainstCampHeat` | 查询阵营热度 |
| 134 | `scene.activityHandler.getCampAgainstReward` | 领取阵营胜负奖励 |
| 133 | `scene.activityHandler.getCampAgainstLevelReward` | 领取阵营等级奖励 |

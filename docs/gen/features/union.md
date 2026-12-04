# 联盟

> 联盟本体、联盟战（城战）、联盟BOSS 三个玩法。涉及 `union` / `leagueHandler` / `unionWar` / `unionBoss` 四个命名空间。

返回：[主页](../README.md) · [路由总表](../ROUTES.md)

## 联盟创建

| code | 路由 | 中文名 |
|---:|---|---|
| 489 | `scene.leagueHandler.createLeague` | 创建联盟 |

## 联盟浏览与搜索

| code | 路由 | 中文名 |
|---:|---|---|
| 497 | `scene.leagueHandler.getLeagueList` | 拉取联盟列表 |
| 33 | `league.leagueHandler.searchLeague` | 搜索联盟 |
| 501 | `scene.leagueHandler.getRecommendList` | 拉取推荐联盟列表 |
| 510 | `scene.leagueHandler.recommend` | 申请加入推荐联盟 |
| 28 | `league.leagueHandler.getLeagueInfo` | 拉取联盟信息 |
| 496 | `scene.leagueHandler.getLeagueIntroduction` | 拉取联盟简介 |

## 联盟申请审批

| code | 路由 | 中文名 |
|---:|---|---|
| 478 | `scene.leagueHandler.applyForJoinLeague` | 提交入盟申请 |
| 492 | `scene.leagueHandler.getApplyForLeagueList` | 拉取入盟申请列表 |
| 509 | `scene.leagueHandler.processApplyForLeague` | 处理入盟申请 |
| 511 | `scene.leagueHandler.removeAllApplyForLeague` | 清空入盟申请 |
| 485 | `scene.leagueHandler.changeLeagueApplyForSetting` | 设置入盟申请条件 |
| 495 | `scene.leagueHandler.getLeagueApplyForBlockList` | 拉取入盟黑名单 |
| 514 | `scene.leagueHandler.unblockLeagueApplyFor` | 移出入盟黑名单 |
| 475 | `scene.leagueHandler.addLeagueBlockListTest` | 加入联盟黑名单 † |

## 联盟成员管理

| code | 路由 | 中文名 |
|---:|---|---|
| 504 | `scene.leagueHandler.kickoutLeague` | 踢出成员 |
| 484 | `scene.leagueHandler.changeJob` | 变更成员职位 |
| 487 | `scene.leagueHandler.changeLeagueJobSetting` | 设置职位权限 |
| 34 | `league.leagueHandler.setJobBuyItemLimit` | 设置职位购买限额 |
| 515 | `scene.leagueHandler.unfreeze` | 解冻成员 |

## 联盟捐献

| code | 路由 | 中文名 |
|---:|---|---|
| 505 | `scene.leagueHandler.leagueDevote` | 联盟捐献 |
| 506 | `scene.leagueHandler.leagueRedevote` | 再次捐献 |

## 联盟福利

| code | 路由 | 中文名 |
|---:|---|---|
| 500 | `scene.leagueHandler.getLeagueRewardNew` | 领取联盟福利 |
| 499 | `scene.leagueHandler.getLeagueReward` | 领取联盟奖励 † |
| 21 | `league.leagueHandler.brocastFireworks` | 联盟放烟花 |

## 联盟仓库

| code | 路由 | 中文名 |
|---:|---|---|
| 32 | `league.leagueHandler.getLeagueWarehouse` | 拉取联盟仓库 |
| 481 | `scene.leagueHandler.buyItem` | 联盟仓库金币购买 |
| 482 | `scene.leagueHandler.buyItemByUnionMoney` | 联盟仓库联盟币购买 |
| 513 | `scene.leagueHandler.sellItem` | 联盟仓库出售 |
| 503 | `scene.leagueHandler.getWarehouseLog` | 拉取仓库日志 |

## 联盟留言板

| code | 路由 | 中文名 |
|---:|---|---|
| 491 | `scene.leagueHandler.getAllLeaveWord` | 拉取全部留言 |
| 508 | `scene.leagueHandler.leaveWord` | 发表留言 |
| 512 | `scene.leagueHandler.removeLeaveWord` | 删除留言 |

## 联盟日志

| code | 路由 | 中文名 |
|---:|---|---|
| 498 | `scene.leagueHandler.getLeagueLog` | 拉取联盟日志 |

## 联盟设置

| code | 路由 | 中文名 |
|---:|---|---|
| 488 | `scene.leagueHandler.changeLeagueName` | 联盟改名 |
| 486 | `scene.leagueHandler.changeLeagueIntroduction` | 修改联盟简介 |
| 24 | `league.leagueHandler.changeAnnouncement` | 设置联盟公告 |

## 退出联盟

| code | 路由 | 中文名 |
|---:|---|---|
| 507 | `scene.leagueHandler.leaveLeague` | 退出联盟 |

## 联盟排行

| code | 路由 | 中文名 |
|---:|---|---|
| 502 | `scene.leagueHandler.getVitalityRank` | 拉取联盟活力排行 |

## 联盟战·报名与开战

| code | 路由 | 中文名 |
|---:|---|---|
| 20 | `league.leagueHandler.applyLeagueWar` | 联盟战报名 |
| 22 | `league.leagueHandler.campaignLeagueWar` | 发起联盟战开战 |
| 35 | `league.leagueHandler.voteLeagueWar` | 联盟战阵营投票 |
| 41 | `leagueWar.leagueWarHandler.getCampVoteInfo` | 拉取阵营投票信息 |

## 联盟战·阵营与建筑

| code | 路由 | 中文名 |
|---:|---|---|
| 42 | `leagueWar.leagueWarHandler.getLeagueWarCampInfo` | 拉取联盟战阵营信息 |
| 43 | `leagueWar.leagueWarHandler.getLeagueWarCampRank` | 拉取联盟战阵营排行 |
| 47 | `leagueWar.leagueWarHandler.setLeagueWarBuildInfo` | 设置联盟战建筑 |
| 48 | `leagueWar.leagueWarHandler.setLeagueWarStaff` | 任命联盟战职务 |
| 30 | `league.leagueHandler.getLeagueWarCampInfo` | 拉取联盟战阵营信息 † |

## 联盟战·攻防战斗

| code | 路由 | 中文名 |
|---:|---|---|
| 36 | `leagueWar.leagueWarHandler.atkSmallFort` | 攻打小堡垒 |
| 38 | `leagueWar.leagueWarHandler.endAtkSmallFort` | 小堡垒战斗结束 |
| 480 | `scene.leagueHandler.btlForLeagueWar` | 攻打大堡垒 |
| 37 | `leagueWar.leagueWarHandler.delMaxScoreInFort` | 清除堡垒最高分记录 |
| 44 | `leagueWar.leagueWarHandler.getLeagueWarFortInfo` | 拉取堡垒信息 |
| 39 | `leagueWar.leagueWarHandler.endLeagueWarExplore` | 联盟战探索结束 |
| 40 | `leagueWar.leagueWarHandler.exploreLeagueWar` | 发起联盟战探索 |

## 联盟战·战报与排行

| code | 路由 | 中文名 |
|---:|---|---|
| 16 | `copyReport.copyReportHandler.getReport` | 拉取战报 |
| 45 | `leagueWar.leagueWarHandler.getLeagueWarReports` | 拉取联盟战战报列表 |
| 46 | `leagueWar.leagueWarHandler.getLeagueWarUserRank` | 拉取联盟战个人排行 |

## 联盟战·聊天

| code | 路由 | 中文名 |
|---:|---|---|
| 19 | `league.leagueHandler.addLeagueWarChat` | 联盟战发送聊天 |
| 31 | `league.leagueHandler.getLeagueWarChat` | 拉取联盟战聊天记录 |
| 27 | `league.leagueHandler.exitLeagueWarChatRoom` | 退出联盟战聊天室 |
| 26 | `league.leagueHandler.delLeagueWarChat` | 删除联盟战聊天 † |

## 联盟BOSS·挑战

| code | 路由 | 中文名 |
|---:|---|---|
| 23 | `league.leagueHandler.challengeBoss` | 挑战联盟BOSS |
| 479 | `scene.leagueHandler.attackBossCopy` | 攻打联盟BOSS副本 |
| 490 | `scene.leagueHandler.exitLeagueCopy` | 退出联盟BOSS副本 |

## 联盟BOSS·副本申请与设置

| code | 路由 | 中文名 |
|---:|---|---|
| 476 | `scene.leagueHandler.applyBossCopy` | 申请BOSS副本 |
| 477 | `scene.leagueHandler.applyBossCopyWithTicket` | 点券申请BOSS副本 |
| 483 | `scene.leagueHandler.changeBossCopySetting` | 修改BOSS副本设置 |
| 432 | `scene.gmHandler.resetBossCopy` | 重置BOSS副本 |
| 427 | `scene.gmHandler.leagueEveryDayReset` | 联盟每日重置 |

## 联盟BOSS·排行与战报

| code | 路由 | 中文名 |
|---:|---|---|
| 493 | `scene.leagueHandler.getBossCopyRank` | 拉取BOSS副本排行 |
| 494 | `scene.leagueHandler.getBossCopyReport` | 拉取BOSS副本战报 |

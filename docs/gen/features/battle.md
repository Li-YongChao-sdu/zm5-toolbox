# 副本与PVE

> 所有 PVE 打法：主线副本、战记挑战、扫荡、等待房间/组队、迷宫、镇妖塔/轮回试炼、通天河、世界BOSS、卡牌与自建关卡。涉及 `copyHandler` / `chapterRole` / `waitingRoomHandler` 等 25 个命名空间。

返回：[主页](../README.md) · [路由总表](../ROUTES.md)

## 进入副本

**时序**：检查可进入 → 创建副本 → 同步怪物

| code | 路由 | 中文名 |
|---:|---|---|
| 303 | `scene.copyHandler.canEnterCopy` | 检查能否进入副本 |
| 305 | `scene.copyHandler.createSinglePlayerCopy` | 创建单人副本 |
| 318 | `scene.copyHandler.getSelectMonster` | 选择副本怪物 |
| 304 | `scene.copyHandler.copyBuyCount` | 购买副本次数 |

## 副本内实时通道

**时序**：进入 → 心跳 / 按键 / 聊天 / 加载 → 退出

| code | 路由 | 中文名 |
|---:|---|---|
| 11 | `copy.copyHandler.enter` | 副本内进入 |
| 14 | `copy.copyHandler.ping` | 副本内心跳 |
| 12 | `copy.copyHandler.keyOperation` | 副本内按键同步 |
| 10 | `copy.copyHandler.chat` | 副本内聊天 |
| 13 | `copy.copyHandler.loadComplete` | 副本内加载完成 |
| 15 | `copy.copyHandler.testNetwork` | 副本内网络测试 |
| 9 | `copy.copyHandler.battleExit` | 副本内退出战斗 |

## 副本通关与结算

**时序**：通关结算 → 拉结算数据 → 领奖 → 翻牌

| code | 路由 | 中文名 |
|---:|---|---|
| 307 | `scene.copyHandler.finishSingleCopy` | 通关结算 |
| 317 | `scene.copyHandler.getMasterCopyRewardData` | 拉取通关结算数据 |
| 316 | `scene.copyHandler.getMasterCopyReward` | 领取三星通关奖励 |
| 309 | `scene.copyHandler.getCard` | 领取通关抽卡 |
| 323 | `scene.copyHandler.turnCard` | 结算翻牌 |

## 掉落与拾取

**时序**：服务端推送掉落 → 客户端领取

| code | 路由 | 中文名 |
|---:|---|---|
| 322 | `scene.copyHandler.syncDropInfo` | 掉落信息同步 |
| 310 | `scene.copyHandler.getDungeonTreasureDrop` | 关卡宝箱掉落 |
| 311 | `scene.copyHandler.getDungeonTreasureDropExt` | 关卡精英怪掉落 |
| 312 | `scene.copyHandler.getDungeonTreasureReward` | 领取关卡宝箱 |
| 314 | `scene.copyHandler.getDungeonWingReward` | 领取天树王奖励 |

## 副本内复活

| code | 路由 | 中文名 |
|---:|---|---|
| 319 | `scene.copyHandler.resurrect` | 副本内复活 |
| 308 | `scene.copyHandler.freeResurrect` | 免费复活 |

## 天树王（翅膀副本）

**时序**：取关卡 → 开始 → 结束 → 购买次数

| code | 路由 | 中文名 |
|---:|---|---|
| 313 | `scene.copyHandler.getDungeonWingId` | 获取天树王关卡 |
| 300 | `scene.copyHandler.beginDungeonWing` | 开始天树王挑战 |
| 306 | `scene.copyHandler.endDungeonWing` | 结束天树王挑战 |
| 302 | `scene.copyHandler.buyDungeonWingCnt` | 购买天树王次数 |

## 等待房间·进出

| code | 路由 | 中文名 |
|---:|---|---|
| 70 | `room.waitingRoomHandler.createWaitingRoom` | 创建等待房间 |
| 73 | `room.waitingRoomHandler.getWaitingRoomList` | 拉取房间列表 |
| 75 | `room.waitingRoomHandler.joinWaitingRoom` | 加入等待房间 |
| 72 | `room.waitingRoomHandler.getAutoJoinWaitingRoom` | 自动加入房间 |
| 71 | `room.waitingRoomHandler.exitWaitingRoom` | 退出等待房间 |
| 76 | `room.waitingRoomHandler.kickOutWaitingRoom` | 踢出房间成员 |
| 74 | `room.waitingRoomHandler.inviteJoinWaitingRoom` | 邀请加入房间 † |

## 等待房间·准备与同步

**时序**：换座 / 状态 → 加载进度 → 心跳

| code | 路由 | 中文名 |
|---:|---|---|
| 66 | `room.waitingRoomHandler.broadcastMessagePingTime` | 房间广播心跳 |
| 67 | `room.waitingRoomHandler.changePlayerStatus` | 房间玩家状态变更 |
| 68 | `room.waitingRoomHandler.changeSeat` | 房间换座 |
| 83 | `room.waitingRoomHandler.swapSeat` | 房间换座 |
| 77 | `room.waitingRoomHandler.loadingProgress` | 房间加载进度 |
| 78 | `room.waitingRoomHandler.ping` | 房间心跳 |
| 79 | `room.waitingRoomHandler.prepareCreateOnlineCopy` | 组队副本预创建 |

## 组队与房间匹配

| code | 路由 | 中文名 |
|---:|---|---|
| 80 | `room.waitingRoomHandler.seekRoom` | 搜索房间 |
| 81 | `room.waitingRoomHandler.setForWaitingRoom` | 设置等待房间 |
| 82 | `room.waitingRoomHandler.setPasswordForWaitingRoom` | 设置房间密码 |
| 301 | `scene.copyHandler.buyDungeonTreasureCnt` | 购买关卡宝箱次数 |

## 战记挑战

**时序**：开始 → 结束 → 领星级奖励

| code | 路由 | 中文名 |
|---:|---|---|
| 273 | `scene.chapterRoleHandler.beginChapterDungeon` | 开始战记挑战 |
| 275 | `scene.chapterRoleHandler.endChapterDungeon` | 结束战记挑战 |
| 276 | `scene.chapterRoleHandler.getStarReward` | 领取战记星级奖励 |
| 280 | `scene.chapterRoleHandler.unlockSpecialReward` | 解锁战记专属奖励 |
| 279 | `scene.chapterRoleHandler.setKeyboard` | 保存按键设置 |

## 战记天赋与法宝

| code | 路由 | 中文名 |
|---:|---|---|
| 271 | `scene.chapterRoleHandler.activeAmulet` | 选择战记法宝 |
| 272 | `scene.chapterRoleHandler.activeTalent` | 激活战记天赋 |
| 277 | `scene.chapterRoleHandler.resetAmulet` | 重置战记法宝 |
| 281 | `scene.chapterRoleHandler.upgradeAmulet` | 升级战记法宝 |
| 283 | `scene.chapterRoleHandler.upgradeTalent` | 升级战记天赋 |

## 战记技能

| code | 路由 | 中文名 |
|---:|---|---|
| 278 | `scene.chapterRoleHandler.resetSkill` | 重置战记技能 |
| 282 | `scene.chapterRoleHandler.upgradeSkill` | 升级战记技能 |

## 扫荡与速通

| code | 路由 | 中文名 |
|---:|---|---|
| 274 | `scene.chapterRoleHandler.chapterSweep` | 战记扫荡 |
| 320 | `scene.copyHandler.sweep` | 副本扫荡 |
| 321 | `scene.copyHandler.sweepBuffCopy` | 扫荡福禄寿副本 |

## 迷宫闯关

**时序**：进图 → 走格子 → 选分支 → 结算

| code | 路由 | 中文名 |
|---:|---|---|
| 536 | `scene.mazeHandler.enterDungeon` | 进入迷宫关卡 |
| 544 | `scene.mazeHandler.goto` | 迷宫走格子 |
| 548 | `scene.mazeHandler.selectOption` | 迷宫选择分支 |
| 545 | `scene.mazeHandler.nextChapter` | 迷宫进入下一章 |
| 541 | `scene.mazeHandler.getMapData` | 拉取迷宫地图 |
| 546 | `scene.mazeHandler.reset` | 重置迷宫 |
| 547 | `scene.mazeHandler.resurrect` | 迷宫内复活 |
| 537 | `scene.mazeHandler.finishDungeon` | 迷宫关卡结算 |

## 迷宫奖励与商店

| code | 路由 | 中文名 |
|---:|---|---|
| 535 | `scene.mazeHandler.chooseReward` | 选择迷宫奖励 |
| 542 | `scene.mazeHandler.getRewardList` | 拉取迷宫奖励列表 |
| 543 | `scene.mazeHandler.getShopData` | 拉取迷宫商店 |
| 538 | `scene.mazeHandler.getFinishReward` | 领取迷宫完成奖励 † |

## 迷宫·周宝箱

| code | 路由 | 中文名 |
|---:|---|---|
| 534 | `scene.mazeHandler.buy` | 购买迷宫次数 |
| 539 | `scene.mazeHandler.getFinishRewardFree` | 领取迷宫周宝箱 |
| 540 | `scene.mazeHandler.getFinishRewardWithTicket` | 点券领取迷宫周宝箱 |

## 自由迷宫（玩家自建关卡）

| code | 路由 | 中文名 |
|---:|---|---|
| 742 | `scene.userMazeHandler.beginChallenge` | 开始自由迷宫挑战 |
| 745 | `scene.userMazeHandler.endChallenge` | 结束自由迷宫挑战 |
| 750 | `scene.userMazeHandler.saveMaze` | 保存发布的迷宫 |
| 747 | `scene.userMazeHandler.getMyUserMaze` | 拉取我的自由迷宫 |
| 749 | `scene.userMazeHandler.recommend` | 推荐自由迷宫 |
| 748 | `scene.userMazeHandler.getRank` | 拉取自由迷宫排行 |
| 746 | `scene.userMazeHandler.getMazeData` | 拉取用户迷宫数据 |
| 743 | `scene.userMazeHandler.buyItem` | 自由迷宫购买道具 |
| 753 | `scene.userMazeHandler.useItem` | 使用自由迷宫道具 |
| 741 | `scene.userMazeHandler.batchUnlockSkin` | 批量解锁迷宫皮肤 |
| 752 | `scene.userMazeHandler.unlockSkin` | 解锁自由迷宫皮肤 |
| 751 | `scene.userMazeHandler.unlockPos` | 解锁迷宫格位 |
| 744 | `scene.userMazeHandler.changeName` | 自由迷宫改名 |

## 镇妖塔挑战

**时序**：开始 → 结束 → 领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 326 | `scene.demonTowerHandler.beginChallenge` | 开始镇妖塔挑战 |
| 328 | `scene.demonTowerHandler.endChallenge` | 结束镇妖塔挑战 |
| 331 | `scene.demonTowerHandler.switchToLayer` | 切换镇妖塔层数 |
| 329 | `scene.demonTowerHandler.getReward` | 领取镇妖塔奖励 |
| 330 | `scene.demonTowerHandler.openTreasureDrop` | 开启镇妖塔宝箱 |
| 327 | `scene.demonTowerHandler.buyChallengeNum` | 购买镇妖塔挑战次数 |

## 轮回试炼·挑战与排行

| code | 路由 | 中文名 |
|---:|---|---|
| 669 | `scene.rebirthTowerHandler.openChallenge` | 开启轮回试炼挑战 |
| 663 | `scene.rebirthTowerHandler.endChallenge` | 结束轮回试炼挑战 |
| 665 | `scene.rebirthTowerHandler.getMyRebirthRank` | 拉取我的轮回试炼排行 † |

## 轮回试炼·投票与奖励

| code | 路由 | 中文名 |
|---:|---|---|
| 666 | `scene.rebirthTowerHandler.getRank` | 拉取轮回试炼排行 |
| 667 | `scene.rebirthTowerHandler.getReward` | 领取轮回试炼奖励 |
| 668 | `scene.rebirthTowerHandler.getVoteInfo` | 拉取试炼投票信息 |
| 670 | `scene.rebirthTowerHandler.vote` | 轮回试炼投票 |

## 通天河·护送与攻打

**时序**：刷新目标 → 护送 → 领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 707 | `scene.tongtianHandler.escort` | 发起护送 |
| 710 | `scene.tongtianHandler.freshEscortGood` | 刷新护送目标 |
| 711 | `scene.tongtianHandler.freshEscortGoodWithTicket` | 点券刷新护送目标 |
| 705 | `scene.tongtianHandler.beginAttack` | 通天河开始攻打 |
| 706 | `scene.tongtianHandler.endAttack` | 通天河结束攻打 |
| 709 | `scene.tongtianHandler.finishNow` | 立即完成护送 |
| 712 | `scene.tongtianHandler.getEscortList` | 拉取护送列表 |
| 718 | `scene.tongtianHandler.getReward` | 领取护送奖励 |
| 708 | `scene.tongtianHandler.escortWithHire` | 点券护送 † |

## 通天河·雇佣与劫掠

| code | 路由 | 中文名 |
|---:|---|---|
| 720 | `scene.tongtianHandler.hireApply` | 申请雇佣 |
| 714 | `scene.tongtianHandler.getHiredList` | 拉取雇佣列表 |
| 716 | `scene.tongtianHandler.getMyHiredCount` | 查询我的雇佣数 |
| 717 | `scene.tongtianHandler.getMyRobEvent` | 查询我的劫掠事件 |
| 719 | `scene.tongtianHandler.getRobEvent` | 查询劫掠奖励 |
| 715 | `scene.tongtianHandler.getLog` | 拉取通天河日志 |
| 713 | `scene.tongtianHandler.getHireData` | 拉取雇佣数据 † |

## 世界BOSS

**时序**：拉房间列表 → 加入 → 攻打 → 退出

| code | 路由 | 中文名 |
|---:|---|---|
| 770 | `scene.worldBossHandler.getWorldBossRoomList` | 拉取世界BOSS房间列表 |
| 771 | `scene.worldBossHandler.joinWorldBossCopy` | 加入世界BOSS副本 |
| 767 | `scene.worldBossHandler.attack` | 攻打世界BOSS |
| 769 | `scene.worldBossHandler.exitWorldBossCopy` | 退出世界BOSS副本 |
| 768 | `scene.worldBossHandler.buyWorldBossCnt` | 购买世界BOSS次数 |

## 卡牌对战

**时序**：开始 → 结束 → 拉取关卡

| code | 路由 | 中文名 |
|---:|---|---|
| 259 | `scene.cardHandler.beginBattle` | 开始卡牌对战 |
| 260 | `scene.cardHandler.beginBattleWithTicket` | 点券开始卡牌对战 |
| 261 | `scene.cardHandler.endBattle` | 结束卡牌对战 |
| 264 | `scene.cardHandler.getPublishLandform` | 拉取已发布关卡 |

## 卡牌对战排行

| code | 路由 | 中文名 |
|---:|---|---|
| 265 | `scene.cardHandler.getRank` | 查询卡牌排行 |
| 266 | `scene.cardHandler.getRecommend` | 获取卡牌推荐 |
| 263 | `scene.cardHandler.getMyRank` | 查询我的卡牌排行 |

## 卡牌屋·自建关卡

| code | 路由 | 中文名 |
|---:|---|---|
| 257 | `scene.cardHandler.activeLandform` | 激活关卡地形 |
| 258 | `scene.cardHandler.activeLandformBooth` | 激活关卡关隘 |
| 268 | `scene.cardHandler.publishLandform` | 发布关卡 |
| 270 | `scene.cardHandler.upgrade` | 卡牌屋升级 |

## 卡牌屋·日志与奖励

| code | 路由 | 中文名 |
|---:|---|---|
| 262 | `scene.cardHandler.getLandformLog` | 拉取关卡战斗日志 |
| 267 | `scene.cardHandler.getReward` | 领取卡牌屋奖励 |

## 地形编辑器

| code | 路由 | 中文名 |
|---:|---|---|
| 269 | `scene.cardHandler.saveLandform` | 保存关卡地形 |

## 光环

| code | 路由 | 中文名 |
|---:|---|---|
| 461 | `scene.haloHandler.getDungeonId` | 请求光环关卡ID |
| 458 | `scene.haloHandler.buyHaloRewardCnt` | 购买光环奖励次数 |
| 462 | `scene.haloHandler.getHaloDungeonLog` | 拉取光环日志 |

## 战斗结算领奖

| code | 路由 | 中文名 |
|---:|---|---|
| 315 | `scene.copyHandler.getHaloReward` | 领取结算光环奖励 |

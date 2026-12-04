# 宠物与坐骑

> 宠物、坐骑、真灵、妖王卡的养成与对战玩法。涉及 `petHorse` / `petHandler` / `petWar` / `petArenaHandler` / `petWorldCup` 等 17 个命名空间。

返回：[主页](../README.md) · [路由总表](../ROUTES.md)

## 坐骑获取与外形

| code | 路由 | 中文名 |
|---:|---|---|
| 565 | `scene.petHandler.activePetFacade` | 激活坐骑外形 |
| 571 | `scene.petHandler.changePetFacade` | 切换坐骑外形 |
| 603 | `scene.petHandler.setShowFace` | 设置骑乘显示 |
| 570 | `scene.petHandler.changeName` | 坐骑改名 |
| 572 | `scene.petHandler.changeSex` | 坐骑性别切换 |
| 577 | `scene.petHandler.enableSwitch` | 开启 / 关闭骑乘 |
| 581 | `scene.petHandler.free` | 放生坐骑 |
| 589 | `scene.petHandler.petHorseSwitch` | 宠物 / 坐骑切换 |

## 坐骑进化与培养

| code | 路由 | 中文名 |
|---:|---|---|
| 579 | `scene.petHandler.evolve` | 坐骑进化 |
| 609 | `scene.petHandler.tryResetPetAttr` | 预览重置坐骑属性 |
| 576 | `scene.petHandler.confirmResetPetAttr` | 确认重置坐骑属性 |

## 坐骑技能

| code | 路由 | 中文名 |
|---:|---|---|
| 606 | `scene.petHandler.studySkill` | 学习主动技能 |
| 612 | `scene.petHandler.upgradeSkill` | 升级主动技能 |
| 605 | `scene.petHandler.studyPassivitySkill` | 学习被动技能 |
| 611 | `scene.petHandler.upgradePassivitySkill` | 升级被动技能 |
| 596 | `scene.petHandler.removePassivitySkill` | 移除被动技能 |
| 604 | `scene.petHandler.studyAoyi` | 学习奥义技能 |
| 610 | `scene.petHandler.upgradeAoyi` | 升级奥义技能 |

## 宠物捕捉与挑战

| code | 路由 | 中文名 |
|---:|---|---|
| 569 | `scene.petHandler.capture` | 捕捉宠物 |
| 567 | `scene.petHandler.beginChallengeDungeon` | 开始宠物挑战副本 |
| 578 | `scene.petHandler.endChallengeDugeon` | 结束宠物挑战副本 |

## 宠物战力

| code | 路由 | 中文名 |
|---:|---|---|
| 585 | `scene.petHandler.getPetFightPower` | 查询宠物战力 |

## 宠物装备

| code | 路由 | 中文名 |
|---:|---|---|
| 590 | `scene.petHandler.putOnEquip` | 给宠物穿装备 |
| 607 | `scene.petHandler.takeOffEquip` | 脱下宠物装备 |
| 343 | `scene.equipHandler.inlaidSoul` | 镶嵌宠物魂 |
| 353 | `scene.equipHandler.uninlaySoul` | 摘除宠物魂 |

## 宠物繁殖

| code | 路由 | 中文名 |
|---:|---|---|
| 587 | `scene.petHandler.mateApply` | 发起配对 |
| 568 | `scene.petHandler.cancelMateApply` | 取消配对申请 |
| 59 | `petMate.petMateHandler.getMateData` | 获取配对信息 |
| 586 | `scene.petHandler.getRecommendMate` | 获取推荐配对 |
| 580 | `scene.petHandler.finishMate` | 完成宠物配对 |

## 宠物转生

| code | 路由 | 中文名 |
|---:|---|---|
| 592 | `scene.petHandler.rebirthWithPlayer` | 与玩家宠物转生 |
| 593 | `scene.petHandler.rebirthWithSelf` | 与自身宠物转生 |
| 594 | `scene.petHandler.rebirthWithSystem` | 与系统宠物转生 |

## 真灵培养

| code | 路由 | 中文名 |
|---:|---|---|
| 566 | `scene.petHandler.advancePetElf` | 真灵进化 |
| 595 | `scene.petHandler.refinePetElf` | 真灵精炼 |
| 582 | `scene.petHandler.freePetElf` | 放生真灵 |
| 591 | `scene.petHandler.rebirthPetElf` | 真灵转生 |

## 聚灵

| code | 路由 | 中文名 |
|---:|---|---|
| 588 | `scene.petHandler.petElfLottery` | 聚灵 |
| 573 | `scene.petHandler.choosePetElfLotteryWish` | 选择聚灵心愿 |

## 幻兽培养

| code | 路由 | 中文名 |
|---:|---|---|
| 355 | `scene.fairyHandler.activeFairy` | 激活幻兽 |
| 359 | `scene.fairyHandler.evolve` | 幻兽进化 |
| 365 | `scene.fairyHandler.upgrade` | 幻兽升级 |
| 360 | `scene.fairyHandler.fairyFixTrain` | 幻兽固定培养 |
| 361 | `scene.fairyHandler.fairyRandomTrain` | 幻兽随机培养 |
| 366 | `scene.fairyHandler.upgradeHalo` | 幻兽光环升级 |

## 宠物魂魄

| code | 路由 | 中文名 |
|---:|---|---|
| 341 | `scene.equipHandler.inheritSoul` | 继承宠物魂魄 |

## 宠物勋章

| code | 路由 | 中文名 |
|---:|---|---|
| 564 | `scene.petHandler.activeBadge` | 激活宠物勋章 |
| 598 | `scene.petHandler.replaceBadge` | 替换宠物勋章 |

## 妖王卡·招募与升级

| code | 路由 | 中文名 |
|---:|---|---|
| 550 | `scene.monsterCardHandler.upgrade` | 升级妖王卡 |
| 549 | `scene.monsterCardHandler.lottery` | 妖王招募 |

## 宠物塔

| code | 路由 | 中文名 |
|---:|---|---|
| 602 | `scene.petHandler.savePetDungeonTeam` | 保存宠物塔阵容 |
| 601 | `scene.petHandler.resetPreLayer` | 宠物塔回到上一层 |
| 608 | `scene.petHandler.toNextLayer` | 宠物塔前往下一层 |
| 600 | `scene.petHandler.resetPetChallengeDungeon` | 重置宠物塔挑战 |

## 宠物PVP匹配与排行

| code | 路由 | 中文名 |
|---:|---|---|
| 616 | `scene.petPvpHandler.getPetPVPInfo` | 拉取宠物PVP信息 |
| 619 | `scene.petPvpHandler.matchStart` | 发起PVP匹配 |
| 618 | `scene.petPvpHandler.matchCancel` | 取消PVP匹配 |
| 615 | `scene.petPvpHandler.getPVPRank` | 查询宠物PVP排行 |
| 614 | `scene.petPvpHandler.getMyPVPRank` | 查询我的宠物PVP排行 |

## 宠物出战编组

| code | 路由 | 中文名 |
|---:|---|---|
| 620 | `scene.petPvpHandler.setBattleGroup` | 设置宠物出战组 |
| 621 | `scene.petPvpHandler.setPetLib` | 设置宠物库 |
| 622 | `scene.petPvpHandler.setTallyGroup` | 设置战旗组 |
| 623 | `scene.petPvpHandler.setTianFuGroup` | 设置天赋组 |

## 宠物竞技场·参赛与战斗

**时序**：拉数据 → 开始战斗 → 结束 → 更新战力

| code | 路由 | 中文名 |
|---:|---|---|
| 559 | `scene.petArenaHandler.getArenaUserData` | 拉取我的竞技场数据 |
| 555 | `scene.petArenaHandler.endArenaBattle` | 结束竞技场战斗 |
| 553 | `scene.petArenaHandler.beginArenaBattleWithTicket` | 点券开始竞技场战斗 † |
| 554 | `scene.petArenaHandler.buyArenaCount` | 购买竞技场次数 † |
| 563 | `scene.petArenaHandler.updateArenaFightPower` | 更新竞技场战力 † |

## 宠物竞技场·排行与奖励

| code | 路由 | 中文名 |
|---:|---|---|
| 557 | `scene.petArenaHandler.getArenaInfo` | 拉取竞技场信息 † |
| 558 | `scene.petArenaHandler.getArenaRank` | 拉取竞技场排行 † |
| 556 | `scene.petArenaHandler.getArenaBattleLog` | 拉取竞技场战报 † |
| 560 | `scene.petArenaHandler.getReward` | 领取竞技场奖励 † |
| 551 | `scene.petArenaHandler.applyFor` | 宠物竞技场报名 † |

## 宠物PVP房间

**时序**：设卡组 / 宠物 → 加载完成 → 上报结果

| code | 路由 | 中文名 |
|---:|---|---|
| 60 | `room.petPvpRoomHandler.delPetPvpCard` | 删除宠物PVP卡组 |
| 65 | `room.petPvpRoomHandler.setPetPvpWaitPet` | 设置PVP等待宠物 |
| 64 | `room.petPvpRoomHandler.setPetPvpWaitFuLu` | 设置PVP等待福禄 |
| 63 | `room.petPvpRoomHandler.setPetPvpTianFu` | 设置PVP天赋 † |
| 61 | `room.petPvpRoomHandler.loadingEnd` | PVP房间加载完成 |
| 62 | `room.petPvpRoomHandler.setBtlResult` | 上报PVP战斗结果 |

## 宠物PVP奖励

| code | 路由 | 中文名 |
|---:|---|---|
| 617 | `scene.petPvpHandler.getPvpReward` | 领取宠物PVP奖励 † |
| 613 | `scene.petPvpHandler.addSysPetLv` | 添加系统宠物等级 † |

## 宠物世界杯·赛程

**时序**：生成数据 → 分区赛 → 决赛 → 发奖

| code | 路由 | 中文名 |
|---:|---|---|
| 628 | `scene.petWorldCupHandler.genPetWorldCupAreaData` | 生成宠物世界杯分区数据 |
| 629 | `scene.petWorldCupHandler.genPetWorldCupData` | 生成宠物世界杯数据 |
| 624 | `scene.petWorldCupHandler.beginPetWorldCupAreaBattle` | 开始宠物世界杯分区赛 |
| 626 | `scene.petWorldCupHandler.endPetWorldCupAreaBattle` | 结束宠物世界杯分区赛 |
| 625 | `scene.petWorldCupHandler.beginPetWorldCupBattle` | 开始宠物世界杯决赛 |
| 627 | `scene.petWorldCupHandler.endPetWorldCupBattle` | 结束宠物世界杯决赛 |
| 635 | `scene.petWorldCupHandler.sendRankReward` | 发放世界杯排行奖励 † |

## 宠物世界杯·数据与竞猜

| code | 路由 | 中文名 |
|---:|---|---|
| 630 | `scene.petWorldCupHandler.getPetWorldCupAreaData` | 拉取世界杯分区数据 |
| 631 | `scene.petWorldCupHandler.getPetWorldCupData` | 拉取世界杯决赛数据 |
| 633 | `scene.petWorldCupHandler.getWorldCupConfig` | 拉取世界杯配置 |
| 632 | `scene.petWorldCupHandler.getPetWorldCupRank` | 拉取世界杯排行 |
| 636 | `scene.petWorldCupHandler.updatePetWorldCupTeam` | 保存世界杯阵容 |
| 634 | `scene.petWorldCupHandler.guessChampion` | 竞猜冠军 |

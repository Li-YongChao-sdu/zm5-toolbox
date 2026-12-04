# GM后台

> `gmHandler` 的 58 条指令，**全部是运营 / 后台用**，客户端代码里一条都不调（表中都带 †）。按用途分组，方便对接后台。

返回：[主页](../README.md) · [路由总表](../ROUTES.md)

## GM·资产与道具发放

| code | 路由 | 中文名 |
|---:|---|---|
| 423 | `scene.gmHandler.give` | 发放道具 |
| 424 | `scene.gmHandler.giveByRewardId` | 按奖励ID发放 † |
| 414 | `scene.gmHandler.drop` | 掉落设置 |
| 419 | `scene.gmHandler.getDrop` | 查询掉落 † |
| 437 | `scene.gmHandler.sendSystemMail` | 发送系统邮件 |
| 396 | `scene.gmHandler.addDouble11PoolYuanbao` | 增加双11奖池元宝 † |
| 397 | `scene.gmHandler.addDragonBoat` | 增加赛龙舟数据 † |
| 398 | `scene.gmHandler.addExtractExp` | 增加提取经验 † |
| 400 | `scene.gmHandler.addLiking` | 增加点赞数 † |
| 401 | `scene.gmHandler.addMagicSrValue` | 增加法宝养成值 † |
| 407 | `scene.gmHandler.addStrongLuck` | 加强运 † |

## GM·活动数据注入

| code | 路由 | 中文名 |
|---:|---|---|
| 399 | `scene.gmHandler.addGmCheer` | 增加助威数据 † |
| 402 | `scene.gmHandler.addMazeRewardCnt` | 增加迷宫奖励次数 † |
| 403 | `scene.gmHandler.addNationalDayWish` | 增加国庆许愿 † |
| 404 | `scene.gmHandler.addPVPScore` | 增加PVP积分 † |
| 405 | `scene.gmHandler.addPetPhoto` | 增加宠物相册 † |
| 406 | `scene.gmHandler.addRechargeActivityScore` | 增加充值活动积分 † |
| 436 | `scene.gmHandler.resetRechargeActivity` | 重置充值活动 † |
| 416 | `scene.gmHandler.everyDayResetAct` | 活动每日重置 † |
| 439 | `scene.gmHandler.setBoCakePoints` | 设置博饼积分 † |
| 440 | `scene.gmHandler.setClimbHighScore` | 设置登高分数 † |

## GM·联盟管理

| code | 路由 | 中文名 |
|---:|---|---|
| 409 | `scene.gmHandler.cancelLeagueCD` | 取消联盟CD |
| 413 | `scene.gmHandler.dissolveLeague` | 解散联盟 † |
| 425 | `scene.gmHandler.leagueAddExp` | 联盟加经验 † |
| 426 | `scene.gmHandler.leagueChangeLeader` | 联盟转让盟主 † |
| 428 | `scene.gmHandler.leagueEveryDayResetAll` | 联盟全员每日重置 † |
| 447 | `scene.gmHandler.setGMLeagueWarInfo` | 设置联盟战信息 † |

## GM·任务与成就

| code | 路由 | 中文名 |
|---:|---|---|
| 418 | `scene.gmHandler.finishQuest` | 完成任务 † |
| 430 | `scene.gmHandler.removeQuest` | 移除任务 † |
| 431 | `scene.gmHandler.resetAchievement` | 重置成就 † |

## GM·重置类

| code | 路由 | 中文名 |
|---:|---|---|
| 415 | `scene.gmHandler.everyDayReset` | 每日重置 † |
| 433 | `scene.gmHandler.resetCloudLadder` | 重置云梯 † |
| 434 | `scene.gmHandler.resetHalo` | 重置光环 † |
| 435 | `scene.gmHandler.resetLandingReward` | 重置登录奖励 † |
| 420 | `scene.gmHandler.getOrSetFormationFlagFloor` | 查询 / 设置阵法旗底价 † |
| 421 | `scene.gmHandler.getOrSetPetEquipFloor` | 查询 / 设置宠物装备底价 † |
| 422 | `scene.gmHandler.getOrSetRebirthTower` | 查询 / 设置轮回试炼 † |
| 454 | `scene.gmHandler.switchToLayer` | GM切换层数 † |
| 452 | `scene.gmHandler.setRedevoteDay` | 设置再次捐献天数 † |

## GM·角色与场次控制

| code | 路由 | 中文名 |
|---:|---|---|
| 410 | `scene.gmHandler.changeCamp` | 修改阵营 |
| 411 | `scene.gmHandler.changePetWorldCup` | 修改宠物世界杯数据 |
| 412 | `scene.gmHandler.discardApprenticeship` | 解除师徒关系 † |
| 417 | `scene.gmHandler.fakeRecordNow` | 伪造记录 † |
| 429 | `scene.gmHandler.oneKeyNewbility` | 一键新手力 |
| 438 | `scene.gmHandler.setArenaTime` | 设置竞技场时间 † |
| 441 | `scene.gmHandler.setCloseUserAllInput` | 关闭用户输入 † |
| 442 | `scene.gmHandler.setEnergyOfflineDay` | 设置离线体力天数 † |
| 443 | `scene.gmHandler.setFashionExpireTime` | 设置时装过期时间 † |
| 445 | `scene.gmHandler.setGMApplyNum` | 设置GM申请数量 † |
| 446 | `scene.gmHandler.setGMIntoStage` | GM进入关卡 † |
| 448 | `scene.gmHandler.setGMTest` | GM测试开关 † |
| 449 | `scene.gmHandler.setOldPayerOfflineDay` | 设置老玩家离线天数 † |
| 450 | `scene.gmHandler.setPassedMaze` | 设置已通关迷宫 † |
| 451 | `scene.gmHandler.setPetPvpScore` | 设置宠物PVP积分 † |
| 453 | `scene.gmHandler.setSmallRecharge` | 设置小额充值 † |
| 444 | `scene.gmHandler.setFire` | 点火（测试） † |
| 455 | `scene.gmHandler.test` | 测试命令 † |
| 408 | `scene.gmHandler.broadcastMessage` | 系统广播 † |

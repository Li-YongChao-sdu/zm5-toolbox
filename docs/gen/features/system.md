# 系统与社交

> 登录入口、主城场景、背包仓库道具、邮件、聊天好友、任务排行成就、师徒、个人名片、账号安全。涉及 34 个命名空间。

返回：[主页](../README.md) · [路由总表](../ROUTES.md)

## 连接与鉴权

| code | 路由 | 中文名 |
|---:|---|---|
| 1 | `connector.entryHandler.auth` | 连接鉴权 |
| 2 | `connector.entryHandler.entry` | 连接入口 |
| 18 | `gate.gateHandler.queryEntry` | 查询入口 |
| 3 | `connector.entryHandler.recordLeave` | 上报离开记录 |

## 选角与用户信息

| code | 路由 | 中文名 |
|---:|---|---|
| 4 | `connector.roleHandler.activeUser` | 激活用户 |
| 6 | `connector.roleHandler.deleteRecord` | 删除角色记录 |
| 8 | `connector.roleHandler.getUserInfo` | 获取用户信息 |
| 5 | `connector.roleHandler.createRecord` | 创建角色记录 |
| 7 | `connector.roleHandler.getOfflineUserInfo` | 查询离线用户信息 |

## 场景进出与移动

| code | 路由 | 中文名 |
|---:|---|---|
| 52 | `map.mainLandHandler.enter` | 进入主城 |
| 53 | `map.mainLandHandler.exit` | 退出主城 |
| 55 | `map.mainLandHandler.move` | 主城移动 |
| 54 | `map.mainLandHandler.getMapStatus` | 拉取主城状态 |
| 58 | `map.mainLandHandler.rideHorse` | 骑乘切换 |
| 49 | `map.mainLandHandler.broadcast` | 主城广播 † |

## 主城发起PK

| code | 路由 | 中文名 |
|---:|---|---|
| 50 | `map.mainLandHandler.doRequestPK` | 主城发起PK |
| 56 | `map.mainLandHandler.requestPK` | 主城请求PK |
| 51 | `map.mainLandHandler.doRequestPetPK` | 主城发起宠物PK |
| 57 | `map.mainLandHandler.requestPetPK` | 主城请求宠物PK |

## 用户通用能力

| code | 路由 | 中文名 |
|---:|---|---|
| 730 | `scene.userHandler.enterScene` | 进入场景 |
| 732 | `scene.userHandler.getCurDateTime` | 获取服务器时间 |
| 721 | `scene.userHandler.canUseTicket` | 查询点券可用 |
| 725 | `scene.userHandler.checkFilterword` | 敏感词校验 |
| 726 | `scene.userHandler.clientClick` | 上报客户端点击 |
| 729 | `scene.userHandler.criticiseTop1Like` | 给榜首点赞 |
| 737 | `scene.userHandler.saveClientStore` | 保存客户端设置 |

## 背包管理

| code | 路由 | 中文名 |
|---:|---|---|
| 673 | `scene.recordHandler.openPack` | 扩展背包 |
| 465 | `scene.itemHandler.batchSellEquip` | 批量出售装备 |
| 467 | `scene.itemHandler.batchUseItem` | 批量使用道具 |
| 374 | `scene.fashionHandler.renew` | 续期 |
| 291 | `scene.characterHandler.setShowFashion` | 设置时装显示 |

## 仓库转移

| code | 路由 | 中文名 |
|---:|---|---|
| 671 | `scene.recordHandler.bagToSuperWarehouse` | 背包转超级仓库 |
| 672 | `scene.recordHandler.bagToWarehouse` | 背包转仓库 |
| 678 | `scene.recordHandler.warehouseToBag` | 仓库转背包 |
| 676 | `scene.recordHandler.superWarehouseToBag` | 超级仓库转背包 |
| 677 | `scene.recordHandler.syncBagAndWarehouse` | 同步背包与仓库 |

## 道具使用与出售

| code | 路由 | 中文名 |
|---:|---|---|
| 474 | `scene.itemHandler.useItem` | 使用道具 |
| 472 | `scene.itemHandler.sellObject` | 出售道具 |
| 466 | `scene.itemHandler.batchSellRune` | 批量出售符文 |
| 471 | `scene.itemHandler.propExchange` | 道具兑换 |
| 468 | `scene.itemHandler.changeUserName` | 修改用户名 † |

## 邮件

| code | 路由 | 中文名 |
|---:|---|---|
| 532 | `scene.mailHandler.getAllMail` | 拉取邮件 |
| 531 | `scene.mailHandler.changeMailStatus` | 修改邮件状态 |
| 533 | `scene.mailHandler.getAndRemoveMail` | 领取并删除邮件 |

## 频道聊天

| code | 路由 | 中文名 |
|---:|---|---|
| 25 | `league.leagueHandler.chat` | 世界频道聊天 |
| 69 | `room.waitingRoomHandler.chat` | 频道聊天 |

## 私聊

| code | 路由 | 中文名 |
|---:|---|---|
| 724 | `scene.userHandler.chat` | 私聊 |

## 好友与申请

| code | 路由 | 中文名 |
|---:|---|---|
| 774 | `social.socialHandler.getSocialInfo` | 拉取好友列表 |
| 778 | `social.socialHandler.requestAddFriend` | 发起好友申请 |
| 772 | `social.socialHandler.getAddFriendRequestInfo` | 获取好友申请信息 |
| 775 | `social.socialHandler.processAddFriendRequest` | 处理好友申请 |
| 776 | `social.socialHandler.removeAllAddFriendRequest` | 清空好友申请 |
| 777 | `social.socialHandler.removeSocialFriend` | 移除好友 |

## 社交信息与设置

| code | 路由 | 中文名 |
|---:|---|---|
| 773 | `social.socialHandler.getFriendType` | 查询好友关系 |
| 29 | `league.leagueHandler.getLeagueMember` | 拉取联盟成员 |
| 703 | `scene.socialHandler.setBackupName` | 设置备用名 |

## 任务接取与提交

| code | 路由 | 中文名 |
|---:|---|---|
| 650 | `scene.questHandler.acceptQuest` | 接取任务 |
| 654 | `scene.questHandler.getQuestList` | 拉取任务列表 † |
| 652 | `scene.questHandler.commitQuest` | 提交任务 |
| 656 | `scene.questHandler.giveUpQuest` | 放弃任务 |
| 655 | `scene.questHandler.getWantedQuestList` | 拉取悬赏任务列表 |

## 任务进度

| code | 路由 | 中文名 |
|---:|---|---|
| 651 | `scene.questHandler.activeAddQuestProgress` | 推进任务进度 |

## 白龙任务

| code | 路由 | 中文名 |
|---:|---|---|
| 201 | `scene.activityHandler.openWhiteDragonSuper` | 开通白龙至尊任务 |

## 每日任务

| code | 路由 | 中文名 |
|---:|---|---|
| 324 | `scene.dailyTaskHandler.dailyTaskSignIn` | 每日任务签到 |
| 325 | `scene.dailyTaskHandler.getReward` | 领取每日任务奖励 |

## 成就

| code | 路由 | 中文名 |
|---:|---|---|
| 653 | `scene.questHandler.getAchievementReward` | 领取成就奖励 |
| 658 | `scene.rankHandler.getMyAchievementRank` | 查询我的成就排行 |

## 排行榜

| code | 路由 | 中文名 |
|---:|---|---|
| 662 | `scene.rankHandler.getRank` | 拉取排行榜 |
| 657 | `scene.rankHandler.getAllTop1` | 拉取全服榜首 † |

## 职业排行

| code | 路由 | 中文名 |
|---:|---|---|
| 659 | `scene.rankHandler.getMyRank` | 查询我的职业排行 |
| 660 | `scene.rankHandler.getMyRankNew` | 查询新版职业排行 |
| 661 | `scene.rankHandler.getNewRankRewards` | 领取排行奖励 |

## 师徒·拜师与推荐

| code | 路由 | 中文名 |
|---:|---|---|
| 227 | `scene.apprenticeshipHandler.apprentice` | 拜师申请 |
| 232 | `scene.apprenticeshipHandler.getApprenticeRequest` | 拉取拜师申请 |
| 241 | `scene.apprenticeshipHandler.processApprenticeRequest` | 处理拜师申请 |
| 236 | `scene.apprenticeshipHandler.getMasterRecommendList` | 拉取师父推荐列表 |
| 243 | `scene.apprenticeshipHandler.toSystemRecommend` | 系统推荐师父 |

## 师徒·培养与出师

**时序**：授课 → 领BUFF / 礼包 → 出师

| code | 路由 | 中文名 |
|---:|---|---|
| 239 | `scene.apprenticeshipHandler.giveLessons` | 授课 |
| 235 | `scene.apprenticeshipHandler.getBuffer` | 领取师徒BUFF |
| 229 | `scene.apprenticeshipHandler.chushi` | 出师 |
| 233 | `scene.apprenticeshipHandler.getApprenticeshipData` | 拉取师徒信息 |
| 234 | `scene.apprenticeshipHandler.getApprenticeshipSimpleData` | 拉取师徒简要信息 |
| 237 | `scene.apprenticeshipHandler.getPrenticeLevelGift` | 领取徒弟等级礼包 |
| 238 | `scene.apprenticeshipHandler.getTeacherMoneyReward` | 领取师父奖金 |
| 226 | `scene.apprenticeshipHandler.addApprenticeCnt` | 开启收徒位置 |

## 师徒·留言与解约

| code | 路由 | 中文名 |
|---:|---|---|
| 240 | `scene.apprenticeshipHandler.leaveWord` | 发表师徒留言 |
| 230 | `scene.apprenticeshipHandler.deleteLeaveWord` | 删除师徒留言 |
| 242 | `scene.apprenticeshipHandler.setManifesto` | 设置师徒宣言 |
| 228 | `scene.apprenticeshipHandler.changeNotice` | 修改师徒公告 |
| 231 | `scene.apprenticeshipHandler.discardApprenticeship` | 解除师徒关系 |

## 个人名片与互动

| code | 路由 | 中文名 |
|---:|---|---|
| 664 | `scene.rebirthTowerHandler.getHistory` | 查询点赞历史 |
| 728 | `scene.userHandler.criticise` | 点评 |
| 738 | `scene.userHandler.setHideList` | 设置隐藏名单 |

## 二级密码

| code | 路由 | 中文名 |
|---:|---|---|
| 727 | `scene.userHandler.create2ndPwd` | 创建二级密码 |
| 723 | `scene.userHandler.change2ndPwd` | 修改二级密码 |
| 722 | `scene.userHandler.cancelReset2ndPwdCD` | 取消重置二级密码 |
| 736 | `scene.userHandler.reset2ndPwd` | 重置二级密码 |
| 731 | `scene.userHandler.forceReset2ndPwd` | 强制重置二级密码 |

## 举报

| code | 路由 | 中文名 |
|---:|---|---|
| 740 | `scene.userHandler.zmreport` | 举报玩家 |
| 674 | `scene.recordHandler.reportCheat` | 举报外挂 |

## VIP礼包与新手增益

| code | 路由 | 中文名 |
|---:|---|---|
| 393 | `scene.giftHandler.getGift` | 领取VIP礼包 |
| 394 | `scene.giftHandler.getLevelGift` | 领取等级礼包 |
| 395 | `scene.giftHandler.getTongTianBuff` | 领取通天BUFF |
| 392 | `scene.giftHandler.getActReward` | 领取活动礼包 † |

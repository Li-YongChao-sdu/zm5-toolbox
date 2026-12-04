# 路由总表

> 服务端共 **778** 条路由，客户端代码中有调用 **693** 条（89.1%），未实现 85 条。
>
> - `code` = connector 握手 `sys.dict` 下发的协议号，客户端发包只发 code。
> - `†` = 客户端代码里搜不到调用，只有服务端/GM 侧有（= 这部分能力前端还没接）。
> - 「所属功能」链到对应主题文件里的功能条目。
>
> 主题 / 功能索引见 [主页](README.md)。

| code | 路由 | 中文名 | 所属功能 |
|---:|---|---|---|
| 1 | `connector.entryHandler.auth` | 连接鉴权 | [系统与社交 · 连接与鉴权](features/system.md#连接与鉴权) |
| 2 | `connector.entryHandler.entry` | 连接入口 | [系统与社交 · 连接与鉴权](features/system.md#连接与鉴权) |
| 3 | `connector.entryHandler.recordLeave` | 上报离开记录 | [系统与社交 · 连接与鉴权](features/system.md#连接与鉴权) |
| 4 | `connector.roleHandler.activeUser` | 激活用户 | [系统与社交 · 选角与用户信息](features/system.md#选角与用户信息) |
| 5 | `connector.roleHandler.createRecord` | 创建角色记录 | [系统与社交 · 选角与用户信息](features/system.md#选角与用户信息) |
| 6 | `connector.roleHandler.deleteRecord` | 删除角色记录 | [系统与社交 · 选角与用户信息](features/system.md#选角与用户信息) |
| 7 | `connector.roleHandler.getOfflineUserInfo` | 查询离线用户信息 | [系统与社交 · 选角与用户信息](features/system.md#选角与用户信息) |
| 8 | `connector.roleHandler.getUserInfo` | 获取用户信息 | [系统与社交 · 选角与用户信息](features/system.md#选角与用户信息) |
| 9 | `copy.copyHandler.battleExit` | 副本内退出战斗 | [副本与PVE · 副本内实时通道](features/battle.md#副本内实时通道) |
| 10 | `copy.copyHandler.chat` | 副本内聊天 | [副本与PVE · 副本内实时通道](features/battle.md#副本内实时通道) |
| 11 | `copy.copyHandler.enter` | 副本内进入 | [副本与PVE · 副本内实时通道](features/battle.md#副本内实时通道) |
| 12 | `copy.copyHandler.keyOperation` | 副本内按键同步 | [副本与PVE · 副本内实时通道](features/battle.md#副本内实时通道) |
| 13 | `copy.copyHandler.loadComplete` | 副本内加载完成 | [副本与PVE · 副本内实时通道](features/battle.md#副本内实时通道) |
| 14 | `copy.copyHandler.ping` | 副本内心跳 | [副本与PVE · 副本内实时通道](features/battle.md#副本内实时通道) |
| 15 | `copy.copyHandler.testNetwork` | 副本内网络测试 | [副本与PVE · 副本内实时通道](features/battle.md#副本内实时通道) |
| 16 | `copyReport.copyReportHandler.getReport` | 拉取战报 | [联盟 · 联盟战·战报与排行](features/union.md#联盟战战报与排行) |
| 17 | `garden.gardenLog.getLog` | 拉取药园日志 | [活动与休闲 · 药园·好友与防护](features/activity.md#药园好友与防护) |
| 18 | `gate.gateHandler.queryEntry` | 查询入口 | [系统与社交 · 连接与鉴权](features/system.md#连接与鉴权) |
| 19 | `league.leagueHandler.addLeagueWarChat` | 联盟战发送聊天 | [联盟 · 联盟战·聊天](features/union.md#联盟战聊天) |
| 20 | `league.leagueHandler.applyLeagueWar` | 联盟战报名 | [联盟 · 联盟战·报名与开战](features/union.md#联盟战报名与开战) |
| 21 | `league.leagueHandler.brocastFireworks` | 联盟放烟花 | [联盟 · 联盟福利](features/union.md#联盟福利) |
| 22 | `league.leagueHandler.campaignLeagueWar` | 发起联盟战开战 | [联盟 · 联盟战·报名与开战](features/union.md#联盟战报名与开战) |
| 23 | `league.leagueHandler.challengeBoss` | 挑战联盟BOSS | [联盟 · 联盟BOSS·挑战](features/union.md#联盟boss挑战) |
| 24 | `league.leagueHandler.changeAnnouncement` | 设置联盟公告 | [联盟 · 联盟设置](features/union.md#联盟设置) |
| 25 | `league.leagueHandler.chat` | 世界频道聊天 | [系统与社交 · 频道聊天](features/system.md#频道聊天) |
| 26 | `league.leagueHandler.delLeagueWarChat` | 删除联盟战聊天 † | [联盟 · 联盟战·聊天](features/union.md#联盟战聊天) |
| 27 | `league.leagueHandler.exitLeagueWarChatRoom` | 退出联盟战聊天室 | [联盟 · 联盟战·聊天](features/union.md#联盟战聊天) |
| 28 | `league.leagueHandler.getLeagueInfo` | 拉取联盟信息 | [联盟 · 联盟浏览与搜索](features/union.md#联盟浏览与搜索) |
| 29 | `league.leagueHandler.getLeagueMember` | 拉取联盟成员 | [系统与社交 · 社交信息与设置](features/system.md#社交信息与设置) |
| 30 | `league.leagueHandler.getLeagueWarCampInfo` | 拉取联盟战阵营信息 † | [联盟 · 联盟战·阵营与建筑](features/union.md#联盟战阵营与建筑) |
| 31 | `league.leagueHandler.getLeagueWarChat` | 拉取联盟战聊天记录 | [联盟 · 联盟战·聊天](features/union.md#联盟战聊天) |
| 32 | `league.leagueHandler.getLeagueWarehouse` | 拉取联盟仓库 | [联盟 · 联盟仓库](features/union.md#联盟仓库) |
| 33 | `league.leagueHandler.searchLeague` | 搜索联盟 | [联盟 · 联盟浏览与搜索](features/union.md#联盟浏览与搜索) |
| 34 | `league.leagueHandler.setJobBuyItemLimit` | 设置职位购买限额 | [联盟 · 联盟成员管理](features/union.md#联盟成员管理) |
| 35 | `league.leagueHandler.voteLeagueWar` | 联盟战阵营投票 | [联盟 · 联盟战·报名与开战](features/union.md#联盟战报名与开战) |
| 36 | `leagueWar.leagueWarHandler.atkSmallFort` | 攻打小堡垒 | [联盟 · 联盟战·攻防战斗](features/union.md#联盟战攻防战斗) |
| 37 | `leagueWar.leagueWarHandler.delMaxScoreInFort` | 清除堡垒最高分记录 | [联盟 · 联盟战·攻防战斗](features/union.md#联盟战攻防战斗) |
| 38 | `leagueWar.leagueWarHandler.endAtkSmallFort` | 小堡垒战斗结束 | [联盟 · 联盟战·攻防战斗](features/union.md#联盟战攻防战斗) |
| 39 | `leagueWar.leagueWarHandler.endLeagueWarExplore` | 联盟战探索结束 | [联盟 · 联盟战·攻防战斗](features/union.md#联盟战攻防战斗) |
| 40 | `leagueWar.leagueWarHandler.exploreLeagueWar` | 发起联盟战探索 | [联盟 · 联盟战·攻防战斗](features/union.md#联盟战攻防战斗) |
| 41 | `leagueWar.leagueWarHandler.getCampVoteInfo` | 拉取阵营投票信息 | [联盟 · 联盟战·报名与开战](features/union.md#联盟战报名与开战) |
| 42 | `leagueWar.leagueWarHandler.getLeagueWarCampInfo` | 拉取联盟战阵营信息 | [联盟 · 联盟战·阵营与建筑](features/union.md#联盟战阵营与建筑) |
| 43 | `leagueWar.leagueWarHandler.getLeagueWarCampRank` | 拉取联盟战阵营排行 | [联盟 · 联盟战·阵营与建筑](features/union.md#联盟战阵营与建筑) |
| 44 | `leagueWar.leagueWarHandler.getLeagueWarFortInfo` | 拉取堡垒信息 | [联盟 · 联盟战·攻防战斗](features/union.md#联盟战攻防战斗) |
| 45 | `leagueWar.leagueWarHandler.getLeagueWarReports` | 拉取联盟战战报列表 | [联盟 · 联盟战·战报与排行](features/union.md#联盟战战报与排行) |
| 46 | `leagueWar.leagueWarHandler.getLeagueWarUserRank` | 拉取联盟战个人排行 | [联盟 · 联盟战·战报与排行](features/union.md#联盟战战报与排行) |
| 47 | `leagueWar.leagueWarHandler.setLeagueWarBuildInfo` | 设置联盟战建筑 | [联盟 · 联盟战·阵营与建筑](features/union.md#联盟战阵营与建筑) |
| 48 | `leagueWar.leagueWarHandler.setLeagueWarStaff` | 任命联盟战职务 | [联盟 · 联盟战·阵营与建筑](features/union.md#联盟战阵营与建筑) |
| 49 | `map.mainLandHandler.broadcast` | 主城广播 † | [系统与社交 · 场景进出与移动](features/system.md#场景进出与移动) |
| 50 | `map.mainLandHandler.doRequestPK` | 主城发起PK | [系统与社交 · 主城发起PK](features/system.md#主城发起pk) |
| 51 | `map.mainLandHandler.doRequestPetPK` | 主城发起宠物PK | [系统与社交 · 主城发起PK](features/system.md#主城发起pk) |
| 52 | `map.mainLandHandler.enter` | 进入主城 | [系统与社交 · 场景进出与移动](features/system.md#场景进出与移动) |
| 53 | `map.mainLandHandler.exit` | 退出主城 | [系统与社交 · 场景进出与移动](features/system.md#场景进出与移动) |
| 54 | `map.mainLandHandler.getMapStatus` | 拉取主城状态 | [系统与社交 · 场景进出与移动](features/system.md#场景进出与移动) |
| 55 | `map.mainLandHandler.move` | 主城移动 | [系统与社交 · 场景进出与移动](features/system.md#场景进出与移动) |
| 56 | `map.mainLandHandler.requestPK` | 主城请求PK | [系统与社交 · 主城发起PK](features/system.md#主城发起pk) |
| 57 | `map.mainLandHandler.requestPetPK` | 主城请求宠物PK | [系统与社交 · 主城发起PK](features/system.md#主城发起pk) |
| 58 | `map.mainLandHandler.rideHorse` | 骑乘切换 | [系统与社交 · 场景进出与移动](features/system.md#场景进出与移动) |
| 59 | `petMate.petMateHandler.getMateData` | 获取配对信息 | [宠物与坐骑 · 宠物繁殖](features/pet.md#宠物繁殖) |
| 60 | `room.petPvpRoomHandler.delPetPvpCard` | 删除宠物PVP卡组 | [宠物与坐骑 · 宠物PVP房间](features/pet.md#宠物pvp房间) |
| 61 | `room.petPvpRoomHandler.loadingEnd` | PVP房间加载完成 | [宠物与坐骑 · 宠物PVP房间](features/pet.md#宠物pvp房间) |
| 62 | `room.petPvpRoomHandler.setBtlResult` | 上报PVP战斗结果 | [宠物与坐骑 · 宠物PVP房间](features/pet.md#宠物pvp房间) |
| 63 | `room.petPvpRoomHandler.setPetPvpTianFu` | 设置PVP天赋 † | [宠物与坐骑 · 宠物PVP房间](features/pet.md#宠物pvp房间) |
| 64 | `room.petPvpRoomHandler.setPetPvpWaitFuLu` | 设置PVP等待福禄 | [宠物与坐骑 · 宠物PVP房间](features/pet.md#宠物pvp房间) |
| 65 | `room.petPvpRoomHandler.setPetPvpWaitPet` | 设置PVP等待宠物 | [宠物与坐骑 · 宠物PVP房间](features/pet.md#宠物pvp房间) |
| 66 | `room.waitingRoomHandler.broadcastMessagePingTime` | 房间广播心跳 | [副本与PVE · 等待房间·准备与同步](features/battle.md#等待房间准备与同步) |
| 67 | `room.waitingRoomHandler.changePlayerStatus` | 房间玩家状态变更 | [副本与PVE · 等待房间·准备与同步](features/battle.md#等待房间准备与同步) |
| 68 | `room.waitingRoomHandler.changeSeat` | 房间换座 | [副本与PVE · 等待房间·准备与同步](features/battle.md#等待房间准备与同步) |
| 69 | `room.waitingRoomHandler.chat` | 频道聊天 | [系统与社交 · 频道聊天](features/system.md#频道聊天) |
| 70 | `room.waitingRoomHandler.createWaitingRoom` | 创建等待房间 | [副本与PVE · 等待房间·进出](features/battle.md#等待房间进出) |
| 71 | `room.waitingRoomHandler.exitWaitingRoom` | 退出等待房间 | [副本与PVE · 等待房间·进出](features/battle.md#等待房间进出) |
| 72 | `room.waitingRoomHandler.getAutoJoinWaitingRoom` | 自动加入房间 | [副本与PVE · 等待房间·进出](features/battle.md#等待房间进出) |
| 73 | `room.waitingRoomHandler.getWaitingRoomList` | 拉取房间列表 | [副本与PVE · 等待房间·进出](features/battle.md#等待房间进出) |
| 74 | `room.waitingRoomHandler.inviteJoinWaitingRoom` | 邀请加入房间 † | [副本与PVE · 等待房间·进出](features/battle.md#等待房间进出) |
| 75 | `room.waitingRoomHandler.joinWaitingRoom` | 加入等待房间 | [副本与PVE · 等待房间·进出](features/battle.md#等待房间进出) |
| 76 | `room.waitingRoomHandler.kickOutWaitingRoom` | 踢出房间成员 | [副本与PVE · 等待房间·进出](features/battle.md#等待房间进出) |
| 77 | `room.waitingRoomHandler.loadingProgress` | 房间加载进度 | [副本与PVE · 等待房间·准备与同步](features/battle.md#等待房间准备与同步) |
| 78 | `room.waitingRoomHandler.ping` | 房间心跳 | [副本与PVE · 等待房间·准备与同步](features/battle.md#等待房间准备与同步) |
| 79 | `room.waitingRoomHandler.prepareCreateOnlineCopy` | 组队副本预创建 | [副本与PVE · 等待房间·准备与同步](features/battle.md#等待房间准备与同步) |
| 80 | `room.waitingRoomHandler.seekRoom` | 搜索房间 | [副本与PVE · 组队与房间匹配](features/battle.md#组队与房间匹配) |
| 81 | `room.waitingRoomHandler.setForWaitingRoom` | 设置等待房间 | [副本与PVE · 组队与房间匹配](features/battle.md#组队与房间匹配) |
| 82 | `room.waitingRoomHandler.setPasswordForWaitingRoom` | 设置房间密码 | [副本与PVE · 组队与房间匹配](features/battle.md#组队与房间匹配) |
| 83 | `room.waitingRoomHandler.swapSeat` | 房间换座 | [副本与PVE · 等待房间·准备与同步](features/battle.md#等待房间准备与同步) |
| 84 | `scene.activityHandler.activeDouble11Dog` | 激活双11抽奖 | [活动与休闲 · 双11抽奖(2018)](features/activity.md#双11抽奖2018) |
| 85 | `scene.activityHandler.beginAnswerTeach` | 开始教师节答题 | [活动与休闲 · 教师节答题](features/activity.md#教师节答题) |
| 86 | `scene.activityHandler.beginAnswerTeachWithTicket` | 点券开始教师节答题 | [活动与休闲 · 教师节答题](features/activity.md#教师节答题) |
| 87 | `scene.activityHandler.beginClimbHigh` | 开始登高 | [活动与休闲 · 重阳登高](features/activity.md#重阳登高) |
| 88 | `scene.activityHandler.beginClimbHighWithTicket` | 点券开始登高 | [活动与休闲 · 重阳登高](features/activity.md#重阳登高) |
| 89 | `scene.activityHandler.beginDragonBoat` | 开始赛龙舟 | [活动与休闲 · 端午赛龙舟](features/activity.md#端午赛龙舟) |
| 90 | `scene.activityHandler.beginDragonBoatWithTicket` | 点券开始赛龙舟 | [活动与休闲 · 端午赛龙舟](features/activity.md#端午赛龙舟) |
| 91 | `scene.activityHandler.beginJump` | 开始跳一跳 | [活动与休闲 · 七夕跳一跳](features/activity.md#七夕跳一跳) |
| 92 | `scene.activityHandler.beginJumpWithTicket` | 点券开始跳一跳 | [活动与休闲 · 七夕跳一跳](features/activity.md#七夕跳一跳) |
| 93 | `scene.activityHandler.beginKillPest` | 开始除害 | [活动与休闲 · 五一除害](features/activity.md#五一除害) |
| 94 | `scene.activityHandler.beginKillPestWithTicket` | 点券开始除害 | [活动与休闲 · 五一除害](features/activity.md#五一除害) |
| 95 | `scene.activityHandler.beginPuzzle` | 开始中秋拼图 | [活动与休闲 · 中秋拼图](features/activity.md#中秋拼图) |
| 96 | `scene.activityHandler.beginRelicTreasure` | 开始遗迹寻宝 | [活动与休闲 · 遗迹寻宝](features/activity.md#遗迹寻宝) |
| 97 | `scene.activityHandler.bisectDouble11Reward` | 拆分双11奖励 | [活动与休闲 · 双11抽奖(2018)](features/activity.md#双11抽奖2018) |
| 98 | `scene.activityHandler.buyDemonTowerCnt` | 购买镇妖塔次数(时光船) | [活动与休闲 · 时光船](features/activity.md#时光船) |
| 99 | `scene.activityHandler.buyDungeonTreasureCnt` | 购买关卡宝箱次数(时光船) | [活动与休闲 · 时光船](features/activity.md#时光船) |
| 100 | `scene.activityHandler.buyGrowthChallenge` | 购买成长挑战 | [活动与休闲 · 成长挑战](features/activity.md#成长挑战) |
| 101 | `scene.activityHandler.buyHolidayMoney` | 购买节日奖金 | [活动与休闲 · 节日福利](features/activity.md#节日福利) |
| 102 | `scene.activityHandler.buyHolidayWelfare` | 购买节日福利 | [活动与休闲 · 节日福利](features/activity.md#节日福利) |
| 103 | `scene.activityHandler.buyLandformChallengeCnt` | 购买关卡挑战次数(时光船) | [活动与休闲 · 时光船](features/activity.md#时光船) |
| 104 | `scene.activityHandler.buyValentineDayCode` | 购买情人节兑换码 | [活动与休闲 · 情人节](features/activity.md#情人节) |
| 105 | `scene.activityHandler.calendarAheadSignIn` | 提前签到 | [活动与休闲 · 每日日历签到](features/activity.md#每日日历签到) |
| 106 | `scene.activityHandler.calendarReSignIn` | 日历补签 | [活动与休闲 · 每日日历签到](features/activity.md#每日日历签到) |
| 107 | `scene.activityHandler.calendarSignIn` | 日历签到 | [活动与休闲 · 每日日历签到](features/activity.md#每日日历签到) |
| 108 | `scene.activityHandler.checkCDKeyIsUsed` | 校验兑换码是否已使用 | [活动与休闲 · 活动通用奖励](features/activity.md#活动通用奖励) |
| 109 | `scene.activityHandler.cloudLadder` | 云梯挑战 | [活动与休闲 · 云梯](features/activity.md#云梯) |
| 110 | `scene.activityHandler.cloudLadderWithTicket` | 点券云梯挑战 | [活动与休闲 · 云梯](features/activity.md#云梯) |
| 111 | `scene.activityHandler.copyBuyCountByEnergy` | 体力购买副本次数 | [活动与休闲 · 时光船](features/activity.md#时光船) |
| 112 | `scene.activityHandler.double11Code2Dog` | 兑换码换抽奖券 | [活动与休闲 · 双11抽奖(2018)](features/activity.md#双11抽奖2018) |
| 113 | `scene.activityHandler.double11Dog2Code` | 抽奖券换兑换码 | [活动与休闲 · 双11抽奖(2018)](features/activity.md#双11抽奖2018) |
| 114 | `scene.activityHandler.double11Lottery` | 双11抽奖 | [活动与休闲 · 双11抽奖(2018)](features/activity.md#双11抽奖2018) |
| 115 | `scene.activityHandler.drawRechagreDay` | 领取充值日返 | [商店与充值 · 充值与返利](features/shop.md#充值与返利) |
| 116 | `scene.activityHandler.endAnswerTeach` | 结束教师节答题 | [活动与休闲 · 教师节答题](features/activity.md#教师节答题) |
| 117 | `scene.activityHandler.endClimbHigh` | 结束登高 | [活动与休闲 · 重阳登高](features/activity.md#重阳登高) |
| 118 | `scene.activityHandler.endDragonBoat` | 结束赛龙舟 | [活动与休闲 · 端午赛龙舟](features/activity.md#端午赛龙舟) |
| 119 | `scene.activityHandler.endJump` | 结束跳一跳 | [活动与休闲 · 七夕跳一跳](features/activity.md#七夕跳一跳) |
| 120 | `scene.activityHandler.endKillPest` | 结束除害 | [活动与休闲 · 五一除害](features/activity.md#五一除害) |
| 121 | `scene.activityHandler.endPuzzle` | 结束中秋拼图 | [活动与休闲 · 中秋拼图](features/activity.md#中秋拼图) |
| 122 | `scene.activityHandler.endRelicTreasure` | 结束遗迹寻宝 | [活动与休闲 · 遗迹寻宝](features/activity.md#遗迹寻宝) |
| 123 | `scene.activityHandler.getActFreeGift` | 领取免费成长礼包 | [活动与休闲 · 快速成长礼包](features/activity.md#快速成长礼包) |
| 124 | `scene.activityHandler.getActivityReward` | 领取活动奖励 | [活动与休闲 · 活动通用奖励](features/activity.md#活动通用奖励) |
| 125 | `scene.activityHandler.getAllMyInvite` | 拉取我的邀请列表 | [活动与休闲 · 回归积分与邀请](features/activity.md#回归积分与邀请) |
| 126 | `scene.activityHandler.getAllStoveFirstUser` | 拉取炼丹排行榜 | [活动与休闲 · 丹方炼制](features/activity.md#丹方炼制) |
| 127 | `scene.activityHandler.getAprilFoolInfo` | 拉取愚人节信息 | [活动与休闲 · 愚人节](features/activity.md#愚人节) |
| 128 | `scene.activityHandler.getAprilFoolReward` | 领取愚人节奖励 | [活动与休闲 · 愚人节](features/activity.md#愚人节) |
| 129 | `scene.activityHandler.getArgotReward` | 领取神秘暗号奖励 | [活动与休闲 · 活动通用奖励](features/activity.md#活动通用奖励) |
| 130 | `scene.activityHandler.getCakeReward` | 领取做饼奖励 | [活动与休闲 · 做月饼](features/activity.md#做月饼) |
| 131 | `scene.activityHandler.getCalendarSignInAccumulativeReward` | 领取签到累计奖励 | [活动与休闲 · 每日日历签到](features/activity.md#每日日历签到) |
| 132 | `scene.activityHandler.getCampAgainstCampHeat` | 查询阵营热度 | [PVP与竞技 · 阵营对抗](features/pvp.md#阵营对抗) |
| 133 | `scene.activityHandler.getCampAgainstLevelReward` | 领取阵营等级奖励 | [PVP与竞技 · 阵营对抗](features/pvp.md#阵营对抗) |
| 134 | `scene.activityHandler.getCampAgainstReward` | 领取阵营胜负奖励 | [PVP与竞技 · 阵营对抗](features/pvp.md#阵营对抗) |
| 135 | `scene.activityHandler.getClimbHighRank` | 拉取登高排行 | [活动与休闲 · 重阳登高](features/activity.md#重阳登高) |
| 136 | `scene.activityHandler.getCloudLadderReward` | 领取云梯奖励 | [活动与休闲 · 云梯](features/activity.md#云梯) |
| 137 | `scene.activityHandler.getConsumeGift` | 领取消费礼包 | [商店与充值 · 充值与返利](features/shop.md#充值与返利) |
| 138 | `scene.activityHandler.getDouble11Data` | 拉取双11数据 | [活动与休闲 · 双11活动数据](features/activity.md#双11活动数据) |
| 139 | `scene.activityHandler.getDouble11LoadingReward` | 领取双11登录奖励 | [活动与休闲 · 双11活动](features/activity.md#双11活动) |
| 140 | `scene.activityHandler.getDragonData` | 拉取龙舟数据 | [活动与休闲 · 端午赛龙舟](features/activity.md#端午赛龙舟) |
| 141 | `scene.activityHandler.getDragonReward` | 领取龙舟奖励 | [活动与休闲 · 端午赛龙舟](features/activity.md#端午赛龙舟) |
| 142 | `scene.activityHandler.getEliminateActRank` | 拉取消除赛排行 | [活动与休闲 · 三打白骨精](features/activity.md#三打白骨精) |
| 143 | `scene.activityHandler.getEliminateReward` | 领取消除赛奖励 | [活动与休闲 · 三打白骨精](features/activity.md#三打白骨精) |
| 144 | `scene.activityHandler.getExtraActivityReward` | 领取额外活动奖励 | [活动与休闲 · 登录奖励](features/activity.md#登录奖励) |
| 145 | `scene.activityHandler.getGmCheerReward` | 领取助威奖励 | [活动与休闲 · 助威GM](features/activity.md#助威gm) |
| 146 | `scene.activityHandler.getGreetCard2Buff` | 领取贺卡BUFF(2) | [活动与休闲 · 贺卡BUFF](features/activity.md#贺卡buff) |
| 147 | `scene.activityHandler.getGreetCardBuff` | 领取贺卡BUFF | [活动与休闲 · 贺卡BUFF](features/activity.md#贺卡buff) |
| 148 | `scene.activityHandler.getGrowthChallenge` | 领取成长挑战奖励 | [活动与休闲 · 成长挑战](features/activity.md#成长挑战) |
| 149 | `scene.activityHandler.getHolidayWelfare` | 领取节日福利 | [活动与休闲 · 节日福利](features/activity.md#节日福利) |
| 150 | `scene.activityHandler.getInviteReward` | 领取邀请奖励 | [活动与休闲 · 回归积分与邀请](features/activity.md#回归积分与邀请) |
| 151 | `scene.activityHandler.getKillPestRank` | 拉取除害排行 | [活动与休闲 · 五一除害](features/activity.md#五一除害) |
| 152 | `scene.activityHandler.getKillPestRankReward` | 领取除害排行奖励 | [活动与休闲 · 五一除害](features/activity.md#五一除害) |
| 153 | `scene.activityHandler.getLandingReward` | 领取登录奖励 | [活动与休闲 · 登录奖励](features/activity.md#登录奖励) |
| 154 | `scene.activityHandler.getLandingRewardOther` | 补领登录奖励 | [活动与休闲 · 登录奖励](features/activity.md#登录奖励) |
| 155 | `scene.activityHandler.getLandingRewardOtherUser` | 领取他人登录奖励 | [活动与休闲 · 登录奖励](features/activity.md#登录奖励) |
| 156 | `scene.activityHandler.getLandingRewardOtherUser_ticket` | 点券领取他人登录奖励 | [活动与休闲 · 登录奖励](features/activity.md#登录奖励) |
| 157 | `scene.activityHandler.getLandingRewardOther_ticket` | 点券补领登录奖励 | [活动与休闲 · 登录奖励](features/activity.md#登录奖励) |
| 158 | `scene.activityHandler.getMidBoCakeLog` | 拉取博饼日志 | [活动与休闲 · 中秋博饼](features/activity.md#中秋博饼) |
| 159 | `scene.activityHandler.getMonthCardReward` | 领取月卡奖励 | [商店与充值 · 月卡](features/shop.md#月卡) |
| 160 | `scene.activityHandler.getMyClimbHighRank` | 拉取我的登高排行 | [活动与休闲 · 重阳登高](features/activity.md#重阳登高) |
| 161 | `scene.activityHandler.getMyRankEliminate` | 拉取我的消除排行 | [活动与休闲 · 三打白骨精](features/activity.md#三打白骨精) |
| 162 | `scene.activityHandler.getNPCCheerData` | 拉取NPC助威数据 | [活动与休闲 · 助威GM](features/activity.md#助威gm) |
| 163 | `scene.activityHandler.getNationDayAccumulativeReward` | 领取国庆累登奖励 | [活动与休闲 · 国庆签到](features/activity.md#国庆签到) |
| 164 | `scene.activityHandler.getNationalDaySignInInfo` | 拉取国庆签到信息 | [活动与休闲 · 国庆签到](features/activity.md#国庆签到) |
| 165 | `scene.activityHandler.getOldPlayerLandingReward` | 领取回归登录奖励 | [活动与休闲 · 老玩家回归](features/activity.md#老玩家回归) |
| 166 | `scene.activityHandler.getOldPlayerReturnReward` | 领取回归奖励 | [活动与休闲 · 老玩家回归](features/activity.md#老玩家回归) |
| 167 | `scene.activityHandler.getRechargeActivityReward` | 领取充值活动奖励 | [活动与休闲 · 充值活动奖励](features/activity.md#充值活动奖励) |
| 168 | `scene.activityHandler.getRechargeLandingReward` | 领取充值每日奖励 | [活动与休闲 · 充值活动奖励](features/activity.md#充值活动奖励) |
| 169 | `scene.activityHandler.getRedPacketReward` | 领取红包奖励 | [活动与休闲 · 红包](features/activity.md#红包) |
| 170 | `scene.activityHandler.getResetActivityReward` | 领取重置活动奖励 | [活动与休闲 · 活动通用奖励](features/activity.md#活动通用奖励) |
| 171 | `scene.activityHandler.getReturnPointReward` | 领取回归积分奖励 | [活动与休闲 · 回归积分与邀请](features/activity.md#回归积分与邀请) |
| 172 | `scene.activityHandler.getSigninMonthDayReward` | 领取月度签到日奖励 | [活动与休闲 · 月度签到](features/activity.md#月度签到) |
| 173 | `scene.activityHandler.getSigninMonthTotalReward` | 领取月度签到总奖励 | [活动与休闲 · 月度签到](features/activity.md#月度签到) |
| 174 | `scene.activityHandler.getSmallRechargeReward` | 领取小额充值奖励 | [商店与充值 · 充值与返利](features/shop.md#充值与返利) |
| 175 | `scene.activityHandler.getStove` | 拉取炼丹信息 | [活动与休闲 · 丹方炼制](features/activity.md#丹方炼制) |
| 176 | `scene.activityHandler.getSummerLoginReward` | 领取夏日登录奖励 | [活动与休闲 · 夏日15天登录](features/activity.md#夏日15天登录) |
| 177 | `scene.activityHandler.getSummerLoginRewards` | 批量领取夏日登录奖励 | [活动与休闲 · 夏日15天登录](features/activity.md#夏日15天登录) |
| 178 | `scene.activityHandler.getTimeGift` | 领取时光礼包 | [活动与休闲 · 时光船](features/activity.md#时光船) |
| 179 | `scene.activityHandler.getTreePlantingData` | 拉取种树数据 | [活动与休闲 · 植树节](features/activity.md#植树节) |
| 180 | `scene.activityHandler.getTreePlantingData_other` | 拉取好友种树数据 † | [活动与休闲 · 好友种树数据](features/activity.md#好友种树数据) |
| 181 | `scene.activityHandler.getTreePlantingReward` | 领取种树奖励 | [活动与休闲 · 植树节](features/activity.md#植树节) |
| 182 | `scene.activityHandler.getValentineDayActiveCode` | 获取情人节激活码 | [活动与休闲 · 情人节](features/activity.md#情人节) |
| 183 | `scene.activityHandler.getValentineDayDailyReward` | 领取情人节每日奖励 | [活动与休闲 · 情人节](features/activity.md#情人节) |
| 184 | `scene.activityHandler.getValentineDayLandingReward` | 领取情人节登录奖励 | [活动与休闲 · 情人节](features/activity.md#情人节) |
| 185 | `scene.activityHandler.getWelfare` | 领取活动福利 | [活动与休闲 · 愚人节](features/activity.md#愚人节) |
| 186 | `scene.activityHandler.getWishPoolInfo` | 拉取许愿池信息 | [活动与休闲 · 许愿池](features/activity.md#许愿池) |
| 187 | `scene.activityHandler.getWishReward` | 领取许愿奖励 | [活动与休闲 · 许愿池](features/activity.md#许愿池) |
| 188 | `scene.activityHandler.getWorksMoneyReward` | 领取劳动奖金 | [活动与休闲 · 五一除害](features/activity.md#五一除害) |
| 189 | `scene.activityHandler.getYUanxiaoReward` | 领取元宵奖励 | [活动与休闲 · 元宵灯谜](features/activity.md#元宵灯谜) |
| 190 | `scene.activityHandler.getYearReward` | 领取周年奖励 | [活动与休闲 · 周年庆](features/activity.md#周年庆) |
| 191 | `scene.activityHandler.getYuanxiaoQuest` | 拉取元宵灯谜 | [活动与休闲 · 元宵灯谜](features/activity.md#元宵灯谜) |
| 192 | `scene.activityHandler.gmCheer` | 免费助威 | [活动与休闲 · 助威GM](features/activity.md#助威gm) |
| 193 | `scene.activityHandler.gmCheerWithTicket` | 点券助威 | [活动与休闲 · 助威GM](features/activity.md#助威gm) |
| 194 | `scene.activityHandler.makeCake` | 制作月饼 | [活动与休闲 · 做月饼](features/activity.md#做月饼) |
| 195 | `scene.activityHandler.midBoCake` | 中秋博饼 | [活动与休闲 · 中秋博饼](features/activity.md#中秋博饼) |
| 196 | `scene.activityHandler.nationalDayReSignIn` | 国庆补签 | [活动与休闲 · 国庆签到](features/activity.md#国庆签到) |
| 197 | `scene.activityHandler.nationalDaySignIn` | 国庆签到 | [活动与休闲 · 国庆签到](features/activity.md#国庆签到) |
| 198 | `scene.activityHandler.oldRecordInvite` | 老玩家邀请领奖 | [活动与休闲 · 回归积分与邀请](features/activity.md#回归积分与邀请) |
| 199 | `scene.activityHandler.openSigninMonthZhizun` | 开通至尊月签 | [活动与休闲 · 月度签到](features/activity.md#月度签到) |
| 200 | `scene.activityHandler.openSummerHighLvLogin` | 开通高级登录奖励 | [活动与休闲 · 夏日15天登录](features/activity.md#夏日15天登录) |
| 201 | `scene.activityHandler.openWhiteDragonSuper` | 开通白龙至尊任务 | [系统与社交 · 白龙任务](features/system.md#白龙任务) |
| 202 | `scene.activityHandler.refreshValentineDayCodeStatus` | 刷新情人节兑换码状态 | [活动与休闲 · 情人节](features/activity.md#情人节) |
| 203 | `scene.activityHandler.removeInvitee` | 移除被邀请人 | [活动与休闲 · 回归积分与邀请](features/activity.md#回归积分与邀请) |
| 204 | `scene.activityHandler.resigninMonthDayReward` | 月度补签 | [活动与休闲 · 月度签到](features/activity.md#月度签到) |
| 205 | `scene.activityHandler.restAprilFoolInfo` | 重置愚人节信息 | [活动与休闲 · 愚人节](features/activity.md#愚人节) |
| 206 | `scene.activityHandler.selectCampAgainstCamp` | 选择阵营 | [PVP与竞技 · 阵营对抗](features/pvp.md#阵营对抗) |
| 207 | `scene.activityHandler.setActivityClose` | 关闭活动 | [活动与休闲 · 活动通用奖励](features/activity.md#活动通用奖励) |
| 208 | `scene.activityHandler.startEliminate` | 开始消除赛 | [活动与休闲 · 三打白骨精](features/activity.md#三打白骨精) |
| 209 | `scene.activityHandler.stoveRefine` | 炼制丹方 | [活动与休闲 · 丹方炼制](features/activity.md#丹方炼制) |
| 210 | `scene.activityHandler.stoveRefineCancelCD` | 取消炼制冷却 | [活动与休闲 · 丹方炼制](features/activity.md#丹方炼制) |
| 211 | `scene.activityHandler.stoveRefine_ticket` | 点券炼制丹方 | [活动与休闲 · 丹方炼制](features/activity.md#丹方炼制) |
| 212 | `scene.activityHandler.stoveUpgrade` | 升级炼丹炉 | [活动与休闲 · 丹方炼制](features/activity.md#丹方炼制) |
| 213 | `scene.activityHandler.treePlantingExpLog` | 拉取种树日志 | [活动与休闲 · 植树节](features/activity.md#植树节) |
| 214 | `scene.activityHandler.treePlantingGameBegin` | 开始种树小游戏 | [活动与休闲 · 植树节](features/activity.md#植树节) |
| 215 | `scene.activityHandler.treePlantingGameEnd` | 结束种树小游戏 | [活动与休闲 · 植树节](features/activity.md#植树节) |
| 216 | `scene.activityHandler.treePlantingSowing` | 播种(种树) | [活动与休闲 · 植树节](features/activity.md#植树节) |
| 217 | `scene.activityHandler.treePlantingWater_other` | 给好友浇水 | [活动与休闲 · 植树节](features/activity.md#植树节) |
| 218 | `scene.activityHandler.treePlantingWater_self` | 给自己浇水 | [活动与休闲 · 植树节](features/activity.md#植树节) |
| 219 | `scene.activityHandler.turnCampAgainst` | 阵营对抗轮换 | [PVP与竞技 · 阵营对抗](features/pvp.md#阵营对抗) |
| 220 | `scene.activityHandler.upgradeGreetCard` | 升级贺卡 | [活动与休闲 · 贺卡](features/activity.md#贺卡) |
| 221 | `scene.activityHandler.useBallEliminate` | 使用消除道具 | [活动与休闲 · 三打白骨精](features/activity.md#三打白骨精) |
| 222 | `scene.activityHandler.useRechargePoint` | 使用充值积分 | [商店与充值 · 充值与返利](features/shop.md#充值与返利) |
| 223 | `scene.activityHandler.useValentineDayCode` | 使用情人节兑换码 | [活动与休闲 · 情人节](features/activity.md#情人节) |
| 224 | `scene.activityHandler.wish` | 许愿 | [活动与休闲 · 许愿池](features/activity.md#许愿池) |
| 225 | `scene.activityHandler.yuanxiaoAnswer` | 元宵灯谜作答 | [活动与休闲 · 元宵灯谜](features/activity.md#元宵灯谜) |
| 226 | `scene.apprenticeshipHandler.addApprenticeCnt` | 开启收徒位置 | [系统与社交 · 师徒·培养与出师](features/system.md#师徒培养与出师) |
| 227 | `scene.apprenticeshipHandler.apprentice` | 拜师申请 | [系统与社交 · 师徒·拜师与推荐](features/system.md#师徒拜师与推荐) |
| 228 | `scene.apprenticeshipHandler.changeNotice` | 修改师徒公告 | [系统与社交 · 师徒·留言与解约](features/system.md#师徒留言与解约) |
| 229 | `scene.apprenticeshipHandler.chushi` | 出师 | [系统与社交 · 师徒·培养与出师](features/system.md#师徒培养与出师) |
| 230 | `scene.apprenticeshipHandler.deleteLeaveWord` | 删除师徒留言 | [系统与社交 · 师徒·留言与解约](features/system.md#师徒留言与解约) |
| 231 | `scene.apprenticeshipHandler.discardApprenticeship` | 解除师徒关系 | [系统与社交 · 师徒·留言与解约](features/system.md#师徒留言与解约) |
| 232 | `scene.apprenticeshipHandler.getApprenticeRequest` | 拉取拜师申请 | [系统与社交 · 师徒·拜师与推荐](features/system.md#师徒拜师与推荐) |
| 233 | `scene.apprenticeshipHandler.getApprenticeshipData` | 拉取师徒信息 | [系统与社交 · 师徒·培养与出师](features/system.md#师徒培养与出师) |
| 234 | `scene.apprenticeshipHandler.getApprenticeshipSimpleData` | 拉取师徒简要信息 | [系统与社交 · 师徒·培养与出师](features/system.md#师徒培养与出师) |
| 235 | `scene.apprenticeshipHandler.getBuffer` | 领取师徒BUFF | [系统与社交 · 师徒·培养与出师](features/system.md#师徒培养与出师) |
| 236 | `scene.apprenticeshipHandler.getMasterRecommendList` | 拉取师父推荐列表 | [系统与社交 · 师徒·拜师与推荐](features/system.md#师徒拜师与推荐) |
| 237 | `scene.apprenticeshipHandler.getPrenticeLevelGift` | 领取徒弟等级礼包 | [系统与社交 · 师徒·培养与出师](features/system.md#师徒培养与出师) |
| 238 | `scene.apprenticeshipHandler.getTeacherMoneyReward` | 领取师父奖金 | [系统与社交 · 师徒·培养与出师](features/system.md#师徒培养与出师) |
| 239 | `scene.apprenticeshipHandler.giveLessons` | 授课 | [系统与社交 · 师徒·培养与出师](features/system.md#师徒培养与出师) |
| 240 | `scene.apprenticeshipHandler.leaveWord` | 发表师徒留言 | [系统与社交 · 师徒·留言与解约](features/system.md#师徒留言与解约) |
| 241 | `scene.apprenticeshipHandler.processApprenticeRequest` | 处理拜师申请 | [系统与社交 · 师徒·拜师与推荐](features/system.md#师徒拜师与推荐) |
| 242 | `scene.apprenticeshipHandler.setManifesto` | 设置师徒宣言 | [系统与社交 · 师徒·留言与解约](features/system.md#师徒留言与解约) |
| 243 | `scene.apprenticeshipHandler.toSystemRecommend` | 系统推荐师父 | [系统与社交 · 师徒·拜师与推荐](features/system.md#师徒拜师与推荐) |
| 244 | `scene.arenaHandler.applyFor` | 竞技场报名 | [PVP与竞技 · 竞技场·挑战](features/pvp.md#竞技场挑战) |
| 245 | `scene.arenaHandler.beginArenaBattle` | 开始竞技场战斗 | [PVP与竞技 · 竞技场·挑战](features/pvp.md#竞技场挑战) |
| 246 | `scene.arenaHandler.beginArenaBattleWithTicket` | 点券开始竞技场战斗 | [PVP与竞技 · 竞技场·挑战](features/pvp.md#竞技场挑战) |
| 247 | `scene.arenaHandler.buyArenaCount` | 刷新竞技场对手 | [PVP与竞技 · 竞技场·奖励与扫荡](features/pvp.md#竞技场奖励与扫荡) |
| 248 | `scene.arenaHandler.endArenaBattle` | 结束竞技场战斗 | [PVP与竞技 · 竞技场·挑战](features/pvp.md#竞技场挑战) |
| 249 | `scene.arenaHandler.getArenaBattleLog` | 拉取竞技场战报 | [PVP与竞技 · 竞技场·信息与排行](features/pvp.md#竞技场信息与排行) |
| 250 | `scene.arenaHandler.getArenaInfo` | 拉取竞技场信息 | [PVP与竞技 · 竞技场·信息与排行](features/pvp.md#竞技场信息与排行) |
| 251 | `scene.arenaHandler.getArenaRank` | 拉取竞技场排行 | [PVP与竞技 · 竞技场·信息与排行](features/pvp.md#竞技场信息与排行) |
| 252 | `scene.arenaHandler.getArenaTargetInfo` | 拉取竞技场对手信息 | [PVP与竞技 · 竞技场·挑战](features/pvp.md#竞技场挑战) |
| 253 | `scene.arenaHandler.getArenaUserData` | 拉取我的竞技场数据 | [PVP与竞技 · 竞技场·信息与排行](features/pvp.md#竞技场信息与排行) |
| 254 | `scene.arenaHandler.getReward` | 领取竞技场奖励 | [PVP与竞技 · 竞技场·奖励与扫荡](features/pvp.md#竞技场奖励与扫荡) |
| 255 | `scene.arenaHandler.sweep` | 竞技场扫荡 | [PVP与竞技 · 竞技场·奖励与扫荡](features/pvp.md#竞技场奖励与扫荡) |
| 256 | `scene.arenaHandler.updateArenaFightPower` | 更新竞技场战力 | [PVP与竞技 · 竞技场·挑战](features/pvp.md#竞技场挑战) |
| 257 | `scene.cardHandler.activeLandform` | 激活关卡地形 | [副本与PVE · 卡牌屋·自建关卡](features/battle.md#卡牌屋自建关卡) |
| 258 | `scene.cardHandler.activeLandformBooth` | 激活关卡关隘 | [副本与PVE · 卡牌屋·自建关卡](features/battle.md#卡牌屋自建关卡) |
| 259 | `scene.cardHandler.beginBattle` | 开始卡牌对战 | [副本与PVE · 卡牌对战](features/battle.md#卡牌对战) |
| 260 | `scene.cardHandler.beginBattleWithTicket` | 点券开始卡牌对战 | [副本与PVE · 卡牌对战](features/battle.md#卡牌对战) |
| 261 | `scene.cardHandler.endBattle` | 结束卡牌对战 | [副本与PVE · 卡牌对战](features/battle.md#卡牌对战) |
| 262 | `scene.cardHandler.getLandformLog` | 拉取关卡战斗日志 | [副本与PVE · 卡牌屋·日志与奖励](features/battle.md#卡牌屋日志与奖励) |
| 263 | `scene.cardHandler.getMyRank` | 查询我的卡牌排行 | [副本与PVE · 卡牌对战排行](features/battle.md#卡牌对战排行) |
| 264 | `scene.cardHandler.getPublishLandform` | 拉取已发布关卡 | [副本与PVE · 卡牌对战](features/battle.md#卡牌对战) |
| 265 | `scene.cardHandler.getRank` | 查询卡牌排行 | [副本与PVE · 卡牌对战排行](features/battle.md#卡牌对战排行) |
| 266 | `scene.cardHandler.getRecommend` | 获取卡牌推荐 | [副本与PVE · 卡牌对战排行](features/battle.md#卡牌对战排行) |
| 267 | `scene.cardHandler.getReward` | 领取卡牌屋奖励 | [副本与PVE · 卡牌屋·日志与奖励](features/battle.md#卡牌屋日志与奖励) |
| 268 | `scene.cardHandler.publishLandform` | 发布关卡 | [副本与PVE · 卡牌屋·自建关卡](features/battle.md#卡牌屋自建关卡) |
| 269 | `scene.cardHandler.saveLandform` | 保存关卡地形 | [副本与PVE · 地形编辑器](features/battle.md#地形编辑器) |
| 270 | `scene.cardHandler.upgrade` | 卡牌屋升级 | [副本与PVE · 卡牌屋·自建关卡](features/battle.md#卡牌屋自建关卡) |
| 271 | `scene.chapterRoleHandler.activeAmulet` | 选择战记法宝 | [副本与PVE · 战记天赋与法宝](features/battle.md#战记天赋与法宝) |
| 272 | `scene.chapterRoleHandler.activeTalent` | 激活战记天赋 | [副本与PVE · 战记天赋与法宝](features/battle.md#战记天赋与法宝) |
| 273 | `scene.chapterRoleHandler.beginChapterDungeon` | 开始战记挑战 | [副本与PVE · 战记挑战](features/battle.md#战记挑战) |
| 274 | `scene.chapterRoleHandler.chapterSweep` | 战记扫荡 | [副本与PVE · 扫荡与速通](features/battle.md#扫荡与速通) |
| 275 | `scene.chapterRoleHandler.endChapterDungeon` | 结束战记挑战 | [副本与PVE · 战记挑战](features/battle.md#战记挑战) |
| 276 | `scene.chapterRoleHandler.getStarReward` | 领取战记星级奖励 | [副本与PVE · 战记挑战](features/battle.md#战记挑战) |
| 277 | `scene.chapterRoleHandler.resetAmulet` | 重置战记法宝 | [副本与PVE · 战记天赋与法宝](features/battle.md#战记天赋与法宝) |
| 278 | `scene.chapterRoleHandler.resetSkill` | 重置战记技能 | [副本与PVE · 战记技能](features/battle.md#战记技能) |
| 279 | `scene.chapterRoleHandler.setKeyboard` | 保存按键设置 | [副本与PVE · 战记挑战](features/battle.md#战记挑战) |
| 280 | `scene.chapterRoleHandler.unlockSpecialReward` | 解锁战记专属奖励 | [副本与PVE · 战记挑战](features/battle.md#战记挑战) |
| 281 | `scene.chapterRoleHandler.upgradeAmulet` | 升级战记法宝 | [副本与PVE · 战记天赋与法宝](features/battle.md#战记天赋与法宝) |
| 282 | `scene.chapterRoleHandler.upgradeSkill` | 升级战记技能 | [副本与PVE · 战记技能](features/battle.md#战记技能) |
| 283 | `scene.chapterRoleHandler.upgradeTalent` | 升级战记天赋 | [副本与PVE · 战记天赋与法宝](features/battle.md#战记天赋与法宝) |
| 284 | `scene.characterHandler.advanceWeaponSpirit` | 武器之灵进阶 | [角色养成 · 武器之灵](features/role.md#武器之灵) |
| 285 | `scene.characterHandler.changeJob` | 转职 | [角色养成 · 职业技能](features/role.md#职业技能) |
| 286 | `scene.characterHandler.getPower` | 查询角色战力 | [角色养成 · 角色战力](features/role.md#角色战力) |
| 287 | `scene.characterHandler.heartUpgrade` | 心法升级 | [角色养成 · 心法](features/role.md#心法) |
| 288 | `scene.characterHandler.putOnEquip` | 衣橱穿戴装备 | [角色养成 · 衣橱（装备外观）](features/role.md#衣橱装备外观) |
| 289 | `scene.characterHandler.resetAllSkill` | 重置全部技能 | [角色养成 · 职业技能](features/role.md#职业技能) |
| 290 | `scene.characterHandler.resetJob` | 重置职业 | [角色养成 · 职业技能](features/role.md#职业技能) |
| 291 | `scene.characterHandler.setShowFashion` | 设置时装显示 | [系统与社交 · 背包管理](features/system.md#背包管理) |
| 292 | `scene.characterHandler.setShowHalo` | 设置光环显示 | [角色养成 · 光环获取与穿戴](features/role.md#光环获取与穿戴) |
| 293 | `scene.characterHandler.setShowTitle` | 设置称号显示 | [角色养成 · 称号](features/role.md#称号) |
| 294 | `scene.characterHandler.setShowWeaponSpirit` | 武器之灵显示 | [角色养成 · 武器之灵](features/role.md#武器之灵) |
| 295 | `scene.characterHandler.setShowWing` | 设置翅膀显示 | [角色养成 · 翅膀外形](features/role.md#翅膀外形) |
| 296 | `scene.characterHandler.setWingSkillInWar` | 翅膀战斗技能开关 | [角色养成 · 翅膀技能](features/role.md#翅膀技能) |
| 297 | `scene.characterHandler.takeOffEquip` | 衣橱脱下装备 | [角色养成 · 衣橱（装备外观）](features/role.md#衣橱装备外观) |
| 298 | `scene.characterHandler.trainProgress` | 提交成长进度 | [角色养成 · 成长与变强](features/role.md#成长与变强) |
| 299 | `scene.characterHandler.useMedical` | 使用心法 | [角色养成 · 心法](features/role.md#心法) |
| 300 | `scene.copyHandler.beginDungeonWing` | 开始天树王挑战 | [副本与PVE · 天树王（翅膀副本）](features/battle.md#天树王翅膀副本) |
| 301 | `scene.copyHandler.buyDungeonTreasureCnt` | 购买关卡宝箱次数 | [副本与PVE · 组队与房间匹配](features/battle.md#组队与房间匹配) |
| 302 | `scene.copyHandler.buyDungeonWingCnt` | 购买天树王次数 | [副本与PVE · 天树王（翅膀副本）](features/battle.md#天树王翅膀副本) |
| 303 | `scene.copyHandler.canEnterCopy` | 检查能否进入副本 | [副本与PVE · 进入副本](features/battle.md#进入副本) |
| 304 | `scene.copyHandler.copyBuyCount` | 购买副本次数 | [副本与PVE · 进入副本](features/battle.md#进入副本) |
| 305 | `scene.copyHandler.createSinglePlayerCopy` | 创建单人副本 | [副本与PVE · 进入副本](features/battle.md#进入副本) |
| 306 | `scene.copyHandler.endDungeonWing` | 结束天树王挑战 | [副本与PVE · 天树王（翅膀副本）](features/battle.md#天树王翅膀副本) |
| 307 | `scene.copyHandler.finishSingleCopy` | 通关结算 | [副本与PVE · 副本通关与结算](features/battle.md#副本通关与结算) |
| 308 | `scene.copyHandler.freeResurrect` | 免费复活 | [副本与PVE · 副本内复活](features/battle.md#副本内复活) |
| 309 | `scene.copyHandler.getCard` | 领取通关抽卡 | [副本与PVE · 副本通关与结算](features/battle.md#副本通关与结算) |
| 310 | `scene.copyHandler.getDungeonTreasureDrop` | 关卡宝箱掉落 | [副本与PVE · 掉落与拾取](features/battle.md#掉落与拾取) |
| 311 | `scene.copyHandler.getDungeonTreasureDropExt` | 关卡精英怪掉落 | [副本与PVE · 掉落与拾取](features/battle.md#掉落与拾取) |
| 312 | `scene.copyHandler.getDungeonTreasureReward` | 领取关卡宝箱 | [副本与PVE · 掉落与拾取](features/battle.md#掉落与拾取) |
| 313 | `scene.copyHandler.getDungeonWingId` | 获取天树王关卡 | [副本与PVE · 天树王（翅膀副本）](features/battle.md#天树王翅膀副本) |
| 314 | `scene.copyHandler.getDungeonWingReward` | 领取天树王奖励 | [副本与PVE · 掉落与拾取](features/battle.md#掉落与拾取) |
| 315 | `scene.copyHandler.getHaloReward` | 领取结算光环奖励 | [副本与PVE · 战斗结算领奖](features/battle.md#战斗结算领奖) |
| 316 | `scene.copyHandler.getMasterCopyReward` | 领取三星通关奖励 | [副本与PVE · 副本通关与结算](features/battle.md#副本通关与结算) |
| 317 | `scene.copyHandler.getMasterCopyRewardData` | 拉取通关结算数据 | [副本与PVE · 副本通关与结算](features/battle.md#副本通关与结算) |
| 318 | `scene.copyHandler.getSelectMonster` | 选择副本怪物 | [副本与PVE · 进入副本](features/battle.md#进入副本) |
| 319 | `scene.copyHandler.resurrect` | 副本内复活 | [副本与PVE · 副本内复活](features/battle.md#副本内复活) |
| 320 | `scene.copyHandler.sweep` | 副本扫荡 | [副本与PVE · 扫荡与速通](features/battle.md#扫荡与速通) |
| 321 | `scene.copyHandler.sweepBuffCopy` | 扫荡福禄寿副本 | [副本与PVE · 扫荡与速通](features/battle.md#扫荡与速通) |
| 322 | `scene.copyHandler.syncDropInfo` | 掉落信息同步 | [副本与PVE · 掉落与拾取](features/battle.md#掉落与拾取) |
| 323 | `scene.copyHandler.turnCard` | 结算翻牌 | [副本与PVE · 副本通关与结算](features/battle.md#副本通关与结算) |
| 324 | `scene.dailyTaskHandler.dailyTaskSignIn` | 每日任务签到 | [系统与社交 · 每日任务](features/system.md#每日任务) |
| 325 | `scene.dailyTaskHandler.getReward` | 领取每日任务奖励 | [系统与社交 · 每日任务](features/system.md#每日任务) |
| 326 | `scene.demonTowerHandler.beginChallenge` | 开始镇妖塔挑战 | [副本与PVE · 镇妖塔挑战](features/battle.md#镇妖塔挑战) |
| 327 | `scene.demonTowerHandler.buyChallengeNum` | 购买镇妖塔挑战次数 | [副本与PVE · 镇妖塔挑战](features/battle.md#镇妖塔挑战) |
| 328 | `scene.demonTowerHandler.endChallenge` | 结束镇妖塔挑战 | [副本与PVE · 镇妖塔挑战](features/battle.md#镇妖塔挑战) |
| 329 | `scene.demonTowerHandler.getReward` | 领取镇妖塔奖励 | [副本与PVE · 镇妖塔挑战](features/battle.md#镇妖塔挑战) |
| 330 | `scene.demonTowerHandler.openTreasureDrop` | 开启镇妖塔宝箱 | [副本与PVE · 镇妖塔挑战](features/battle.md#镇妖塔挑战) |
| 331 | `scene.demonTowerHandler.switchToLayer` | 切换镇妖塔层数 | [副本与PVE · 镇妖塔挑战](features/battle.md#镇妖塔挑战) |
| 332 | `scene.dragonTreasureHandler.goNext` | 进入下一题 | [活动与休闲 · 游戏45度](features/activity.md#游戏45度) |
| 333 | `scene.dragonTreasureHandler.guessChoose` | 选择猜测答案 | [活动与休闲 · 游戏45度](features/activity.md#游戏45度) |
| 334 | `scene.equipHandler.activeWardRobe` | 激活衣橱 | [角色养成 · 衣橱（装备外观）](features/role.md#衣橱装备外观) |
| 335 | `scene.equipHandler.advance` | 装备进阶 | [角色养成 · 装备精炼](features/role.md#装备精炼) |
| 336 | `scene.equipHandler.advanceWithTicket` | 点券装备进阶 | [角色养成 · 装备精炼](features/role.md#装备精炼) |
| 337 | `scene.equipHandler.confirmReset` | 确认装备洗练 | [角色养成 · 装备洗练](features/role.md#装备洗练) |
| 338 | `scene.equipHandler.extract` | 提取宝石 | [角色养成 · 宝石镶嵌](features/role.md#宝石镶嵌) |
| 339 | `scene.equipHandler.gemResolve` | 宝石分解 | [角色养成 · 宝石与道具分解](features/role.md#宝石与道具分解) |
| 340 | `scene.equipHandler.inheritExtract` | 继承提取 | [角色养成 · 宝石镶嵌](features/role.md#宝石镶嵌) |
| 341 | `scene.equipHandler.inheritSoul` | 继承宠物魂魄 | [宠物与坐骑 · 宠物魂魄](features/pet.md#宠物魂魄) |
| 342 | `scene.equipHandler.inject` | 注入属性 | [角色养成 · 宝石镶嵌](features/role.md#宝石镶嵌) |
| 343 | `scene.equipHandler.inlaidSoul` | 镶嵌宠物魂 | [宠物与坐骑 · 宠物装备](features/pet.md#宠物装备) |
| 344 | `scene.equipHandler.inlay` | 镶嵌宝石 | [角色养成 · 宝石镶嵌](features/role.md#宝石镶嵌) |
| 345 | `scene.equipHandler.lock` | 装备上锁 | [角色养成 · 装备锁定](features/role.md#装备锁定) |
| 346 | `scene.equipHandler.recast` | 装备重铸 | [角色养成 · 装备重铸](features/role.md#装备重铸) |
| 347 | `scene.equipHandler.recastSkill` | 重铸技能 | [角色养成 · 装备重铸](features/role.md#装备重铸) |
| 348 | `scene.equipHandler.refine` | 装备精炼 | [角色养成 · 装备精炼](features/role.md#装备精炼) |
| 349 | `scene.equipHandler.reset` | 装备洗练 | [角色养成 · 装备洗练](features/role.md#装备洗练) |
| 350 | `scene.equipHandler.resetAttr` | 单条属性洗练 | [角色养成 · 装备洗练](features/role.md#装备洗练) |
| 351 | `scene.equipHandler.uninlay` | 摘除宝石 | [角色养成 · 宝石镶嵌](features/role.md#宝石镶嵌) |
| 352 | `scene.equipHandler.uninlayAll` | 一键摘除宝石 | [角色养成 · 宝石镶嵌](features/role.md#宝石镶嵌) |
| 353 | `scene.equipHandler.uninlaySoul` | 摘除宠物魂 | [宠物与坐骑 · 宠物装备](features/pet.md#宠物装备) |
| 354 | `scene.equipHandler.upgradeHoleQuality` | 升级宝石孔品质 | [角色养成 · 宝石孔位](features/role.md#宝石孔位) |
| 355 | `scene.fairyHandler.activeFairy` | 激活幻兽 | [宠物与坐骑 · 幻兽培养](features/pet.md#幻兽培养) |
| 356 | `scene.fairyHandler.buyCollectCount` | 购买派遣次数 | [活动与休闲 · 幻兽派遣](features/activity.md#幻兽派遣) |
| 357 | `scene.fairyHandler.collect` | 开始派遣 | [活动与休闲 · 幻兽派遣](features/activity.md#幻兽派遣) |
| 358 | `scene.fairyHandler.complete` | 完成派遣 | [活动与休闲 · 幻兽派遣](features/activity.md#幻兽派遣) |
| 359 | `scene.fairyHandler.evolve` | 幻兽进化 | [宠物与坐骑 · 幻兽培养](features/pet.md#幻兽培养) |
| 360 | `scene.fairyHandler.fairyFixTrain` | 幻兽固定培养 | [宠物与坐骑 · 幻兽培养](features/pet.md#幻兽培养) |
| 361 | `scene.fairyHandler.fairyRandomTrain` | 幻兽随机培养 | [宠物与坐骑 · 幻兽培养](features/pet.md#幻兽培养) |
| 362 | `scene.fairyHandler.getCollectReward` | 领取派遣奖励 | [活动与休闲 · 幻兽派遣](features/activity.md#幻兽派遣) |
| 363 | `scene.fairyHandler.refreshCollectTask` | 刷新派遣任务 | [活动与休闲 · 幻兽派遣](features/activity.md#幻兽派遣) |
| 364 | `scene.fairyHandler.reset` | 重置派遣 | [活动与休闲 · 幻兽派遣](features/activity.md#幻兽派遣) |
| 365 | `scene.fairyHandler.upgrade` | 幻兽升级 | [宠物与坐骑 · 幻兽培养](features/pet.md#幻兽培养) |
| 366 | `scene.fairyHandler.upgradeHalo` | 幻兽光环升级 | [宠物与坐骑 · 幻兽培养](features/pet.md#幻兽培养) |
| 367 | `scene.fashionHandler.addBaoZhuExp` | 参与宝珠经验 | [角色养成 · 时装进阶与传承](features/role.md#时装进阶与传承) |
| 368 | `scene.fashionHandler.advance` | 时装进阶 | [角色养成 · 时装进阶与传承](features/role.md#时装进阶与传承) |
| 369 | `scene.fashionHandler.advanceByItem` | 材料批量进阶 | [角色养成 · 时装进阶与传承](features/role.md#时装进阶与传承) |
| 370 | `scene.fashionHandler.discard` | 时装分解 † | [角色养成 · 时装进阶与传承](features/role.md#时装进阶与传承) |
| 371 | `scene.fashionHandler.discards` | 时装分解(新) | [角色养成 · 时装进阶与传承](features/role.md#时装进阶与传承) |
| 372 | `scene.fashionHandler.fashionInherit` | 时装传承 † | [角色养成 · 时装进阶与传承](features/role.md#时装进阶与传承) |
| 373 | `scene.fashionHandler.fashionInheritNew` | 时装传承(新) | [角色养成 · 时装进阶与传承](features/role.md#时装进阶与传承) |
| 374 | `scene.fashionHandler.renew` | 续期 | [系统与社交 · 背包管理](features/system.md#背包管理) |
| 375 | `scene.formationHandler.discardFormationFlag` | 丢弃阵法旗 | [角色养成 · 阵法旗](features/role.md#阵法旗) |
| 376 | `scene.formationHandler.equip` | 装备阵法旗 | [角色养成 · 阵法旗](features/role.md#阵法旗) |
| 377 | `scene.formationHandler.formationFlagRest` | 阵法旗洗练 | [角色养成 · 阵法旗](features/role.md#阵法旗) |
| 378 | `scene.formationHandler.formationFlagSureRest` | 确认阵法旗洗练 | [角色养成 · 阵法旗](features/role.md#阵法旗) |
| 379 | `scene.formationHandler.oneKeyDiscardFormationFlag` | 一键丢弃阵法旗 | [角色养成 · 阵法旗](features/role.md#阵法旗) |
| 380 | `scene.formationHandler.unequip` | 卸下阵法旗 | [角色养成 · 阵法旗](features/role.md#阵法旗) |
| 381 | `scene.gardenHandler.activeSoil` | 激活药园土壤 | [活动与休闲 · 药园·种植与收获](features/activity.md#药园种植与收获) |
| 382 | `scene.gardenHandler.fertilization` | 药园施肥 | [活动与休闲 · 药园·种植与收获](features/activity.md#药园种植与收获) |
| 383 | `scene.gardenHandler.gardenProtect` | 设置药园防护 | [活动与休闲 · 药园·好友与防护](features/activity.md#药园好友与防护) |
| 384 | `scene.gardenHandler.getFriendGardenInfo` | 查看好友药园 | [活动与休闲 · 药园·好友与防护](features/activity.md#药园好友与防护) |
| 385 | `scene.gardenHandler.getGardenInfo` | 拉取药园信息 | [活动与休闲 · 药园·种植与收获](features/activity.md#药园种植与收获) |
| 386 | `scene.gardenHandler.getGardenSimpleInfo` | 拉取药园简要信息 | [活动与休闲 · 药园·好友与防护](features/activity.md#药园好友与防护) |
| 387 | `scene.gardenHandler.matureWithTicket` | 点券催熟 | [活动与休闲 · 药园·种植与收获](features/activity.md#药园种植与收获) |
| 388 | `scene.gardenHandler.pick` | 采摘 | [活动与休闲 · 药园·种植与收获](features/activity.md#药园种植与收获) |
| 389 | `scene.gardenHandler.sow` | 药园播种 | [活动与休闲 · 药园·种植与收获](features/activity.md#药园种植与收获) |
| 390 | `scene.gardenHandler.uproot` | 铲除植物 | [活动与休闲 · 药园·种植与收获](features/activity.md#药园种植与收获) |
| 391 | `scene.gardenHandler.water` | 药园浇水 | [活动与休闲 · 药园·种植与收获](features/activity.md#药园种植与收获) |
| 392 | `scene.giftHandler.getActReward` | 领取活动礼包 † | [系统与社交 · VIP礼包与新手增益](features/system.md#vip礼包与新手增益) |
| 393 | `scene.giftHandler.getGift` | 领取VIP礼包 | [系统与社交 · VIP礼包与新手增益](features/system.md#vip礼包与新手增益) |
| 394 | `scene.giftHandler.getLevelGift` | 领取等级礼包 | [系统与社交 · VIP礼包与新手增益](features/system.md#vip礼包与新手增益) |
| 395 | `scene.giftHandler.getTongTianBuff` | 领取通天BUFF | [系统与社交 · VIP礼包与新手增益](features/system.md#vip礼包与新手增益) |
| 396 | `scene.gmHandler.addDouble11PoolYuanbao` | 增加双11奖池元宝 † | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 397 | `scene.gmHandler.addDragonBoat` | 增加赛龙舟数据 † | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 398 | `scene.gmHandler.addExtractExp` | 增加提取经验 † | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 399 | `scene.gmHandler.addGmCheer` | 增加助威数据 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 400 | `scene.gmHandler.addLiking` | 增加点赞数 † | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 401 | `scene.gmHandler.addMagicSrValue` | 增加法宝养成值 † | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 402 | `scene.gmHandler.addMazeRewardCnt` | 增加迷宫奖励次数 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 403 | `scene.gmHandler.addNationalDayWish` | 增加国庆许愿 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 404 | `scene.gmHandler.addPVPScore` | 增加PVP积分 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 405 | `scene.gmHandler.addPetPhoto` | 增加宠物相册 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 406 | `scene.gmHandler.addRechargeActivityScore` | 增加充值活动积分 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 407 | `scene.gmHandler.addStrongLuck` | 加强运 † | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 408 | `scene.gmHandler.broadcastMessage` | 系统广播 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 409 | `scene.gmHandler.cancelLeagueCD` | 取消联盟CD | [GM后台 · GM·联盟管理](features/gm.md#gm联盟管理) |
| 410 | `scene.gmHandler.changeCamp` | 修改阵营 | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 411 | `scene.gmHandler.changePetWorldCup` | 修改宠物世界杯数据 | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 412 | `scene.gmHandler.discardApprenticeship` | 解除师徒关系 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 413 | `scene.gmHandler.dissolveLeague` | 解散联盟 † | [GM后台 · GM·联盟管理](features/gm.md#gm联盟管理) |
| 414 | `scene.gmHandler.drop` | 掉落设置 | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 415 | `scene.gmHandler.everyDayReset` | 每日重置 † | [GM后台 · GM·重置类](features/gm.md#gm重置类) |
| 416 | `scene.gmHandler.everyDayResetAct` | 活动每日重置 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 417 | `scene.gmHandler.fakeRecordNow` | 伪造记录 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 418 | `scene.gmHandler.finishQuest` | 完成任务 † | [GM后台 · GM·任务与成就](features/gm.md#gm任务与成就) |
| 419 | `scene.gmHandler.getDrop` | 查询掉落 † | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 420 | `scene.gmHandler.getOrSetFormationFlagFloor` | 查询 / 设置阵法旗底价 † | [GM后台 · GM·重置类](features/gm.md#gm重置类) |
| 421 | `scene.gmHandler.getOrSetPetEquipFloor` | 查询 / 设置宠物装备底价 † | [GM后台 · GM·重置类](features/gm.md#gm重置类) |
| 422 | `scene.gmHandler.getOrSetRebirthTower` | 查询 / 设置轮回试炼 † | [GM后台 · GM·重置类](features/gm.md#gm重置类) |
| 423 | `scene.gmHandler.give` | 发放道具 | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 424 | `scene.gmHandler.giveByRewardId` | 按奖励ID发放 † | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 425 | `scene.gmHandler.leagueAddExp` | 联盟加经验 † | [GM后台 · GM·联盟管理](features/gm.md#gm联盟管理) |
| 426 | `scene.gmHandler.leagueChangeLeader` | 联盟转让盟主 † | [GM后台 · GM·联盟管理](features/gm.md#gm联盟管理) |
| 427 | `scene.gmHandler.leagueEveryDayReset` | 联盟每日重置 | [联盟 · 联盟BOSS·副本申请与设置](features/union.md#联盟boss副本申请与设置) |
| 428 | `scene.gmHandler.leagueEveryDayResetAll` | 联盟全员每日重置 † | [GM后台 · GM·联盟管理](features/gm.md#gm联盟管理) |
| 429 | `scene.gmHandler.oneKeyNewbility` | 一键新手力 | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 430 | `scene.gmHandler.removeQuest` | 移除任务 † | [GM后台 · GM·任务与成就](features/gm.md#gm任务与成就) |
| 431 | `scene.gmHandler.resetAchievement` | 重置成就 † | [GM后台 · GM·任务与成就](features/gm.md#gm任务与成就) |
| 432 | `scene.gmHandler.resetBossCopy` | 重置BOSS副本 | [联盟 · 联盟BOSS·副本申请与设置](features/union.md#联盟boss副本申请与设置) |
| 433 | `scene.gmHandler.resetCloudLadder` | 重置云梯 † | [GM后台 · GM·重置类](features/gm.md#gm重置类) |
| 434 | `scene.gmHandler.resetHalo` | 重置光环 † | [GM后台 · GM·重置类](features/gm.md#gm重置类) |
| 435 | `scene.gmHandler.resetLandingReward` | 重置登录奖励 † | [GM后台 · GM·重置类](features/gm.md#gm重置类) |
| 436 | `scene.gmHandler.resetRechargeActivity` | 重置充值活动 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 437 | `scene.gmHandler.sendSystemMail` | 发送系统邮件 | [GM后台 · GM·资产与道具发放](features/gm.md#gm资产与道具发放) |
| 438 | `scene.gmHandler.setArenaTime` | 设置竞技场时间 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 439 | `scene.gmHandler.setBoCakePoints` | 设置博饼积分 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 440 | `scene.gmHandler.setClimbHighScore` | 设置登高分数 † | [GM后台 · GM·活动数据注入](features/gm.md#gm活动数据注入) |
| 441 | `scene.gmHandler.setCloseUserAllInput` | 关闭用户输入 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 442 | `scene.gmHandler.setEnergyOfflineDay` | 设置离线体力天数 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 443 | `scene.gmHandler.setFashionExpireTime` | 设置时装过期时间 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 444 | `scene.gmHandler.setFire` | 点火（测试） † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 445 | `scene.gmHandler.setGMApplyNum` | 设置GM申请数量 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 446 | `scene.gmHandler.setGMIntoStage` | GM进入关卡 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 447 | `scene.gmHandler.setGMLeagueWarInfo` | 设置联盟战信息 † | [GM后台 · GM·联盟管理](features/gm.md#gm联盟管理) |
| 448 | `scene.gmHandler.setGMTest` | GM测试开关 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 449 | `scene.gmHandler.setOldPayerOfflineDay` | 设置老玩家离线天数 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 450 | `scene.gmHandler.setPassedMaze` | 设置已通关迷宫 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 451 | `scene.gmHandler.setPetPvpScore` | 设置宠物PVP积分 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 452 | `scene.gmHandler.setRedevoteDay` | 设置再次捐献天数 † | [GM后台 · GM·重置类](features/gm.md#gm重置类) |
| 453 | `scene.gmHandler.setSmallRecharge` | 设置小额充值 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 454 | `scene.gmHandler.switchToLayer` | GM切换层数 † | [GM后台 · GM·重置类](features/gm.md#gm重置类) |
| 455 | `scene.gmHandler.test` | 测试命令 † | [GM后台 · GM·角色与场次控制](features/gm.md#gm角色与场次控制) |
| 456 | `scene.haloHandler.activeFacade` | 激活光环外形 | [角色养成 · 光环获取与穿戴](features/role.md#光环获取与穿戴) |
| 457 | `scene.haloHandler.activeHalo` | 激活光环 | [角色养成 · 光环获取与穿戴](features/role.md#光环获取与穿戴) |
| 458 | `scene.haloHandler.buyHaloRewardCnt` | 购买光环奖励次数 | [副本与PVE · 光环](features/battle.md#光环) |
| 459 | `scene.haloHandler.changeFacade` | 切换光环外形 | [角色养成 · 光环获取与穿戴](features/role.md#光环获取与穿戴) |
| 460 | `scene.haloHandler.equipHalo` | 穿戴光环 | [角色养成 · 光环获取与穿戴](features/role.md#光环获取与穿戴) |
| 461 | `scene.haloHandler.getDungeonId` | 请求光环关卡ID | [副本与PVE · 光环](features/battle.md#光环) |
| 462 | `scene.haloHandler.getHaloDungeonLog` | 拉取光环日志 | [副本与PVE · 光环](features/battle.md#光环) |
| 463 | `scene.haloHandler.haloItemResolve` | 光环道具分解 | [角色养成 · 宝石与道具分解](features/role.md#宝石与道具分解) |
| 464 | `scene.haloHandler.trainHalo` | 培养光环 | [角色养成 · 光环培养](features/role.md#光环培养) |
| 465 | `scene.itemHandler.batchSellEquip` | 批量出售装备 | [系统与社交 · 背包管理](features/system.md#背包管理) |
| 466 | `scene.itemHandler.batchSellRune` | 批量出售符文 | [系统与社交 · 道具使用与出售](features/system.md#道具使用与出售) |
| 467 | `scene.itemHandler.batchUseItem` | 批量使用道具 | [系统与社交 · 背包管理](features/system.md#背包管理) |
| 468 | `scene.itemHandler.changeUserName` | 修改用户名 † | [系统与社交 · 道具使用与出售](features/system.md#道具使用与出售) |
| 469 | `scene.itemHandler.compose` | 合成道具 | [活动与休闲 · 炼丹炉合成](features/activity.md#炼丹炉合成) |
| 470 | `scene.itemHandler.composeAll` | 一键合成道具 | [活动与休闲 · 炼丹炉合成](features/activity.md#炼丹炉合成) |
| 471 | `scene.itemHandler.propExchange` | 道具兑换 | [系统与社交 · 道具使用与出售](features/system.md#道具使用与出售) |
| 472 | `scene.itemHandler.sellObject` | 出售道具 | [系统与社交 · 道具使用与出售](features/system.md#道具使用与出售) |
| 473 | `scene.itemHandler.updateComposeByTicket` | 点券加速合成 | [活动与休闲 · 炼丹炉合成](features/activity.md#炼丹炉合成) |
| 474 | `scene.itemHandler.useItem` | 使用道具 | [系统与社交 · 道具使用与出售](features/system.md#道具使用与出售) |
| 475 | `scene.leagueHandler.addLeagueBlockListTest` | 加入联盟黑名单 † | [联盟 · 联盟申请审批](features/union.md#联盟申请审批) |
| 476 | `scene.leagueHandler.applyBossCopy` | 申请BOSS副本 | [联盟 · 联盟BOSS·副本申请与设置](features/union.md#联盟boss副本申请与设置) |
| 477 | `scene.leagueHandler.applyBossCopyWithTicket` | 点券申请BOSS副本 | [联盟 · 联盟BOSS·副本申请与设置](features/union.md#联盟boss副本申请与设置) |
| 478 | `scene.leagueHandler.applyForJoinLeague` | 提交入盟申请 | [联盟 · 联盟申请审批](features/union.md#联盟申请审批) |
| 479 | `scene.leagueHandler.attackBossCopy` | 攻打联盟BOSS副本 | [联盟 · 联盟BOSS·挑战](features/union.md#联盟boss挑战) |
| 480 | `scene.leagueHandler.btlForLeagueWar` | 攻打大堡垒 | [联盟 · 联盟战·攻防战斗](features/union.md#联盟战攻防战斗) |
| 481 | `scene.leagueHandler.buyItem` | 联盟仓库金币购买 | [联盟 · 联盟仓库](features/union.md#联盟仓库) |
| 482 | `scene.leagueHandler.buyItemByUnionMoney` | 联盟仓库联盟币购买 | [联盟 · 联盟仓库](features/union.md#联盟仓库) |
| 483 | `scene.leagueHandler.changeBossCopySetting` | 修改BOSS副本设置 | [联盟 · 联盟BOSS·副本申请与设置](features/union.md#联盟boss副本申请与设置) |
| 484 | `scene.leagueHandler.changeJob` | 变更成员职位 | [联盟 · 联盟成员管理](features/union.md#联盟成员管理) |
| 485 | `scene.leagueHandler.changeLeagueApplyForSetting` | 设置入盟申请条件 | [联盟 · 联盟申请审批](features/union.md#联盟申请审批) |
| 486 | `scene.leagueHandler.changeLeagueIntroduction` | 修改联盟简介 | [联盟 · 联盟设置](features/union.md#联盟设置) |
| 487 | `scene.leagueHandler.changeLeagueJobSetting` | 设置职位权限 | [联盟 · 联盟成员管理](features/union.md#联盟成员管理) |
| 488 | `scene.leagueHandler.changeLeagueName` | 联盟改名 | [联盟 · 联盟设置](features/union.md#联盟设置) |
| 489 | `scene.leagueHandler.createLeague` | 创建联盟 | [联盟 · 联盟创建](features/union.md#联盟创建) |
| 490 | `scene.leagueHandler.exitLeagueCopy` | 退出联盟BOSS副本 | [联盟 · 联盟BOSS·挑战](features/union.md#联盟boss挑战) |
| 491 | `scene.leagueHandler.getAllLeaveWord` | 拉取全部留言 | [联盟 · 联盟留言板](features/union.md#联盟留言板) |
| 492 | `scene.leagueHandler.getApplyForLeagueList` | 拉取入盟申请列表 | [联盟 · 联盟申请审批](features/union.md#联盟申请审批) |
| 493 | `scene.leagueHandler.getBossCopyRank` | 拉取BOSS副本排行 | [联盟 · 联盟BOSS·排行与战报](features/union.md#联盟boss排行与战报) |
| 494 | `scene.leagueHandler.getBossCopyReport` | 拉取BOSS副本战报 | [联盟 · 联盟BOSS·排行与战报](features/union.md#联盟boss排行与战报) |
| 495 | `scene.leagueHandler.getLeagueApplyForBlockList` | 拉取入盟黑名单 | [联盟 · 联盟申请审批](features/union.md#联盟申请审批) |
| 496 | `scene.leagueHandler.getLeagueIntroduction` | 拉取联盟简介 | [联盟 · 联盟浏览与搜索](features/union.md#联盟浏览与搜索) |
| 497 | `scene.leagueHandler.getLeagueList` | 拉取联盟列表 | [联盟 · 联盟浏览与搜索](features/union.md#联盟浏览与搜索) |
| 498 | `scene.leagueHandler.getLeagueLog` | 拉取联盟日志 | [联盟 · 联盟日志](features/union.md#联盟日志) |
| 499 | `scene.leagueHandler.getLeagueReward` | 领取联盟奖励 † | [联盟 · 联盟福利](features/union.md#联盟福利) |
| 500 | `scene.leagueHandler.getLeagueRewardNew` | 领取联盟福利 | [联盟 · 联盟福利](features/union.md#联盟福利) |
| 501 | `scene.leagueHandler.getRecommendList` | 拉取推荐联盟列表 | [联盟 · 联盟浏览与搜索](features/union.md#联盟浏览与搜索) |
| 502 | `scene.leagueHandler.getVitalityRank` | 拉取联盟活力排行 | [联盟 · 联盟排行](features/union.md#联盟排行) |
| 503 | `scene.leagueHandler.getWarehouseLog` | 拉取仓库日志 | [联盟 · 联盟仓库](features/union.md#联盟仓库) |
| 504 | `scene.leagueHandler.kickoutLeague` | 踢出成员 | [联盟 · 联盟成员管理](features/union.md#联盟成员管理) |
| 505 | `scene.leagueHandler.leagueDevote` | 联盟捐献 | [联盟 · 联盟捐献](features/union.md#联盟捐献) |
| 506 | `scene.leagueHandler.leagueRedevote` | 再次捐献 | [联盟 · 联盟捐献](features/union.md#联盟捐献) |
| 507 | `scene.leagueHandler.leaveLeague` | 退出联盟 | [联盟 · 退出联盟](features/union.md#退出联盟) |
| 508 | `scene.leagueHandler.leaveWord` | 发表留言 | [联盟 · 联盟留言板](features/union.md#联盟留言板) |
| 509 | `scene.leagueHandler.processApplyForLeague` | 处理入盟申请 | [联盟 · 联盟申请审批](features/union.md#联盟申请审批) |
| 510 | `scene.leagueHandler.recommend` | 申请加入推荐联盟 | [联盟 · 联盟浏览与搜索](features/union.md#联盟浏览与搜索) |
| 511 | `scene.leagueHandler.removeAllApplyForLeague` | 清空入盟申请 | [联盟 · 联盟申请审批](features/union.md#联盟申请审批) |
| 512 | `scene.leagueHandler.removeLeaveWord` | 删除留言 | [联盟 · 联盟留言板](features/union.md#联盟留言板) |
| 513 | `scene.leagueHandler.sellItem` | 联盟仓库出售 | [联盟 · 联盟仓库](features/union.md#联盟仓库) |
| 514 | `scene.leagueHandler.unblockLeagueApplyFor` | 移出入盟黑名单 | [联盟 · 联盟申请审批](features/union.md#联盟申请审批) |
| 515 | `scene.leagueHandler.unfreeze` | 解冻成员 | [联盟 · 联盟成员管理](features/union.md#联盟成员管理) |
| 516 | `scene.livenessHandler.getReward` | 领取成长奖励 | [角色养成 · 成长与变强](features/role.md#成长与变强) |
| 517 | `scene.magicWeaponHandler.advance` | 法宝进阶 | [角色养成 · 法宝升级与进阶](features/role.md#法宝升级与进阶) |
| 518 | `scene.magicWeaponHandler.compose` | 法宝合成 | [角色养成 · 法宝升级与进阶](features/role.md#法宝升级与进阶) |
| 519 | `scene.magicWeaponHandler.confirmResetAttr` | 确认法宝属性重置 | [角色养成 · 法宝属性洗练](features/role.md#法宝属性洗练) |
| 520 | `scene.magicWeaponHandler.confirmResetLuckyAttr` | 确认法宝幸运属性 | [角色养成 · 法宝属性洗练](features/role.md#法宝属性洗练) |
| 521 | `scene.magicWeaponHandler.confirmResetRuneAttr` | 确认法宝符文重置 | [角色养成 · 法宝符文](features/role.md#法宝符文) |
| 522 | `scene.magicWeaponHandler.inheritRune` | 继承法宝符文 | [角色养成 · 法宝符文](features/role.md#法宝符文) |
| 523 | `scene.magicWeaponHandler.inlayRune` | 镶嵌法宝符文 | [角色养成 · 法宝符文](features/role.md#法宝符文) |
| 524 | `scene.magicWeaponHandler.tryResetAttr` | 尝试法宝属性重置 | [角色养成 · 法宝属性洗练](features/role.md#法宝属性洗练) |
| 525 | `scene.magicWeaponHandler.tryResetAttrFree` | 免费法宝属性重置 | [角色养成 · 法宝属性洗练](features/role.md#法宝属性洗练) |
| 526 | `scene.magicWeaponHandler.tryResetAttrFreeVIP` | VIP免费法宝属性重置 | [角色养成 · 法宝属性洗练](features/role.md#法宝属性洗练) |
| 527 | `scene.magicWeaponHandler.tryResetLuckyAttr` | 尝试法宝幸运属性 | [角色养成 · 法宝属性洗练](features/role.md#法宝属性洗练) |
| 528 | `scene.magicWeaponHandler.tryResetRuneAttr` | 尝试法宝符文重置 | [角色养成 · 法宝符文](features/role.md#法宝符文) |
| 529 | `scene.magicWeaponHandler.uninlayRune` | 摘除法宝符文 | [角色养成 · 法宝符文](features/role.md#法宝符文) |
| 530 | `scene.magicWeaponHandler.upgrade` | 法宝升级 | [角色养成 · 法宝升级与进阶](features/role.md#法宝升级与进阶) |
| 531 | `scene.mailHandler.changeMailStatus` | 修改邮件状态 | [系统与社交 · 邮件](features/system.md#邮件) |
| 532 | `scene.mailHandler.getAllMail` | 拉取邮件 | [系统与社交 · 邮件](features/system.md#邮件) |
| 533 | `scene.mailHandler.getAndRemoveMail` | 领取并删除邮件 | [系统与社交 · 邮件](features/system.md#邮件) |
| 534 | `scene.mazeHandler.buy` | 购买迷宫次数 | [副本与PVE · 迷宫·周宝箱](features/battle.md#迷宫周宝箱) |
| 535 | `scene.mazeHandler.chooseReward` | 选择迷宫奖励 | [副本与PVE · 迷宫奖励与商店](features/battle.md#迷宫奖励与商店) |
| 536 | `scene.mazeHandler.enterDungeon` | 进入迷宫关卡 | [副本与PVE · 迷宫闯关](features/battle.md#迷宫闯关) |
| 537 | `scene.mazeHandler.finishDungeon` | 迷宫关卡结算 | [副本与PVE · 迷宫闯关](features/battle.md#迷宫闯关) |
| 538 | `scene.mazeHandler.getFinishReward` | 领取迷宫完成奖励 † | [副本与PVE · 迷宫奖励与商店](features/battle.md#迷宫奖励与商店) |
| 539 | `scene.mazeHandler.getFinishRewardFree` | 领取迷宫周宝箱 | [副本与PVE · 迷宫·周宝箱](features/battle.md#迷宫周宝箱) |
| 540 | `scene.mazeHandler.getFinishRewardWithTicket` | 点券领取迷宫周宝箱 | [副本与PVE · 迷宫·周宝箱](features/battle.md#迷宫周宝箱) |
| 541 | `scene.mazeHandler.getMapData` | 拉取迷宫地图 | [副本与PVE · 迷宫闯关](features/battle.md#迷宫闯关) |
| 542 | `scene.mazeHandler.getRewardList` | 拉取迷宫奖励列表 | [副本与PVE · 迷宫奖励与商店](features/battle.md#迷宫奖励与商店) |
| 543 | `scene.mazeHandler.getShopData` | 拉取迷宫商店 | [副本与PVE · 迷宫奖励与商店](features/battle.md#迷宫奖励与商店) |
| 544 | `scene.mazeHandler.goto` | 迷宫走格子 | [副本与PVE · 迷宫闯关](features/battle.md#迷宫闯关) |
| 545 | `scene.mazeHandler.nextChapter` | 迷宫进入下一章 | [副本与PVE · 迷宫闯关](features/battle.md#迷宫闯关) |
| 546 | `scene.mazeHandler.reset` | 重置迷宫 | [副本与PVE · 迷宫闯关](features/battle.md#迷宫闯关) |
| 547 | `scene.mazeHandler.resurrect` | 迷宫内复活 | [副本与PVE · 迷宫闯关](features/battle.md#迷宫闯关) |
| 548 | `scene.mazeHandler.selectOption` | 迷宫选择分支 | [副本与PVE · 迷宫闯关](features/battle.md#迷宫闯关) |
| 549 | `scene.monsterCardHandler.lottery` | 妖王招募 | [宠物与坐骑 · 妖王卡·招募与升级](features/pet.md#妖王卡招募与升级) |
| 550 | `scene.monsterCardHandler.upgrade` | 升级妖王卡 | [宠物与坐骑 · 妖王卡·招募与升级](features/pet.md#妖王卡招募与升级) |
| 551 | `scene.petArenaHandler.applyFor` | 宠物竞技场报名 † | [宠物与坐骑 · 宠物竞技场·排行与奖励](features/pet.md#宠物竞技场排行与奖励) |
| 552 | `scene.petArenaHandler.beginArenaBattle` | 开始组队竞技场战斗 | [PVP与竞技 · 竞技场·挑战](features/pvp.md#竞技场挑战) |
| 553 | `scene.petArenaHandler.beginArenaBattleWithTicket` | 点券开始竞技场战斗 † | [宠物与坐骑 · 宠物竞技场·参赛与战斗](features/pet.md#宠物竞技场参赛与战斗) |
| 554 | `scene.petArenaHandler.buyArenaCount` | 购买竞技场次数 † | [宠物与坐骑 · 宠物竞技场·参赛与战斗](features/pet.md#宠物竞技场参赛与战斗) |
| 555 | `scene.petArenaHandler.endArenaBattle` | 结束竞技场战斗 | [宠物与坐骑 · 宠物竞技场·参赛与战斗](features/pet.md#宠物竞技场参赛与战斗) |
| 556 | `scene.petArenaHandler.getArenaBattleLog` | 拉取竞技场战报 † | [宠物与坐骑 · 宠物竞技场·排行与奖励](features/pet.md#宠物竞技场排行与奖励) |
| 557 | `scene.petArenaHandler.getArenaInfo` | 拉取竞技场信息 † | [宠物与坐骑 · 宠物竞技场·排行与奖励](features/pet.md#宠物竞技场排行与奖励) |
| 558 | `scene.petArenaHandler.getArenaRank` | 拉取竞技场排行 † | [宠物与坐骑 · 宠物竞技场·排行与奖励](features/pet.md#宠物竞技场排行与奖励) |
| 559 | `scene.petArenaHandler.getArenaUserData` | 拉取我的竞技场数据 | [宠物与坐骑 · 宠物竞技场·参赛与战斗](features/pet.md#宠物竞技场参赛与战斗) |
| 560 | `scene.petArenaHandler.getReward` | 领取竞技场奖励 † | [宠物与坐骑 · 宠物竞技场·排行与奖励](features/pet.md#宠物竞技场排行与奖励) |
| 561 | `scene.petArenaHandler.savePetTeam` | 保存竞技场宠物阵容 | [PVP与竞技 · 竞技场·奖励与扫荡](features/pvp.md#竞技场奖励与扫荡) |
| 562 | `scene.petArenaHandler.sweep` | 竞技场宠物扫荡 | [PVP与竞技 · 竞技场·奖励与扫荡](features/pvp.md#竞技场奖励与扫荡) |
| 563 | `scene.petArenaHandler.updateArenaFightPower` | 更新竞技场战力 † | [宠物与坐骑 · 宠物竞技场·参赛与战斗](features/pet.md#宠物竞技场参赛与战斗) |
| 564 | `scene.petHandler.activeBadge` | 激活宠物勋章 | [宠物与坐骑 · 宠物勋章](features/pet.md#宠物勋章) |
| 565 | `scene.petHandler.activePetFacade` | 激活坐骑外形 | [宠物与坐骑 · 坐骑获取与外形](features/pet.md#坐骑获取与外形) |
| 566 | `scene.petHandler.advancePetElf` | 真灵进化 | [宠物与坐骑 · 真灵培养](features/pet.md#真灵培养) |
| 567 | `scene.petHandler.beginChallengeDungeon` | 开始宠物挑战副本 | [宠物与坐骑 · 宠物捕捉与挑战](features/pet.md#宠物捕捉与挑战) |
| 568 | `scene.petHandler.cancelMateApply` | 取消配对申请 | [宠物与坐骑 · 宠物繁殖](features/pet.md#宠物繁殖) |
| 569 | `scene.petHandler.capture` | 捕捉宠物 | [宠物与坐骑 · 宠物捕捉与挑战](features/pet.md#宠物捕捉与挑战) |
| 570 | `scene.petHandler.changeName` | 坐骑改名 | [宠物与坐骑 · 坐骑获取与外形](features/pet.md#坐骑获取与外形) |
| 571 | `scene.petHandler.changePetFacade` | 切换坐骑外形 | [宠物与坐骑 · 坐骑获取与外形](features/pet.md#坐骑获取与外形) |
| 572 | `scene.petHandler.changeSex` | 坐骑性别切换 | [宠物与坐骑 · 坐骑获取与外形](features/pet.md#坐骑获取与外形) |
| 573 | `scene.petHandler.choosePetElfLotteryWish` | 选择聚灵心愿 | [宠物与坐骑 · 聚灵](features/pet.md#聚灵) |
| 574 | `scene.petHandler.collect` | 开始采集 | [活动与休闲 · 采集玩法](features/activity.md#采集玩法) |
| 575 | `scene.petHandler.collectFinishWithTicket` | 点券完成采集 | [活动与休闲 · 采集玩法](features/activity.md#采集玩法) |
| 576 | `scene.petHandler.confirmResetPetAttr` | 确认重置坐骑属性 | [宠物与坐骑 · 坐骑进化与培养](features/pet.md#坐骑进化与培养) |
| 577 | `scene.petHandler.enableSwitch` | 开启 / 关闭骑乘 | [宠物与坐骑 · 坐骑获取与外形](features/pet.md#坐骑获取与外形) |
| 578 | `scene.petHandler.endChallengeDugeon` | 结束宠物挑战副本 | [宠物与坐骑 · 宠物捕捉与挑战](features/pet.md#宠物捕捉与挑战) |
| 579 | `scene.petHandler.evolve` | 坐骑进化 | [宠物与坐骑 · 坐骑进化与培养](features/pet.md#坐骑进化与培养) |
| 580 | `scene.petHandler.finishMate` | 完成宠物配对 | [宠物与坐骑 · 宠物繁殖](features/pet.md#宠物繁殖) |
| 581 | `scene.petHandler.free` | 放生坐骑 | [宠物与坐骑 · 坐骑获取与外形](features/pet.md#坐骑获取与外形) |
| 582 | `scene.petHandler.freePetElf` | 放生真灵 | [宠物与坐骑 · 真灵培养](features/pet.md#真灵培养) |
| 583 | `scene.petHandler.getCollectPhotoReward` | 领取图鉴奖励 | [活动与休闲 · 采集玩法](features/activity.md#采集玩法) |
| 584 | `scene.petHandler.getCollectReward` | 领取采集奖励 | [活动与休闲 · 采集玩法](features/activity.md#采集玩法) |
| 585 | `scene.petHandler.getPetFightPower` | 查询宠物战力 | [宠物与坐骑 · 宠物战力](features/pet.md#宠物战力) |
| 586 | `scene.petHandler.getRecommendMate` | 获取推荐配对 | [宠物与坐骑 · 宠物繁殖](features/pet.md#宠物繁殖) |
| 587 | `scene.petHandler.mateApply` | 发起配对 | [宠物与坐骑 · 宠物繁殖](features/pet.md#宠物繁殖) |
| 588 | `scene.petHandler.petElfLottery` | 聚灵 | [宠物与坐骑 · 聚灵](features/pet.md#聚灵) |
| 589 | `scene.petHandler.petHorseSwitch` | 宠物 / 坐骑切换 | [宠物与坐骑 · 坐骑获取与外形](features/pet.md#坐骑获取与外形) |
| 590 | `scene.petHandler.putOnEquip` | 给宠物穿装备 | [宠物与坐骑 · 宠物装备](features/pet.md#宠物装备) |
| 591 | `scene.petHandler.rebirthPetElf` | 真灵转生 | [宠物与坐骑 · 真灵培养](features/pet.md#真灵培养) |
| 592 | `scene.petHandler.rebirthWithPlayer` | 与玩家宠物转生 | [宠物与坐骑 · 宠物转生](features/pet.md#宠物转生) |
| 593 | `scene.petHandler.rebirthWithSelf` | 与自身宠物转生 | [宠物与坐骑 · 宠物转生](features/pet.md#宠物转生) |
| 594 | `scene.petHandler.rebirthWithSystem` | 与系统宠物转生 | [宠物与坐骑 · 宠物转生](features/pet.md#宠物转生) |
| 595 | `scene.petHandler.refinePetElf` | 真灵精炼 | [宠物与坐骑 · 真灵培养](features/pet.md#真灵培养) |
| 596 | `scene.petHandler.removePassivitySkill` | 移除被动技能 | [宠物与坐骑 · 坐骑技能](features/pet.md#坐骑技能) |
| 597 | `scene.petHandler.removePetAlbum` | 移除宠物相册 | [活动与休闲 · 采集玩法](features/activity.md#采集玩法) |
| 598 | `scene.petHandler.replaceBadge` | 替换宠物勋章 | [宠物与坐骑 · 宠物勋章](features/pet.md#宠物勋章) |
| 599 | `scene.petHandler.resetCollect` | 重置采集数据 | [活动与休闲 · 采集玩法](features/activity.md#采集玩法) |
| 600 | `scene.petHandler.resetPetChallengeDungeon` | 重置宠物塔挑战 | [宠物与坐骑 · 宠物塔](features/pet.md#宠物塔) |
| 601 | `scene.petHandler.resetPreLayer` | 宠物塔回到上一层 | [宠物与坐骑 · 宠物塔](features/pet.md#宠物塔) |
| 602 | `scene.petHandler.savePetDungeonTeam` | 保存宠物塔阵容 | [宠物与坐骑 · 宠物塔](features/pet.md#宠物塔) |
| 603 | `scene.petHandler.setShowFace` | 设置骑乘显示 | [宠物与坐骑 · 坐骑获取与外形](features/pet.md#坐骑获取与外形) |
| 604 | `scene.petHandler.studyAoyi` | 学习奥义技能 | [宠物与坐骑 · 坐骑技能](features/pet.md#坐骑技能) |
| 605 | `scene.petHandler.studyPassivitySkill` | 学习被动技能 | [宠物与坐骑 · 坐骑技能](features/pet.md#坐骑技能) |
| 606 | `scene.petHandler.studySkill` | 学习主动技能 | [宠物与坐骑 · 坐骑技能](features/pet.md#坐骑技能) |
| 607 | `scene.petHandler.takeOffEquip` | 脱下宠物装备 | [宠物与坐骑 · 宠物装备](features/pet.md#宠物装备) |
| 608 | `scene.petHandler.toNextLayer` | 宠物塔前往下一层 | [宠物与坐骑 · 宠物塔](features/pet.md#宠物塔) |
| 609 | `scene.petHandler.tryResetPetAttr` | 预览重置坐骑属性 | [宠物与坐骑 · 坐骑进化与培养](features/pet.md#坐骑进化与培养) |
| 610 | `scene.petHandler.upgradeAoyi` | 升级奥义技能 | [宠物与坐骑 · 坐骑技能](features/pet.md#坐骑技能) |
| 611 | `scene.petHandler.upgradePassivitySkill` | 升级被动技能 | [宠物与坐骑 · 坐骑技能](features/pet.md#坐骑技能) |
| 612 | `scene.petHandler.upgradeSkill` | 升级主动技能 | [宠物与坐骑 · 坐骑技能](features/pet.md#坐骑技能) |
| 613 | `scene.petPvpHandler.addSysPetLv` | 添加系统宠物等级 † | [宠物与坐骑 · 宠物PVP奖励](features/pet.md#宠物pvp奖励) |
| 614 | `scene.petPvpHandler.getMyPVPRank` | 查询我的宠物PVP排行 | [宠物与坐骑 · 宠物PVP匹配与排行](features/pet.md#宠物pvp匹配与排行) |
| 615 | `scene.petPvpHandler.getPVPRank` | 查询宠物PVP排行 | [宠物与坐骑 · 宠物PVP匹配与排行](features/pet.md#宠物pvp匹配与排行) |
| 616 | `scene.petPvpHandler.getPetPVPInfo` | 拉取宠物PVP信息 | [宠物与坐骑 · 宠物PVP匹配与排行](features/pet.md#宠物pvp匹配与排行) |
| 617 | `scene.petPvpHandler.getPvpReward` | 领取宠物PVP奖励 † | [宠物与坐骑 · 宠物PVP奖励](features/pet.md#宠物pvp奖励) |
| 618 | `scene.petPvpHandler.matchCancel` | 取消PVP匹配 | [宠物与坐骑 · 宠物PVP匹配与排行](features/pet.md#宠物pvp匹配与排行) |
| 619 | `scene.petPvpHandler.matchStart` | 发起PVP匹配 | [宠物与坐骑 · 宠物PVP匹配与排行](features/pet.md#宠物pvp匹配与排行) |
| 620 | `scene.petPvpHandler.setBattleGroup` | 设置宠物出战组 | [宠物与坐骑 · 宠物出战编组](features/pet.md#宠物出战编组) |
| 621 | `scene.petPvpHandler.setPetLib` | 设置宠物库 | [宠物与坐骑 · 宠物出战编组](features/pet.md#宠物出战编组) |
| 622 | `scene.petPvpHandler.setTallyGroup` | 设置战旗组 | [宠物与坐骑 · 宠物出战编组](features/pet.md#宠物出战编组) |
| 623 | `scene.petPvpHandler.setTianFuGroup` | 设置天赋组 | [宠物与坐骑 · 宠物出战编组](features/pet.md#宠物出战编组) |
| 624 | `scene.petWorldCupHandler.beginPetWorldCupAreaBattle` | 开始宠物世界杯分区赛 | [宠物与坐骑 · 宠物世界杯·赛程](features/pet.md#宠物世界杯赛程) |
| 625 | `scene.petWorldCupHandler.beginPetWorldCupBattle` | 开始宠物世界杯决赛 | [宠物与坐骑 · 宠物世界杯·赛程](features/pet.md#宠物世界杯赛程) |
| 626 | `scene.petWorldCupHandler.endPetWorldCupAreaBattle` | 结束宠物世界杯分区赛 | [宠物与坐骑 · 宠物世界杯·赛程](features/pet.md#宠物世界杯赛程) |
| 627 | `scene.petWorldCupHandler.endPetWorldCupBattle` | 结束宠物世界杯决赛 | [宠物与坐骑 · 宠物世界杯·赛程](features/pet.md#宠物世界杯赛程) |
| 628 | `scene.petWorldCupHandler.genPetWorldCupAreaData` | 生成宠物世界杯分区数据 | [宠物与坐骑 · 宠物世界杯·赛程](features/pet.md#宠物世界杯赛程) |
| 629 | `scene.petWorldCupHandler.genPetWorldCupData` | 生成宠物世界杯数据 | [宠物与坐骑 · 宠物世界杯·赛程](features/pet.md#宠物世界杯赛程) |
| 630 | `scene.petWorldCupHandler.getPetWorldCupAreaData` | 拉取世界杯分区数据 | [宠物与坐骑 · 宠物世界杯·数据与竞猜](features/pet.md#宠物世界杯数据与竞猜) |
| 631 | `scene.petWorldCupHandler.getPetWorldCupData` | 拉取世界杯决赛数据 | [宠物与坐骑 · 宠物世界杯·数据与竞猜](features/pet.md#宠物世界杯数据与竞猜) |
| 632 | `scene.petWorldCupHandler.getPetWorldCupRank` | 拉取世界杯排行 | [宠物与坐骑 · 宠物世界杯·数据与竞猜](features/pet.md#宠物世界杯数据与竞猜) |
| 633 | `scene.petWorldCupHandler.getWorldCupConfig` | 拉取世界杯配置 | [宠物与坐骑 · 宠物世界杯·数据与竞猜](features/pet.md#宠物世界杯数据与竞猜) |
| 634 | `scene.petWorldCupHandler.guessChampion` | 竞猜冠军 | [宠物与坐骑 · 宠物世界杯·数据与竞猜](features/pet.md#宠物世界杯数据与竞猜) |
| 635 | `scene.petWorldCupHandler.sendRankReward` | 发放世界杯排行奖励 † | [宠物与坐骑 · 宠物世界杯·赛程](features/pet.md#宠物世界杯赛程) |
| 636 | `scene.petWorldCupHandler.updatePetWorldCupTeam` | 保存世界杯阵容 | [宠物与坐骑 · 宠物世界杯·数据与竞猜](features/pet.md#宠物世界杯数据与竞猜) |
| 637 | `scene.pvp2Handler.getMyPVP2Rank` | 查询我的PVP2排行 | [PVP与竞技 · PVP匹配（二代·单人/组队）](features/pvp.md#pvp匹配二代单人组队) |
| 638 | `scene.pvp2Handler.getPVP2Rank` | 查询PVP2排行 | [PVP与竞技 · PVP匹配（二代·单人/组队）](features/pvp.md#pvp匹配二代单人组队) |
| 639 | `scene.pvp2Handler.getPvp2Reward` | 领取PVP2奖励 | [PVP与竞技 · PVP匹配（二代·单人/组队）](features/pvp.md#pvp匹配二代单人组队) |
| 640 | `scene.pvp2Handler.matchCancel` | 取消PVP2匹配 | [PVP与竞技 · PVP匹配（二代·单人/组队）](features/pvp.md#pvp匹配二代单人组队) |
| 641 | `scene.pvp2Handler.robotPVPFinish` | PVP2机器人战斗结束 † | [PVP与竞技 · PVP匹配（二代·单人/组队）](features/pvp.md#pvp匹配二代单人组队) |
| 642 | `scene.pvp2Handler.singleMatchStart` | 单人PVP2匹配开始 | [PVP与竞技 · PVP匹配（二代·单人/组队）](features/pvp.md#pvp匹配二代单人组队) |
| 643 | `scene.pvp2Handler.teamMatchStar` | 组队PVP2匹配开始 | [PVP与竞技 · PVP匹配（二代·单人/组队）](features/pvp.md#pvp匹配二代单人组队) |
| 644 | `scene.pvpHandler.getMyPVPRank` | 查询我的PVP排行 | [PVP与竞技 · PVP匹配（一代）](features/pvp.md#pvp匹配一代) |
| 645 | `scene.pvpHandler.getPVPRank` | 查询PVP排行 | [PVP与竞技 · PVP匹配（一代）](features/pvp.md#pvp匹配一代) |
| 646 | `scene.pvpHandler.getPvpReward` | 领取PVP奖励 | [PVP与竞技 · PVP匹配（一代）](features/pvp.md#pvp匹配一代) |
| 647 | `scene.pvpHandler.matchCancel` | 取消PVP匹配 | [PVP与竞技 · PVP匹配（一代）](features/pvp.md#pvp匹配一代) |
| 648 | `scene.pvpHandler.matchStart` | 发起PVP匹配 | [PVP与竞技 · PVP匹配（一代）](features/pvp.md#pvp匹配一代) |
| 649 | `scene.pvpHandler.robotPVPFinish` | PVP机器人战斗结束 | [PVP与竞技 · PVP匹配（一代）](features/pvp.md#pvp匹配一代) |
| 650 | `scene.questHandler.acceptQuest` | 接取任务 | [系统与社交 · 任务接取与提交](features/system.md#任务接取与提交) |
| 651 | `scene.questHandler.activeAddQuestProgress` | 推进任务进度 | [系统与社交 · 任务进度](features/system.md#任务进度) |
| 652 | `scene.questHandler.commitQuest` | 提交任务 | [系统与社交 · 任务接取与提交](features/system.md#任务接取与提交) |
| 653 | `scene.questHandler.getAchievementReward` | 领取成就奖励 | [系统与社交 · 成就](features/system.md#成就) |
| 654 | `scene.questHandler.getQuestList` | 拉取任务列表 † | [系统与社交 · 任务接取与提交](features/system.md#任务接取与提交) |
| 655 | `scene.questHandler.getWantedQuestList` | 拉取悬赏任务列表 | [系统与社交 · 任务接取与提交](features/system.md#任务接取与提交) |
| 656 | `scene.questHandler.giveUpQuest` | 放弃任务 | [系统与社交 · 任务接取与提交](features/system.md#任务接取与提交) |
| 657 | `scene.rankHandler.getAllTop1` | 拉取全服榜首 † | [系统与社交 · 排行榜](features/system.md#排行榜) |
| 658 | `scene.rankHandler.getMyAchievementRank` | 查询我的成就排行 | [系统与社交 · 成就](features/system.md#成就) |
| 659 | `scene.rankHandler.getMyRank` | 查询我的职业排行 | [系统与社交 · 职业排行](features/system.md#职业排行) |
| 660 | `scene.rankHandler.getMyRankNew` | 查询新版职业排行 | [系统与社交 · 职业排行](features/system.md#职业排行) |
| 661 | `scene.rankHandler.getNewRankRewards` | 领取排行奖励 | [系统与社交 · 职业排行](features/system.md#职业排行) |
| 662 | `scene.rankHandler.getRank` | 拉取排行榜 | [系统与社交 · 排行榜](features/system.md#排行榜) |
| 663 | `scene.rebirthTowerHandler.endChallenge` | 结束轮回试炼挑战 | [副本与PVE · 轮回试炼·挑战与排行](features/battle.md#轮回试炼挑战与排行) |
| 664 | `scene.rebirthTowerHandler.getHistory` | 查询点赞历史 | [系统与社交 · 个人名片与互动](features/system.md#个人名片与互动) |
| 665 | `scene.rebirthTowerHandler.getMyRebirthRank` | 拉取我的轮回试炼排行 † | [副本与PVE · 轮回试炼·挑战与排行](features/battle.md#轮回试炼挑战与排行) |
| 666 | `scene.rebirthTowerHandler.getRank` | 拉取轮回试炼排行 | [副本与PVE · 轮回试炼·投票与奖励](features/battle.md#轮回试炼投票与奖励) |
| 667 | `scene.rebirthTowerHandler.getReward` | 领取轮回试炼奖励 | [副本与PVE · 轮回试炼·投票与奖励](features/battle.md#轮回试炼投票与奖励) |
| 668 | `scene.rebirthTowerHandler.getVoteInfo` | 拉取试炼投票信息 | [副本与PVE · 轮回试炼·投票与奖励](features/battle.md#轮回试炼投票与奖励) |
| 669 | `scene.rebirthTowerHandler.openChallenge` | 开启轮回试炼挑战 | [副本与PVE · 轮回试炼·挑战与排行](features/battle.md#轮回试炼挑战与排行) |
| 670 | `scene.rebirthTowerHandler.vote` | 轮回试炼投票 | [副本与PVE · 轮回试炼·投票与奖励](features/battle.md#轮回试炼投票与奖励) |
| 671 | `scene.recordHandler.bagToSuperWarehouse` | 背包转超级仓库 | [系统与社交 · 仓库转移](features/system.md#仓库转移) |
| 672 | `scene.recordHandler.bagToWarehouse` | 背包转仓库 | [系统与社交 · 仓库转移](features/system.md#仓库转移) |
| 673 | `scene.recordHandler.openPack` | 扩展背包 | [系统与社交 · 背包管理](features/system.md#背包管理) |
| 674 | `scene.recordHandler.reportCheat` | 举报外挂 | [系统与社交 · 举报](features/system.md#举报) |
| 675 | `scene.recordHandler.strongLuckRefine` | 强运洗炼 | [角色养成 · 强运洗炼](features/role.md#强运洗炼) |
| 676 | `scene.recordHandler.superWarehouseToBag` | 超级仓库转背包 | [系统与社交 · 仓库转移](features/system.md#仓库转移) |
| 677 | `scene.recordHandler.syncBagAndWarehouse` | 同步背包与仓库 | [系统与社交 · 仓库转移](features/system.md#仓库转移) |
| 678 | `scene.recordHandler.warehouseToBag` | 仓库转背包 | [系统与社交 · 仓库转移](features/system.md#仓库转移) |
| 679 | `scene.shopHandler.batchBuyMall` | 批量购买商城商品 | [商店与充值 · 商城购买](features/shop.md#商城购买) |
| 680 | `scene.shopHandler.buy` | 充值下单 | [商店与充值 · 充值与返利](features/shop.md#充值与返利) |
| 681 | `scene.shopHandler.buyBlackMarket` | 购买黑市商品 | [商店与充值 · 黑市](features/shop.md#黑市) |
| 682 | `scene.shopHandler.buyBlackMarket_activity` | 购买黑市活动商品 † | [商店与充值 · 黑市·活动商店](features/shop.md#黑市活动商店) |
| 683 | `scene.shopHandler.buyBuff` | 购买BUFF | [商店与充值 · 商城购买](features/shop.md#商城购买) |
| 684 | `scene.shopHandler.buyGlobalLimitShop` | 购买限时限购商品 | [活动与休闲 · 双11活动](features/activity.md#双11活动) |
| 685 | `scene.shopHandler.buyMall` | 购买商城商品 | [商店与充值 · 商城购买](features/shop.md#商城购买) |
| 686 | `scene.shopHandler.buyMonthCard` | 购买月卡 | [商店与充值 · 月卡](features/shop.md#月卡) |
| 687 | `scene.shopHandler.buyMysteryShop` | 购买神密商店商品 | [商店与充值 · 神密商店](features/shop.md#神密商店) |
| 688 | `scene.shopHandler.buyMysteryShopCount` | 购买神密商店次数 | [商店与充值 · 神密商店](features/shop.md#神密商店) |
| 689 | `scene.shopHandler.double11Buy` | 双11购买 | [活动与休闲 · 双11抽奖(2018)](features/activity.md#双11抽奖2018) |
| 690 | `scene.shopHandler.forceRefreshBlackMarket` | 强制刷新黑市 | [商店与充值 · 黑市](features/shop.md#黑市) |
| 691 | `scene.shopHandler.forceRefreshBlackMarket_activity` | 强制刷新黑市活动商店 † | [商店与充值 · 黑市·活动商店](features/shop.md#黑市活动商店) |
| 692 | `scene.shopHandler.freeForceRefreshBlackMarket` | 免费强制刷新黑市 | [商店与充值 · 黑市](features/shop.md#黑市) |
| 693 | `scene.shopHandler.freeForceRefreshBlackMarket_activity` | 免费强制刷新黑市活动商店 † | [商店与充值 · 黑市·活动商店](features/shop.md#黑市活动商店) |
| 694 | `scene.shopHandler.getBlackMarket` | 拉取黑市信息 | [商店与充值 · 黑市](features/shop.md#黑市) |
| 695 | `scene.shopHandler.getBlackMarket_activity` | 拉取黑市活动商店信息 † | [商店与充值 · 黑市·活动商店](features/shop.md#黑市活动商店) |
| 696 | `scene.shopHandler.getLimitShopInfo` | 拉取限时商店信息 | [活动与休闲 · 双11活动](features/activity.md#双11活动) |
| 697 | `scene.shopHandler.getMysteryShop` | 拉取神密商店信息 | [商店与充值 · 神密商店](features/shop.md#神密商店) |
| 698 | `scene.skillHandler.equipSecretSill` | 装备秘技 | [角色养成 · 秘技](features/role.md#秘技) |
| 699 | `scene.skillHandler.resetSecretSkill` | 重置秘技 | [角色养成 · 秘技](features/role.md#秘技) |
| 700 | `scene.skillHandler.secretItemResolve` | 秘技道具分解 | [角色养成 · 宝石与道具分解](features/role.md#宝石与道具分解) |
| 701 | `scene.skillHandler.skillUpgrade` | 技能升级 | [角色养成 · 职业技能](features/role.md#职业技能) |
| 702 | `scene.skillHandler.upgradeSecretSkill` | 升级秘技 | [角色养成 · 秘技](features/role.md#秘技) |
| 703 | `scene.socialHandler.setBackupName` | 设置备用名 | [系统与社交 · 社交信息与设置](features/system.md#社交信息与设置) |
| 704 | `scene.titleHandler.activeTitle` | 激活称号 | [角色养成 · 称号](features/role.md#称号) |
| 705 | `scene.tongtianHandler.beginAttack` | 通天河开始攻打 | [副本与PVE · 通天河·护送与攻打](features/battle.md#通天河护送与攻打) |
| 706 | `scene.tongtianHandler.endAttack` | 通天河结束攻打 | [副本与PVE · 通天河·护送与攻打](features/battle.md#通天河护送与攻打) |
| 707 | `scene.tongtianHandler.escort` | 发起护送 | [副本与PVE · 通天河·护送与攻打](features/battle.md#通天河护送与攻打) |
| 708 | `scene.tongtianHandler.escortWithHire` | 点券护送 † | [副本与PVE · 通天河·护送与攻打](features/battle.md#通天河护送与攻打) |
| 709 | `scene.tongtianHandler.finishNow` | 立即完成护送 | [副本与PVE · 通天河·护送与攻打](features/battle.md#通天河护送与攻打) |
| 710 | `scene.tongtianHandler.freshEscortGood` | 刷新护送目标 | [副本与PVE · 通天河·护送与攻打](features/battle.md#通天河护送与攻打) |
| 711 | `scene.tongtianHandler.freshEscortGoodWithTicket` | 点券刷新护送目标 | [副本与PVE · 通天河·护送与攻打](features/battle.md#通天河护送与攻打) |
| 712 | `scene.tongtianHandler.getEscortList` | 拉取护送列表 | [副本与PVE · 通天河·护送与攻打](features/battle.md#通天河护送与攻打) |
| 713 | `scene.tongtianHandler.getHireData` | 拉取雇佣数据 † | [副本与PVE · 通天河·雇佣与劫掠](features/battle.md#通天河雇佣与劫掠) |
| 714 | `scene.tongtianHandler.getHiredList` | 拉取雇佣列表 | [副本与PVE · 通天河·雇佣与劫掠](features/battle.md#通天河雇佣与劫掠) |
| 715 | `scene.tongtianHandler.getLog` | 拉取通天河日志 | [副本与PVE · 通天河·雇佣与劫掠](features/battle.md#通天河雇佣与劫掠) |
| 716 | `scene.tongtianHandler.getMyHiredCount` | 查询我的雇佣数 | [副本与PVE · 通天河·雇佣与劫掠](features/battle.md#通天河雇佣与劫掠) |
| 717 | `scene.tongtianHandler.getMyRobEvent` | 查询我的劫掠事件 | [副本与PVE · 通天河·雇佣与劫掠](features/battle.md#通天河雇佣与劫掠) |
| 718 | `scene.tongtianHandler.getReward` | 领取护送奖励 | [副本与PVE · 通天河·护送与攻打](features/battle.md#通天河护送与攻打) |
| 719 | `scene.tongtianHandler.getRobEvent` | 查询劫掠奖励 | [副本与PVE · 通天河·雇佣与劫掠](features/battle.md#通天河雇佣与劫掠) |
| 720 | `scene.tongtianHandler.hireApply` | 申请雇佣 | [副本与PVE · 通天河·雇佣与劫掠](features/battle.md#通天河雇佣与劫掠) |
| 721 | `scene.userHandler.canUseTicket` | 查询点券可用 | [系统与社交 · 用户通用能力](features/system.md#用户通用能力) |
| 722 | `scene.userHandler.cancelReset2ndPwdCD` | 取消重置二级密码 | [系统与社交 · 二级密码](features/system.md#二级密码) |
| 723 | `scene.userHandler.change2ndPwd` | 修改二级密码 | [系统与社交 · 二级密码](features/system.md#二级密码) |
| 724 | `scene.userHandler.chat` | 私聊 | [系统与社交 · 私聊](features/system.md#私聊) |
| 725 | `scene.userHandler.checkFilterword` | 敏感词校验 | [系统与社交 · 用户通用能力](features/system.md#用户通用能力) |
| 726 | `scene.userHandler.clientClick` | 上报客户端点击 | [系统与社交 · 用户通用能力](features/system.md#用户通用能力) |
| 727 | `scene.userHandler.create2ndPwd` | 创建二级密码 | [系统与社交 · 二级密码](features/system.md#二级密码) |
| 728 | `scene.userHandler.criticise` | 点评 | [系统与社交 · 个人名片与互动](features/system.md#个人名片与互动) |
| 729 | `scene.userHandler.criticiseTop1Like` | 给榜首点赞 | [系统与社交 · 用户通用能力](features/system.md#用户通用能力) |
| 730 | `scene.userHandler.enterScene` | 进入场景 | [系统与社交 · 用户通用能力](features/system.md#用户通用能力) |
| 731 | `scene.userHandler.forceReset2ndPwd` | 强制重置二级密码 | [系统与社交 · 二级密码](features/system.md#二级密码) |
| 732 | `scene.userHandler.getCurDateTime` | 获取服务器时间 | [系统与社交 · 用户通用能力](features/system.md#用户通用能力) |
| 733 | `scene.userHandler.getNewRoleVote` | 拉取新角色投票信息 | [活动与休闲 · 新角色投票](features/activity.md#新角色投票) |
| 734 | `scene.userHandler.getVote` | 拉取投票信息 | [活动与休闲 · 玩家投票](features/activity.md#玩家投票) |
| 735 | `scene.userHandler.newRoleVote` | 新角色投票 | [活动与休闲 · 新角色投票](features/activity.md#新角色投票) |
| 736 | `scene.userHandler.reset2ndPwd` | 重置二级密码 | [系统与社交 · 二级密码](features/system.md#二级密码) |
| 737 | `scene.userHandler.saveClientStore` | 保存客户端设置 | [系统与社交 · 用户通用能力](features/system.md#用户通用能力) |
| 738 | `scene.userHandler.setHideList` | 设置隐藏名单 | [系统与社交 · 个人名片与互动](features/system.md#个人名片与互动) |
| 739 | `scene.userHandler.vote` | 投票 | [活动与休闲 · 玩家投票](features/activity.md#玩家投票) |
| 740 | `scene.userHandler.zmreport` | 举报玩家 | [系统与社交 · 举报](features/system.md#举报) |
| 741 | `scene.userMazeHandler.batchUnlockSkin` | 批量解锁迷宫皮肤 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 742 | `scene.userMazeHandler.beginChallenge` | 开始自由迷宫挑战 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 743 | `scene.userMazeHandler.buyItem` | 自由迷宫购买道具 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 744 | `scene.userMazeHandler.changeName` | 自由迷宫改名 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 745 | `scene.userMazeHandler.endChallenge` | 结束自由迷宫挑战 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 746 | `scene.userMazeHandler.getMazeData` | 拉取用户迷宫数据 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 747 | `scene.userMazeHandler.getMyUserMaze` | 拉取我的自由迷宫 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 748 | `scene.userMazeHandler.getRank` | 拉取自由迷宫排行 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 749 | `scene.userMazeHandler.recommend` | 推荐自由迷宫 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 750 | `scene.userMazeHandler.saveMaze` | 保存发布的迷宫 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 751 | `scene.userMazeHandler.unlockPos` | 解锁迷宫格位 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 752 | `scene.userMazeHandler.unlockSkin` | 解锁自由迷宫皮肤 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 753 | `scene.userMazeHandler.useItem` | 使用自由迷宫道具 | [副本与PVE · 自由迷宫（玩家自建关卡）](features/battle.md#自由迷宫玩家自建关卡) |
| 754 | `scene.wingHandler.activeFacade` | 激活翅膀外形 | [角色养成 · 翅膀外形](features/role.md#翅膀外形) |
| 755 | `scene.wingHandler.changeFacade` | 切换翅膀外形 | [角色养成 · 翅膀外形](features/role.md#翅膀外形) |
| 756 | `scene.wingHandler.discard` | 分解羽毛 | [角色养成 · 翅膀升级与进阶](features/role.md#翅膀升级与进阶) |
| 757 | `scene.wingHandler.featherRest` | 羽毛培养 | [角色养成 · 翅膀羽毛培养](features/role.md#翅膀羽毛培养) |
| 758 | `scene.wingHandler.featherSureRest` | 确认羽毛培养 | [角色养成 · 翅膀羽毛培养](features/role.md#翅膀羽毛培养) |
| 759 | `scene.wingHandler.featherTicketRest` | 点券羽毛培养 | [角色养成 · 翅膀羽毛培养](features/role.md#翅膀羽毛培养) |
| 760 | `scene.wingHandler.featherVIPRest` | VIP羽毛培养 | [角色养成 · 翅膀羽毛培养](features/role.md#翅膀羽毛培养) |
| 761 | `scene.wingHandler.feathterAdvance` | 翅膀进阶 | [角色养成 · 翅膀升级与进阶](features/role.md#翅膀升级与进阶) |
| 762 | `scene.wingHandler.inlay` | 镶嵌翅膀宝石 | [角色养成 · 翅膀宝石](features/role.md#翅膀宝石) |
| 763 | `scene.wingHandler.oneKeyDiscard` | 一键分解羽毛 | [角色养成 · 翅膀升级与进阶](features/role.md#翅膀升级与进阶) |
| 764 | `scene.wingHandler.uninlay` | 摘除翅膀宝石 | [角色养成 · 翅膀宝石](features/role.md#翅膀宝石) |
| 765 | `scene.wingHandler.upgrade` | 翅膀升级 | [角色养成 · 翅膀升级与进阶](features/role.md#翅膀升级与进阶) |
| 766 | `scene.wingHandler.upgradeWingSkill` | 升级翅膀技能 | [角色养成 · 翅膀技能](features/role.md#翅膀技能) |
| 767 | `scene.worldBossHandler.attack` | 攻打世界BOSS | [副本与PVE · 世界BOSS](features/battle.md#世界boss) |
| 768 | `scene.worldBossHandler.buyWorldBossCnt` | 购买世界BOSS次数 | [副本与PVE · 世界BOSS](features/battle.md#世界boss) |
| 769 | `scene.worldBossHandler.exitWorldBossCopy` | 退出世界BOSS副本 | [副本与PVE · 世界BOSS](features/battle.md#世界boss) |
| 770 | `scene.worldBossHandler.getWorldBossRoomList` | 拉取世界BOSS房间列表 | [副本与PVE · 世界BOSS](features/battle.md#世界boss) |
| 771 | `scene.worldBossHandler.joinWorldBossCopy` | 加入世界BOSS副本 | [副本与PVE · 世界BOSS](features/battle.md#世界boss) |
| 772 | `social.socialHandler.getAddFriendRequestInfo` | 获取好友申请信息 | [系统与社交 · 好友与申请](features/system.md#好友与申请) |
| 773 | `social.socialHandler.getFriendType` | 查询好友关系 | [系统与社交 · 社交信息与设置](features/system.md#社交信息与设置) |
| 774 | `social.socialHandler.getSocialInfo` | 拉取好友列表 | [系统与社交 · 好友与申请](features/system.md#好友与申请) |
| 775 | `social.socialHandler.processAddFriendRequest` | 处理好友申请 | [系统与社交 · 好友与申请](features/system.md#好友与申请) |
| 776 | `social.socialHandler.removeAllAddFriendRequest` | 清空好友申请 | [系统与社交 · 好友与申请](features/system.md#好友与申请) |
| 777 | `social.socialHandler.removeSocialFriend` | 移除好友 | [系统与社交 · 好友与申请](features/system.md#好友与申请) |
| 778 | `social.socialHandler.requestAddFriend` | 发起好友申请 | [系统与社交 · 好友与申请](features/system.md#好友与申请) |

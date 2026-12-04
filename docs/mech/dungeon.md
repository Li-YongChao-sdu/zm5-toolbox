# 机制 · 副本

> 自 `GAME-REF.md` §6 迁出（2026-10-16）；2026-11-14 按主题拆出两份：
> [`dungeon-run.md`](dungeon-run.md)（默认值 / 次数 / 背包闸）与 [`sweep.md`](sweep.md)（扫荡）。
> 本文件保留核心：怎么进本、怎么结算、四族 / 活动 boss 关卡、道具栏闸门、镇妖塔。
> 详细方案 `docs/archive/DUNGEON-PLAN.md`。

## 先看：两条容易复发的错话

这两句在旧注释 / 旧文档 / 以及若干次 AI 分析里都出现过，**都是错的**，看到就改：

1. 「镇妖塔掉落**事前不可知**，所以没法判背包」→ 错。`towerDropId` 写得很清楚，能算上界。
2. 「镇妖塔可以**逐塔停**（更细粒度更省次数）」→ 错。逐塔停 = **白烧一整轮**（次数在第 1 座就扣了）。

---

## 单人副本 / 模拟通关

**单人副本 / 模拟通关**（详细方案 `docs/archive/DUNGEON-PLAN.md`）：
* **关卡主表 = `Dungeon`**（`mid` = id；列 `needLevel/prevId/difficult/type/closeType/isShowList/isShow/consume_type/subType/count/dailyCountMax/sceneId/fromId/comefromId/dropId`）。
  存档：`info.dungeon`（普通）+ `info.chapter.dungeon`（战记）→ `passNum/dailyCount/star`（`LevelRecordVO`）。
* **三档关卡（`difficult`）= 0 普通 / 1 精英 / 2 噩梦**（铁证 `modules/createTeam/view/TeamRoomView.as:150` 用 `difficult` 索引 `["","精英","噩梦"]`）：
  **普通关 = 主线链**（从 id=1 顺 `nextId` 走到哨兵，共 80 关，`isShowList=0`、不在任何列表；入口是城镇地图 `TownMap`）；精英/噩梦走 `isShowList==1`：

  | | 普通(0) | 精英(1) | 噩梦(2) |
  |---|---|---|---|
  | 定位 | 主线 | 每日挑战 | 高难 BOSS |
  | 数量/id | **80 关**，`1..80` | **80 关**，`30010..30800` | **27 关**，`40010..40270` |
  | 与普通关系 | 本体 | 1:1 同名（`30000+普通id×10`） | 每 3 关取 BOSS 档（`40000+普通id×10`） |
  | `isShowList` | 0（不进列表） | 1 | 1 |
  | `dailyCountMax` | 哨兵 `-1`（不限次） | **2**（每关） | 哨兵（进本不限次；**奖励**看共享宝箱池） |
  | 进本消耗 | 无 | 100 点券票（**仅"买额外次数"**） | 无 |
  | `closeType` | 2（前 18）/ 0 | 1 | 1 |
  | `getStar` | 1 | 1 | **0** |
  | 单人/组队 | 只能单人（`teamMaxNum=1`） | **只能单人**（`TeamDoorView.as:492` 对 `difficult==1` 隐藏组队按钮） | 可单人可多人（`teamMaxNum=2`） |
  | 入口 | 城镇地图 `TownMap` | 关卡列表 `battleEntry` / 队伍大厅 | 关卡列表 / 队伍大厅 |

* **进入门禁** `UserModelManager.getCanEnterLevel`（`:629-705`）：等级 `needLevel` → 每日次数（**仅当 `consume_type=="-1"` 且 `dailyCountMax>0` 才判**，`:653`）→ 消耗 `getHasEnoughConsume`（**只对 `consume_type=="item"` 查背包**，`:707-724`）→ `prevId` 全 `passNum≥1`。
  精英的每日次数另在 `GotoBattleCheckCmd.as:25-33`（`difficult==1` → "挑战次数已用尽"；由 `RequestProxy.as:270-272` 的 `openModule("battle")` 触发）。
  精英「买次数」= `scene.copyHandler.copyBuyCount`（花点券，`CreateTeamProxy.as:113-140`）；**付费，不做**。
* **前置关名必须带难度前缀**（2026-10-14 用户反馈：「精英雷罚殿」的提示写成 `需先通关「天雷门」「雷罚殿」`，分不出难度）：
  * **为什么**：精英与普通关**同名**（`30000+普通id×10`），而**精英/噩梦的 `prevId` 跨难度** ——
    精英关挂「同难度的上一关 **+** 普通档的同名关」，噩梦关挂「同难度的上一关 **+** 精英档的同名关」。实测配置：
    `Dungeon[30210 精英雷罚殿].prevId == "30200;21"`（= 精英天雷门 + 普通雷罚殿）、
    `Dungeon[40070 噩梦雷罚殿].prevId == "40060;30210"`（= 噩梦化世桥 + 精英雷罚殿）。
    全量统计（2026-10-14 实测 `Dungeon.json`）：**可选精英 80 关**（`isShowList=1`）**全部跨难度**
    —— 含首关 `30010` 碧玉径，其前置是**普通档** `1`（同名关）；**噩梦 27 关全部跨难度**
    —— 首关 `40010` 昆仑宫的前置是**精英档** `30090` 玉英宫；而**普通档 195 行一个都没有**
    （全是同难度）→ 所以只有精英/噩梦的提示会被加前缀。
  * **官方口径**：`TeamHallView.as:196-205` 是唯一的用户可见先例 —— 列出未通关的前置关时，
    `difficult==1` 拼 `"需要通关精英"`、`==2` 拼 `"需要通关噩梦"`，**紧接着直接拼关卡名**（`:205` `_loc3_ += _loc2_.name`，**无分隔符**）；
    `difficult==0/3/41` **不加任何前缀**（那几档的关名本身已自带「精英九宫玄塔-第1层」这类前缀）。
    于是显示成 `需先通关「精英天雷门」「雷罚殿」`。
  * ⚠️ `getCanEnterLevel:697` 的日志 `name + "未通过，无法进入" + name` **不带前缀**，那是 `SimpleTextLog` 调试输出，别照它抄。
  * 落地：`dungeon_modes.dart::dungeonDifficultyPrefix` / `dungeonTieredLevelName`（选择器置灰提示 + 编辑器「前置」列共用同一份）。
* **路由分流** `CreateBattleServerCmd.as:76-176`：`countdownMode>0`→镇妖塔 `demonTowerHandler.beginChallenge`；`isNewSkyTree`→`copyHandler.beginDungeonWing`；`isChapter`→`chapterRoleHandler.beginChapterDungeon`；`isCard`→`cardHandler.*`；
  **普通/精英/噩梦单人**→`scene.copyHandler.createSinglePlayerCopy {mid,costGem,rnd}`；**组队**→`cmdLoginServerTeam`（`:163`）→ `TeamLoginServerCmd.as:28` 连**队伍战斗服务器**（Pomelo），之后走 `copy.copyHandler.enter/loadComplete/battleExit/ping`（前缀是 `copy.`）。
* **一轮完整链路（单人）**：`createSinglePlayerCopy {mid,costGem,rnd}` →（战斗中**每捡一件掉落**发一次领取）→ `finishSingleCopy {win,rnd:ServerRand^MyRand,star,starInfo,sceneBuffScore,maxCombo,...}`（`ExitBattleServerCmd.as:72-83`；`rnd`=反作弊）→（`closeType==1`）`getCard`。
  * **官方正常副本**不发 `canEnterCopy`（只有少数活动走 `ModelManager.getCanIn`，`ModelManager.as:472`）；准入是**本地** `getCanEnterLevel`，次数另有 `GotoBattleCheckCmd.as:25-33`（仅 `difficult==1`）。
  * ⚠️ **"一轮"不一定是本关**：很多关的地图里**没有结算门**（`bId==0`），必须走门进它的 **BOSS 关 / 下一层 / 随机房间**，只在终点结算、服务端再按 `finishBId` 把入口关记账。走法由生成物 `DungeonRoute.json` 给出（`lib/battle/dungeon_route.dart`；机制与真服实测见 `docs/MAP-REF.md §4.2 / §4.2.1 / §5.1`）。**我方照此**：一路 `create` 到底、只在末关 `finish`（**不再**对 `closeType==0` 的入口关"直接结算"）。
* **掉落要逐件领**（`PickUpDropItemCmd.as:119-192`）：`create` 回包的 `drops[]` 只是“这一局会掉什么”；**不发领取路由就一件都拿不到**（含经验/灵魂，2026-10-12 实测）。
  * **普通/精英**：每件 `scene.copyHandler.syncDropInfo {index,key}`，`index = (dropIndex + r) ^ (ServerRand ^ MyRand)`、`key = r ^ MyRand`、`r = ceil(random()*10000)`；`dropIndex` = 在 `drops[]` 里的位置。
  * **噩梦**：`scene.copyHandler.getDungeonTreasureDrop {}` 取共享宝箱（回包 `drop[]`，每件带 `dropIndex`）→ 逐件 `scene.copyHandler.getDungeonTreasureReward {i: dropIndex}`；**宝箱非空 = `hasReward`**。
    * **时机 = 宝箱怪被打死那一刻**，不是 `create` 之后立刻发：`E8998.as:151-186`（`difficult==2` → `useOld=4` 分支）在宝箱怪的 `ToPlayDead` 里才发 `getDungeonTreasureDrop`，回包里 `drop` 非空才置 `levelInfo.hasReward=true`，随后掉落由 `cmdDropItem` 生成、玩家拾取时逐件发 `getDungeonTreasureReward`（`PickUpDropItemCmd.as:123-131/171-178` 把它和 `difficult==41` 归到同一分支）。⇒ 这一步的**顺序**是「打完 → 取宝箱 → 逐件拾取 → `finishSingleCopy`」；进本就发等于抢跑（服务端那一箱还没生成）。我方口径见 `battle_sim.dart::run`（2026-10-22 修正）。
* **翻牌**：`closeType==1`（精英/噩梦）通关 `getCard`（`MissonCompleteCmd.as:397`）；**噩梦仅当 `hasReward` 才翻**（`:402-410`）。`closeType==2`（普通）**无翻牌**（`GameOverView.as:2637-2649`）。
  * ⚠️ **`getCard` 只是牌面，不是到手**：回包 `items` 是 4 张候选牌；真正翻一张要再发
    `scene.copyHandler.turnCard {}`（`TurnCardCmd.as:18-37`，回包 `give` 才进背包）。
    第一张免费；再翻会消耗翡翠钥匙（`nightmare_cards.py:75-80` 的 `required = number-1`），
    日常自动化**只翻第一张免费牌**。少了 `turnCard` = 通关了但翻牌奖励没拿到。
* **噩梦的「次数」是共享宝箱池**（不是 `Dungeon.dailyCountMax`）：`DungeonGrade[mid].treasureShareId` → 表 `DungeonTreasureShare`。
  ⚠️ **两张表这一列不一致，读表必须回退**（2026-10-14 实测）：噩梦 27 关 `40010…40270` **只有 `DungeonGrade` 带 `1400200`**，`Dungeon[mid].treasureShareId` 是**空的**；
  万象古树 `300113` 则**两张都有** `1400600`。所以统一走
  `dungeon_modes.dart::dungeonTreasureShareId`（先 `Dungeon`、缺则回 `DungeonGrade`；两处都没有 → 0 = 不判宝箱）。
  27 关共用 `1400200`（`challengeNumMax/initChallengeNum/challengeNumDaily = 2`、`purchaseTicket=200` 可花点券买、`zeroChallenge=1`）。
  状态在 `info.dungeonTreasure[shareId].remainCnt`（`EveryDaySetting.dungeonTreasure`）。
  * **进本不限次**（`zeroChallenge=1`）；**每次 `getDungeonTreasureDrop` 扣 1**（该回包自带的 `dungeonTreasure` 已是扣后的值）。
  * 池空（`remainCnt=0`）→ 箱子为空 → `hasReward=false` → **不翻牌**、无掉落；但 `finish` 仍 `200`、进度照常（2026-10-12 实测）。
  * 精英的「次数」仍是每关 `dailyCountMax=2`（买额外次数 = `scene.copyHandler.copyBuyCount`，100 点券，不做）。
* **掉宝率**：`create` 回包带 `drops[]`（进本即生成）、`getCard` 回包带 `items[]`；**概率在服务端**。客户端只有配置侧的权重形状：`DungeonGrade` 的 `propId_1/2/3` + `weight_1/2/3`（3 星另有 `*_baodi` 保底池）——但客户端代码不读（`getProps(star)` 无调用者）。同表 `treasureItemId/Nm/PointTicket`；怪物掉落池 = `Dungeon.dropId` → `Drop` 表（本仓未抓）；`LevelDropVo` 有整套客户端掉落算法但当前构建**未被调用**（死代码）。
* **隐藏关 / 子关** → **机制与实例见 `docs/MAP-REF.md`**（本轮从地图数据挖出）。要点：
  * 客户端**没有「隐藏关」这个概念**；进另一关的唯一方式是**地图 `.tmx` 里 `type="Gateway"` 的门**，门上的 **`bId` = 目标关卡 id**（`bId>0` 才通往另一关；`bId==0` 只是“打完 BOSS 的结算门”）。
  * **判定“某关有没有隐藏关”只能读它地图 TMX 的 `Gateway.bId`**。`Dungeon.fromId` / `isShow` / 名字 **客户端一个都不读**（编辑器/服务端字段）。
  * **精英关地图里的门几乎全是 `bId=0`**（571 张地图全扫，指向精英关的门**只有 1 条**：`30481 东极妙严宫-地宫 → 30482 东极妙严宫-BOSS`）→ **精英关基本没有隐藏关**；它的 `fromId` 子关（`30121 瑶池阁宫殿`、`30721 琼芝星树-BOSS`…）里 64/65 条**没有地图门、游戏里进不去**（只是 `finishBId=父关` 的“二段”配置）。
  * 服务端另按父子关系校验：子关**不能单独 `create`**（`500 非法进入关卡`），必须**先 `create` 父关**（父关要匹配）再进子关；进子关会**顶掉父关副本**。
  * 例：`5 天墉城墙` --（打掉地图上的「狮子头」5 下）--> `1002 天墉城墙-隐藏a` --（打宝箱得「血玉扳指」饰品；清完小怪）--> `1003 天墉城墙（续）`（美术与原图同一套，看着像“回了原地图”）。
* **关卡消耗品**：回元露（`101009001..`）/ 还魂丹（`101001001`）等，用 `scene.itemHandler.useItem {index,count,id}`（`UseItemCmd.as:137`）。
* **星级**：`DungeonGrade[mid]` 的 `star_complete/star_time/star_hitCombo/star_hpPercent` → `starInfo` 位（`1`=通关/`2`=时间/`4`=血/`8`=连击），`star`=位数。官方客户端在战斗结算时**本地逐位算**再上报（`EnterGatewayCmd.as:111-163`；时间星比的是**客户端自己的战斗计时** `GameFrame.time`、血量星比的是**本地残血比**），`star`/`starInfo` 一起进 `finishSingleCopy` 的 body（`ExitBattleServerCmd.as:72-83`，**协议里没有血量/用时字段**）。服务端只校验 `star` 计数（必须 ≤ 该关可得星数，否则 `code 500`），通过后把 `{star, starInfo, …}` 写档并回包下发。
  * **我方口径（2026-10-16 拍板、2026-10-20 修订）= 照客户端本地逐位算**（`lib/battle/stars.dart::starInfoForGrade`）：时间星用**这一关本地耗的秒数**（= 参数「刷图时间」；默认值唯一实现在 `dungeon_run_plan.dart::dungeonFightDefaults`：**有三星时间的关（普通 / 精英 / 噩梦）一律取该关 `star_time` 的 80%**；**没有三星时间的玩法关按 `DungeonHelper.type` 分组给内置档** —— 十殿 / 神兽森林 **30±5**、精英九宫玄塔 / 四象宝塔 / 七宝玲珑塔 **60±10**、九宫玄塔 **180±30**、万象古树 / 天树王 **120±20**、其余（含活动 boss）**60±10**），血量星用**残血比**（= 参数「剩余生命 ± 生命抖动」，默认 **90±5%**），连击星恒不置位（我们不打）。**无分表 / `star_time<=0` 的关 → 返回 `1`**（只声称「完成」；真服实测：`mid 16` 无分表时发 `{star:1,starInfo:1}` → 200）。派生比例**必须取 10 的整数倍**（`star_time` 全是 30 的倍数，取 75% 会算出 157.5）。
  * **配置表实况（2026-10-16 全扫：选择器口径共 243 关）**：`star_time` 只有 **180 / 210 / 240 / 300 / 360** 五个值；血量阈值**全是 0.8**；**没有一关开放连击星**。其中 **187 关满星正好 3**、**45 关满星 0**（十殿 / 九宫塔 / 四象宝塔 / 七宝玲珑塔 / 天树王 / 神兽森林那几族，`closeType=3`、有配置行 → 客户端**如实报** `star:0, starInfo:0`）、**11 关连配置行都没有**（九宫玄塔一层~九层 `100011~100091`、天树王入口 `700201/700301`）。
    ⚠️ 这 11 关**地图里都没有结算门** ⇒ 客户端**根本走不到"查分表"那一步**（真踩到会直接 `throw NullError`，`DungeonGradeProxy.as:29-32`）⇒ **官方永不在这些关结算**；我方也**不结算**（走流程表到终点结算关）。见 `MAP-REF.md §4.2.1` 的不变量。
* **我们是"模拟通关"（不真打）**：`create →（按时间线 useItem）→ finish →（closeType==1 时）getCard`，见 `DEV.md §0` 偏差 #7。**✅ 2026-10-12 探针实测服务端接受**（`create/useItem/finish/getCard` 全 200，进度落库）—— 见 `archive/DUNGEON-PLAN.md §14`。掉落 `drops[]` 在 `create` 回包**进入时已生成**。

## 结算请求的字段

**结算请求的字段表（2026-10-18 全量核对反编译源码）**：客户端**不按副本类型裁字段**，而是按**关卡配置**
选一条请求，且每条请求的字段表**写死**。同一路由在不同调用点还能不一样（GM 通路
`controllers/createModule/CreateGmCmd.as:611-636` 只发 `{win,rnd,star}` 三个）。

| 结算请求 | 走的玩法 | win | rnd | star/starInfo | 关卡分 | 连击 | 击杀数 | 法宝次数 | Boss卡次数 | 出处 |
|---|---|---|---|---|---|---|---|---|---|---|
| `scene.copyHandler.finishSingleCopy`（**9 字段全发**） | 刷图 / 活动 boss（魔龙·GM切磋·挑战刑天·挑战GM·快速养成）/ 福禄寿·挑战 | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | `controllers/ExitBattleServerCmd.as:72-83` |
| `scene.demonTowerHandler.endChallenge`（倒计时归零那条） | 镇妖塔 | ✓(1) | ✗ | ✗ | ✗ | ✓ | ✓ | ✓ | ✗ | `prefabs/scripts/CountDownProgress.as:187-208` |
| `scene.demonTowerHandler.endChallenge`（中途退出那条） | 镇妖塔（提前退） | ✓(**硬编码 0**) | ✗ | ✗ | ✗ | ✓ | ✓ | ✓ | ✓ | `ExitBattleServerCmd.as:84-94` |
| `scene.copyHandler.endDungeonWing` | 天树王噩梦链 | ✓(0) | ✗ | ✗ | ✗ | ✓ | ✓ | ✓ | ✓ | `ExitBattleServerCmd.as:95-105` |
| `scene.rebirthTowerHandler.endChallenge` | 重生塔（body **只有 `bossHp`**） | — | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | `models/proxys/NewBattleHander.as:259-291` |
| `scene.cardHandler.endBattle` | 藏宝洞 | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | `controllers/battle/MissonCompleteCmd.as:155-163` |
| `scene.petHandler.endChallengeDugeon` | 灵宠试炼 | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | 同上 `:196-200` |
| `scene.chapterRoleHandler.endChapterDungeon` | 章节副本 | ✓ | ✗ | **✓** | ✗ | ✗ | ✗ | ✗ | ✗ | 同上 `:236-244` |
| `arenaHandler.endArenaBattle` / `petArenaHandler.endArenaBattle` / `tongtianHandler.endAttack` / `activityHandler.endRelicTreasure` | 竞技场 / 斗宠大会 / 通天 / 遗迹（各带一个目标 id） | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | 同上 `:127-134` / `:183-191` / `:140-147` / `:256` |

* **「用不着就发 0」只发生在第一条**（9 字段那条）；**其余请求根本没有那些字段位**（不是填 0，是不发）。
* **「胜利发 0」的只有翼链一族**（2026-10-22 全量核查带 `win` 字段的全部发送点）：
  `endDungeonWing` 是唯一一个**打赢与退出共用、且 `win` 写死 0** 的结算（两条动作都汇进
  `ExitBattleServerCmd`，见上文天树王段）；其余所有带 `win` 的结算——普通副本
  `finishSingleCopy`、镇妖塔**倒计时归零**（`CountDownProgress`）、竞技场 / 斗宠 / 通天 /
  仙府卡牌 / 灵宠试炼 / 章节 / 遗迹——胜利时都发 `result.win = 1`。发 0 的只有各玩法的
  **中途退出**（`onBackClick` 构造 `LevelResultParam(false,…)` 那条：普通副本与镇妖塔退出），
  以及天树王（打赢、退出都是 0）。联盟 boss / 世界 boss 的退出路由 body 为空、没有 `win` 位。
* 这些字段的值**全部是客户端本地算出来的**：`star/starInfo` 按 完成/时间/血量 逐位置位
 （`controllers/battle/EnterGatewayCmd.as:111-163`）；`maxCombo/killMonsterCnt/useMagicWeaponCnt/useBossCardCnt`
 取本地计数器（`com/wdcgame/engine/managers/BattleModelManagerBase.as:144-190`）；`rnd = ServerRand ^ MyRand`。
* **「星级」与「战绩」是两组独立的位**：章节副本发星级但不发战绩；镇妖塔发战绩但不发星级。
* **镇妖塔结算后还要逐件领掉落**：`endChallenge` 回包的 `give` 只是「地图里掉出了什么」，
  官方的倒计时副本走 `PickUpDropItemCmd.as:151-162`（`countdownMode > 0`）→
  `SyncRuneDropCmd.as:42-47` 发 `scene.demonTowerHandler.getReward {index: dropIndex}`；
  **这个回包的 `give` 才是真正进背包的东西**。`dropIndex` 缺省 = 数组下标
  （`LevelDropVo.as:54-62`）。少这一步 = 通关了但什么也拿不到。

**「关卡分」（`sceneBuffScore`）官方只有福禄寿三关有值**（2026-10-18 核对）：
* 字段在上述 9 字段里**恒发**，值 = `levelParam.score`（本地分）+ VIP 加成（`ExitBattleServerCmd.as:66-71`）。
* 但**全客户端只有 4 个加分点**：三只怪死亡时 `addScore`（`viewers/entitys/enemys/E500101.as:101`、
  `E500205.as:100`、`E500309.as:102`）、捡"禄"掉落物（`prefabs/scripts/DropLuItemEntity.as:49`），
  再加福禄寿结算面板的 VIP 加成（`modules/Overs/GameOverView.as:1725/1756/1787`）。
* 那三只怪（`500101 / 500205 / 500309`）**正是福禄寿三关各自的怪** ——
  `Dungeon.json`：福星 `monsterID` 含 500101、禄星含 500205、寿星含 500309；`DropLuItem` 也是"禄"关专属
  ⇒ **别的关没人加分，恒 0**（这不是我们的取舍，是官方行为）。
* ⚠️ 想"照源码自己算"也**算不出**：每只怪的 `deadEffectType/deadEffectValue` 在**未随包发布**的 `Monster` 表里
  （`swf/scripts/paths.py:58`）；掉落物的分值字段，随包的 `Drop.json` 里**根本没有**。
* 我方口径（**已对齐**）：其他关如实报 `0`；福禄寿**自选**一个稳过 100 分门槛的值（≥100 才解锁扫荡）。

## 战绩默认值（我方口径）

**战绩默认值（我方口径，2026-10-23 修订）**：
`maxCombo` 固定 **100±50**；`useMagicWeaponCnt` / `useBossCardCnt` 按**这张图的默认刷图时间**
（`dungeonFightDefaults(...).clearSec`：有三星时间 = `star_time × 80%`，玩法关 = 内置档）分档：

| 默认刷图时间 | 法宝 | 妖王卡 |
|---|---|---|
| ≥150 秒 | 3±2 | 1±1 |
| ≥100 秒 | 2±1 | 1±1 |
| ≥60 秒 | 1±1 | 1±1 |
| 更短（含 30~59 秒） | 1±0 | 0±1 |

* 镇妖塔单独 **1±0**（它没有妖王卡次数项）；噩梦天树王是 30 秒档 → 法宝 1±0、妖王卡 0±1。
* **只改默认值，不改已保存的方案**。实现：`dungeon_run_plan.dart::dungeonCombatDefaults`。

## 四族「入口不在列表里」的副本玩法

**四族「入口不在列表里」的副本玩法**（2026-10-14 挖出并实现，落地 `lib/tasks/dungeon_modes.dart` + `dungeon_run.dart` 选择器）：
它们的关卡 `isShowList=0`、`difficult=3`（万象古树 `41`），**不在副本列表里**，所以按下表从
**`DungeonHelper`**（客户端每个面板都用 `ItemVoManager.getDungeonHelpers(type)` 取一组关）进选择器。
**但都是普通单人副本族**（同样的 `createSinglePlayerCopy` / `finishSingleCopy`）—— 只有次数与掉落领取方式不同：

| 玩法（官方名） | `DungeonHelper.type` | 关卡 | `difficult` | 每日次数 | 掉落领取 |
|---|---|---|---|---|---|
| 神兽森林（`forest` 主页，次页万象古树） | 25 | 300101..300112（12 关） | 3 | **4 次/天共享** | `syncDropInfo` |
| 万象古树（`forest` 次页） | 27 | 300113 丹熏山（1 关） | **41** | 哨兵（走共享**宝箱**） | `getDungeonTreasureDrop`→`getDungeonTreasureReward` |
| 九宫玄塔（模块官方名「九宫塔」） | 1 / 8 / 13 / 21 | 100011..100091 / 100101..100109 / 100201..100204 / 100301..100303 | 3 | **3 次/天共享**（四组共用**同一份 25 关名单**） | `syncDropInfo` |
| 天树王（`treeKing` tab0 `commonPanel`） | 4 | 700101 / 700201 / 700301 | 3 | **2 次/天共享** | `syncDropInfo` |

* **天树王 tab0 不是翼链族**（2026-10-16 实测）：`wing_*` 只是**美术名**；`beginDungeonWing/endDungeonWing` 只属 `type==12`（`LevelConfigVO.isNewSkyTree()`）的 `700601/700602/700603`。tab0 三个入口 `type=None` ⇒ 走**普通** `createSinglePlayerCopy`，且都是"**入口关 → BOSS 子关**"：`700101→700102`、`700201→700202`、`700301→700302`（子关 `finishBId` 指回入口关）。真服实测 `700101→700102→finish` 全 200、两关都记为通关。
* **九宫塔各层是"入口层 → 随机房间 → 结算层"**（2026-10-16 实测）：入口层地图没有结算门，出口门带 `randomBIds` + `randomCount` + `randomBIdsPush`，房间图的门带 `usePrevRandomBId` —— 客户端**洗牌房间池 → 取 `randomCount` 间 → 追加 `push`** 排成"房间队列"，再逐间 `shift()`，最后进结算层（`100014/100029/100039/100049/…`）。**"random"修饰的是池、`randomCount` 个数是固定的**；各层 1 间（一、四层）或 2 间。真服实测 `100011→100012→100014→finish` 与 `100021→100022→100023→100029→finish` 全 200；**跳过房间**（`100011→100014`）被拒 `500 非法进入关卡`。落地：走法表 `DungeonRoute.json` 的 `rooms` 段 + `lib/battle/dungeon_route.dart::dungeonRuns(pickRooms:)`，**每轮重新洗牌**。
* **一条不变量（单人副本族）**：**「地图有结算门（`bId==0`） ⟺ 有 `DungeonGrade` 行」** —— 73 个无分表行的关地图里都没有结算门 ⇒ 官方永不在这些关结算；实现上它们一律靠流程表走到有结算门的关再 `finish`。见 `docs/MAP-REF.md §4.2.1`。
* **共享次数算法**（照抄 `ItemVoManager.getDungeonHelperNumRemain:970-994`）：
  `上限(= Dungeon.dailyCountMax[组内第一关]) − Σ(shareDailyDungeonId 名单里每一关的 dungeonDaily)`；
  `resetType==1` 的组改用 `DungeonHelper.challengeNumMax`。**不是**逐关 `Dungeon.dailyCountMax`（对共享组没意义）。

## 活动 boss 家族

**活动 boss 家族**（`activityAlone` 壳，2026-10-18 实现 / 2026-11-03 按 `cg1_20261019` 快照逐行复核）：
和上面四族同源 —— 都是 `DungeonHelper` 一个 `type` = 一组两关（`shareDailyDungeonId = "普通;噩梦"`），
`difficult=3`、`closeType=3`（不翻牌）、`isShowList=0`，走普通单人副本链路（`createSinglePlayerCopy` / `finishSingleCopy`）：

| 玩法（官方名） | `FunctionOpen` | `DungeonHelper.type` | 两关（普通;噩梦） | 每日次数 | 噩梦 `powerMin2` | 法宝（普通 / 噩梦） |
|---|---|---|---|---|---|---|
| 挑战魔龙（面板「魔龙」） | `moLong` | 7 | `500107;500108` | 2 | `-1`（不要求） | 禁 / **可用** |
| GM切磋 | `fightGm2` | 20 | `500120;500127` | 2 | `750000` | 禁 / 禁 |
| 挑战刑天 | `xingTian` | 10 | `500105;500111` | 2 | `-1`（不要求） | 禁 / 禁 |
| 挑战牛魔 | `bullKing` | 9 | `500104;500110` | 2 | `-1`（不要求） | 禁 / 禁 |
| **挑战GM** | **`fightGm`** | **12** | **`500112;500113`** | **3** | **`517000`** | 禁 / **可用** |
| 快速养成·挑战 | `speedDevelop` | 14 + 26（当周三组里取两组） | `500114;500115` / `500137;500138` | 各 1 | `750000` | 禁 / 禁 |

* 次数口径与四族同一份（上一条共享组闸）：`dailyCountMax` 取组内**第一关**，两关共享。
* **噩梦战力不足自动改打普通**（用户 2026-11-11 拍板）：选「挑战噩梦」时，本地按
  `Dungeon[噩梦].powerMin2` 判战力；不够就自动改打同一组的普通关，普通关也不够才跳过。
  状态后缀会写「噩梦战力不足，改打普通」，参数里的问号也说明这条规则。
* 普通档 `fixedAttribute=1` → **打不开背包**；噩梦档 `fixedAttribute=0` → 能开（[dungeon-run.md](dungeon-run.md) §8.2）。法宝看
  `closeMagicWeapon`（1 = 禁）。
* 进本要预留的格数写在 `Dungeon.bagLimit`（`装备;材料;消耗品;时装`）：魔龙 `-1;1;-1;-1`、
  挑战GM 普通 `-1;2;-1;-1` / 噩梦 `-1;1;1;-1`、刑天 `-1;2;1;-1`、牛魔 `-1;3;1;-1`、GM切磋 `-1;3;0;-1`、
  快速养成 `-1;1;1;-1` —— 跑前闸照官方口径判（[dungeon-run.md](dungeon-run.md) §8.3）。
* ⚠️ **挑战GM ≠ GM切磋**：两个独立功能，`FunctionOpen` 分别是 `fightGm`（id 65，content「挑战GM」，30 级解锁）
  与 `fightGm2`；`Activity` 表同名活动历次返场行的 `dungeonId` 分别恒为 `500112;500113` / `500120;500127`，
  与上表 `DungeonHelper.type` 的 `shareDailyDungeonId` 一一对应。**名字像，别混**（次数 3 vs 2、门槛 51.7w vs 75w、
  噩梦档法宝可用 vs 不可用，全都不一样）。
* 挑战GM 的**源码依据只到配置表层**：反编译源里只有 `FightGm2.as`，**没有 `FightGm.as`**。
  现在的四条一致性证据 = `FunctionOpen.fightGm` + `Activity` 行 `dungeonId` + `DungeonHelper.type 12`
  + `Dungeon` 关名「挑战GM（普通/噩梦）」。哪天源码出现 `FightGm.as`，回来补调用链。
* **配置界面与新刷图设计同源**（2026-11-03 合并）：活动 boss 的任务弹窗只留「刷图次数 +
  挑战噩梦」，时长 / 抖动 / 战绩 / 道具消耗一律由「刷图设置」的 `activity_boss` 分类补
  （`taskStepParamsWithDefaults`）。白名单按 `TaskInfo.sub == '活动BOSS'` 判、**不逐个
  `type` 点名** —— 挑战GM 就是漏点名那次：弹窗里又冒出「刷图时间 / 刷图间隔」，跟
  [`dungeon-run.md`](dungeon-run.md) §五「执行细节只在刷图设置配」的口径打架（`ui/widgets/dialogs/param_dialog.dart`）。
* **神兽森林的额外一步（不只是「换怪」——它是领取掉落的白名单）**：
  `beast_*` 地图关（判据 = `LevelConfigVO.isPetForest_Level()`，`mapURL.startsWith("beast_")`，`:786-789`）
  进本后官方补发一次 **`scene.copyHandler.getSelectMonster {}`**（`LoadBattleAssetCmd.as:171-186`）；被拒不拦、照常继续。
  **回包才是关键**：它告诉客户端**这一轮打哪一只部位怪**。一关 5~6 只怪
  （`Dungeon.monsterID`），每轮只上场**一只**，但进本回包 `drops` 是**整关每只怪各一份**
  （`Dungeon.dropId` 按 `;` 分段 ↔ `monsterID`，如 `300111` 六段）。**只有选中那只的掉落能领**；
  领到不在场的怪 → 服务端回 `500 怪物数据异常` 并**当场踢下线**（2026-10-28 实测事故：
  `create 300111` 后第一条 `syncDropInfo` 就被踢，见 `tmp/zm5_log_20261028_005319(1).txt`）。
  * 回包实测形状（2026-10-28 真服，`app/tool/probe_forest.dart`）：
    `{"code":200,"selectMonster":{"300101":{"700103":[100,1]},"300102":{…},"time":…}}`
    —— 外层键是**关卡 id**（另夹 `time` 这种非关卡键），内层 `{怪id:[出生点,序号]}`，每关**一个**怪。
  * 真服对拍：`300101` 进本回包 33 件掉落覆盖 5 只怪（7/5/7/6/8），选中 `700103`
    → 只有它的 6~7 件可领（每次进本件数会浮动）；只对它发 `syncDropInfo` 全部 `200` 并真到手
    （`give` 见 `coin|spirit`、`coin|exp`、`item|101005101`、`equipment|…`）。
  * 落地：`battle/select_monster.dart::selectedMonsterIdsOf`（解析）；
    `battle/battle_sim.dart` 的 `petForest` 参数（发那一包 + 只领选中怪）；
    **拿不到选中怪就一件都不领**（宁可少拿，不冒踢号），原因写进 `sim.claimSkipReason` 由刷图任务记日志。
* **万象古树 = 噩梦同族的共享宝箱**（不同池）：`DungeonGrade[300113].treasureShareId = 1400600`
  （角色 `ShareCountManager.wxgsId = 1400600`，`Forest2View.as:19-26`）；进本不限次，奖励看池。
* **天树王 tab1「噩梦天树王」= `Dungeon.type==12` 的 3 张周轮换图**（`LevelConfigVO.isNewSkyTree()`，
  `:766-769`）：`700601 噩梦盘云根 / 700602 噩梦擎天茎 / 700603 噩梦覆日梢`，
  周表 `DungeonWingHelper[1].weekDungeonId = "700602;700603;700601"`。**已落地为独立任务
  `lib/tasks/sky_tree.dart`（不进刷图选择器）**：
  * 链路：`getDungeonWingId {}`（回 `cnt` = 本周剩余、`dungeonId` = **本周打哪张，由服务端定**）→
    `beginDungeonWing {}`（**空 body、不带 mid**；回包 `cnt` 已扣、`drop[]` = 这一局的掉落清单）
    → 打一局 → 逐件 `getDungeonWingReward {index: dropIndex}`（回包 `give` 才到手）→
    `endDungeonWing {win:0, maxCombo, killMonsterCnt, useMagicWeaponCnt, useBossCardCnt}`。
    **单局时长我方取 `30±5` 秒**（2026-10-22 拍板：一局一张图 3 个 boss，真机几十秒；
    不沿用刷图选择器的「天树王 120±20」默认档——那是给星级时间用的）。
  * **body / 次数 / 掉落口径**：进本 body 空、`canRetry=0`；**每周 2 次**（`DungeonWingHelper[1]
    .challengeNumMax=2`，该表**未随包** → 代码里是常量，真值以 `cnt` 为准）；掉落键是 `drop`
    （不是 `drops`），结算 body **无 `rnd/star/starInfo`**，`win` 官方**硬编码 0**
    （`ExitBattleServerCmd.as:95-105`）；顺序必须是「进本 → 打完 → 逐件领 → 结算」
    （宝箱怪 `8998` 死时才把 `drop` 摊成地图掉落，`EntityDeadCmd.as:331-337`）。
  * **`win:0` 是官方「打赢时」的载荷（2026-10-22 二次核查）**：`endDungeonWing` 全客户端
    **只有一个发送方** `ExitBattleServerCmd`（`isNewSkyTree()` 分支硬编码 0），而**打赢**
    （`MissonCompleteCmd` → `finishBattle(result)`，`CommandModelManager.as:903-909`，胜利界面
    随后发 `getDungeonWingId` 读 `res.cnt`，`GameOverView.as:2422-2433`）和**中途退出**
    （`BattleMapBase.onBackClick` → `finishBattle(LevelResultParam(false,…))`，`BattleMapBase.as:1020`）
    两条动作都汇进它 —— 官方**不存在**发 `win:1` 的路径（镇妖塔不同：它有
    `CountDownProgress.as:177-208` 这个单独的胜利发送方，发 1）。`win` 在翼链不承载胜负语义；
    参考实现 `nightmare_sky.py` 发 1 是它自己的偏离（服务端接受但未核对通关记录）。
  * 门槛：`Dungeon[7006xx].powerMin2 = 500000` + 前置关 `prevId = 700301`（须已通关）。
  * **没有翻牌**（`closeType=3`）、不走共享宝箱（`treasureShareId` 空）、不支持扫荡；
    三张图各只有一扇 `bId=0` 的结算门（`swf/tmx/`）⇒ 一局 = 一张图，`Dungeon.name` 用来写进度行。
  * 见 `dungeon_modes.dart::kDungeonWingLevelId`（该常量只标注「这张图属翼链族」，选择器不据此收关）。
* 这些关 `closeType` 是 3 / 0 → **不翻牌**（`getCard` 只在 `closeType==1`）。

## 逐档门禁核对表 / 已知缺口

**逐档门禁核对表**（2026-10-14，照反编译源码逐档过一遍；「已实现」= 选择器会据此置灰）：

| 档 | 等级 | 前置关 | 进入道具 | 每日次数 | 共享宝箱 | 其它 | 源码出处 |
|---|---|---|---|---|---|---|---|
| 普通（主线 80） | ✅ | ✅ | — | 哨兵不限次 | — | — | `getCanEnterLevel:641/670` |
| 精英（80） | ✅ | ✅（**跨难度**，见上） | —（`coin/ticket` 只用于**买额外次数**，`getHasEnoughConsume` 跳过） | ✅ 逐关 `dailyCountMax=2` | — | — | `ItemVoManager.isLevelNum:915-925`；`GotoBattleCheckCmd.as:25-33` |
| 噩梦（27） | ✅ | ✅（跨难度） | — | 进本不限次（`zeroChallenge=1`） | ✅ 池 `1400200` | — | `getCanEnterLevel:653` 判不到（`dailyCountMax` 是哨兵）；`PickUpDropItemCmd.as:129` |
| 神兽森林（12） | ✅ **逐关独立**（1/24/36…144） | —（`prevId` 全 `-1`） | —（`coin/ticket 100`） | ✅ 组共享 4 次 | — | 进本后补 `getSelectMonster` | `Forest1View.as:145`（判 `playerLevel>=needLevel`）、`:167`（判 `remain>0`）、`:256-263`（「开启条件」只写等级）、`getDungeonHelperNumRemain(25)` |
| 万象古树（1） | ✅ 130 | — | —（`coin/ticket 200`） | 哨兵 | ✅ 池 `1400600` | — | `DungeonGrade[300113].treasureShareId`；`Forest2View.as:19-26` |
| 九宫玄塔 / 精英九宫玄塔 / 四象宝塔 / 七宝玲珑塔 | ✅ | ✅（跨难度，如 `100021.prevId="100014;9"`） | —（`coin/ticket 100`） | ✅ 4 组共享 3 次（同一份 25 关名单） | — | ⚠️ **精英九宫玄塔还要「拥有指定法宝并升到 7 级」——未实现，见下** | `NineTower1View.as:269-313`（前置）、`getDungeonHelperNumRemain(type)` |
| 天树王 tab0（3） | ✅ | ✅ | —（`coin/ticket 300`） | ✅ 组共享 2 次 | — | ⚠️ 还要「羽毛背包空位 ≥4（或已有翅膀）」——未实现，见下 | `TKCommonView.as:143-156`（前置/等级）、`:121`（次数）、`:133-141`（羽毛位） |

> **用户曾怀疑「神兽森林漏了前置条件」—— 核对结论：没漏。** 官方面板对单关只判两件事：
> 等级（`Forest1View.as:145`）和整组剩余次数（`:167`，`getDungeonHelperNumRemain(25)`），
> 「开启条件」提示里也只有等级一条（`:256-263`）。`Dungeon` 里 `prevId` 全是 `-1`，
> 等级是**逐关独立**的（`300102` 要 24 级、`300112` 要 144 级），都已实现。
>
> **九宫塔/四象/七宝的「跨难度」不加前缀**：它们的 `prevId` 跨的是 `difficult 3 ↔ 0`
> （如 `100021.prevId == "100014;9"` = 九宫玄塔一层 + 一关普通主线），官方口径只给 1/2 加前缀，
> 所以显示仍是原名 —— 这也没问题：这两个难度的关卡**名字本来就不同**（不像精英/普通 1:1 同名）。
> 真正会「同名分不清」的只有精英↔普通、噩梦↔精英这两组，已按上条处理。

**⚠️ 已知缺口（判据查到了，但**本地数据拿不到**，故未实现 —— 不是漏看，是没法算）：**

* **精英九宫玄塔（`DungeonHelper` type 8）要「拥有指定法宝 + 升到 7 级」**：
  `NineTower1View.as:314-330` 判 `DungeonHelper.magicweaponId/magicweaponLevel`
  （精英 9 关分别是 `65004945/65009953/…`，`magicweaponLevel` 全 `17` = `order 1` + `等级 7`）；
  **没有这件法宝也置灰**（`:328-330`）。提示文案 `:350-355`：`完成副本：…，拥有法宝：<名>并升级到7级，后开启`。
  别的档这个字段是哨兵 `-1`（= 不要求）。
  **本地判不了**：要背包里的法宝实例与等级（`BagModelManager.getMagicweaponById`），
  得先在 `services/save_state.dart` 把 `info.*` 里的法宝数据存出来、再挂到 `DailyContext` 上。
* **天树王 tab0 要「羽毛背包空位 ≥ 4」**（`TKCommonView.as:133-141`：没翅膀时空位不足就 `alert(326)` 拦住）。
  同理，本地 `DailyContext` 没有羽毛背包数据，判不了。

## 小怪房 / boss 房的判定

**小怪房 / boss 房的判定**（`Dungeon.monsterID` × `Monster.boss`，2026-10-13 实测，**必须走配置、不许按关卡名**）：

* `Dungeon.monsterID` / `monsterNum` 是**分号分隔的并行列表**，不是单值。
  例：`30761 浮梦-BOSS` = `monsterID 232802;233001;233002;233003;233004` ⨯ `monsterNum 1;20;20;20;20`
  —— **boss 房里也带着成拨的小怪**，所以「boss 房」不等于「只有 boss」。
* 判据：拿每个 `monsterID` 去 `Monster` 表查 `boss`（`==1` 即 boss）。
  **一张图里既有 boss 怪又有非 boss 怪 = 「混合房」**（两者兼有的关才有「小怪 / boss 各占多少时间」可言）。
* **不能按名字**：`1004 瑶池宫-宫殿` 是 BOSS 关（`41012` 的 `Monster.boss=1`）但**名字里没有 BOSS**
  —— 全表按名字判唯一会漏的就是它。
* 回包侧只有**怪 id、没有 boss 标记**：`create` 回包带 `selectMonster`（→ `buildMonsters`）与
  `drops[].monsterId`（`CreateBattleServerCmd.as:223/259-260`，`randMonster` 在读这个字段）。
  客户端那句 `if (param2.boss == 1)`（`BattleModelManager.as:618`）判的是由配置生成的**战斗实体**（带 `hp`/`allhpMax`），不是回包字段。
  所以「这关有没有 boss」**进本前就能从配置判出来**，不必等回包。
* 实测分布（2026-10-13，979 行 `Dungeon`）：**530 行含 boss 怪** / 449 行不含 / 5 行无怪列表。
  按上面的判据三分类，**只收「刷图真正会碰到的关」**（= **入口** ∪ **链成员**，见下），
  烘进 `DungeonRoute.json`（ver 4）：**`mobOnly` 71 / `bossOnly` 85 / `mixed` 124**（共 280）。
  三份名单**必须齐全**：只给 `mixed`/`bossOnly` 的话，「纯小怪房」和「压根没有怪列表的关」
  会混成同一种（都不在名单里），判据就有歧义了。
* **收哪些关：入口 ∪ 链成员** —— 这两个概念别混：
  * **入口** = 选择器里能作为起点选中的关（`isShowList==1` 的精英 80 + 噩梦 27，加上主线上 `difficult==0` 的普通 80，共 **187**）；
  * **链成员** = 靠**路由**走进去的关（`DungeonRoute.levels` 的 `main`/`extra` 里出现过的子关/隐藏关，**选择器里选不到**）。
  只收「入口」是**错的**：`14 → 1009 → 1010 → 1008` 里的 `1009/1010/1008` 全是链成员，
  滤掉它们会让「跨关划分」在**最常见的形态上直接失效**（链成员被判成「认不出」）。
  不收活动 / 测试 / 新手引导等刷图够不到的关（曾经全表收了 974 条，其中 ~790 条永远查不到）。
* 用于时间占比时的两条排除（实现见 `lib/ui/state/dungeon_editor_controller.dart::bossSplitUsable`）：
  **精英与噩梦都是单张地图**（没有「小怪关 / boss 关」的关间之分），占比没有落处；
  且**噩梦走共享宝箱**（见上）一次拿完、**没有按怪的波次**可以铺。

## 战斗内「道具栏」与两类消耗品

**战斗内「道具栏」与两类消耗品**（2026-10-18 全量核对反编译源码 + 真服写探针 + 用户实测）：

* **道具栏 = 战斗界面那两格药**（`viewers/container/uis/RoleSkillView.as:486-522` 渲染
  `takeSkills["Item1"/"Item2"]`，内容由 `controllers/GoToBattleCmd.as:1140-1153` 装配）。
  格子里能放**回元露**（`Prop.propType=1009` `YAO_RECOVER`）或**妖王卡**（= Boss卡/怪物卡，
  `ItemClass.isCardYw`，id 前两位 `"20"`；面板名「妖王帖」= `modules/personalShow/view/PSBossCardView.as:15`）。
* **回元露能用 ⟺ 本关道具栏没被关**（判据=官方那串"置灰"条件的**并集**，`LevelConfigVO.as:661-819`
  + `RoleSkillView.as:742-777` + 运行态链 `prefabs/scripts/ManEntity.as:1317-1372`）：

  | 闸门 | 出处 | 我们涉及 |
  |---|---|---|
  | `isShou`（福禄寿—寿星 `200301`）/`isPk`(50020)/`isTongTian`(1100101)/`isSingleThree`(1410101..21)/`isUnionBoss`/`isWorldBoss`/`isPetTower`(900101..112)/`islh`(type16)/`isPvP`(∈`Common.pvpDungeonId`) | `LevelConfigVO.as:661-819`、`ManEntity.as:1332-1343` | 福禄寿—寿星、灵宠试炼 |
  | **`fixedAttribute == 1`**（道具快捷键只放行 M 键） | `models/ShortKey.as:64-70` | **活动 boss「普通」关** |
  | `countdownMode > 0` → `ModelManager.getCanUseItem()==false` | `ModelManager.as:624-643` | **镇妖塔** |
  | ⚠️ **`canTakeItem` 不是判据**（2026-10-18 实测推翻）：活动 boss **普通与噩梦都是 `canTakeItem=0`**，但噩梦**实测能用回元露** | `GoToBattleCmd.as:1140` 那处管的是别的 | — |
  | ⚠️ **镇妖塔塔层的倒计时不在 `Dungeon.custom`**：在**各塔层行 `DungeonTower.countdown`**（如 `{"dungeonID":1000305,"countdown":55}`，单位是**秒**）；胜负模式另看 `Dungeon.countdownMode`（1 = 撑到时间结束 / 2 = 杀光即胜 / 3 = 镜像单挑） | `CreateBattleServerCmd.as:76`（`countdownMode>0` 走镇妖塔） | 镇妖塔（`dungeonTowerCountdown`） |

* **妖王卡（妖王帖）要过两道闸**：① **道具栏没被关**（同上，卡片占同一个格子）
  + ② **`Dungeon.canTakeMonsterCard == 1`**（`RoleSkillView.as:798-808`、`ManEntity.as:1365-1372`）。
  用卡时 `useBossCardCnt` +1（`viewers/container/BattleMapBase.as:3390-3405`）。
  ⇒ **「回元露用不了而妖王卡能用」的关不存在**（结构上不可能）；反过来有（如福禄寿福星/禄星）。
* **还魂丹（`101001001`）不走道具栏**：它是**死亡复活**，客户端发
  **`scene.copyHandler.resurrect {num}`**（`controllers/battle/RevivePlayerCmd.as:46-47`），
  **不发道具 id、由服务端扣 1 颗还魂丹**。与上面的闸门无关 ⇒ 只要该关允许复活
  （`resurrection`/`canReviveAuto`）就能用。
* **回元露"满血满蓝不给用"是纯本地**（`ManEntity.as:1377-1383`：`propType==1009` 且
  `|hp−hpMax|<2 && |mp−mpMax|<2` 时**直接 return，连 `UseItem(...)` 都不调用**）⇒ **客户端根本不发这条**；
  服务端看不到，也就无从校验。（同段 `propType==1017` 也有一条自检。）
* **服务端对这些闸门一律不校验**（2026-10-18 真服写探针）：在**闸门明确关闭**的关
  （福禄寿 `200101`、活动 boss 普通 `500107`）照发 `useItem {id:101009001 or 101001001}` 和
  `resurrect {num:1}` → **都是 `code:200` 且真扣道具**。⇒ **判"这关能不能用药"必须客户端自己判**
  （`lib/tasks/dungeon_run_params.dart::dungeonItemBarUsable` / `dungeonBossCardUsable`），
  不能指望服务端拦；发错的代价是**白扣玩家背包里的药**。
* **四组合统计（全表 979 关，按上面的判据算）**：回元露能用/妖王卡不能用 **61 关**；
  回元露不能用/妖王卡能用 **0 关**（不可能）；两个都能用 **685 关**；两个都不能用 **233 关**。
* **我们做成任务的图的实际口径**（✔/✘ = 回元露 / 妖王卡）：

  | 任务 | 图 | 口径 |
  |---|---|---|
  | 刷图（普通/精英/噩梦/十殿/神兽森林·万象古树/九宫玄塔族/天树王） | 见上四族表 | ✔ / ✔ |
  | 藏宝洞 | `600101~600105`（仙府/高阶仙府/伏魔洞/玄斧伏魔洞/天毒伏魔洞） | ✔ / ✔（**配置判定，未实测**） |
  | 福禄寿—福星 / 禄星 | `200101` / `200201` | **✔** / ✘ |
  | 福禄寿—寿星 | `200301` | ✘（`isShou`）/ ✘ |
  | 活动 boss **普通**（魔龙/GM切磋/挑战刑天/挑战GM/快速养成） | `500107` 等 | ✘（`fixedAttribute`）/ ✘ |
  | 活动 boss **噩梦** | `500108` 等 | **✔** / **✔** |
  | 灵宠试炼 | `900101~900112` | ✘（`isPetTower`）/ ✘ |
  | 镇妖塔 | 塔层（`DungeonTower`） | ✘（倒计时）/ ✘ |
  | 还魂丹（复活） | 上述**全部** | 都能用（与道具栏无关） |

## 镇妖塔：房间类型与时长

**镇妖塔的房间类型与时长**（2026-10-20 核对 `DungeonTower` 327 行 + `DemonTowerChallenge` 16 层 + `Dungeon` 胜负字段）：

* **一层 = 5 张图**：前 4 张从 `DemonTowerChallenge[layer].towerId_0` 随机（每次打开重新抽），
  第 5 张固定 `towerId_4`（= 最终 boss）。每层随机池 = 生存战 5 / 限时战 5 / 机关战 4 /
  守卫战 1 / 镜像战 1 / 追击战 0–2（第 9 层起才有追击战）。
* **配置表有 8 种 `DungeonTower.mode`，日常塔层能抽到的只有 7 种**：`环境战` 仅 1 行
  （塔 `400001`，图 `1000401`），16 层里没有任何一层引用它。
* **胜负条件看 `Dungeon.countdownMode`**（`prefabs/scripts/CountDownProgress.as:64-138`）：
  `1` = 倒计时走完即胜（撑住）；`2` = 杀光所有怪即胜、倒计时是上限（超时判负）；
  `3` = 打死镜像对手即胜、超时判负。

  | 房间类型（`mode`） | 能抽到的塔 / 地图 | 塔倒计时（秒） | 胜负 | 位置 | 时长怎么配 |
  |---|---|---|---|---|---|
  | 生存战 | 80 / 43 | 30–55 | 1 | 随机 | 用该图倒计时 |
  | 机关战 | 64 / 16 | 20–55 | 1 | 随机 | 用该图倒计时 |
  | 守卫战 | 16 / 16 | 30–52 | 1 | 随机 | 用该图倒计时 |
  | 限时战 | 41 / 41 | 60 | 2 | 随机（中间 boss） | 「限时战时间」默认 10 秒 |
  | 追击战 | 13 / 3 | 40–60 | 2 | 随机（中间 boss，第 9 层起） | 「追击战时间」默认 10 秒 |
  | 镜像战 | 16 / 1 | 35–100 | 3 | 随机 | 「镜像战时间」默认 10 秒 |
  | 妖王战 | 16 / 16 | 300 | 2 | **固定第 5 张（最终 boss）** | 「妖王战时间」默认 20 秒 |
  | 环境战 | 1（无层引用）/ 1 | 30 | 1 | — | 不涉及 |

* **`DemonTowerBoss.json` 只表示「地图里刷了 boss 怪」，不是房间类型**：生存战 80 张也全部命中
  （图里有 boss，但赢法是撑到倒计时结束）。判时长必须按 `DungeonTower.mode`。
* 327 行塔配置里**日常塔层真正用得上的是 246 行**；没用上的 81 行 = 机关战 80 + 环境战 1。

## 镇妖塔：哪些层能打

**镇妖塔的「层」能不能打**（2026-11-08 真服实测 + 官方源码定案，替代 11-07 / 10-22 的旧口径）：

* **一局 = 1 次次数 = 5 座塔 = 一个完整关卡**（用户 2026-11-08 机制说明）：
  `DTManager.as:54-66` 把游戏内显示层号算成 `(layer-1)*10 + index + 1`，
  `bestRecord.index` 0~4 = 本局打到第几座塔 —— 我们叫的「第 16 层」就是游戏里的
  151~155 层；`index=4`（5 座全打完）才算通关这一层，**通关后才解锁下一层**。
  配置表 `DemonTowerChallenge` 只有 `needPower`、没有「前置层」字段，是因为
  **进度记在服务端的存档里、不在配置表里**；11-07 由此推断「不卡进度」是错的。
* **战力门槛**：`DemonTowerChallenge[layer].needPower` 与当前战力比
  （`DemonTowerModule.as:207-212` 的 `hasFight`，面板上把 `needPower` 按绿/红染色显示，`:117-120`）；
  **服务端也卡**（真服探针：战力不够时 `beginChallenge` 回 `500 战力不足,无法挑战`，不扣次数）。
  ⚠️ 16 层的 `needPower` 是**真实值**（20w → 77w），不是别处的哨兵 `-1`；
  **16 层是配置表最后一行**，到了就没有「下一层」，老号一天多轮反复刷 16 层属正常。
* ⚠️ **服务端还卡一道「历史最高层」**：`switchToLayer {layer}` 的层号大于它就直接回
  `500 无法切换到该层,大于历史最高层`，**一次都不扣**、也不会发 `beginChallenge`。
  真服三次复现：`tmp/zm5_log_20261108_175724.txt:29680-29683`（17:00:09）、
  `:29700-29703`（17:54:38）、`:29720-29723`（17:57:16）；对照组是同日志
  `:77-100`（12:23:20）目标第 16 层 5/5 成功。
  **官方口径 = `bestRecord.layer`**：`DTManager.as:63` `maxId = bestRecord.layer`
  （无 `bestRecord` 时 `maxId` 默认 1，`:14`），`DTMoveView.as:112` 用
  `maxId == currId` 控制「前往下一层」按钮能不能点；`cur.layer` 只是当前所在层、恒 ≤ 上限。
  11-07 那两条抓包只说明「那个号已经爬到 16 层」，推不出「不用逐层通关」——
  「历史最高层」是**长期累积**的，不是当天进度。
  ⇒ 起始层 = 「战力够 ∩ 已解锁」里的最高层（`demonTowerTargetLayer`），**只看战力必被拒**。
* **一趟之内自动往上爬**（2026-11-08 用户拍板，无开关）：每完整打完一局 = 通关一层 =
  解锁下一层，所以第 N 轮的层 = `min(战力天花板, 起始层 + 已完成局数)`
  （`demonTowerLayerForRound`）；到战力天花板就一直刷那一层 —— 更高层奖励更好，
  唯一目标是刷能刷的最高层。切下一层仍被 500 拒时下调上限、退回上一层继续刷，
  不空耗剩余次数（拒绝本身不扣次数）。
* ⇒ **日常页没有「挑战层数」参数**（2026-11-07 用户拍板取消，保留）：层数由程序自动定。
  少一个可配置项 = 少一处「配置与执行不一致」；旧方案里残留的 `layer` 键直接忽略。


## 镇妖塔：一轮 = 5 座塔，必须连打

这一条被写错过，而且**不能改成"逐塔停"**：

1. **一轮固定 5 座**：`switchToLayer` 回包 `demonTower.cur.towerIds` 给你 5 个塔 id，
   前 4 座从 `towerId_0` 随机、第 5 座固定 `towerId_4`（最终 boss）。
2. **次数是在第 1 座就扣掉的**：`DTManager` 只存 `towerIds`（5 座）与 `count`（还剩几轮），
   **没有任何"本轮打到第几座"的字段**（存档里的 `bestRecord.index` 是历史通关进度，
   见上面「镇妖塔：哪些层能打」一节，不是本轮队列指针）；`TowerModelManager` 把这 5 座塞进内存队列 `_bids`，
   `gotoNextBattle` 用 `shift()` 一座一座弹。
3. ⇒ **中途停下 = 这一轮次数已经扣了、剩下几座作废、下次打开重新随机 5 座**。
   所以「逐塔停」不是"更细的粒度"，而是**白烧一轮**。
4. 同理，**镇妖塔的掉落不是"事前不可知"**（旧注释写错了）：
   `DemonTowerChallenge[layer].towerDropId` 是**分号分 5 段**、每段是该座塔的掉落组，
   查 `Drop` 表就能算整轮最坏占格（`domain/dungeon_bag.dart::towerRoundCellsOf`）。
   层 1 = 5 段 × 4 组 = 20 组掉落：材料全是同一个 id（`101026006`）→ **1 格**；
   符文 20 组里 10 组掉符文、每组 1 件 → **10 格**（符文不堆叠，一件一格）。
   合计 **11 格/轮**。2026-10-31 二次勘误：早先按"符文也堆叠、去重后 3 格"算成 7，
   低估；符文是带词条的独立实例（`Rune` 表），与装备同类。
   `treasureDropId` 是同一批掉落的**扁平重复**，客户端 `DemonTowerChallengeVo` 里根本没有这个字段
   —— 两边都算会数两遍，**不许加**。

于是镇妖塔的背包闸只有一种形态：**每轮开打前判一次**（不够就不开这一轮），
轮内**绝不停**。这一条与「刷图能在轮内按秒退出」不同，别混。

### 代码落点（改这里之前先读完上面 4 条）

| 位置 | 干什么 | **不许**做的事 |
| --- | --- | --- |
| `tasks/demon_tower.dart` 轮循环顶部 | `towerRoundCellsOf` + `dropCellsBlockReason` → 不够就 `break`（`doneRounds==0` 时整任务 `TaskResult.ok('跳过：…')`） | 不许在**轮内**（5 座塔之间）插任何 `break`／`return`；不许把闸挪到 `begin` 之后 |
| `domain/dungeon_bag.dart::towerRoundCellsOf` | 读 `towerDropId`（分号 5 段）→ 跨组合并数格子 | 不许把 `treasureDropId` 加进去（重复计数） |
| `tasks/demon_tower.dart::info.bagRewards` | `BagRewards.deferred()` | 不许改成"事前算出奖励清单"：我们只算**上界**，实发由服务端抽 |

判据来源（可复核）：`swf/decompiled/scripts/.../DTManager.as`（只有 `towerIds` + `count`）、
`TowerModelManager.as`（`_bids` 队列 + `shift()`）、`DemonTowerChallengeVo.as`
（字段只有 `towerDropId` / `towerDropId_Vip`，**没有** `treasureDropId`）。

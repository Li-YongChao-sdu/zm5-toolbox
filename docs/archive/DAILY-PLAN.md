# 日常任务方案 v2（源码驱动 · 单人）

> **v1 的错误**：只按 `docs/ROUTES.md` 的**路由名**设计 → 译名错（`monsterCard` 不是「怪兽」）、
> 且没看出「一个 handler 服务多个活动」。v2 一律以 `swf/decompiled/scripts/**`（官方源码）为准。
>
> **名称的三个权威来源**（按优先级）：
> 1. `controllers/createModule/CreateGmCmd.as:141-153` 的 names 名单 + `onSelect` 映射 = **134 条官方中文名**；
> 2. `app/assets/props/activity.json` 每行的 **`name`** 字段（活动官方名，1686 行）；
> 3. 模块 view 类里的中文字串（如 `MCLPropView.as:127`）。
>
> 路由名只是实现细节，**不作为命名依据**（例：`scene.rebirthTowerHandler.*` 其实是「轮回试炼」）。

## 0. 名称对照（修正 v1）

| v1 的叫法 | 官方名（源码+依据） | 备注 |
|---|---|---|
| 怪兽 / 怪兽卡 | **妖王卡**（`CreateGmCmd.as:146`；图鉴页 `PSBossCardView.as:15` 标题「妖王帖」） | 收集 + **升级**（`monsterCardHandler.upgrade`） |
| 怪兽抽卡 | **妖王招募**（`MCLPropView.as:127`「剩余招募次数」） | `monsterCardHandler.lottery` |
| 精灵 / 元素宠 | **真灵**（`CreateGmCmd.as:149`「真灵培养」；`ItemPart.as:122`） | |
| 精灵抽奖 | **聚灵**（`PELLotteryMediator.as:56`「免费聚灵」） | `petHandler.petElfLottery` |
| 花园 | **药园**（`GardenModule.as:156`） | |
| 章节角色 | **战记挑战**（`CreateGmCmd.as:150`） | |
| 植树 / 浇水 | **植树节**（`CreateGmCmd.as:150`） | |
| 迷雾森林 | **神兽森林**（次页「万象古树」，`ForestMediator.as:62`） | |
| — | **天树王**（`CreateGmCmd.as:142`） | 翅膀副本 |
| — | **抓捕鱼怪**（`CreateGmCmd.as:151`） | **纯客户端小游戏，无任何服务端路由** → 做不了 |
| — | **轮回试炼**（`CreateGmCmd.as:151`） | 路由却叫 `rebirthTowerHandler` |
| — | **镇妖塔 / 九宫塔 / 星斗 / 迷宫 / 三打白骨精 / 宠物爬塔 / 灵宠 / 幻兽试炼** | `DTProxy.as:42` / `CreateGmCmd` |
| 商店 | **商店** 与 **神密商店**（源码即错别字，`CreateGmCmd.as:141`） | |
| 商城 | **商城（点券）** / **商城（元宝）** | |
| 炉子 / 合成 | **炼丹炉**（`compose` / 一键 `composeAll`）；配方页 **丹方**（有 CD） | |
| 洗属性 | **装备锻造**（强化/进阶/**洗练**/**重铸**/精炼传承） | 洗练·重铸·传承**不可逆** |
| 分解 | **宝石分解**（宝石/光环/秘技三种） | **不可逆** |
| 我要变强 | **我要变强**（`changeStrong`） | **只是导航**，无服务端动作 |

## 1. 设计原则（v2 的关键修正）

1. **按「玩法模块 + 官方名」建任务，不按路由建**。一个模块 = 一个任务（或一个任务族）。
   **活动类尤甚**：`iconUrl` 决定归属模块，领取由该模块实现（见 §2）→ **一模块一任务**。
2. **三种形态分开处理**：
   - **A 单一动作**：一个系统一个动作，参数来自存档或固定 choice。
   - **B 模块驱动 + 活动表当开关**：任务属于**模块**；活动的「今天开没开、能不能领」由
     `activity.json`（`iconUrl` 前缀匹配 + 服务器时间窗 + `functionOpen`）动态判定。
     **只有 `resetType==1` 那 19 行是跨模块通用的**（`getResetActivityReward`）。
   - **C 等待/状态机**：药园、采集、幻兽试炼、爬塔、迷宫… → 需要「开始」+「收取」两步或干脆不做。
3. **同壳多皮肤**（一个壳 + 皮肤参数）：`loginReward`＝八天登录/六一儿童节/五天登录/二周年庆/感恩节…；
   `signinReward`＝清明节签到/五一签到/母亲节/七夕签到/情人节戒指…；`activityAlone`、`giftBag`、`redPacket`、`recharge`。
   → 这些**只做一条任务 + skin 参数**，不做 N 条。
4. **数据三源**：① 存档 entry（官方 `info.activity/actReward/actOpen/everyDaySetting/everyWeekSetting/level/quest/bossCard/petElf`）
   ② 本地配置表（`app/assets/props/*.json` 的 activity/functionopen + SWF 其它表）③ 运行时回包。
5. 边界同 v1：**单人 / 非点券 / 非不可逆**。

## 2. 活动是怎么分发的（v3 关键修正：**不能统一走一条路由**）

`modules/activity/view/ActivityContentView.as:285-318` 按 **`btnLabel` + `resetType` + `iconUrl`** 分流：

| 情况 | 客户端行为 | 统一路由? |
|---|---|---|
| `resetType==1`（表内 19 行） | `event-click{activeId}` → **`getResetActivityReward {activeId}`** | ✅ **唯一真统一的一类** |
| `resetType==0` | **打开 `iconUrl` 指定的玩法模块**（`iconUrl` 就是模块名，可带皮肤参数） | ❌ 领取在该模块自己的路由里 |
| `resetType==2` | 打开网页 `webUrl` | ❌ |
| `resetType==3` | 提交口令（CDKEY；另有 `checkCDKeyIsUsed`） | ❌ |
| `btnLabel != "-1"`（「前往商城」「领取双倍」…） | 按钮语义归模块处理 | ❌ |

**「签到型 / 通关型」的差别不在 `Activity.type`**（表里只有 `0/1/2/871`，`type` 只被两处特判），
而在于**它挂在哪个模块 + 领取由谁实现**。`iconUrl` 即「活动 → 模块」映射，实测值：

```
mall(27) | activity(20) | union(15) | intoModule(8) | tongtianRiver(6) | arenaPet(5)
worldBoss(5) | teacherStudent(5) | signinReward;chineseNewYear(3) | nationalDay(3)
activityAlone;nianShou(3) | createTeam(3) | cheerGm(2) | nineTower | forest | fairy
blackMarket | midAutumnPt | recharge;TOTAL | loginReward;login_three | activityAlone;moLong …
```

→ **结论：活动不落成「一条通用任务」，而是「一个模块一条任务」**；活动表 + `iconUrl` 只作为
**「今天该不该跑这个模块任务」的动态开关**（例如 `signinReward` 皮肤任务：遍历 activity 表中
`iconUrl` 以 `signinReward` 开头且开放的行 → 用其 `id` 作 `activeId`）。

### 2.1 重叠窗口 / 同时开放多个（常态，不是异常）

- `ActivityProxy.list`（`ActivityProxy.as:22-47`）返回**全部** `showLocation(1) && openTime && noIn870 && roleConditions` 的行，
  按 `order` 排序 → 多条并列是常态。
- **「已领/次数」按 `activeId` 各自独立**：`ActivityManager.getRewardNum(id) < ActivityVo.receiveNum`、
  `actReward[id]`、`EveryDaySetting.resetActivityReward[id]` → 重叠不冲突。
- **时间窗必须用服务器时间**：`DateModelManager.isTimeWithin(showShelfTime, showUnderTime)`
  把 `2026/9/14-23:59:59` → `2026/9/14 23:59:59` 与 `getServeDate()` 比（闭区间）→ 用我们已有的 `serverTime`，
  **禁用本机时钟**。
- **同一壳多条同时开放**：壳内按皮肤参数分发（`LoginFactory`/`SigninFactory` switch）→ 模块任务要
  **遍历该模块下所有开放活动（按 `order`）逐条判定 + 领取**，不能只取第一条。
- **父子活动**：`childId/childIds`（父行点开是子活动列表）→ 展开子活动，或只用父行的通用口。
- `location` 判定是**字符串包含**（不是位掩码）：`showLocation(n) = '$location'.contains('$n')`；
  `268435455` 是「-1 哨兵」，天然不含 `1`，正好被排除。
- `openTime` = 时间窗内 **且**（`functionOpen == -1` 或 `FunctionOpenManager.isOpenById(functionOpen)`）。

### 2.2 仍然可用的「通用口」（仅限其对应的模块/壳）

| 通用口 | 判别字段 | 用在哪个模块/壳 |
|---|---|---|
| `getResetActivityReward` | `activeId` | **`resetType==1` 那 19 行**（跨模块通用） |
| `getActivityReward` | `activeId` | 模块自己调的通用领取（如 giftBag 壳、防沉迷固定 54） |
| `getRechargeActivityReward` | `activeId` | Recharge 表相关壳 |
| `getLandingReward*` | `activeId` | `loginReward` 壳各皮肤 |
| `calendarSignIn*` | `activeId`/`rewardId` | `signinReward` 壳各皮肤 |
| `getActFreeGift` | `giftId`+`giftKey` | SpeedDevelop（我要变强/成长基金） |
| `getGreetCard2Buff` | `activeId` | 周年庆 / 小周年合集 |

## 3. 分档清单

### T1 · 单一动作（纯路由，无需列表/等待）

| 官方名 | 模块 | 调用链（路由 + 实参） | 次数/「已完成」判据 | 依据 |
|---|---|---|---|---|
| 成长之路·活跃度奖励 | growth | `scene.livenessHandler.getReward {"rewardId":id}` | `EveryDaySetting.livenessReward[id]`；**档位自动遍历** | GrowthProxy.as:43 |
| **月卡**（每日领奖，不牵扯签到） | monthCard | `scene.activityHandler.getMonthCardReward {}`（**空 body**，服务端挑可领的卡） | entry `info.monthCard`；有没有卡 `getHasCard(data,id)=data[id]‖data[id+"_"+rid]`；**购买是付费 → 不做** | MonthCardProxy.as:36；EnterRecordCmd.as:152；JudgmentManager.as:698 |
| 签到月 | signinMonth | `scene.activityHandler.getSigninMonthDayReward {"id":day}` | `signinMonth[id].days[YYYYMMDD]` | SigninMonthMediator.as:51 |
| 等级礼包 | levelBag | `scene.giftHandler.getLevelGift {…}` | `GiftBagManager.gift["lvbag_"+id]` | LevelBagMediator.as:22 |
| 妖王招募（**只抽每日免费**） | monsterCardLottery | `scene.monsterCardHandler.lottery {"id":池}` | 仅当 `everyDaySetting.monsterCardLottery.freeNum_<池>` < `vipFreeNum`（**用尽即停**） | MCLProxy.as:18；MCLPropView.as:119 |
| 聚灵（**只抽每日免费**） | petElfLottery | `scene.petHandler.petElfLottery {"id":池}` | 仅当 `everyDaySetting.petElfLottery[<池>]` < `vipFreeNum[VIP]` | PELProxy.as:21；PELLotteryView.as:112 |
| **黑市**（买灵魂档 + 免费刷新） | blackMarket | 循环：**买下所有可买的灵魂档摊位** → 免费次数还剩就 `freeForceRefreshBlackMarket {}` → 再买 | 见 §6.3；买条件 `consume_subType=="spirit" && data[shopId]==0 && spirit>=consume_count`；免费次数 `VIP.freeBlackMarketNum − everyDaySetting.freeBlackMarketNum[_activity]` | BlackMarketMediator.as:34-120；BlackMarketModule.as:145-279 |
| 福牛红包 / 开葫芦 | redPacket | `scene.activityHandler.getRedPacketReward`（body 待探针） | 待探针 | RedPacketProxy.as:22 |
| 助威GM | cheerGm | `scene.activityHandler.getNPCCheerData {}` → `gmCheer {"npcIndex":n}` | 每日免费次（待探针） | CheerGmProxy.as:22/42 |
| 许愿池 | wishPool | `scene.activityHandler.wish {"wishId":id}` → `getWishReward {}` | 每周次数 | WishPoolProxy.as:268/280/294 |

> **用户拍板（2026-10-11）**：**「每日任务」相关一律不做** —— 含通用面板那套「接任务→完成→提交」
> 与独立面板「每日日常任务」（含它的签到行与进度档位奖）。理由：要先接取/多数要进玩法，收益不划算（见 §6.1/§6.6）。


> **参数策略（用户拍板 2026-10-11）**：活跃度档位等**自动遍历全部档位**（成功/已领/失败只记日志）；
> 抽卡类**只抽每日免费次数**（`freeNum < vipFreeNum`）；**VIP 免费洗炼（法宝/翅膀/阵法属性）不做**。

### T1.5 · 邮件（用户拍板：做）

| 官方名 | 调用链 | 说明 |
|---|---|---|
| 邮件 | `scene.mailHandler.getAllMail {}` → 对有附件的逐封 `getAndRemoveMail {"mailId"}` | 官方「领附件」= **删邮件**（不可逆，用户已知并接受）；**拉取后计数为 0 → 返回「无邮件可领」**（等同「已完成」，只记日志，不算失败） |

### 现有 3 个任务的修正

| 任务 | 问题 | 修正 |
|---|---|---|
| **师徒学艺**（`apprentice_data`） | 我们给用户 1/2/3 档 choice —— **错**。档位 id 是 `TeacherLearn` 配置表的**行 id**，由客户端按**我当前师值**挑（`TSManager.teacherLearnVo`：按 id 升序取第一个 `likingAll >= myTeacherLikingAll` 的行），body 才是 `{type:0,id}` | 改成**自动挑档**：先 `getApprenticeshipData/SimpleData` 拿师值 → 按 `TeacherLearn` 表挑 id → 仅在 `helpVo.remainLearnFreeNum > 0 && myTeacherGiveLesson` 时发 `{type:0,id}`（对齐 `LearnView.updateStatus`）。**需提取 `TeacherLearn` 配置表** |
| 师徒授课（`apprentice_lesson`） | 未见明显偏差 | 保持；判据 `EveryDaySetting.teachFreeNum` |
| 联盟贡献（`union_devote`） | 无 | 保持 |

### T2 · 配置驱动 / 读列表

| 官方名 | 形态 | 调用链 | 已完成判据 | 备注 |
|---|---|---|---|---|
| **重置型福利领取** ★ | B 配置驱动（**唯一真通用**） | 读 `activity.json` 过滤 `resetType==1` 且开放的 `activeId` → 逐个 `getResetActivityReward {activeId}` | `EveryDaySetting.resetActivityReward[id]` | 19 行候选，跨模块通用；其余活动**必须按模块做**（见 §2） |
| 每日日常任务·提交 | A 列表 | `scene.questHandler.getQuestList {}` → 对 `status==2` 的 `commitQuest {"qId"}` 逐条 | `TaskDataVo.status==2` 可领 | 官方 TaskProxy 就是这么干的 |
| 天龙八部·领奖 | A 列表 | `commitQuest {"qId"}` **循环**（官方 `GetRewardCommand.as:78-100` 已是批量） | `TaskDataVo.isCanGetReward` | 一个 handler 服务任务/双倍/领奖/重置 |
| 在线奖励 | A 特例 | `scene.questHandler.commitQuest {"qId":currTask.id}`（5 档，需在线攒时长） | `OnlineRewardManager.currTask==null` | 与 P5 长连接契合；无需战斗 → 其实很简单 |
| 邮件 | A 列表 | `scene.mailHandler.getAllMail {}` → `getAndRemoveMail {"mailId"}` ×N | 列表为空 | **官方「领附件」= 删邮件（不可逆）→ 需你拍板** |
| 妖王卡·升级 | A | `scene.monsterCardHandler.upgrade {"id":"卡id_等级"}` | `bossCard.<id>.level ≥ levelMax` | 消耗材料，需选择要升的卡 |
| 炼丹炉·一键合成 | A | `scene.itemHandler.composeAll {"composeId","count"}` | — | 需选择配方 |
| 商城/商店/黑市（**灵魂**档） | A | `shopHandler.buy {shopId,count}` / `buyMall {…}` / `buyBlackMarket {shopId}` | `everyDaySetting.shopBuyCount` 等 | 需选商品；点券/元宝档**排除** |

### T3 · 等待 / 状态机 / 战斗（记录，暂不做）

| 官方名 | 为什么难 | 关键点 |
|---|---|---|
| 药园 | 种/浇/收，需等成熟 | `SoilVo.finishTime`/`needTime`；每日免费浇水 `GardenVo.wateringFreeNum - EveryDaySetting.wateringFreeNum` |
| 采集 | 等待 `CollectServerVo.finishTime` | 无「查询是否完成」路由，只能按本地倒计时 |
| 幻兽试炼 | 等待 `fairyCollectData[pos].expiredTime`（配置 `FairySendVo.cd` 单位分钟） | 派遣→到期领取 |
| 宠物爬塔 / 镇妖塔 / 九宫塔 / 神兽森林 / 天树王 / 战记挑战 / 星斗 / 迷宫 / 轮回试炼 / 三打白骨精 | 需进战斗或走格子/小游戏 | 扫荡只覆盖部分（见下） |

**可纯路由的扫荡只有 4 种**：`scene.copyHandler.sweep {mid,type,passNum}`（普通/精英/噩梦）、
`scene.chapterRoleHandler.chapterSweep {mid}`（战记挑战）、`scene.copyHandler.sweepBuffCopy {mid,passNum}`（福禄寿）、
`arenaHandler.sweep`/`petArenaHandler.sweep`（**多人异步 PVP → 排除**）。
消耗**速通能量**，次数 = `LevelRecordVO.dailyCountMax - dailyCount`（`SweepModule.as:191-319`）。
→ 扫荡要落地，**前置＝副本配置表**（`mid → 名称/等级/消耗/次数`），我们目前没有。

### X · 不做（记录）

- **多人/跨玩家**：通天河（抢掠/雇佣他人护送队）、竞技场/斗宠/宠物乱斗/世界杯、联盟与公会战、
  组队/房间、社交/好友/私聊、宠物配对、世界BOSS、星斗 P2 同屏（非组队但仍多人）。
- **付费/点券**：充值/月卡/首充/`*WithTicket`/商城（点券/元宝）/黑市点券刷新/丹方清 CD。
- **不可逆**：宝石分解（宝石/光环/秘技）、装备锻造的**洗练/重铸/精炼传承**、灵宠属性重置/放生/删相册、邮件删除。
- **无服务端动作**：抓捕鱼怪（纯客户端小游戏）、我要变强（纯导航）、帮助提示。

## 4. 待补基础设施（做 T1 之前）

1. **官方名称表**：从 `CreateGmCmd.as` 导出 `assets/gameinfo/official_names.json`（模块 ↔ 官方中文名），
   并**用它修正 `docs/ROUTES.md` 全部 772 条功能名**（用户拍板「一起改」；按模块分批提交）。
2. **探针工具** `tool/probe_task.dart <官方名>`：登录→进档→只发该玩法的路由→打印**原始回包（脱敏）**。
   （用途：把 body 与响应字段钉死，替代「猜字段」。带 `?` 的条目全部先探针。）
3. **「已完成」映射表**：`type → info.* 字段路径`，替换 `AlreadyCompletedRule` 里的硬编码 switch。
4. **玩法配置表提取** `tool/gen_gameinfo.dart` → `assets/gameinfo/*.json`（现有 `props/{activity,functionopen,…}.json` 之外）：
   `TeacherLearn`（师徒学艺挑档）、`DailyTask`+`DailyTaskHelper`+`CommonConfig`（每日任务范围）、
   `Liveness`/`LivenessReward`、`MonsterCardLottery`/`PetElfLottery`（抽卡池 id）、`LevelBag`、
   `LevelRecord`/`DungeonHelper`（副本次数，扫荡用）。**没有它，师徒学艺/每日任务/抽卡/扫荡都得手填 id。**
5. **活动表读取器** `ActivityTable`：解析 `props/activity.json` → `isOpen(serverTime)`（时间窗 + `functionOpen`）、
   `inPanel()`（`'$location'.contains('1')`）、`moduleOf()`（`iconUrl` 前缀）、`resetType==1` 过滤。

## 5. 建议批次

| 批次 | 内容 | 前置 |
|---|---|---|
| **1** | 基础设施：**配置表动态获取**（拉清单→cg1→解析→缓存）+ 官方名称表（+ 改 ROUTES.md 772 条）+ 探针工具 + 已完成映射表 + **进档批量探测**（`CMD_START_REQUEST_DATA` → 会话快照） | — |
| **2** | **成长与福利**：成长之路活跃度（自动遍历档位）、**月卡领奖**、**黑市（买灵魂档 + 免费刷新）**、邮件（无邮件可领）、妖王招募（只抽免费）、聚灵（只抽免费） | 批次 1 |
| **3** | **师徒（客户端同构）**：师徒学艺（自动挑档）、师徒授课 | `TeacherLearn` 表 |
| **4** | **活动型**：每日登录礼包（`loginReward` 皮肤）、日历签到（`signinReward` 皮肤）、签到月、重置型福利领取、等级礼包 | 活动表读取器 |
| **5** | 妖王卡升级、炼丹炉一键合成、灵魂档商店 | 配置表 |
| **6** | 副本扫荡 / 战记挑战扫荡 / 福禄寿扫荡 | `LevelRecord`/`DungeonHelper` |
| 不做 | **每日任务族（接取/提交/每日日常任务面板）**、T3 全部、X 全部（含 VIP 免费洗炼） | 用户拍板 |

每个任务验收：能红的假回包测试 + `analyze` 0 + `test` 全绿 + 真机探针取证（结论回写本文件）。

---

## 6. v5 追加（2026-10-11 用户四点 + 源码复核）

### 6.1 「每日任务」到底是什么（第 1 点）

游戏里存在**两套**「每日」：

- **(A) 通用任务面板的「日常任务」**（`TaskContentMediator`）：**必须先接取** `acceptQuest {"qId"}`
  → 完成（多数要点「前往」进玩法/副本，**我们不做**）→ `commitQuest {"qId"}` 领奖。
  每日可接次数有上限（VIP `dailyTaskAccNum − dailyTaskDailyCnt`）。
- **(B) 独立面板「每日日常任务」**（`modules/dailyTask`）：**没有接取**！任务由服务器
  `info.quest`（label 97）下发后才显示，按钮只有「去完成(openModule，需进玩法) / 领奖(commitQuest) / 已领」三态。
  面板内还有 **签到行**（`DailyTask` 表 `id==970001`）→ `dailyTaskSignIn {}`（**代码是活的**；
  用户「看不到签到」是因为该活动窗口未开：`CommonConfig.dailyTaskCloseTime` / `dailyTaskSpecialBeginTime`，
  `ToolProxy.as:395-413` 据此上/下架按钮）与**进度档位奖励** `getReward {"dailyTaskExp",i}`。

**用户的决定（2026-10-11）：这一套以及「每日日常任务」面板 —— 都不做。**
理由：要先接取、完成多需进玩法，收益不划算。**保留 §6.1 作为机制记录**，实现层面不排期。
（唯一例外：`dailyTaskSignIn` 代码是活的，将来若活动真正开启再议。）
判据：`info.dailyTaskSpecial{day,dailyTaskExp,dailyTaskMoney,lastSignInTime,reward{},startTime}`。

> 反面教材：`scene.questHandler.getQuestList` 在**我们的路由表里存在**，但**客户端从不调用**
> （任务列表来自 entry `info.quest`）→ 再次印证「路由存在 ≠ 客户端在用」，实现一律以客户端调用链为准。

### 6.2 动态探测能力（第 2 点）：**官方本来就有，照做即可**

`controllers/scene/EnterRecordCmd.as:180` 在**进入存档之后**发 `CMD_START_REQUEST_DATA`
（`controllers/item/StartRequestDataCmd.as`），一次性拉：

| 拉取 | 路由 | 落地 |
|---|---|---|
| 邮件 | `scene.mailHandler.getAllMail {}` | `MailManager.initData` |
| 神秘商店 | `scene.shopHandler.getMysteryShop` | `ShopProxy.mysteryCount` |
| 双十一 | `scene.activityHandler.getDouble11Data` | `D11DProxy.initData` |
| 许愿池 | `scene.activityHandler.getWishPoolInfo` | `WishPoolProxy.initData` |
| 师徒简单数据 | `scene.apprenticeshipHandler.getApprenticeshipSimpleData` | `TSManager.initSimpleData` |

另外 `ServerPushMessageCmd.as:274` 会在推送时补拉 `["mail"]`。

→ 设计：**在 `enterSlot` 成功后补这一批请求**（P0 同构，不是偏差），把结果写进**会话快照**
（扩展 `services/save_state.dart`，或新增 `PanelFacts`），供：
1. UI 的「已完成 / 可领」判定（不用每次现拉）；
2. 任务参数与次数判断（例：师徒剩余免费次数、许愿次数、神秘商店次数）。
**原则不变：只做官方做过的读；新读的面板数据必须对应官方某个「打开面板」动作**，且登记在案。

### 6.3 黑市：买灵魂档 + 免费刷新（第 3 点，**用户策略**）

**不买光、也不刷新到极限**；策略就是「**买下所有需要灵魂购买的物品**；灵魂不够 → 提示并跳过刷新」：

```
getBlackMarket(+_activity?)                       // 回包: blackMarket.data{shopId→num} + everyDaySetting
loop:
  affordable = true
  for shopId, num in data:
    if cfg[shopId].consume_subType == "spirit"    // 灵魂档（点券档 ticket 跳过）
       and num == 0:                              // 未买
         if player.spirit >= cfg[shopId].consume_count: buyBlackMarket {shopId}
         else: affordable = false; 提示「灵魂不足，跳过刷新」
  if !affordable: break                           // 灵魂不够 → 不刷新（避免刷新替换掉没买的摊位）
  if VIP.freeBlackMarketNum - everyDaySetting.freeBlackMarketNum[_activity] <= 0: break
  freeForceRefreshBlackMarket {}                  // 只用免费刷新；**永不发付费 forceRefreshBlackMarket**
```

- 灵魂不足：客户端本地就拦（`BlackMarketMediator.as:58-73`），我们同样跳过并把原因写进日志。
- 刷新会**整批替换**摊位（`backData → setData` 重建），所以「买 → 刷」的顺序不能反。
- `_activity` 后缀由 `isActive`（活动时间）决定，一次会话内固定。
- 前置：`BlackMarket` 配置表（摊位 id/币种/价格/权重）→ 见 §6.4（**动态获取**）。

### 6.4 配置表：**动态获取**（第 5 点，用户要求，不做成静态内置）

不再「编译期提取一次、内置 assets」，而是**运行时按需拉取 + 缓存**：

1. 解析当前资源根 `<BASE>`（形如 `https://www.4399.com/images/zmhj/flash<日期>/`）；
2. 拉**版本化清单** `<BASE>assets/data/gameresources_<日期>_1.xml`（源码里是
   `AssetsURL.PATH + "assets/data/gameresources_<日期>_1.xml"`；`tmp/scratch/fetch_config.py` 就是按这个拉的）；
3. 从清单里找 `config` 资源（`cg1_*.swf`）→ 下载；
4. 按 `AssetLoader.parseFz` 的格式解析（AMF3；`ver==2` 用 lzma，否则 zlib）→ 取出需要的表；
5. 缓存到 `data/gameinfo/<版本>/<表>.json`；**失败回退**上次缓存；首次无缓存时回退内置 `assets/gameinfo/*.json`。

- 需要的表：`DailyTask` 系列（**已不做，可不取**）、`TeacherLearn`、`Teacher`（师徒学艺上限）、`BlackMarket`、`Liveness`/`LivenessReward`、
  `VIP`、`LevelBag`、`MonsterCardLottery`/`PetElfLottery`、`LevelRecord`/`DungeonHelper`、`CommonConfig`。
- 实现：`app/tool/gen_gameinfo.dart`（开发期一键导出）+ `lib/services/gameinfo_service.dart`（运行时拉取/缓存）。
  Dart 侧解析用 `ZLibCodec` + **`package:archive`（LZMA，已是本项目依赖）**。
- **本机目前没有可用的 Python**（只有 Windows Store 占位），`tmp/scratch/*.py` 那套暂时跑不了；
  用户稍后会装 Python，但**长期方案以 Dart 为准**（不依赖外部运行时）。
- 表已确认在 `cg1` 包里（字符串命中 `DailyTask`/`TeacherLearn`/`BlackMarket`/`Liveness`/`VIP`）。

### 6.5 其余两点

- **邮件**：文案用「**无邮件可领**」（等同已完成，不算失败）。
- **师徒学艺**：与客户端完全一致 —— 档位由客户端按「我当前师值」**确定性**挑选
  （`myTeacherLikingAll` = 各师傅 `liking` 之和；按 `TeacherLearn` 表 id 升序取第一个 `likingAll >= 师值` 的行），
  客户端**全程无随机**（`probability` 只被战斗/AI 用），随机的是**服务端发的 buff**；
  仅在 `helpVo.remainLearnFreeNum > 0 && myTeacherGiveLesson` 时发 `{type:0, id}`。

---

## 7. 总路线（定稿 2026-10-11）

> 目标：**一条链、零启发式、零兜底链**。来源一律是官方客户端的权威来源；「失败 = 不更新」，而不是层层退化。

### 7.1 配置自动获取（最终方案）

| 层 | 作用 |
|---|---|
| 内置 baseline `app/assets/gameinfo/*.json` | **默认数据**，保证任何环境都能跑（开发期由 `swf/scripts/gen_gameinfo.py` 生成） |
| 在线更新 `data/gameinfo/` | 跟随线上，**只留最新一版** |

**更新链（5 步，全权威；仅在版本号变化时执行）**
1. `GET https://www.4399.com/flash/zmhj2.htm`（5KB）→ `<a href=…/1/v<版本><字母?>.htm>` → `baseDir` + 版本号（`4760` → **V47.6**）
   - 入口页的**字母是不透明 token**（实测 21 版：大量重复 s×4/z×3、时有时无、同版本还能有两个；
     推导不出；客户端源码无 `.htm` 引用）→ 按 `v(\d+)[^./?#]*\.htm` 匹配，不猜字母；
     认出本作靠**固定资源目录**，同目录多个入口时取版本号最大的
   - 版本号 == `state.version` → **结束**（平时就这 1 个请求）
2. `GET v<版本><字母?>.htm`（2KB）→ `<param name="movie">` = `v<版本>.swf`
3. `GET v<版本>.swf`（2.33MB）→ **ZWS(LZMA) 解到内存**（不落盘），正则取 `gameresources_<资源日期>_1.xml`（硬编码，`PreloadProxy.as`）
4. `GET gameresources_<资源日期>_1.xml`（26KB）→ `<name>config</name>` 的 `url`
5. `GET cg1_<资源日期>_1.swf`（2.67MB）→ AMF3 → 解 **23 张需要的表** → 写 `data/gameinfo/`
   - 解表丢到**后台 isolate**（不卡 UI）。入口必须是**顶层函数**：闭包写在实例方法里会连带捕获
     `GameInfoService`（持有 HttpClient，真下载后有 keep-alive 空闲连接 → `Isolate.run` 抛
     `object is unsendable`，线上实测卡在这一步）。arch 约束 A4 守着这条。

**实测（2026-10-11 本机）**

| 项 | 数 |
|---|---|
| 平时启动 | 1 请求 / 5KB / ~150ms |
| 更新（5 步） | ~5MB / ~1.5s（后台） |
| 主 SWF 下载 / 纯 Dart ZWS 解码 | 284ms / **373ms**（6.87MB） |
| cg1 只解需要的 23 张（纯 Dart LZMA，`parse(only:)`） | **~291ms**（全量 394 张 ~3s，已弃） |
| 纯 Dart LZMA 吞吐（`archive` 3.6.1） | 3~49 MB/s |
| 清单名在解压流偏移 | 216,664 B = **3%** |

**为什么不用「日期扫描」（实测对比）**

| 方案 | 耗时 | 流量 | 确定性 |
|---|---|---|---|
| 并发扫描清单名（窗口 7~30 天） | 254~365ms | 0 | ⚠️ 启发式（"日期最新=当前" + 窗口常量 + 7~30 并发 HEAD） |
| **读主 SWF** | **657ms** | 2.33MB | ✅ 确定 |
| 用 `Last-Modified` 猜日期 | 150ms | 0 | ❌ **实测就是错的**（SWF mtime 09 Oct ≠ 资源日期 08 Oct） |

→ 更新是**罕见 + 后台**事件，省 0.3s / 2.33MB 无意义；**取确定性**。

**三个坑（实测）**
1. `sda.4399.com` **防盗链**：不带 `Referer` 返回 23,832B 通用 CWS 存根（且 HTTP **200**！）→ 必须带 `Referer` 且**核对大小/魔数**。
2. `cg1_*.swf` **不是 SWF**：魔数 `0A 0B 01 05` = 裸 AMF3（`.swf` 是幌子，清单 `type=fz`）→ **不需要 SWF 容器解码**。
3. 清单 **397 表全部 `ver==2`（LZMA）**，无 zlib；运行时**只解 23 张需要的表**（压缩 ≈170KB，
   其中 `Prop` 占 ~62KB —— 表最大但 LZMA 压得也最狠）。

**需要的表（21，一套：内置=在线更新，见 `DEV.md §11.4`）**：`Activity` `BlackMarket` `BlackMarket_activity` `Common`（**不是 `CommonConfig`**）
`ConsumeConfig` `Dungeon` `DungeonGrade` `DungeonHelper` `FunctionOpen` `LevelBag` `Liveness`
`LivenessReward` `Mail` `MonsterCardLottery` `PetElfLottery` `Scene` `Sweep` `Teacher` `TeacherLearn`
`VIP` `Wish`。
冷表（`Prop`/`Equipment`/`Monster`/`Skill`…）只走内置 baseline，运行时**不更新**。

### 7.2 `data/` 文件架构（新增部分）

```
data/
├─ store/            accounts.json · settings.json · jobs.json      （已有）
├─ logs/             app-YYYYMMDD.log（2MB 轮换）                    （已有）
└─ gameinfo/         配置快照（只留最新版）
   ├─ state.json     {version, displayVersion, resourceDate, swfName, fetchedAt}
   ├─ v4750/         当前版本热表（整目录一次成型）
   │  └─ Activity.json · BlackMarket.json · …
   └─ .tmp/          下载/解析暂存 → 就绪后 rename 成 v<ver>/；崩溃残留启动自清
```

- **原始包（SWF / 清单 / cg1）不落盘**：内存解码，用完即弃。
- 换版：写 `v<new>/` → 更新 `state.json` → 删其它 `v*/`。
- 读取：`data/gameinfo/v<state.version>/<表>.json`；缺失直接读内置 baseline（**默认数据，不是兜底链**）。

### 7.3 进度条

设置页「配置更新」卡片：当前版本 / 自动检查开关 / **进度条** / 「全量拉取」按钮 / 上次更新时间 / 失败原因。
按字节计精确进度（权重：③ 主 SWF **46%**、⑤ cg1 **52%**、其余 ~2%）：

```dart
enum GameInfoStage { idle, checking, downloading, parsing, done, failed }
class GameInfoUpdate { GameInfoStage stage; int received, total; String detail; String? error; }
```

静默自动更新也写这张卡片（不打断当前操作），结果追加进 `logs/`。

### 7.4 批次

| 批次 | 内容 |
|---|---|
| **0** | `VersionProbe`(①②) → `SwfManifestReader`(③) → `ManifestReader`(④) → `Cg1Parser`(⑤) → `GameInfoService`（含进度条 + 设置页卡片） |
| **1** | 会话事实：进档补 `CMD_START_REQUEST_DATA` 5 条 + `PanelFacts` 快照 + 已完成映射表 + 探针 `tool/probe_task.dart` |
| **2** | 9 个日常：成长之路活跃度 / 月卡 / 黑市 / 邮件 / 妖王招募 / 聚灵 / 师徒学艺 / 师徒授课(核对) / 联盟贡献(核对) |
| **3** | 名表：`official_names.json`(134) + `ROUTES.md` 772 条功能名（分批提交） |
| **4** | 交付：`guard.json` 覆盖 → `analyze` 0 + `test` 全绿 + `build windows --release` |

**不做（拍板 2026-10-11）**：日期扫描 / mtime 猜日期 / 三级回退链 / 冷表运行时更新；
每日任务族（接取/提交/面板）；全部活动型（登录礼包/日历签到/签到月/等级礼包/许愿池/助威GM/福牛红包/重置型）；
在线奖励；副本/战记/福禄寿扫荡；多人/社交/付费/不可逆；VIP 免费洗炼。

---

## 8. 交接清单（2026-10-11 · 新对话从这里开始）

### 8.0 上手须知
- **先 `skill`**：`zm5-game-ref`（官方名/机制）、`zm5-gameinfo`（配置表/版本链路）、`zm5-swf-update`（版本）、`zm5-new-task`（新任务脚手架）、`zm5-test`（跑测试）。
- 改 `app/` 前读 `docs/DEV.md` §0（P0–P5）；提交**默认允许**（`STYLE §7`）。
- 判据：`flutter analyze --no-pub` 0 + `flutter test` 全绿 + `scripts\build.ps1`（出 `dist\`）。
- 环境：仓库根执行 `. .\scripts\env.ps1`（带 Python + Flutter，路径自动定位）；workdir `app\`。
- 日志/配置文案口径：**「当前配置 V47.5（资源 20261008）」/「配置已是最新 V47.5」**。

### 8.1 已完成（直接用，别重造）
| 件 | 位置 | 说明 |
|---|---|---|
| 配置自动获取 | `lib/gameinfo/{version,source,snapshot,service}.dart` | 版本发现→主 SWF→清单→cg1→17 热表；设置页「配置更新」卡片 + 进度条 |
| 内置 baseline | `app/assets/gameinfo/*.json` | 17 热表 + `_meta.json`（V47.5 / 20261008）；`gen_gameinfo.py --hot` 再生 |
| 进档补拉 | `lib/services/panel_facts.dart` | 官方 `CMD_START_REQUEST_DATA` 5 条 → `SaveState.panel`（会话生灭） |
| 已完成判据表 | `lib/tasks/service/completed_rules.dart` | `type → 判据`（scope：everyDay/everyWeek/league/**panel**/quest） |
| 任务注册 | `lib/tasks/registry.dart`（单一事实源）+ `tasks/service/daily_registry.dart`（UI schema/规则） | `buildDailyTask` 委托 `taskRegistry`；加任务 = 一个文件 + 两行注册 |
| 现有 9 个任务 | `lib/tasks/{union_devote,apprentice_data,apprentice_lesson,liveness_reward,mail,monster_card_lottery,pet_elf_lottery,month_card,black_market}.dart` | 批次 2 全部落地（见 §8.3） |
| 任务运行事实 | `TaskContext.daily`（存档：everyDay/everyWeek/vipLevel/spirit/panel/serverTime）+ `TaskContext.tables`（配置表） | 引擎按步注入（`engine/pipeline.dart`）；不现拉 |
| 执行/进度 | `lib/services/{run_service,run_trace}.dart`、`lib/engine/{events,pipeline}.dart` | 进度按方案保留 |
| 可执行性引擎 | `lib/tasks/service/executability_engine.dart` | 6 条规则（周末/功能解锁/活动窗/活跃度/已完成/师徒） |
| 热表读取 | `runtime.gameInfo.table('TeacherLearn')` | 内置 baseline 优先，联网快照覆盖 |

已提交（时间序）：`ad92167` → `24b0c8b` → `28e22d8` → `aafddf6` → `d7d4586` → `d281245` → `d1387c5`

### 8.2 批次 1 剩余（先做这两个）
| # | 事项 | 要点 |
|---|---|---|
| ③ ✅ | **任务参数的「次数」接「配置上限 + 存档已用」**（2026-10-11 修正：原写「接 `PanelFacts`」有误） | **已实现**：`TaskContext` 新增 `daily`（存档事实，进档即得）+ `tables`（`runtime.gameInfo.table`，配置表访问）；「师徒学艺」已按此自动挑档（见 §8.3 #7）。`Teacher` 表已加进 17 张热表。要点：次数类参数 = **配置表上限 − 存档已用**，**不现拉**：<br>· 上限在配置表：如 `Teacher.learnNum_free`（`TeacherVo.as:31`）<br>· 已用在存档：`info.everyDaySetting.personFreeLearnNum`（entry 已有）<br>· 例：`remainLearnFreeNum = learnNum_free − personFreeLearnNum`（`TeacherVo.as:63`）<br>**与 `PanelFacts` 无关** —— panel 只装 `CMD_START_REQUEST_DATA` 补拉的 5 条（邮件/神秘商店/许愿池/双十一/师徒**简单**数据）。<br>挑档所需的 `myTeacherLikingAll` 来自**完整** `getApprenticeshipData`（官方「打开学艺面板」动作）。 |
| ④ ✅ | **探针 `app/tool/probe_task.dart`** | **已实现**（2026-10-11）：`登录 → 进档 → 只发一条玩法路由 → 打印脱敏回包`；**纯 Dart**（不 import Flutter，故可 `dart run`）；危险路由默认拒发（需 `--force`）；凭据用本机 Cookie 走 `userAuth` 免密、退回存着的 token。 |

> ⚠️ 既有缺陷（2026-10-11 发现）：`tool/probe_chain.dart` 现在**跑不起来** —— 它 import 的 `AccountService` → `SaveState` → `function_open_catalog`（`package:flutter/services`），`dart run` 报 `dart:ui 不可用`。`probe_task.dart` 特意避开这条链。`probe_chain` 待修（改成不依赖 `AccountService`，或换运行方式）。

### 8.3 批次 2 · 9 个日常
> 每个任务：**先写能红的测试再实现**；配置一律从 `runtime.gameInfo.table('X')` 取。

| # | 官方名 | type | 调用链 | 已完成判据 | 参数/策略 | 需用的表 |
|---|---|---|---|---|---|---|
| 1 | 成长之路·活跃度 ✅ | `liveness_reward` | `scene.livenessHandler.getReward {rewardId}` | 档位自动遍历：`everyDay/weekSetting.activePoint ≥ activePoint` 且 `livenessReward` 无该 id | **档位自动遍历**（成功/已领/失败只记日志）；`count==0`/`type==2` 跳过 | `Liveness` `LivenessReward` |
| 2 | 月卡（每日领奖）✅ | `month_card` | `scene.activityHandler.getMonthCardReward {}`（**空 body**） | entry `info.monthCard` + `getHasCard(data,id)=data[id]‖data[id_'_'rid]`；**任务按「未过期且 `history` 无 `getFullDate()`（不补零）」自判** | 领所有可领的卡；**购买是付费 → 不做** | `MonthCard`（本任务未用） |
| 3 | 黑市 ✅ | `black_market` | 循环：`getBlackMarket(+_activity?)` → `buyBlackMarket {shopId}` →（还有免费次数）`freeForceRefreshBlackMarket {}` | `blackMarket.data{shopId→num}` | 买**所有灵魂档**（`consume_subType=="spirit" && num==0`）；灵魂不够 → 提示并**跳过刷新**；**永不发付费 `forceRefreshBlackMarket`** | `BlackMarket` `BlackMarket_activity` `VIP` `Common` |
| 4 | 邮件 ✅ | `mail` | `scene.mailHandler.getAllMail {}` → 有附件的逐封 `getAndRemoveMail {mailId}` | **`panel.mailCount == 0`**（已在判据表里） | **直接领、不加二次确认**，日志提示；文案「无邮件可领」 | — |
| 5 | 妖王招募 ✅ | `monster_card_lottery` | `scene.monsterCardHandler.lottery {id}` | 只抽免费：`MonsterCardLottery[id].vipFreeNum[vipLevel] − everyDaySetting.monsterCardLottery.freeNum_<池>`，**用尽即停** | 遍历池 id | `MonsterCardLottery` `VIP` |
| 6 | 聚灵 ✅ | `pet_elf_lottery` | `scene.petHandler.petElfLottery {id}` | `PetElfLottery[id].vipFreeNum[vipLevel] − everyDaySetting.petElfLottery[<池>]`，**用尽即停** | 同上 | `PetElfLottery` `VIP` |
| 7 | 师徒学艺 ✅ | `apprentice_data`（**已改**） | `getApprenticeshipData`（完整，取 `master` → `myTeacherLikingAll`）→ 按 `TeacherLearn` id 升序取首个 `likingAll >= 师值` 的行 → `{type:0,id}` | `everyDaySetting.personFreeLearnNum` / `personPayLearnNum` | 仅当 `helpVo.remainLearnFreeNum > 0 && myTeacherGiveLesson`（`helpVo` = `Teacher` 配置行，`remainLearnFreeNum = Teacher.learnNum_free − everyDaySetting.personFreeLearnNum`）；**客户端无随机**；**档位自动挑、无用户参数**（2026-10-11 已实现） | `TeacherLearn` `Teacher` |
| 8 | 师徒授课 ✅ | `apprentice_lesson`（**核对完成**） | 保持现有（`giveLessons {}` 空 body，`TeachMediator.as:26`） | `everyDaySetting.teachFreeNum` | **无偏差，不动** | `Teach` |
| 9 | 联盟贡献 ✅ | `union_devote`（**核对保留**） | 保持现有（`leagueDevote {devoteId}`，`UnionDevoteView.as:175`） | 周计数（`everyWeekSetting.devote` / `leagueDevote`） | **无偏差，不动** | `UnionDevote` |

### 8.4 批次 3 · 名表与文档
- ✅ `app/assets/gameinfo/official_names.json`：**134 条**官方名（`entries[{index,name,module,arg}]`，来自 `CreateGmCmd.as` names:141-153 + onSelect:1069-1483）。生成器 `swf/scripts/gen_official_names.py`（读反编译源，可复现）。
- ✅ `docs/ROUTES.md` / `README.md` / `features/*`：按官方名修正 `tools/docs/docs_data/*.py` 后重新生成（`python tools/docs/build_docs.py`，778 路由 / 193 功能）。本轮改正的**模块名**：花园→**药园**、章节→**战记挑战**、魔塔→**镇妖塔**、轮回塔/循环试炼→**轮回试炼**、`haloHandler` 误标十绝阵→**光环**、怪物招募/图鉴→**妖王招募/妖王卡**、精灵→**真灵**/聚灵、神秘商店→**神密商店**（源码错别字）、炼制炉→**炼丹炉**。
  > 口径说明：ROUTES.md 的**逐条中文名是人工整理的描述**（如「拉取 X 日志」），本次只改其中**非官方的模块名**；描述性措辞未逐条重写。
- ⏳ `docs/GAME-REF.md` §7 存档字段索引补全（`info.*`）——部分（`Teacher`/`spirit`/`vipLevel` 已在实现中用到）。

### 8.5 批次 4 · 交付 ✅（2026-10-11）
- `guard.json`：新任务路由**无一命中** `spendTicket`/`irreversible`（黑市买的是**灵魂**不是点券；付费 `forceRefreshBlackMarket` 未进任何任务 → 不会发）。**无需改 guard**。
- `flutter analyze --no-pub` **0** + `flutter test` **354 全绿** + `scripts\build.ps1` 出 `dist\` ✅。
- 配置链路：`$env:ZM5_LIVE='1'; flutter test test\gameinfo\live_test.dart` ✅（17 热表，含 `Teacher`）。

### 8.6 明确不做（已拍板，别再问）
日期扫描 / mtime 猜日期 / 三级回退链 / 冷表运行时更新；**每日任务族**（接取/提交/每日日常任务面板）；
**全部活动型**（每日登录礼包 / 日历签到 / 签到月 / 等级礼包 / 许愿池 / 助威GM / 福牛红包开葫芦 / **重置型福利领取**）；
**在线奖励**；副本 / 战记挑战 / 福禄寿**扫荡**；多人 / 社交 / 付费 / 不可逆；VIP 免费洗炼（法宝/翅膀/阵法属性）。

### 8.7 纪律
- **先加载 skill 再动手**；路径不硬编码（SWF 侧走 `swf/scripts/paths.py`）。
- 挖到新机制 → 判断是否值得沉淀 → **问用户**是否落成 skill / AGENTS 条目 / 文档。
- 每个改动：测试先行 → `analyze` 0 → `test` 全绿 → `build.ps1` → 提交（默认允许，push 需明确要求）。

### 8.8 任务状态标签与「不可执行」原因目录（2026-10-12）

**每个任务在清单里一律显示三态之一**（引擎 `ExecutabilityEngine` → `daily_page` 状态芯片）：

| 标签 | 含义 | 判定来源 |
|---|---|---|
| 🟢 **可执行** | 现在跑它会**真的做事** | 规则全过且未完成 |
| 🔵 **已执行** | 本周期（日/周）该做的已做完 | 规则 `isCompleted` |
| 🔴 **不可执行（原因）** | 现在不能/不该跑，**原因写清楚** | 规则 `check` 返回的字符串 |

**三种状态都能带一句补充提示**（`ExecutabilityResult.detail`，规则 `detail()` 提供；空 = 不加）。
例：聚灵可执行 → `剩余免费 1 次`；黑市可执行 → `暂无可买，还有 1 次免费刷新`；
成长之路 → `日 1/4 差20；周 0/2`（**短**，太长会把行挤变形）。

**规则表**（`tasks/service/`）：`functionUnlock` `activityOpen` `activityLevel` `weekendOnly`
`alreadyCompleted` `teacherStudent` + 门槛 `livenessReward` `lotteryFree` `monthCard` `mailEmpty`
`blackMarket` `climbHighFree`（`task_gate_rules.dart`）。**加新任务必须挂规则**，不能只在自己
`run()` 里偷偷跳过。

**用户可见的「还剩几次」是硬要求（2026-10-13 反馈：光写「可执行」不明确）**：
次数型任务的 `detail()` 必须写出 `今日剩余 N/M 次` 这类**具体数字**（登高采菊 =
`climbHighFree`：`ClimbHigh.freeNum` − `everyDaySetting.climbFreeNum`；用完即**已执行**，
不自动转「花点券继续」）。

**发道具的任务必须表态（2026-10-13，防"白烧次数"）**：任务 `info()` 里写 `bagRewards`，
三态之一（**漏写 = `registry_test` 直接红**）：
* `BagRewards.items(['<9 位 subType>'])` —— **事前能算出**会发什么（活动固定奖励）→
  跑之前精确判「放得下吗」（含"已在包里会堆叠"），放不下就 `⏭ 跳过`、**一次都不消耗**；
* `BagRewards.none()` —— 不发背包道具（捐献 / 加 buff）；
* `BagRewards.deferred()` —— **只有服务端行动后才知道**（掉落 / 抽卡 / 邮件附件 / 购买物品）→
  事前判不了，靠 `TaskContext` 公共漏斗兜底（这类多是**单包原子**：拒了 = 什么都没发生；
  真会烧的是「先扣次数、再结算」的**两段式**，那种必须写 `items`）。`deferred` 清单被
  `registry_test` 冻结（新增必须有意为之）。

背景：官方客户端有**同一套通用机制**（`BasicView`/`RequestProxy.getHasEmptyBag(ids)` =
判 + 弹提示 + 拦，判据 `BagModelManager.getHasEmptyByItemIds`，见 `GAME-REF §6`），
但它靠**每个调用点自己记得调**（登高采菊那处还传错了 8 位 id → 判不动）。
我们用"元数据必须表态 + 测试守住"补上这个洞：声明了却判不了（id 不在 `Prop` 表）
也会红 —— 伪装成有保护比没有更糟。

**「不可执行」原因目录（一一对应，文案即标签）**

- 功能/解锁：`需 N 级解锁` · `需通关副本 X` · `需完成任务 X` · `未获取存档数据，请先登录`
- 联盟/付费：`未在联盟` · `未购买月卡` · `月卡已过期`
- 时间/活动：`活动未开放 (起-止)` · `仅周末开放` · `活跃度未达标（当前 N）`
- 关系：`没有师父，无法学艺` · `没有徒弟，无法授课`
- 次数/资源：`无免费次数（VIP N）` · `无邮件可领` · `灵魂不足（最便宜需 X）` · `无可买摊位且无免费刷新`
  · `今日免费次数已用完（0/N）`

**「已执行」情形**：`今日已完成`（日计数/已领）· `本周已完成`（周计数）·
`今日免费次数已用完` · `今日月卡已领` · `本周期活跃度奖励已领`。

**特例：黑市「跑前判状态」= 进档多查 1 条（P0 偏差，已登记）**
摊位是服务器 `getBlackMarket[_activity]` 返回的，配置/存档算不出来 → 为了**跑前**能给标签，
我们在**进档时额外补拉 1 条**（`panel_facts.dart`：按 `Common.blackMarketActivityId` 的活动窗口
选 `getBlackMarket` 或 `getBlackMarket_activity`；官方 `CMD_START_REQUEST_DATA` **没有**黑市）。
之后**一律用回包更新本地快照**（官方 `BlackMarketMediator.backData`），**不再重拉**。
> 活动黑市 = `blackMarketActivityId` 指向的活动（当前 `1951` = **装备宝石养成**，窗口 2026/5/18–9/21）。

判定：
* 有买得起的灵魂档 → 可执行（`可买 N 档`）；
* 有灵魂档但灵魂不够 → 不可执行 `灵魂不足`；
* 无货但还有免费刷新 → 可执行（`暂无可买，还有 N 次免费刷新`）；
* 无货且无免费刷新 → 不可执行 `无可买摊位且无免费刷新`。

**刷新策略（对齐官方，零重拉）**：官方从不「跑完整体重拉」。我们同样：
* 进档 1 次 `CMD_START_REQUEST_DATA`（官方 5 条）+ 黑市 1 条（偏差）；
* 邮件/黑市状态**用回包更新**：`SaveState._applyPanel`（对应官方 `MailManager.initData/removeData`、
  黑市 `backData`）；邮件领完按本地 `mailId` 从列表删（`gate.onResponse` 带上请求体）。
* 收到 `onNewMail` 推送时官方会重拉（`ServerPushMessageCmd.as:272`）——我们暂未接（可后补）。

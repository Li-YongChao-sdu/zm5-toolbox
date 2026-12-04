# 游戏设定与客户端参考（GAME-REF）

> **用途**：记录《造梦西游5》**官方玩法设定、名称、机制、数据来源**，供本项目（协议客户端 + zm5日常助手）
> 长期参考。凡涉及「这个玩法叫什么 / 怎么调 / 次数怎么算 / 字段在哪」，**先查这里**，再查源码。
>
> **铁律（血泪教训，2026-10-11）**
> 1. **路由名不可信**：`scene.*` 的路由名与玩法常常不对应，且**一条路由服务多个活动**
>    （如 `scene.rebirthTowerHandler.*` 其实是「轮回试炼」）。**一律以客户端调用链为准**。
> 2. **路由存在 ≠ 客户端在用**：`routes_prod.json` 是服务端路由表，含客户端从不调用的路由
>    （例：`scene.questHandler.getQuestList` 存在，但客户端任务列表来自 entry `info.quest`）。
> 3. **名称从源码取，不翻译**：`CreateGmCmd.as` 名表 / `assets/props/activity.json` 的 `name` / 模块 view 字串。
> 4. **时间判定用服务器时间**（`DateModelManager.getServeDate()`），不用本机时钟。
> 5. **有意的偏差必须先登记**（[DEVIATIONS.md](DEVIATIONS.md)）。

## 1. 权威来源

| 来源 | 位置 | 说明 |
|---|---|---|
| 官方反编译源码 | `swf/decompiled/scripts/**` | **唯一权威**。`modules/<玩法>` / `models/**` / `controllers/**` |
| 上一版源码 | `swf/decompiled_prev/**` | 版本对比 |
| **官方名称表** | `controllers/createModule/CreateGmCmd.as:141-153`（names）+ `onSelect`（:1075-1483） | **134 条**「中文名 ↔ 模块/活动」 |
| **活动配置表** | `app/assets/props/activity.json` | 1686 行，含 `name`(官方名)/时间窗/`resetType`/`receiveNum`/`rewardId`/`functionOpen`/`iconUrl`/`btnLabel` |
| 功能开放表 | `app/assets/props/functionopen.json` | `name`(英文 key，对应 `TaskInfo.functionOpenName`) + `content`(中文) |
| 道具/职业/月卡 | `app/assets/props/{props,careers,monthcard}.json` | 由配置包提取 |
| 路由表（服务端） | `tools/routes/routes_prod.json` | 778 条；**只表示"存在"** |
| 配置包（原始） | `swf/downloads/cg1_<日期>_<序号>.swf` | 客户端配置资源（`fzDict`） |

## 2. 官方名称表（与日常相关，照抄源码）

| 模块 | 官方中文名 | 备注 |
|---|---|---|
| `dailyTask` | **每日日常任务** | 面板：任务(不可接)+签到行+进度档位奖 |
| `growth` | **成长之路** | 活跃度 `livenessHandler`（另一套日活） |
| `signinReward` | **清明节签到 / 五一签到 / 母亲节 / 七夕签到 / 情人节戒指** | 一个壳多皮肤（`SigninFactory`） |
| `loginReward` | **八天登录 / 六一儿童节 / 五天登录 / 二周年庆 / 感恩节** | 一个壳多皮肤（`LoginFactory`） |
| `landingReward15` | **15天登陆** | |
| `signinMonth` | **签到月** | |
| `monthCard` | **月卡** | 领奖与付费分开 |
| `monsterCard` | **妖王卡**（图鉴页标题「妖王帖」） | 收集 + `upgrade` |
| `monsterCardLottery` | **妖王招募**（面板「剩余招募次数」） | 每日免费次 |
| `petElf` | **真灵**（GM「真灵培养」） | |
| `petElfLottery` | **聚灵**（「免费聚灵」） | 每日免费次 |
| `fairy` | **幻兽** | |
| `fairySend` | **幻兽试炼** | 派遣（等待型） |
| `petHorse` | **灵宠** | |
| `petTower` | **宠物爬塔** | 战斗型 |
| `garden` | **药园** | 不是「花园」 |
| `collect` | **灵宠采集** | 等待型（3 个采集位） |
| `chapterRole` | **战记挑战** | 不是「章节角色」 |
| `sweep` | （无中文名，通用扫荡面板） | |
| `demonTower` | **镇妖塔** | 战斗型 |
| `nineTower` | **九宫塔** | 战斗型 |
| `cyclicTrial` | **轮回试炼** | 路由却叫 `rebirthTowerHandler` |
| `starMaze` | **星斗** | 走格子 |
| `freeMaze` | **迷宫** | 走格子 |
| `tongtianRiver` | **通天河** | **多人**（抢掠/雇佣） |
| `treeKing` | **天树王** | 翅膀副本 |
| `treeWater` | **植树节** | |
| `forest` | **神兽森林**（次页「万象古树」） | |
| `catchFishMonster` | **抓捕鱼怪** | **纯客户端小游戏，无任何服务端路由** |
| `threeHit` | **三打白骨精** | 小游戏 |
| `stove` | **炼丹炉**（`compose`/一键 `composeAll`） | |
| `danFang` | **丹方** | **有 CD** |
| `refine` | **装备锻造**（强化/进阶/**洗练**/**重铸**/精炼传承） | 洗练可「保留原属性」或「替换」（`confirmReset sure`）；重铸·传承**不可逆** |
| `gemResolve` | **宝石分解**（宝石/光环/秘技） | **不可逆** |
| `changeStrong` | **我要变强** | **纯导航** |
| `shop` | **商店** / **神密商店**（源码即错别字） | |
| `shopAlone` | refineShop | 点券档 |
| `mall` / `mallYuanbao` | **商城（点券）** / **商城（元宝）** | |
| `blackMarket` | **黑市** | |
| `wishPool` | **许愿池** | |
| `redPacket` | **福牛红包 / 开葫芦** | 一个壳两皮肤 |
| `cheerGm` | **助威GM** | |
| `giftBag` | **开学礼包 / 造五3周年庆 / 十周年庆** | 一个壳多皮肤 |
| `activityAlone` | **圣诞节 / 年兽 / 刑天 / 牛魔 / 中元节 / 挑战GM / GM切磋** | 一个壳多皮肤；⚠️「挑战GM」(`fightGm`) 与「GM切磋」(`fightGm2`) 是**两个功能**，见 [mech/dungeon.md](mech/dungeon.md) |
| `whiteDragonTask` | **天龙八部**（活动名随职业，见 §6「新手养成」） | 一键领只该领每日任务 |
| `growthChallenge` | **成长有礼**（客户端 5 页签聚合：成长祝福 / 登录奖励 / 新手养成 / 永久时装 / 盛典任务） | 5 页签各有各的路由，见 §6 |
| `holidayWelfare` | **假期福利** | |
| `relicTreasure` | **遗迹宝藏** | 有战斗 |
| `oldPlayerReturn` | **老玩家** | 回归号 |
| `newPlayerTask` | **新手任务**（7 天制，`belongDay`；成长版 = `GrowthNewPlayerTask`） | 见 §6 |
| `achieve` | **成就** | |
| `title` | 称号（无 GM 名） | |

> 完整 134 条见 `CreateGmCmd.as:141-153`。

## 3. 活动体系（**不能统一走一条路由**）

分发在 `modules/activity/view/ActivityContentView.as:285-318`，按 **`btnLabel` + `resetType` + `iconUrl`**：

| 情况 | 客户端行为 |
|---|---|
| `resetType==1`（19 行） | `event-click{activeId}` → **`getResetActivityReward {activeId}`**（**唯一跨模块统一的一类**） |
| `resetType==0` | **打开 `iconUrl` 指定的模块**（`iconUrl` = 模块名，可带皮肤参数如 `signinReward;chineseNewYear`） |
| `resetType==2` | 打开网页 `webUrl` |
| `resetType==3` | 提交口令（CDKEY） |
| `btnLabel != "-1"`（「前往商城」「领取双倍」…） | 语义归模块 |

**同壳多皮肤**：`loginReward`/`signinReward`/`activityAlone`/`giftBag`/`redPacket`/`recharge`
→ 只做一条任务 + 皮肤参数，**不要一活动一任务**。

**重叠窗口（常态）**：`ActivityProxy.list`（`ActivityProxy.as:22-47`）返回全部
`showLocation(1) && openTime && noIn870 && roleConditions` 的行，按 `order` 排序；
「已领/次数」按 **`activeId` 各自独立**（`ActivityManager.getRewardNum(id) < receiveNum`、`actReward[id]`、
`EveryDaySetting.resetActivityReward[id]`）；**同一壳多条要逐条处理**；`childId/childIds` 是父子活动。

- `location` 判定 = **字符串包含**：`showLocation(n) = '$location'.contains('$n')`（`-1` 是不含 `1` 的哨兵值）。
- `openTime` = `isTimeWithin(showShelfTime, showUnderTime)` **且**（`functionOpen == -1` 或 已开放）。
- 时间串格式 `2026/9/14-23:59:59` → 解析成 `2026/9/14 23:59:59` 与**服务器时间**比（闭区间）。

**通用口**（各自只服务对应壳/类型）：`getActivityReward{activeId}`、`getResetActivityReward{activeId}`、
`getRechargeActivityReward{activeId}`、`getLandingReward*{activeId}`、`calendarSignIn*{activeId}`、
`getActFreeGift{giftId,giftKey}`、`getGreetCard2Buff{activeId}`。

## 4. 启动批量探测（**官方行为，照做**）

`controllers/scene/EnterRecordCmd.as:180`：**进入存档之后**发 `CMD_START_REQUEST_DATA`
→ `controllers/item/StartRequestDataCmd.as` 一次拉：

| 拉取 | 路由 | 落地 |
|---|---|---|
| 邮件 | `scene.mailHandler.getAllMail {}` | `MailManager.initData` |
| 神秘商店 | `scene.shopHandler.getMysteryShop` | `ShopProxy.mysteryCount` |
| 双十一 | `scene.activityHandler.getDouble11Data` | `D11DProxy.initData` |
| 师徒简单数据 | `scene.apprenticeshipHandler.getApprenticeshipSimpleData` | `TSManager.initSimpleData` |

⚠️ **许愿池不在官方启动补拉里**：`StartRequestDataCmd.as:24` 的数组里虽然有 `"wishPool"`，但
`:29-44` 的循环**没有它的分支**（`getWishData` 方法存在、没人调用）→ 官方是**打开许愿池面板**才拉。
我们为了日常页打开就能看到状态，**进档多读一次** `scene.activityHandler.getWishPoolInfo`（只读、会话内存、不落盘；
偏差登记 `DEVIATIONS.md` #14）。

推送时补拉：`controllers/ServerPushMessageCmd.as:274` → `CMD_START_REQUEST_DATA ["mail"]`。

→ 我们**在 `enterSlot` 成功后补这一批**（P0 同构），结果写入**会话快照**（`SaveState` / 新增 `PanelFacts`），
供 UI「已完成」判定与任务参数使用。**新增的面板数据必须对应官方某个"打开面板"动作**，不得凭空多读。

## 5. 配置包与**动态获取**

- 配置在客户端资源里：`Game.as:288` → `"cg":"assets/data/cg1.swf"`；运行时经 `AssetLoader.parseFz`
  解析 `fzDict[prefixName]`（`ver==2` 用 lzma，否则 zlib）→ `ItemVoManager` 建 VO。
- **资源根（已核实，唯一权威）**：`https://sda.4399.com/4399swf/upload_swf/ftp22/csya/20170622/1/`
  （目录固定，只有文件名带版本；`www.4399.com/images/zmhj/flash*/` 是另一个游戏，别用）。
- **获取链**：游戏页 `www.4399.com/flash/zmhj2.htm` → `<a href=…/1/v<版本><字母?>.htm>` →
  `<param name="movie" value="v<版本>.swf">` → 主 SWF 里**硬编码**清单名
  `assets/data/gameresources_<资源日期>_<序号>.xml`（`PreloadProxy.as`）→ 清单里 `<name>config</name>`
  的 `url` = `assets/data/cg1_<资源日期>_<序号>.swf`。源码里是 `AssetsURL.PATH + "assets/data/…"`，
  `PATH` 来自入口页 `params.path`（微端无 `path`，按 SWF 自身 URL 解析）。
  （末尾 `<序号>` = 同日资源重打包的修订号：2026-11-17 的 v4811 起是 `_2`，此前都是 `_1`；
  匹配时不写死数字，见 `app/lib/gameinfo/version.dart`。）
- **入口页的字母 = 不透明 token**（2026-10-13 实测 21 个版本）：造梦5 `v4300e` `v4400s`
  `v4550d`+`v4550z`（**同版本两个**）`v4600`（**无字母**）… `v4760x`；字母**大量重复**
  （s×4 / z×3 / g×2 / m×2 / x×2）、时有时无，且**推导不出**（暴力搜版本号/日期的
  mod 26/27/36、位和、crc、md5 全不命中）。入口页 HTML 与字母无关，`.swf` 永远不带字母，
  客户端源码里也没有任何 `.htm`/`sda.4399` 引用 → 纯 CDN 上传命名，不是「微端/网页」渠道
  （旧文档那么写，**已证伪**）。**认本作只能靠固定资源目录** `ftp22/csya/20170622/1/`；
  匹配用 `v(\d+)[^./?#]*\.htm`，同目录多入口取版本号最大的，见 `app/lib/gameinfo/version.dart`。
- **当前版本**：`swf/VERSION`（现 `v4750` = V47.5 / 资源 20261008）。**版本号不从公告取**（公告会滞后），
  从 `zmhj2.htm` 的 href 取。
- **工具（已完成）**：`python swf/scripts/gen_gameinfo.py [--fetch] [--props] [--list]`
  （AMF3 + zlib + lzma，纯标准库；复用 `tmp/scratch/extract_props.py` 的 `parseFz` 语义）→ 全量表写
  `swf/out/gameinfo/*.json`，`--props` 刷 `app/assets/props/*`。Skill：`zm5-gameinfo`。
- **运行时获取定稿（`archive/DAILY-PLAN.md` §7）**：**一条链、零启发式**。仅当 `zmhj2.htm` 的 href 版本号变化时才走：
  `v<版本><后缀>.htm` → `v<版本>.swf`(ZWS 解到内存，取硬编码清单名) → `gameresources_<日期>_<序号>.xml`
  → `cg1_<日期>_<序号>.swf` → 解**清单里那套表**（当前 90 张；清单一处维护、口径见 `DEV.md §11.4`）→ `data/gameinfo/v<版本>/`（只留最新）。
  原始包**不落盘**；失败 = **不更新**（内置 baseline 是默认数据，不是兜底链）。
- **实测（2026-10-11）**：平时启动 1 请求/5KB/~150ms；更新 ~5MB/~1.5s（后台）；
  纯 Dart LZMA(`archive` 3.6.1) 3~49 MB/s，主 SWF 全解 **373ms**；清单 **397 表全是 `ver==2`(LZMA)**；
  清单名在解压流 **3%** 处。"日期扫描"实测 254~365ms/0 字节但属启发式；`Last-Modified` 猜日期**实测错误**
  （SWF mtime 09 Oct ≠ 资源日期 08 Oct）→ 均**不采用**。
- **两个坑（实测）**：`sda.4399.com` **防盗链**（不带 `Referer` 返回 23,832B 通用 CWS 存根且 HTTP 200）→
  必带 `Referer` 并核对大小/魔数；`cg1_*.swf` **不是 SWF 容器**（魔数 `0A0B0105` = 裸 AMF3）。
- **需要的那套表**：**唯一出处 = `app/lib/gameinfo/cg1.dart` 的 `hotTables`**（当前 **90 张**；改它必须同步
  `swf/scripts/gen_gameinfo.py` 的 `HOT_TABLES`，见 `DEV.md §11.4`）。**本文件不再逐张罗列清单**
  —— 历史上这里写过"23 张"、"42 张"、"58 张"，都已过时且会一直漂移（实话：2026-10-27 点数 = **90 张**）。
  几条容易记错的：`Common`（不是 `CommonConfig`）、`Prop`（道具主表：**背包分类 `isConsume`**、名字、
  propType —— key 是 **9 位 subType**）、`Teacher`（师徒免费学艺上限 `learnNum_free`）、
  `ClimbHigh`（登高采菊：每日免费次数 `freeNum`、分数→道具阶梯 `perItem`）、
  `Wish`（许愿池：每个池位/道具一行，`wishPos`/`unionType`/`consume_count`/`des`）、
  `WishCommon`（`wishMax`/`maxLevel`）、`FairyFeed`（幻兽喂养：`feedDayNum`/`feedDayNum_Activity`/
  `activityId`/`consume_count`/`fairyExpAdd`）、`FairyExp`（幻兽每级升级经验）。
  （体积参考：`Prop` 一览 2226 行 ~62KB(LZMA)/1393KB(JSON)，解码 ~19ms。）

## 6. 玩法机制（索引）

> 本节原为逾 500 行的「机制大杂烩」，2026-10-16 按域拆出：正文**逐字迁入** `docs/mech/` 各文件（未改写、未删减），
> 此处只留索引。

| 域 | 文件 | 覆盖内容 |
|---|---|---|
| 副本 | [mech/dungeon.md](mech/dungeon.md) | 单人副本/模拟通关、星级、掉落领取、DungeonHelper、四族、九宫塔/天树王链路、小怪房/boss 房、逐档门禁、地图与门、道具栏闸门、镇妖塔 |
| 副本·运行参数 | [mech/dungeon-run.md](mech/dungeon-run.md) | 参数默认值唯一出处、次数三道闸（逐关/共享组/宝箱池）、背包闸（能不能开/够不够/满了挂起） |
| 副本·扫荡 | [mech/sweep.md](mech/sweep.md) | 四种可扫荡玩法、`passNum` 与节奏、三道门槛、两次会静默花钱的位置、我方闸门 |
| 精英日常 | [mech/elite_daily.md](mech/elite_daily.md) | 精英××系列任务（77 条、每日可接数、绑定精英关、与刷图共用次数） |
| 多人 | [mech/multiplayer.md](mech/multiplayer.md) | 上古蛮荒 `teamThree` 房间 / 战斗服 / 结算，与单人版的边界 |
| 商店 | [mech/shop.md](mech/shop.md) | 黑市、限时折扣商店、快速养成礼包、月卡、GlobalBuy、商城 |
| 活动 | [mech/activity.md](mech/activity.md) | 福禄寿、周末在线奖励、龙宫寻宝、双十一神汪卡、许愿池、成长有礼/新手任务/新手养成、永久时装、成长之路·活跃度（`Liveness` 任务 + `LivenessReward` 档位）、时光能量、灵宠采集、幻兽试炼、联盟药园 |
| 竞技场 | [mech/arena.md](mech/arena.md) | 竞技场、斗宠大会（含「有没有上传帧数据」） |
| 背包 | [mech/bag.md](mech/bag.md) | 背包容量/背包满判定、背包道具操作、仓库操作、幻兽二级 tab、Prop 表 |
| 炼丹炉 | [mech/stove.md](mech/stove.md) | 8 重等级与升级经验、合成经验随等级差打折（同级100%/高1级50%/高2级及以上0）、开放判定、各等级可炼物品完整清单 |
| 养成 | [mech/feather.md](mech/feather.md) | 羽毛洗练：所有已镶嵌翅膀（p1/p2 + 背包）、三档路由与消耗、锁定、保留/替换、免费额度与 VIP8 限制、词条范围与品质门槛、羽毛战斗力 |
| 社交 | [mech/social.md](mech/social.md) | 师徒学艺、联盟、社交 |
| 通用 | [mech/system.md](mech/system.md) | 跨域/通用条目（幻兽喂养次数、服务端回包整条省略 0/空值、每日任务 不做、二级密码 等） |

**条目索引**（→ 出处文件）

- 师徒学艺 —— 档位按师值确定性挑、客户端无随机 → [mech/social.md](mech/social.md)
- 4399 论坛群组签到（网页） —— 读状态必须 POST `sign=0`，GET 恒回全零；判重看日历不看 `isSigned` → [mech/social.md](mech/social.md)
- 黑市 —— 摊位/灵魂档/免费刷新，顺序「先买→再刷」 → [mech/shop.md](mech/shop.md)
- 限时折扣商店 / 快速养成灵魂礼包 —— GlobalBuy 表，表键 ≠ 行内 id → [mech/shop.md](mech/shop.md)
- 月卡 —— 领奖空 body，状态来自 entry → [mech/shop.md](mech/shop.md)
- 背包容量 / 「背包满」判定 —— 客户端本地算，拦截在发包前 → [mech/bag.md](mech/bag.md)
- 背包道具操作 —— 出售/使用/批量/锁定/批量出售装备与符文 → [mech/bag.md](mech/bag.md)
- 仓库操作 —— 存入/取出/一键入库入包 → [mech/bag.md](mech/bag.md)
- 二级密码 —— code=502 根因、受保护路由、错误码语义 → [mech/system.md](mech/system.md)
- 每日任务 —— 用户拍板不做 → [mech/system.md](mech/system.md)
- 扫荡 —— 可纯路由的只有 4 种；两轮必须带新 `passNum`、至少 2 秒；次数/能量不够时会静默花钱 → [mech/sweep.md](mech/sweep.md)
- 战绩默认值 —— 法宝/妖王卡按图时长分档 → [mech/dungeon.md](mech/dungeon.md)
- 参数默认值的唯一出处 / 次数三道闸 / 背包闸（能不能开、够不够、满了挂起） → [mech/dungeon-run.md](mech/dungeon-run.md)
- 单人副本 / 模拟通关 —— 三档关卡、进入门禁、掉落逐件领、翻牌、噩梦共享宝箱、星级、隐藏关/子关 → [mech/dungeon.md](mech/dungeon.md)
- 四族「入口不在列表里」的副本玩法 —— 神兽森林/万象古树/九宫玄塔/天树王 → [mech/dungeon.md](mech/dungeon.md)
- 活动 boss 家族 —— 魔龙 7 / GM切磋 20 / 挑战刑天 10 / 挑战牛魔 9 / **挑战GM 12（≠ GM切磋）** / 快速养成 14+26；
  `type` 即分组、两关共享次数、噩梦档战力门槛与法宝各不同 → [mech/dungeon.md](mech/dungeon.md)
- 逐档门禁核对表 —— 逐档核对 + ⚠️ 已知缺口（法宝/羽毛位未实现） → [mech/dungeon.md](mech/dungeon.md)
- 灵宠采集 —— 3 个采集位、材料按地图解锁、宠物擅长加成、先领后开 → [mech/activity.md](mech/activity.md)
- 联盟药园 —— 4 块地（默认开 1 块）、保底 + 4 次琼浆、先浇满再收再铲再种、自己的地不能浇水 → [mech/activity.md](mech/activity.md)
- 小怪房 / boss 房的判定 —— monsterID × Monster.boss，走配置不按名 → [mech/dungeon.md](mech/dungeon.md)
- 时光能量 / 时光之舟 —— 四条兑换链、周额度 → [mech/activity.md](mech/activity.md)
- 许愿池 —— 每天 3 池、单池按等级、昨日奖励默认领、状态读服务端 → [mech/activity.md](mech/activity.md)
- 幻兽喂养 —— 每日次数（活动/VIP）、`feedId` = 当前等级、按角色计 → [mech/system.md](mech/system.md)
- 背包「幻兽」二级 tab —— `bag.fairy` + 已装备补入、只读 → [mech/bag.md](mech/bag.md)
- 羽毛洗练 —— 所有已镶嵌翅膀（p1/p2 + 背包）都列；免费/羽枝/凤绒三档；目标命中自动转 lock 并落盘，全锁 = 洗好；`_VIP` 是凤绒范围，不是玩家 VIP 范围；战斗力按 `PowerAttribute` 加权 → [mech/feather.md](mech/feather.md)
- 竞技场 / 斗宠大会 —— 免费场次、报名、已打场次 → [mech/arena.md](mech/arena.md)
- 竞技场「有没有上传帧数据」 —— 没有，只报 {targetId, win} → [mech/arena.md](mech/arena.md)
- 福禄寿 —— 三关免费次数、扫荡前置 → [mech/activity.md](mech/activity.md)
- 周末在线奖励 —— 六档 + 累计奖，循环重取 → [mech/activity.md](mech/activity.md)
- 永久时装 —— 签到 + 970002 在线奖励 → [mech/activity.md](mech/activity.md)
- ⚠️ 在线类任务的「每分钟自动刷新」 —— 全项目一个 60 秒心跳 → [mech/system.md](mech/system.md)
- 成长有礼 —— 5 页签各有各路由；成长祝福 ≠ 通天祝福 → [mech/activity.md](mech/activity.md)
- 成长之路·活跃度 —— **两条奖励链**（`Liveness` 任务先领、`LivenessReward` 档位后领）；
  显示条件 = 官方 `checkOpen(level/levelMax/dungeonId/showPreTaskId)` **或**存档已有记录；
  `openModule` 不参与隐藏；点数要客户端本地累加 → [mech/activity.md](mech/activity.md)
- 新手任务 —— belongDay 1..6，未实现 → [mech/activity.md](mech/activity.md)
- 新手养成 —— WhiteDragonTask.resetType；表键 ≠ 行内 id → [mech/activity.md](mech/activity.md)
- 龙宫寻宝 —— 掷骰/答题（答案恒为 0）/换图 → [mech/activity.md](mech/activity.md)
- 双十一神汪卡 —— 剩余次数 = `dailyDrawNum + addDouble11LotteryCnt − double11LotteryCnt`，
  抽完不设上限；赠卡只送**已激活**且有存量的卡（`type:1`，回包 `cdkey`）→ [mech/activity.md](mech/activity.md)
- 四个「次数已满」的上限 —— 蛮荒/镇妖塔/十绝阵/世界 boss → [mech/system.md](mech/system.md)
- 养成周四行轮换 —— SpeedDevelop develop_frame → [mech/system.md](mech/system.md)
- ⚠️ 通用坑：服务端回包整条省略 0/空值 —— 缺字段按 0/空处理 → [mech/system.md](mech/system.md)

## 7. 存档字段索引（`info.*`，来自 entry / 回包增量）

| 字段 | 用途 |
|---|---|
| `info.quest` | 任务列表（`status`：1 进行中 / 2 可领 / 3 已领；`label` 区分主线/日常…） |
| `info.everyDaySetting` | 当日动作计数（`livenessReward`、`wateringFreeNum`、`monsterCardLottery.freeNum_<池>`、`petElfLottery`、`freeBlackMarketNum`、`personFreeLearnNum`、`teachFreeNum`、`feedDayNum_0/1`（幻兽喂养已用，按角色 0/1）、`featherResetNum`（羽毛免费洗练已用）、`double11LotteryCnt` / `addDouble11LotteryCnt`（神汪卡已抽 / 赠送换来的额外次数）…） |
| `info.everyWeekSetting` | 本周动作计数（`devote`、`mazeCnt`、`timeEnergy`（时光能量周已用）、`wish[curKey].pos`（许愿池已许；`curKey` **每天换**）、`arenaSetting.week` / `petArenaSetting.week`（竞技场/斗宠已打场次）、`applyForArenaTime` / `applyForPetArenaTime`（是否已报名）、`buffCopy`（福禄寿，客户端不读）…） |
| `info.activity` / `info.actReward` / `info.actOpen` | 活动开关 / 已领 / 已开 |
| `info.monthCard` | 月卡状态（`getHasCard`） |
| `info.dailyTaskSpecial` | 每日日常任务状态 |
| `info.level`（`LevelRecord`） | 副本 `passNum` / `dailyCount` / `star` |
| `info.bossCard` | 妖王卡等级 |
| `info.petElf` | 真灵 |
| `info.leader` / `info.masterUid` | 师徒 |
| `info.liveness` | 活跃度点数 |
| `info.everyDaySetting.activePoint` / `.livenessReward` | 当日活跃度点数 / 当日档位已领（`{id: 次数}`） |
| `info.everyWeekSetting.activePoint` / `.livenessReward` | 本周活跃度点数 / 周档位已领 |
| `info.energy` | 时光能量余额（上限 `Common.timeEnergyMax`） |
| `info.dungeonTreasure` | 共享宝箱池剩余（`{shareId → {remainCnt}}`：噩梦 `1400200` / 万象古树 `1400600` / 蛮荒 `1400100`） |
| `info.demonTower` | 镇妖塔剩余次数（`count`） |
| `info.p1/p2.equipments.wing.inlay` / `info.bag.wing[].inlay` / `info.bag.feather` | 已镶嵌羽毛：原生 `inlay` 是 `{孔位: 条目}`，羽毛条目是 Map（带 `entityId`/`id`/`type:"feather"`/`atk...`），灵符等其它镶嵌是 int；客户端才把它转成内存 `inlayInfo`（`ItemVo.as:252-276`）。/ 散装羽毛；**洗练面板只认原生 `inlay`**（旧镜像无 `inlay` 时回退 `inlayInfo`，见 [mech/feather.md](mech/feather.md)） |
| `info.halo` | 十绝阵可领次数（`haloRewardCnt`） |
| `info.worldBoss` | 世界 boss 剩余次数（`count`） |
| `info.dragonTreasure` | 龙宫寻宝（`{activeId, map, pos}`） |
| `info.whiteDragon` | 新手养成（`{activityId, enable, expiredTime(毫秒), openTaskType}`；**职业由 `activityId` 定**，见 `mech/activity.md`） |
| `info.holidayWelfare` | 盛典（`holidayMoney` 积分 / `rewardHistory` 已领档 / `open` 已开类型） |

## 8. 相关文档

- 玩法机制（按域拆分）：`docs/mech/*.md`（见 §6 索引）
- 地图 / 传送门 / 隐藏关机制：`docs/MAP-REF.md`
- 竞技场机制专项：`docs/ARENA-REF.md`
- 日常任务清单与批次：`docs/archive/DAILY-PLAN.md`
- 开发规则：`AGENTS.md`、`docs/DEV.md`（§0 原则）；外观 / 交互 / 工作区 / 三层模型 / 数据目录见 `docs/APP-ARCH.md`
- 路由全表：`docs/gen/ROUTES.md`（⚠️ 功能名列正在按第 2 节修正）

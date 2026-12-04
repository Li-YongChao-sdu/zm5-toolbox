# 单人副本 · 模拟通关（刷图）方案 v3 · 最终（2026-10-12）

> 需求（用户）：**用协议路由模拟「选关 → 进入 → 不真打 → 结算 → 领奖」全流程**（不是扫荡）。
> 交互：当普通任务——可单跑、可进方案；同方案可放**多条**刷图（不同关卡/设置，互相独立）。
> 关键：**战斗模拟**与**道具消耗**都要做成**底层可复用组件**（未来镇妖塔/天树王/战记…都要用）。
> 源码依据 `swf/decompiled/scripts/**`。**本文件是实现前的最终方案**。

## 0. 定位与 P0 偏差登记（先登记）

- 官方 `finishSingleCopy` 的结果由**客户端战斗**产生（`ExitBattleServerCmd.as:72-83`）。我们不跑战斗，直接发结果 + 用 `useItem` 真实消耗关卡消耗品。
- → **有意偏差**（P0），登记 `DEV.md` §0 / §17。仍不伪造字段以外的数据（`rnd` 按官方算法算）。
- **先探针验证**（§8）；不通则不做。

## 1. 底层组件（本次重点：可复用）

放 `lib/battle/`（新目录，纯 Dart，protocol 层之上、任务之下）：

### 1.1 `Consumption` / `ConsumptionPlan`（道具消耗时间线）
- 一条消耗：`{ itemId, count, atPct, atJitterPct }`
  - `itemId`：要消耗的道具（**各级回元露** ∪ **还魂丹**）。
  - `count`：消耗数量（`how`）。
  - `atPct`：**在刷图时间的百分之几**消耗（如 80 = 刷图 100s 时约第 80s 消耗）。
  - `atJitterPct`：消耗时间抖动（**百分比**）。
- `ConsumptionPlan.schedule(totalSec, rng)` → 按时间的 `[(atSeconds, itemId, count)]`（排序、可测）。
  - `at = totalSec × atPct/100 × (1 ± atJitterPct/100)`。
- **纯函数、可单测**；与任务/UI 无关。

### 1.2 `BattleSim`（模拟战斗会话）
- 输入：`{ mid, clearSec, jitterSec, consumptions, targetStar, request }`（`request(route, body)` 为注入的协议调用）。
- 流程：`canEnterCopy` → `createSinglePlayerCopy` → **按时间线**在 `clearSec±jitterSec` 内插 `useItem` → `finishSingleCopy`（`win/star/starInfo/rnd=ServerRand^MyRand/...`）→ 返回结果。
- 复用点：**任何"进本→结算"的系统**（镇妖塔/天树王/战记/卡牌…各填各的 create/finish 路由）。

> 任务 `dungeon_run` = 调这两个组件的**薄壳**（建 `BattleSim`、循环 `times` 次、间隔等待）。

## 2. 交互模型

- 任务 type `dungeon_run`，分类/tab **「刷图」**；有「**运行**（单跑）」与「**增加**（进方案）」，同别的任务。
- 参数弹窗：**选关卡 + 设参数**；换关卡不重置其他参数。
- **同方案可放多条**（「刷 A×10」「刷 B×5」独立）→ 放开"每类一条"的重复限制，**仅对 `dungeon_run`**。
- 关卡选择器 **分组 + 置灰**。

## 3. 参数与默认值

| 参数 | 控件 | 默认 |
|---|---|---|
| `mid` | 关卡选择器（§5，分组+置灰） | 空 |
| `times` | 数字 | **1** |
| `clearSec` | 数字（秒）「刷图时间」 | **5** |
| `jitterSec` | 数字（秒）「时间抖动」 | **0** |
| `intervalSec` | 数字（秒）「刷图间隔」 | **1** |
| `consumptions` | **可增删的消耗条目列表** | 空 |

- **其余一律默认 0**。
- **`clearSec` = 一轮（这张图整条链）的总时长**，不是"每关的时长"：链里有几关就摊到几关
  （`clearSplitFor`），且**进本/结算/领取的网络往返也算进这一轮**（实跑时按已超支秒数扣后面几关）。
  依据：2026-10-13 实测日志里 5s 设定跑成 12.5s（`13→1007` 两关 × 每关 5s）—— 用户要"真正用时 ≈ 设定值"。
- **一条消耗**（UI 可"增加消耗"）：`道具`（回元露各品级 ∪ 还魂丹，**并列**）＋`数量`＋`消耗时间(%)`＋`消耗时间抖动(%)`。
- 时间抖动单位 = **秒**（±）；消耗时间抖动单位 = **百分比**（与用户口径一致）。

## 4. 每轮路由链（单人副本，**与客户端逐条对齐**）

> 2026-10-12 重核客户端源码后的定稿。**官方正常副本不发 `canEnterCopy`**（只有少数活动走
> `ModelManager.getCanIn`）；准入是本地 `getCanEnterLevel`。

1. `MyRand = ceil(random()*10000)`（`BattleLevelParam.as:85`）。
2. `scene.copyHandler.createSinglePlayerCopy {mid, costGem:0, rnd: MyRand}`（`CreateBattleServerCmd.as:151-157`）
   → 回包 `rnd`(=ServerRand)、`drops[]`（掉落清单，**此时还没发到手**）。
3. **领掉落**（战斗中，每件一次；`PickUpDropItemCmd.as:119-192`）：
   - 普通/精英（`difficult` 0/1）：逐件 `scene.copyHandler.syncDropInfo {index,key}`，
     `index = (dropIndex + r) ^ (ServerRand ^ MyRand)`、`key = r ^ MyRand`、`r = ceil(random()*10000)`；
     `dropIndex` = 在 `drops[]` 里的位置。
   - 噩梦（`difficult` 2）：`scene.copyHandler.getDungeonTreasureDrop {}` → 逐件
     `scene.copyHandler.getDungeonTreasureReward {i: dropIndex}`；**宝箱非空 = `hasReward`**。
4. **模拟战斗**（`BattleSim`）：在 `clearSec ± jitterSec` 内，按 `ConsumptionPlan` 到点发
   `scene.itemHandler.useItem {index:0, count, id}`（`UseItemCmd.as:137/141`；`isBattle==1` 免二级密码）。
5. `scene.copyHandler.finishSingleCopy {win:1, rnd: ServerRand^MyRand, star, starInfo, sceneBuffScore, maxCombo, killMonsterCnt, useMagicWeaponCnt, useBossCardCnt}`（`ExitBattleServerCmd.as:72-83`）。
6. `getCard`（仅 `Dungeon.closeType==1`，且噩梦须 `hasReward`，`MissonCompleteCmd.as:393-420`）；`turnCard` 用券 → **不做**。
7. 等 `intervalSec` 秒 → 下一轮；`times` 到 / 失败 / 次数满 / 道具不足 → 停。

非本族（暂不做）：镇妖塔 `demonTowerHandler.*`、天树王 `begin/endDungeonWing`、战记 `chapterRoleHandler.*`、卡牌、多人（组队 socket）。

## 5. 关卡选择器（分组 + 置灰）

- 数据 `Dungeon`（主表）+ 存档 `info.dungeon` / `info.chapter.dungeon`（`passNum/dailyCount/star`）。
- 置灰（照官方 `UserModelManager.getCanEnterLevel` `:629-705`）：等级不足 / 前置未通关 / **今日次数满**（已实现）；**进入道具不足暂未做**（`DailyContext` 未带背包）。
- 过滤：`isShowList!=1` 不进列表。
- 分组：按 `Scene`（城镇）一级。
- 运行侧：**不再先发 `canEnterCopy`**（客户端正常副本不发）；被拒由 `create`/`finish` 的非 200 暴露（`BattleRejected`）。

## 6. 掉落 / 星级

- 掉落：`create` 回包的 `drops[]` 只是清单，**必须逐件领**（见 §4 第 3 步）——不发就一件都拿不到（含经验/灵力，实测）。普通/精英 `syncDropInfo`；噩梦 `getDungeonTreasureDrop`+`getDungeonTreasureReward`。`turnCard` 用券不做。
- 星级：按 `DungeonGrade[mid]` 的 `star_complete/star_time/star_hpPercent/star_hitCombo` 算 `starInfo` 位（1/2/4/8），**`star` = 位数**（`lib/battle/stars.dart`：`starInfoForGrade`）。
  - 本模拟**不声称连击星**（bit 8）→ 最多 3 星，规避不可得位。
  - **服务端只校验收到的 `star` 计数**（实测 `star=4` → `code 500 结算错误`；`star=3, starInfo=15` → **200 通过**）。→ 必须按实际条件算 `star`，**不能写死 3 星/`starInfo=15`**。

## 7. 配置表（按 DEV §11.4）

需加进 **baseline + 动态**：`Dungeon`、`DungeonGrade`、`ConsumeConfig`、`Scene`（`Sweep`/`DungeonHelper` 已有）。（不整包 394 表。）

## 8. 探针先行（决定成败）

手动验证：`canEnterCopy` → `createSinglePlayerCopy` → **`scene.itemHandler.useItem {index:0,count:1,id:101009001}`（关卡内用回元露）** → `finishSingleCopy` → `getCard`。
- 全 200 → 实现；结算/用药被拒 → 停，回退扫荡，结论回写本文 + GAME-REF。

## 9. 代码改动清单

1. **底层组件** `lib/battle/consumption.dart`（`Consumption`/`ConsumptionPlan`）+ `lib/battle/battle_sim.dart`（`BattleSim`）——纯 Dart、可单测。
2. 任务 `lib/tasks/dungeon_run.dart`（薄壳：建 `BattleSim`、循环、间隔）→ `registry.dart` + `daily_registry.dart`（分类「刷图」）。
3. **动态参数 / 置灰选择器**：参数弹窗读 `DailyContext`（存档+配置表）生成关卡下拉（分组+置灰+原因）；扩 `TaskParam` 支持"分组/禁用项"或加"上下文相关参数"钩子。
4. **放开重复任务**：`daily_page._addTask` 对 `dungeon_run` 允许多条。
5. `SaveState.applyResponse`：`finishSingleCopy` 回包带 `dungeon` 时更新 `info.dungeon`（passNum/dailyCount）。

## 10. 安全边界

单人、非付费（不发 `turnCard`/`*WithTicket`）；无不可逆；次数/道具不足即停；同账号串行。

## 11. 沉淀（建议）

- `GAME-REF.md` 加「单人副本机制」节；新增 skill `zm5-dungeon`；偏差登记 `DEV.md §0/§17`。

## 12. 用户确认（2026-10-12）

1. 时间抖动 = **秒**（±）；消耗时间抖动 = **%**。✅
2. 消耗道具**全列**（回元露各品级 + 还魂丹），**用时检测背包还有没有**，没有就跳过（不算失败）。✅
3. **加数量抖动 %**。✅
4. 组件解耦选 **B**：`useItem` 是最底层函数；"定时用道具"用**通用时间线**组合（刷图不内置道具逻辑）。✅

## 13. 实现状态（2026-10-12）

已实现（`analyze` 0 + `test` 全绿 + `build`）：

- 底层：`lib/battle/{timeline,consumption,item_use,battle_sim,bag}.dart`（通用时间线 / 消耗模型 / 用道具 / 模拟战斗 / 背包数量）。
- 任务：`lib/tasks/dungeon_run.dart`（分类「刷图」）+ 注册 `registry.dart` / `daily_registry.dart`。
- 参数：`paramsFor(ctx)` 动态生成关卡选择器（`Dungeon`+`Scene`，分组 + 等级/前置置灰）；`times/clearSec=5/jitterSec=0/intervalSec=1/consumptions`。
- 弹窗：置灰下拉 + 道具消耗列表编辑器（`dialogs.dart`）。
- 方案：**刷图允许同方案多条**（其余任务仍每类一条）。
- 配置表：`Dungeon/DungeonGrade/ConsumeConfig/Scene` 已加入 **23 张热表**（baseline + 动态）。

**探针**：`app/tool/probe_dungeon.dart`（纯 Dart）。默认只做 `canEnterCopy`；`--create` / `--finish` 才真发进入/结算。

**探针结果（2026-10-12 实测，账号 `test`）**：✅ **服务端接受模拟通关**。见 §14。

---

## 14. 探针实测结果（2026-10-12，正式服，账号 `test` 档 0）

命令（默认只读；发包需显式旗标）：

```
dart run tool/probe_dungeon.dart --data <dist/windows/data> --label test --mid 30060 --create --finish
```

| 步骤 | 结果 |
|---|---|
| `canEnterCopy {mid:30060}` | `code 200` |
| `createSinglePlayerCopy {mid,costGem:0,rnd:MyRand}` | `code 200`，回包含 `rnd`(=ServerRand) + `drops[]`（掉落**进入时已生成**） |
| `useItem {index:0,count:1,id:101009002}` | `code 200`，`consume:[{type:item,subType:101009002,count:1}]`，背包 82→81 |
| `finishSingleCopy {win:1, rnd:ServerRand^MyRand, star:3, starInfo:7, ...}` | `code 200`，回包 `dungeon.dailyCount 0→1、passNum 2→3` |
| `getCard` | `code 200`，翻牌 `items[]` |

**主线关（`mid 16`，`closeType=0`、无 `DungeonGrade`）**：`finish {star:1, starInfo:1}` → `code 200`（`passNum 0→1`）；对其发 `getCard` → `code 500 星级配置错误` —— 印证 **`getCard` 只对 `closeType==1` 的关发**（官方 `MissonCompleteCmd.as:397`），且**无星表时 `starInfoForGrade(null)=1` 可用**。

**服务端校验规则（实测）**：

- `rnd` 必须 = `ServerRand ^ MyRand`（按官方算法），否则拒。
- **`star` 必须 ≤ 该关可得的星数**（由 `DungeonGrade` 的 `star_*` 决定；`star_hitCombo==268435455` 视为不启用）：
  - `star=3, starInfo=7` → **200**；`star=3, starInfo=15` → **200**（`starInfo` 位本身不校验）；
  - `star=4, starInfo=15` / `star=4, starInfo=7` → **`code 500 结算错误,请稍候重试!`**。
- 结论：**不跑战斗也能结算**；`star` 按实际条件算（本模拟最多 3 星）即可。
- 已落地修正（`4079f9e` 之后）：`BattleSim` 默认 `starInfo` 由 `15`→`1`；任务用 `starInfoForGrade`（`lib/battle/stars.dart`）按 `DungeonGrade` 算；`closeType==1` 通关后补 `getCard`；`SaveState.applyResponse` 合并回包 `dungeon` 单条记录（`info.dungeon` 更新）。
- 另：`BattleSim` 对 `canEnterCopy`/`create`/`finish`/`getCard` 的**非 200 一律抛 `BattleRejected`**（不把被拒当成功）；关卡选择器按 `dailyCountMax` 与存档 `dailyCount` **置灰「今日次数已满」**（实测服务端对满次关卡回 `canEnterCopy code 500 次数已用完`）。

---

## 15. 三档关卡定位与「刷图」覆盖（2026-10-12 源码核对）

详细机制见 `GAME-REF.md §6`。这里只记**与本功能的关系**。

- **三档（`Dungeon.difficult`）= 0 普通 / 1 精英 / 2 噩梦**；我们这条单人链（`createSinglePlayerCopy → finishSingleCopy`）**三档单人通用**，**三档都进了选择器**。
- 选择器收录规则：**普通 = 主线链**（`difficult==0` 且从 id=1 顺 `nextId` 能走到，共 80 关，`isShowList=0`）；**精英/噩梦 = `isShowList==1`**（80 + 27）。按档（普通/精英/噩梦）分组，组内按 id。
  - 普通关 `closeType` 是 2/0 → **没有翻牌**（`getCard` 不发），但**照样逐件领掉落**（`syncDropInfo`）+ 结算；无限次。
    - `closeType==2`（前 18 关）：正常结算路径。`closeType==0`（其余 62 关）：客户端 `EnterGatewayCmd.as:76` 对 `closeType==0 && gate.type==1`（“返回”类出口）**直接 `exitBattle`、不结算**；走其它出口才 `cmdMissionComplete`。我们按“已通关”发 `finishSingleCopy`——**实测服务端接受且进度正确**（mid 16 / mid 6 均验证）。
- 「今日次数已满」置灰：**精英按每关 `dailyCountMax=2`**；**噩梦按共享宝箱池** `1400200`（每天 2 次，见 §16.1）；普通不限次不置灰。
- **待办 / 风险**：
  1. ~~普通关卡未纳入选择器~~ → **已纳入**（主线链 1..80；注意普通 `closeType` 是 2/0、**没有翻牌**）。
  2. ~~噩梦的 `getCard` 未验证~~ → **已在真服验证**（见 §16）。
  3. 噩梦**组队**走另一台战斗服务器（`cmdLoginServerTeam`），**不做**（只做单人）。
  4. **隐藏关/隐藏秘境**靠地图传送门进（`GatewayEntity`），不可反复刷，**不做**。

---

## 16. 客户端链路逐条对照 + 补上「领掉落」（2026-10-12）

把单人副本从客户端源码重新捋了一遍，与本实现逐条对照，**发现并修掉一个大漏洞**。

| 客户端做的事 | 本实现（对照后） |
|---|---|
| 本地 `getCanEnterLevel` 判准入；**正常副本不发 `canEnterCopy`** | ✅ 已去掉 `canEnterCopy`（选择器本地置灰；`create` 被拒即失败） |
| `createSinglePlayerCopy {mid,costGem,rnd}`；`rnd = ceil(random*10000)` | ✅ 一致（`MyRand` 由 `floor+1` 改为 `ceil` 对齐） |
| **战斗中每捡一件掉落**发一次领取 | ❌→✅ **本轮补上**（见下） |
| 时间线内 `useItem` 用关卡消耗品 | ✅ 一致（`UseItemCmd`） |
| `finishSingleCopy {win,rnd:ServerRand^MyRand,star,starInfo,...}` | ✅ 字段/顺序一致（`sceneBuffScore`/`maxCombo` 等填 0，服务端接受） |
| `closeType==1` 通关 `getCard`（噩梦另需 `hasReward`） | ✅ 一致（噩梦按 `hasReward` 门控） |

**掉落的真相（实测）**：`create` 回包的 `drops[]` 只是“这一局会掉什么”，**不发领取路由一件都拿不到**
（连经验/灵力都没有——对照实验：30090 全程不领 → 前后 `spirit/exp/背包` 完全不变）。
领取方式按难度分两条（见 `lib/battle/drops.dart`）：

- **普通/精英**：每件 `syncDropInfo {index,key}`，`index=(dropIndex+r)^(ServerRand^MyRand)`、`key=r^MyRand`；
- **噩梦**：`getDungeonTreasureDrop {}` → 逐件 `getDungeonTreasureReward {i:dropIndex}`。

`index` 用的**不是**回包里那个小写 `index`（那是"这只怪第几次掉"），而是**条目在数组里的下标**
（`LevelDropVo.as:54-62`：`DropIndex = 数组下标`，回包显式给 `dropIndex` 才覆盖）——服务端据此定位到**具体那一件**。
另外：涨经验/灵力/宠物经验**也要发 sync**（官方 `DropItemCmd.as:42-52` 对这三类**立刻自动捡**），
"经验本地结算、不发请求"那条分支是死的（`DropVO.getIsXP()` 硬编码 `return false`）。

### 16.0.1 地图内临时道具：**不发 sync、不进背包**（2026-10-12 修正）

小怪掉落里有**地图内临时道具**：`萝卜/蟠桃/蓝瓶/蓝壶`（`Prop.propType == 1014`，回血 25%·50% / 回蓝 25%·50%）。
官方捡到它们时是**在地图里当场吃掉**——本地 `updateHP`/`updateMp`，然后 `onSyncFinish({code:200})` **直接 return，不发任何请求**
（`PickUpDropItemCmd.as:83-117`）。所以**真实游戏里这些道具永远不会进背包**。

> ⚠️ 这是一个**无意偏差**（已修）：本实现原来对 `drops[]` **逐件全发** sync，于是服务端把它们当普通道具塞进了背包。
> 现在领掉落时跳过它们（`isMapTempDrop`，判定 = `type=="item"` 且 id 第 3~6 位 == `1014`）。
> **只有普通/精英那条链需要过滤**：噩梦走的是共享宝箱（`getDungeonTreasureReward`），
> 宝箱**百分百不出**临时道具（用户确认 2026-10-12），所以那条链不加过滤。

**判定为什么能不看表**：`propType` 的 4 位就嵌在 9 位道具 id 的第 3~6 位（`101014003` → `1014`）。
核对过 `Prop` 表 2225 行：**2221 行吻合**，4 个例外是 `101098xx`（真 `propType` 1097/1099，与 1014 无关，不会误判）；
`Drop` 表涉及的全部 1003 个道具 id 里 `propType==1014` 的**只有 `101014001~004`**，全部吻合 ✓。
（这也是客户端自己的做法：`PropType.getItemClass(id) = int(id.substr(0,2))` 取类别。）

**真服验证（2026-10-12 晚，`--via-sim --mid 5` 天墉城墙，其 `Drop[11]` 就含这 4 件）**：

| | 跑前 → 跑后 |
|---|---|
| `101014001/2/3/4`（临时道具） | `12/7/18/16` → **一件不变** ✅ |
| 真道具 `101002001/101003001/101004001/101006002` | +4 / +2 / +3 / +1 ✅ |
| 经验 / 灵力 | +1844 / +500 ✅ |

### 16.0.2 领取时序：按「拨」铺在战斗时长里（2026-10-12）

原来"进本瞬间把整关的 sync 全发完"（`14 施雨台` 一次 160+ 个请求）在服务端看是一串没节奏的请求。
现在改成**跟真实战斗一个节奏**：

* 回包 `drops[]` 是**按怪连续排**的，每条带 `index` = **这只怪第几次死**（0 起）。
  实测 `14 施雨台`：三个怪 `50214/50314/50414` 的 `index` 范围 `0..2 / 0..17 / 0..14`，
  正好等于 `Dungeon[14].monsterNum = 3;18;15` ✓。
* 所以**「同一拨」= 同一个 `index`**：同一拨怪会被同一波 AOE 一起打死，掉落几乎同时被捡 →
  **它们的 sync 一起发**。
* 各拨按击杀顺序**均匀铺在整段战斗时长**里：第 `i` 拨落在 `(i+1)/N × 90%`（末拨 90%，留 10% 走门/结算）。
  例：刷 30 秒、18 拨 → 1.5s、3s、…、27s。
* 实现：`BattleSim.run(dropTiming:)`，默认 `DropClaimTiming.spreadByWave`；`atOnce` = 进本即全发（诊断/对照用）。
  掉落领取被排进**与"到点用道具"同一条时间线**（`lib/battle/timeline.dart`），所以 `finish` 之前必然发完。
* 时间线按**真实时钟**推进（`Stopwatch`）：发请求本身花的时间也算进这段"战斗时长"，
  否则一串串行请求会把整轮拖长（实测 169 次 sync ≈ +19s，12 秒的关跑成 32 秒）。
  注意请求量决定下限：`5 天墉城墙` 一关 ~170 次 sync、每次 ~130ms ≈ 22s，
  所以 **`clearSec` 小于 ~22s 时压不进窗口**（请求本身就要那么久）；30 秒则完全铺得开。
  （**已过时**：并发 8 之后这条下限降到 ~3s，见 §16.0.3。）

**真服看时序**（`--via-sim --mid 5 --clear-sec 30 --trace-drops`，2026-10-12）：

| 时间窗 | sync 次数 |
|---|---|
| 0–5s / 5–10s / 10–15s / 15–20s / 20–25s / 25–30s | 20 / 37 / 37 / 39 / 33 / 13 |

首个请求 +0.96s、`finish` +31.5s（≈ 设的 30 秒）✓ —— 均匀铺开，最后一拨落在 27s 附近。

### 16.0.3 领取并发 + 离开关卡前排空（2026-10-13，真服验证）

**问题**：把领取改成后台异步后，日志出现大量 `syncDropInfo → 500 无效的领取奖励`（一次 561 条里 97 条 ≈17%，**真丢**）。
根因（日志实证）：**服务端在"进了下一关"之后就不再认上一关的领取** —— `createSinglePlayerCopy(1007)` 成功后紧跟的 sync 全 500；
而我们把一关压成 3 秒，171 件的串行领取要 ~23 秒（每次往返 ~110–130ms），队列没发完就进下一关了。

**做法**（两条，缺一不可）：

1. **限并发**：`BattleSim(claimConcurrency: kDropClaimConcurrency)` —— 同时最多 N 件在飞。
   现在是**设置页项**「掉落领取并发」（`SettingsRepo.dropClaimConcurrency`，**默认 16**；
   `kDropClaimConcurrency` = 同值，`store_test` 守着）；真服验证时的值是 **8**，"16" 待验。
   官方是**串行**（`SyncDropCmd` 的 `LOADING`+`_list`），这是**有意偏差**（登记 `DEV.md §0` 偏差 #8）：
   每件 `syncDropInfo` 自带 `index/key`、互不依赖，官方串行只是"不需要快"。
2. **离开关卡前排空**：`run()` 在 `finishSingleCopy` 之前 `await _queue` —— 保证"所有领取都发完才离开这一关"。

**真服验证**（`--via-sim --mid 5 --clear-sec 3`，2026-10-13）：

| 配置 | 领取失败 | 总耗时 | 掉落 |
|---|---|---|---|
| `--claim-concurrency 1`（串行）+ 排空 | **0** | ~27s | ✓ |
| `--claim-concurrency 8` + 排空 | **0** | **~6s** | ✓ 道具 +5/+4/+1、灵力 +500、经验 +1844、临时道具不变 |

**结论**：8 并发 + 排空 = **不丢 + 3 秒关卡约 6 秒跑完** ✓（并发是唯一能让"压缩时长"和"一件不丢"兼得的办法）。

**真服验证（用生产代码 `BattleSim`+`drops`，`probe_dungeon --via-sim`）**：

- 精英 `30090`：`drops=19`，`spirit 3296885→3298463`（+1578），`passNum/dailyCount` 递增；
- 噩梦 `40010`：`getDungeonTreasureDrop` 非空 → `hasReward=true`，`getDungeonTreasureReward` 逐件给奖励，
  `spirit +523`、`exp +3588`，`passNum/dailyCount` 递增。

> 说明：`--via-sim` 直接调 `lib/battle/battle_sim.dart`（生产代码），不是探针手写序列。
> 探针新增开关：`--sync-drops` / `--treasure-drop` / `--sync-treasure` / `--via-sim` / `--treasure-mode`。

### 16.0.4 「刷图时间」= 一轮（整条链）的总时长（2026-10-13，用户反馈"误差较大"）

**现象**（用户真机日志 `dist/data/logs/zm5.log`）：设定 5 秒，实际 12.5s / 24.3s。
按日志逐条核对：

| 那次 | 路径 | 关数 | 领取件数 | 实际耗时 |
|---|---|---|---|---|
| 02:15 | `17→1014` | 2 | 94 | 12.5s |
| 02:16 | `18→1016` ×2 轮 | 4 | ~400 | 24.3s |
| 01:17 | `16→1013` | 2 | 204 | 11.3s |

**根因**：`clearSec` 被当成**每一关**的时长 —— 一条链有 2 关就 ×2，再叠加领取排空与进本/结算往返。

**改法**（`dungeon_run.dart`）：

1. `clearSec` = **一轮（这张图的整条链）**的总时长：`clearSplitFor(clearSec, 关数)` 均摊到每一关
   （`5` + `13→1007` 两关 → `[3, 2]`）。
2. 每关实跑时再扣掉**已超支的秒数**（进本/结算/领取往返也算进这一轮）→ 整轮 ≈ 设定值。
3. 每轮日志给一行 `刷图第 i/N 轮 A→B：用时 X（设定 Ys），领 Z 件`（秒表实测），误差可核对。

**默认值**：`clearSec=5`、`jitterSec=0`、`intervalSec=1`（原来 30/5/0）。
（2026-10-13 用户指定；`13→1007` 这类两关链从此按"整轮 5 秒"跑。）

### 16.0.5 领取慢的真因：**队列是"每拨串行"的**（2026-10-13，用户追问"领取不是异步的吗"）

**异步 ≠ 快**。领取确实是异步（不阻塞关卡时间线），但**发得多快**由实现决定：

* 老做法：`_enqueue(job)` = `_queue = _queue.then(...)` —— **把"每拨"当成一个 job 串成一根链**。
  一拨 ~11 件、并发 8 → 一拨要跑 **2 个批次**（8 + 3），而且**拨与拨之间要排队** →
  同一时刻只有一拨在发，实际并发只有 ~3–4，不是 8。
* 实测（真机日志 08:47:54–08:48:01，`19→1017`）：第 1 关 **196 件**，逐秒 8/33/40/26/32/20/20/17 件
  ≈ **28–40 件/秒**，光发完就要 **~7 秒** → 声明 3 秒的关卡被拖成 7 秒，整轮 8.7s（设定 5s）。
* 修法：改成**共享并发池**（`_pending` FIFO + `_pumpClaims`）——同一时刻最多 `claimConcurrency` 件在飞、
  **跨拨也并行**（FIFO 保序）。理论耗时 = `件数 ÷ 并发 × 往返` ≈ 196/8×100ms ≈ **2.5 秒**，
  正好塞进 3 秒窗口里，不用再拖尾。
* 拿到 `201 在线背包空间不足`（背包满）时**算被拒、不算领到**：新增 `claimsRejected`，
  日志 `刷图获得（共领 N 件，被拒 M 件）`。真机那次有 6 件被拒（件是真丢了）。
* 官方仍**串行**（`SyncDropCmd` 的 `LOADING`+`_list`）；我们并发 = **有意偏差**（`DEV.md §0` #8）。

### 16.0.6 领取并发变成**设置页项**（2026-10-13 用户要求，默认 16）

* 设置页「执行」组新增 **「掉落领取并发」**（1–64，默认 **16**）→ `SettingsRepo.dropClaimConcurrency`
  （落 `store/settings.json`）。0 值不存在；**1 = 官方严格串行**（慢，仅诊断用）。
* 链路：设置页 → `SettingsRepo` → `RunService.runPlan(dropClaimConcurrency:)` →
  `TaskContext.dropClaimConcurrency` → `DungeonRunTask` 建 `BattleSim(claimConcurrency:)`。
* 单一事实来源：`battle/battle_sim.dart` 的 `kDropClaimConcurrency = 16`。`TaskContext`/`SettingsRepo`
  的默认值都是 16，**`store_test` 断言两者相等**（改单边会红）。
* 探针 `probe_dungeon --via-sim` 不给 `--claim-concurrency` 时**读设置**（与 App 同口径）；
  显式给值仍按给的来（诊断用）。
* 风险：真服只验过 **8**（0 失败）；**16 待验**（`dart run tool/probe_dungeon.dart --via-sim --mid 5`
  即可看失败项）。怕被服务端限流就把设置调回 8 或更低。

### 16.0.7 时间重做：**整图抖动只抽一次** + 混合房 boss 占比 + 进度改日志（2026-10-13）

**抖动从「每关各抽一次」改成「整张图抽一次」。** 用户要求：设 30 秒、抖动 5 秒 → 实际落在
25~35 秒之间的某个数。老做法链越长总时长方差越大，也不符合「这一趟刷多久」的直觉。

* 纯函数 `planRoundTime({clearSec, jitterSec, levels, rand01})`（`lib/tasks/dungeon_run.dart`）：
  先 `rand` **一次**定总时长（对称抖动，夹 `[1,3600]`），再用老的 `clearSplitFor` 摊到各关。
  `BattleSim.run(clearJitter:)` 在刷图路径上恒收 0 —— **别在这里再抽一次**。
* 测试靠**计数器包住注入的随机源**直接断言「无论链上几关都只抽一次」，不写任何容差。

**混合房的 boss 时间占比**（新参数 `bossPct`，**-1 = 不切分（默认）**，0..100 = boss 占该关的百分比）：
**两种切法都支持**（用户要求 A、B 都实现），由链上每关的**身份**决定走哪种：

* **跨关（B）**：链上既有**纯小怪关**又有**纯 boss 关** → 总时长先按占比分成「小怪池 / boss 池」，
  各池在自己的关卡里均摊。例 `14 → 1009 → 1010 → 1008`：设 30s / boss 50% → 小怪池 15s 摊 3 关（8/7）、
  boss 池 15s 给末关。**混合房若也在这条链上，算进小怪池**（它的关内 boss 段另行处理，不重复扣）。
* **关内（A）**：链上**只有一关**且它是混合房（例 `5 天墉城墙`）→ 整关照摊，占比留给
  `battle/drops.dart::wavePctsWithBossSplit` 在关内把「小怪拨 / boss 拨」切成两段。
* 两边都不成立（链上只有小怪 / 只有 boss / 认不出）→ 不切，回退平均摊法。
* 关卡身份 = `mobOnly` / `bossOnly` / `mixed` 三份名单（`DungeonRoute.json` ver 4，
  由 `Dungeon.monsterID` × `Monster.boss` 生成 —— 判据见 `docs/GAME-REF.md` §6）。
  **只收「刷图真正会碰到的关」= 入口 ∪ 链成员**（71 / 85 / 124）：只收入口会让链成员
  被判成「认不出」，跨关划分在 `14 → 1009 → 1010 → 1008` 上直接失效。
* **只有普通档显示这个设置**：精英 / 噩梦都是单张地图（没有「小怪关 / boss 关」的关间之分），
  且噩梦走共享宝箱、没有按怪的波次 —— 用户明确要求「删除，因为精英只有一张地图」。
* 纯函数 `planRoundTime({clearSec, jitterSec, bossShare, sides, rand01})` 收口全部算术，
  **不吃时钟 / 网络 / 异步**，`rand01` 注入；`rand` 用计数器一包就能断言「整图只抽一次」。

**「路由开销」照旧被吸收（"大致精确"就靠这里）**：`_runPath` 的**超支扣减**保留原样 ——
整轮挂秒表，把进本/结算/领奖的**真实往返**从后面几关的预算里扣掉。

**进度条删掉，改成日志文字**（用户反馈"一直没看到进度条"）：`engine/progress.dart` 整个删除，
`log_panel` 的两处 UI 与 `TaskContext.onProgress` 一并去掉；`dungeon_run` 改为打日志行
（`刷图 1/1 轮 · 施雨台 · 打图中（50%）`），并按「阶段种类 + 25% 档」**节流**
（上报很密：时间线每事件一次、排空时每 0.15 秒一次），测试直接断言「打图中」不超过 4 行。

## 16.1 噩梦的次数 = **共享宝箱池**（用户补充 + 实测确认）

之前把噩梦 `dailyCountMax=268435455` 当成“不限次”，**是漏了一层**：噩梦的次数不在 `Dungeon.dailyCountMax`，
而在 **共享宝箱池**：

- `DungeonGrade[mid].treasureShareId` → 表 `DungeonTreasureShare`；**27 个噩梦关共用 `1400200`**：
  `challengeNumMax=initChallengeNum=challengeNumDaily=2`（**每天 2 次**）、`purchaseTicket=200`（花点券可买）、
  `zeroChallenge=1`（**次数为 0 仍可进**）、`openModule="createTeam"`（组队大厅入口）。
- 状态：`info.dungeonTreasure[shareId].remainCnt`（`EveryDaySetting.dungeonTreasure`）。
- **扣次时机 = `getDungeonTreasureDrop`**（该回包自带的 `dungeonTreasure` 已是扣后的值）——实测 `1400200.remainCnt` 2→1→0。
- 池空时再进：`finish` 仍 `200`（能进），但 `hasReward=false`、**不翻牌**、无掉落（实测）。

**已落地**：`archive.dungeonTreasureOf` + `DailyContext.dungeonTreasure`；关卡选择器对**噩梦关**
按 `DungeonGrade.treasureShareId` 查共享池，池空则置灰「今日宝箱已用完」。
（精英仍是每关 `dailyCountMax=2`。）

---

## 17. 刷隐藏关 / 额外分支（2026-10-12；2026-10-12 晚按流程表重做）

**交互**：参数弹窗里一个勾选框「**刷隐藏关**」——**只在所选关卡的流程表里有 `extra` 时才显示**
（`TaskParam.visibleWhen` → `dungeonRouteOf(...).hasExtra`，见 `lib/ui/widgets/dialogs.dart`）；
**勾上以后的动作 = 每轮再走一遍 `extra` 那条路径**。
* 精英/噩梦**不在流程表里**（表只收主线普通关）→ **不出现这个勾选框**（附件里原「精英关也会显示」的错已消除）。

**"走哪几关"由生成物说了算**：`app/assets/gameinfo/DungeonRoute.json`
（生成器 `swf/scripts/gen_dungeon_route.py`，依据 = 地图 `.tmx` 的 `Gateway.bId` + `Dungeon.finishBId`；
机制与统计见 **`docs/MAP-REF.md §3.1/§3.3/§5.1`**）。每关两项：

| 字段 | 含义 |
|---|---|
| `main` | **必经路径**（相对本关；一条）。缺省 `[]` = 进本关 → 结算本关 |
| `extra` | **额外分支**（相对本关；一条，隐藏关 / 饰品BOSS 之类） |

**路径怎么跑**（`dungeonRuns(...)` → `[本关, ...路径]`）：

1. 按序 `createSinglePlayerCopy`，**每一关都领掉落**；
2. **只有最后一关** `finishSingleCopy`。

依据（实测 + 源码）：**官方走 `bId>0` 的门时不结算当前关**（`ExitBattleServerCmd.as:56-60`：
`gate 非空 && result 为空` → 直接回 200），当前关副本被丢弃后 `create` 下一关 —— 所以
「隐藏关必须先有父关副本」这条服务端规则，在路径里自然满足（见 `MAP-REF.md §4.2`）。
`BattleSim.run(finish: false)` = 只进本不结算，就是这个语义。

**所以勾选后每轮做两件事**：① 跑 `main`（必经，缺省就是本关）；② 再跑一遍 `extra`（隐藏关）。
隐藏关**尽力而为**：失败只记日志，不影响主流程（`TaskResult` 里报「隐藏关 X/N」）。

**真服验证**（生产代码 `BattleSim`+`drops`；`tool/probe_dungeon.dart`）：

- `--via-sim --mid 5`：`drops=180 finish=true`，`passNum 3→4`；`--hidden-mid 1002`：`drops=13 finish=true`，`passNum 2→3`；
- **深层链用 `--path`**：`--via-sim --path 14,1009,1010,1008`（逐关进本，只在 1008 结算）——
  **✅ 2026-10-12 晚已真服验证**：`14→1009→1010→1008` 4 次 `create` 全 200，落库 `14` pass 3→4、`1008` pass 2→3、
  `1010` 新增一条（进过未通）、掉落 `101006011` 到手。这是全表最深的一条（4 层），也是唯一"绕回 BOSS 关"的跳法。

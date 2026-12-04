# 竞技场机制参考（ARENA-REF）

> 2026-10-16 专项深挖：竞技场（含斗宠大会）**到底往服务端发什么**，特别是**有没有「上传帧数据」这回事**。
> 全部结论都带 `文件:行`；找不到证据的地方一律标「未证实」，不猜。

## 0. 一句话结论

**竞技场（`arena`，关卡 id 50020）与斗宠大会（`arenaPet`，关卡 id 50030）不存在上传帧数据。**
整场对局由**客户端本地模拟**打完，结束时**只上报两个字段** `{targetId, win}`。
真正会把「按键操作」发到服务端的，只有**组队多人局**那一类（`isMultiplayer == true` 且连着组队房间服），
路由是 `copy.copyHandler.keyOperation`，body 是 `{keys:[…], objs:[…]}` —— 那是**按键同步**，也不是完整战斗录像。

## 1. 竞技场 / 斗宠的完整链路（客户端实际发的每一条）

| # | 步骤 | 路由 | body | 回包 / 作用 | 证据 |
|---|---|---|---|---|---|
| 1 | 拿推荐对手 / 面板信息 | `scene.arenaHandler.getArenaInfo` | `{}` | `recommend[]`（每项含 `rid`）；⚠️ **不带** `arenaSetting` | `modules/arena/model/ArenaProxy.as` |
| 2 | 查对手详情 | `scene.arenaHandler.getArenaTargetInfo` | `{targetId: rid}` | `userData` = **对手角色快照**（服务端下发） | `ArenaProxy.as:185-188` |
| 3 | 开打 | `scene.arenaHandler.beginArenaBattle` | **两条都是空 `{}`**（对手由第 2 步的 `getArenaTargetInfo` 定） | 回包 `everyWeekSetting`（**无** `userData`） | `ArenaProxy.as:164-195`（`enterSendServer.param = {}`） |
| 4 | 打这一局 | （不发请求） | — | 进战斗地图 `goToBattle(50020 | 50030, pMode, **false**, 1, fightData)` —— **本地模拟** | `ArenaProxy.as:190/222/233`、`BattleMapBase.as:1188-1197` |
| 5 | **结算** | `scene.arenaHandler.endArenaBattle` / `scene.petArenaHandler.endArenaBattle` | **`{targetId, win}`** | `give`（奖励） | `controllers/battle/MissonCompleteCmd.as:127-133`（竞技场）、`:183-189`（斗宠） |
| 6 | 领奖 | `scene.arenaHandler.getReward` | `{}` | `give` + `arenaMoney` / `petArenaMoney` | `ArenaProxy.as:247-267` |
| 7 | 看战报（可选） | `scene.arenaHandler.getArenaBattleLog` | `{}` | 服务端**已有**的战报记录（**读**，不是写） | `ArenaProxy.as:139-148` |
| 8 | 报名 | `scene.arenaHandler.applyFor` | `{index: 0}` | 更新 `everyWeekSetting.applyForArenaTime` | `ArenaApplyMediator.as:27` |
| 9 | 花次数刷新对手（可选） | `scene.arenaHandler.buyArenaCount` | — | 更新 `everyWeekSetting` | `ArenaProxy.as:151-162` |

**⚠️ 结算的调用点全仓只有两处**：`endArenaBattle` 在反编译源码里 **只出现在 `MissonCompleteCmd.as`（2 次）**。
也就是说客户端**没有第二条把战斗结果送出去的路径** —— 不存在「另开一条通道偷偷传过程数据」。

**一处资料分歧（已按官方定案 2026-10-17）**：官方 `ArenaProxy.startFight` 给竞技场战斗地图塞的
`enterSendServer.param = {}`（**空 body**），对手由**先发的** `getArenaTargetInfo {targetId}` 定；
第三方实现发的是 `{targetId: rid}`（`daily_auto.py:487`）。**我们现已跟官方**：
`getArenaTargetInfo {targetId}` → `beginArenaBattle {}`（真服实测两条都能跑通；见 `tasks/arena.dart` 头注释）。

## 2. 服务端怎么校验（为什么它敢让客户端自己打）

- **竞技场**：客户端交上去的只有 **一个胜负位**（`win`）+ 目标 `targetId`。没有随机盐、没有伤害/星级/掉落数据。
  → 服务端基本**采信客户端的上报**，靠「免费次数 + 服务端持有的对手快照 + 排名/积分表」约束，而不是校验战斗过程。
- **对比：副本**（说明厂商把反作弊做在哪）：
  - 结算 `scene.copyHandler.finishSingleCopy {win, rnd, star, starInfo, sceneBuffScore, maxCombo, killMonsterCnt, …}`
    （`controllers/ExitBattleServerCmd.as:72-83`）；
  - `rnd` = **`ServerRand ^ MyRand`** 这类「服务端随机数 ⊕ 客户端随机数」的校验参数；掉落领取
    `syncDropInfo {index, key}` 还要叠一个随机 `salt`（`controllers/battle/PickUpDropItemCmd.as:181-190`）。
  → **反作弊落在「数值与掉落」上，而不是「把整场战斗传上去」**。
- **竞技场连「反作弊参数」都没有**：副本那套 `rnd` 需要先走 `scene.copyHandler.createSinglePlayerCopy`
  把客户端的 `MyRand` 报上去、再由服务端回一个 `ServerRand`（见 §8）；而**竞技场没有 create 这一步**，
  `endArenaBattle` 的 body 里也没有 `rnd`。也就是说**服务端手里根本没有这颗种子**，理论上无法复算这一局。

## 3. 「帧」到底是什么（本次重点，三个通道别混）

### (a) 服务端 → 客户端：推帧
`command "qcOnReceive"` → `QCOnServerFrame`（`controllers/battle/qc/QCOnServerFrame.as:30-60`）：
收到 `message = {frames:[{currFrame, status:[{connected…}]}], serFrameNum}`，维护 `serCurrFrame` / `cliCurrFrame`
并往 `FRAMES` 里补 `FrameVO`（`rand=true` 表示本地补帧）。
**方向是下行**：服务端权威出帧，客户端跟着跑。

### (b) 客户端 → 服务端：上报按键（**唯一真正「上传操作」的通道**）
`command "qcSendKey"` → `QCSendKey`（`controllers/battle/qc/QCSendKey.as:20-91`）：

```
if (levelInfo.isMultiplayer) {                      // ← 关键闸门
    if (teamLoginSocketProxy) {
        notify("copy.copyHandler.keyOperation", {keys:[key], objs:[…]});   // ← 真发服务端（组队房间服）
    } else if (levelInfo.isPvPRobot) { SimulateServerFrame.addSendKey(…) } // 本地假发
    else if (levelInfo.isLh)        { SimulateServerFrame.addSendKey(…); saveSendKey(…) } // 本地假发+存盘
} else {
    SimulateServerFrame.addSendKey(…);              // ← 单机局：纯本地假同步，**不发服务端**
}
```

- 路由名：`copy.copyHandler.keyOperation`（`models/net/CopyHandlerURL.as:23-26`）。
- body：`{keys:[keyCode]，objs:[…]}`；**抬起键 = `keyCode + 300`**（`QCSendKey.as:36-39`）。
- 它走的是 **`SocketTeamProxy`（组队房间服的长连接 `notify`）**，不是 `scene.*` 业务路由。
- **竞技场不在这个分支里**：见下。

### (c) 「帧号」上报（是编号，不是过程数据）
多人局退出战斗时：`exitPlayerInfos {frameNum: cliCurrFrame, bossHp, battleResult, data:[]}`
（`controllers/ExitBattleServerCmd.as:148-153`、`models/proxys/NewBattleHander.as:267-273`；
`Game.as:4542-4550` 还留了一条真实样本 `frameNum:1582`）。
进组队副本时还会带 `abnormalFrameNum: 0`（「异常帧数」，`models/net/SocketTeamProxy.as:97-103`）。
→ 传的是**一个数字**，不是帧序列、更不是录像。

## 4. 关卡类型开关：谁走帧同步，谁本地打

`com/wdcgame/engine/model/LevelConfigVO.as`：

| 判据 | 关卡 id | 含义 |
|---|---|---|
| `isQc()` | **50010** | 帧同步关（:669-672） |
| `isXzQc()` | **50080** | 帧同步关（:674-677） |
| `isQc2()` | **50050** | 帧同步关（:741-744） |
| `isPvP2()` | **50060** | 二代 PVP（:736-739） |
| `isPvP()` | `CommonConfig.pvpDungeonIdArr` 列表 | PVP 关（:709-） |
| `isPk()` | **50020 = 竞技场** | **本地打，只报胜负**（:679-682） |
| `isPetPk()` | **50030 = 斗宠大会** | **本地打，只报胜负**（:684-687） |

而 `MissonCompleteCmd.as:121-133` 明确写着：**只有「不是 QC 关」且 `isPk()` 时**，才走
`endArenaBattle {targetId, win}` 这条**本地结算**路径。两处证据互相印证。

**`isMultiplayer` 是调用方显式传的**：竞技场走 `goToBattle(50020, pMode, false, 1, fightData)`
—— 第三个参数就是 `isMultiplayer`，**写死 `false`**（`ArenaProxy.as:190/222/233`、`CreateGmCmd.as:953-955`）。
所以 `QCSendKey` 对竞技场只会走 `else` 分支：**本地假同步**。

## 5. 「录像 / 回放」是**下行**，不是上传

`models/managers/CommandModelManager.as:459-493`：在 `isPvP` / `isPvP2` 分支里看**回包**里的
`message.isVideo` → 置 `isPvPVideo`，`message.isRobot` → 置 `isPvPRobot`。
即：**服务端把录像下发下来给客户端播放**（`isVideo`），或让客户端和机器人打（`isRobot`）。
方向是服务端 → 客户端；客户端**不会**把录像传上去。

## 6. 存档字段与配置表

- `info.everyWeekSetting.arenaSetting.week[星期索引]` = 竞技场**已打场次**（斗宠 `petArenaSetting.week`）；
  星期索引 0=周日…6=周六（`ArenaHomeView.as:74-87`）。**真服实测**：这份计数就在**进档整档**里
  （`tool/probe_arena.dart`），而 `getArenaInfo` 回包**不带**它。
- `info.everyWeekSetting.applyForArenaTime` / `applyForPetArenaTime` = 是否已报名（`>0`）。
- 每日免费场次上限 = `Challenge` 表 id 1（竞技场）/ 2（斗宠）的 `jjcChallengeNum`
  （值 `"10;5;5;5;5;10;10"`，**按周日~周六排列**）。
- 报名时段 = `ChallengeApply` id 1 / 2 的 `applyStartTime "5-16:00:00"` ～ `applyEndTime "7-22:00:00"`。
- 回包另有 `arenaWinNumCurr/Total`（面板用）、`arenaMoney` / `petArenaMoney`（可领奖励数）。

## 7. 对我们这个项目（P0 对齐）的含义

- 我们的做法（`app/lib/tasks/arena.dart`）：`getArenaInfo` →（取推荐**末位**）→
  **`getArenaTargetInfo{targetId}`** → **`beginArenaBattle {}`** → 等一小段 →
  `endArenaBattle{targetId: getArenaTargetInfo.userData.rid, win:1}` →
  只走**免费**场次（绝不碰 `…WithTicket` 的 20 点券/场）。**与官方链路一致**（2026-10-17 对齐）；
  而且因为服务端只要那一对字段，**我们不需要（也无法）复现战斗过程**。
- **对手会不会换**：推荐名单按名次 / 功勋给，**功勋不变 → 名单不变**（不报名时功勋不涨，故一直同一批人）。
  这是服务端行为、客户端也这样 —— 2026-10-17 真机探针实测：连赢 3 场名单未变、且**跨账号拿到同一份名单**。
- 因此「本地模拟一局、直接报 `win:1`」属于**客户端本来就会做的动作**（官方就是本地打完报 `win`），不算偏差。
- `2.5s` 的战斗间隔：来自参考实现注释「模拟战斗时长，降低联机检测风险」（`ref/zm5-assistant/daily_auto.py:495-496`），
  **客户端源码里没有这个约束** → 算我们自己的节奏，落在 `tasks/service/rate_limit.dart`。
- **红线**：`endArenaBattle` 的 body 必须保持只有 `{targetId, win}`，**不要**加客户端不会产生的字段（现在没有，保持住）。

## 8. 种子机制：谁掌握这一局的随机（补挖，2026-10-16）

这是理解「战斗在哪解算」的关键。

| 环节 | 代码 | 结论 |
|---|---|---|
| 客户端本地种子 | `models/vo/BattleLevelParam.as:85` **`this._myRand = Math.ceil(Math.random() * 10000)`**；getter `:118-121` | 每个战斗关卡对象**自己在本地**抽一颗种子（1..10000） |
| 服务端种子 | 创建单机副本 `scene.copyHandler.createSinglePlayerCopy {mid, costGem, **rnd: MyRand**}`（`controllers/CreateBattleServerCmd.as:152-155`）→ 回包 `_levelParam.ServerRand = param1.rnd`（`:220`） | 只有**副本**才有：客户端先交自己那半，服务端再回它那半 |
| 结算校验 | `controllers/ExitBattleServerCmd.as:75` `"rnd": _levelParam.ServerRand ^ _levelParam.MyRand` | 双方各半、**异或**起来当校验参数 → 服务端能复算 |
| 掉落校验 | `controllers/battle/PickUpDropItemCmd.as:181-185` `ServerRand ^ MyRand` 再叠 `Math.ceil(Math.random()*10000)` 作 salt | 同理，只有副本链路有 |

**竞技场/斗宠不属于这条链路**：它们直接 `beginArenaBattle` → 本地打完 → `endArenaBattle {targetId, win}`，
**既不上报 `MyRand`、也没有 `ServerRand`、结算里没有 `rnd`**。
→ 结论：**竞技场这一局的随机完全由客户端独占**（`Math.random()` 决定），服务端不持有种子、也收不到过程，因此**无法复算/校验战斗**。

## 9. 与 `ref/` 参考实现的交叉复核（2026-10-16 补）

### 9.1 真服跑通的竞技场自动化，做法与我方一致

`ref/zm5-assistant/daily_auto.py:440-510`（函数 `battle_arena`）：

- 先 `getArenaInfo {}`，**用回包里的 `jjcChallengeNum`** 当当日免费上限（`:454-456`，按「周日~周六」取星期位）；
- 竞技场 `beginArenaBattle {"targetId": rid}`、斗宠 `beginArenaBattle {}`（`:486-489`）；
- `FIGHT_DELAY` 时 `time.sleep(2.5)`，**注释原文：「模拟战斗时长, 降低联机检测风险」**（`:495-496`）；
- 结算 `endArenaBattle {"targetId": actual_rid, "win": 1}`，`actual_rid` **优先取 begin 回包 `userData.rid`**（`:497-499`）；
- `ARENA_MODE = "fixed"`（随机选一人连打）/ `"refresh"`（每场重新取推荐对手）；`ARENA_REFRESH_INTERVAL = 5`；
- 限流自愈：遇「请勿频繁请求」`sleep(3)` 重试最多 10 次（`:462-470`）；
- **付费保护**：`_is_money_err` 命中「点券/ticket/票/元宝/支付/扣费」立即停（`:432-437`）；付费续战
  `beginArenaBattleWithTicket` 只在开关打开时才调（`:540-542`）。

另一条独立脚本同样口径：`ref/zm5-assistant/new_player_daily.py:133-138`
（`getArenaInfo` → `beginArenaBattle {targetId}` → `sleep 3` → `endArenaBattle {targetId, win:1}` → `sleep 5`）。
**两个脚本、同一套字段** → 再现了「竞技场只有 `{targetId, win}`」。

### 9.2 附件实证：战斗确实在**本地**由引擎解算（对「没有帧上传」最有力的旁证）

`ref/zm5-assistant/附件/` 里有整套「把战斗搬到本地复现」的工具链：

- **宠物对战研究室**（`附件/宠物对战研究室/使用说明.md`）：用 Fiddler 精确替换主 SWF 为打补丁的
  `v4750_pet_lab_results.swf`，**在本地跑原生战斗引擎**；补丁接的是**原生** `StageClearCmd` 与
  `MissonCompleteCmd` 入口，自动读胜负；游戏左上角显示「左右胜方、**种子、帧数**」。
  - 原生终局判定原文：**左方全灭判右胜；右方全灭判左胜；超时按原生剩余生命比例总和比较，相同时原生判左胜**（使用说明 §21）。
  - **擂台生命 ×2.5**（回血也 ×2.5，`使用说明 §44`）。
- **斗宠阵容推荐器**（`附件/阵容推荐器/使用说明.md`）：用离线的 V4 模型（宠物/真灵/站位/10 维属性/8 抗性/战力）
  **预测胜率**；「种子允许 0–99999」（`§17`，对应客户端 `Math.random()*10000`）；布阵顺序：**左侧第 0、2 位会被交换，右侧保持原顺序**（原生行为）。
- **附件说明.md**：**「种子均为本地选择/随机生成，不是官方比赛种子」**；`擂台测试JSON/随机3种子/种子清单.json` 里
  同一次擂台对局（`groupId "0_0_15"`、`isFinal false`）配 **`seeds: [521, 93, 475]`** → 他们**换种子重跑同一场**来做「预测检测」。

**怎么读这些证据**：只有在「战斗由客户端本地引擎 + 本地种子解算、服务端不参与」的前提下，
才可能靠替换 SWF 在本地复现比赛、并靠离线模型预测胜负。这从另一个方向印证了 §0 的结论。

⚠️ **别把它们当定论**：研究室 `使用说明` 自己写明「**尚未验证：Flash 客户端中完整创建六宠、战斗结束与回城，
以及同阵容同种子重现真实比赛**」「当前是迁移验证版，不能声称已与真实比赛完全一致」；
推荐器也声明「单局胜率是**模型估计**，不是模拟实测胜率」。所以：**「可本地复现」是他们的目标与阶段性成果，不是已证结论**。

## 10. 未证实 / 待核实（如实列出）

1. 服务端是否对 `endArenaBattle` 做**时长 / 胜率**校验（客户端看不到，只能靠真服行为反推；
   注意 §8 表明它**拿不到种子**，所以最多只能查时长/频次这类外部特征）。
2. `getArenaBattleLog` 的回包结构（未实抓；只知道前端用它渲染战报）。
3. 斗宠 `beginArenaBattle {}` **不带 targetId**，服务端怎么定对手（未证实）。
4. `isPvP()` 依赖的 `CommonConfig.pvpDungeonIdArr` 具体清单（未查配置值）。
5. `copy.copyHandler.keyOperation` 的服务端路由表条目与校验细节（`tools/routes/routes_prod.json` 里未见同名 `scene.*` 路由；
   它是房间服通道，不在业务路由表口径内）。
6. 服务端到底有没有别的途径拿到 `MyRand`（比如进战斗地图时还有一条未注意到的心跳/上报）——
   本次只核了 `endArenaBattle` 的调用点（全仓仅 2 处）与 `createSinglePlayerCopy` 的存在条件，**未见**竞技场上报种子。
7. `ARENA_MODE=refresh` 时 `buyArenaCount` 的次数消耗口径（ref 与我们都按免费段停，未深挖付费口径）。

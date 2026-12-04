# 机制 · 竞技场

> 自 `GAME-REF.md` §6 迁出（2026-10-16）。

**竞技场 / 斗宠大会**（模块 `arena`）：每日免费场次上限 = `Challenge[id].jjcChallengeNum`
（`"10;5;5;5;5;10;10"`，**按「周日~周六」排列**，id1 = 竞技场 / id2 = 斗宠）；**已打场次**在
`info.everyWeekSetting.arenaSetting.week[星期]`（斗宠 `petArenaSetting.week`），界面算式 `ArenaHomeView.as:74-87` +
`DateModelManager.as:420-430`（`week` 0 = 周日）。⚠️ **实测 entry 回包里这些键会整条缺失**（服务器省略 0/空值，见下「通用坑」）
→ 官方也是**打开竞技场面板（`scene.arenaHandler.getArenaInfo`）才拿到**（`ArenaProxy.as:88-97`）；
**我们的做法：进档补读这 2 条（竞技场 + 斗宠）并登记 P0 偏差**（`docs/DEV.md §0`）。报名
`scene.arenaHandler.applyFor {index: 0}`（斗宠换 `petArenaHandler`，`ArenaApplyMediator.as:27`），时段 `ChallengeApply[id]`
（`"5-16:00:00"`~`"7-22:00:00"` = 周五 16 点~周日 22 点，判法 `ArenaModule.as:84-118`），**已报名 = `everyWeekSetting.applyForArenaTime > 0`**
（斗宠 `applyForPetArenaTime`）。落地 `tasks/arena.dart`。

**竞技场「有没有上传帧数据」**（2026-10-16 专项深挖，全文见 `docs/ARENA-REF.md`）：**没有**。
结算只上报两个字段 `{targetId, win}` —— `endArenaBattle` 在**全仓只出现 2 次**（都在
`controllers/battle/MissonCompleteCmd.as:121-133`(竞技场) / `:183-189`(斗宠)），没有第二条上报路径。

- **关卡开关决定用不用「帧」**（`com/wdcgame/engine/model/LevelConfigVO.as`）：帧同步关 = `isQc()`**50010** /
  `isXzQc()`**50080** / `isQc2()`**50050** / `isPvP2()`**50060**；而 `isPk()`**50020 = 竞技场**、
  `isPetPk()`**50030 = 斗宠**是**本地打**（`MissonCompleteCmd.ad:121` 明确「非 QC 关」才走本地结算）。
- **三条「帧」通道别混**：①**下行推帧** `qcOnReceive` → `QCOnServerFrame`（`{frames, serFrameNum}`）；
  ②**上行按键** `qcSendKey` → `QCSendKey`，路由 `copy.copyHandler.keyOperation`（走**组队房间服** socket notify），
  body `{keys:[keyCode(+300=抬起)], objs}` —— **只在 `levelInfo.isMultiplayer == true` 且有 teamLoginSocketProxy 时真发**；
  单机局只 `SimulateServerFrame.addSendKey`（本地假同步）。**竞技场进战斗时 `isMultiplayer` 写死 `false`**
  （`ArenaProxy.as:190/222/233` 的 `goToBattle(50020, pMode, false, …)`）→ 竞技场**不发按键**。
  ③**帧号**（不是过程数据）：多人局退出带 `exitPlayerInfos{frameNum: cliCurrFrame, bossHp, …}`、
  进组队实例带 `abnormalFrameNum:0`。
- **「录像」是下行**：`CommandModelManager.as:459-493` 从**回包**看 `message.isVideo` → `isPvPVideo`（服务端发录像给客户端播）。
- **种子归属**（`models/vo/BattleLevelParam.as:85`）：客户端 `_myRand = ceil(Math.random()*10000)`；**只有副本**先
  `createSinglePlayerCopy {mid, costGem, rnd: MyRand}` 把自选种子报上去、服务端回 `ServerRand`，结算再报
  `rnd = ServerRand ^ MyRand`（`ExitBattleServerCmd.as:75`）→ 服务端**能复算**。**竞技场没有 create 这一步、
  `endArenaBattle` 里也没有 `rnd`** → 服务端拿不到种子，理论上无法复算这一局（只报胜负位）。
- 参考实现（真服跑通）同口径：`ref/zm5-assistant/daily_auto.py:440-510`（`begin{targetId}` → `sleep 2.5`（注释
  「模拟战斗时长, 降低联机检测风险」）→ `end{targetId, win:1}`；`ARENA_MODE=refresh` 时每场重新 `getArenaInfo`）。

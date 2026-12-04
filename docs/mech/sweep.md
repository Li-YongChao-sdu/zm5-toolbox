# 机制 · 副本 · 扫荡

> 自 [`dungeon.md`](dungeon.md) 拆出（2026-11-14）：本文件只管「扫荡」—— 不发战斗、按路由直接结算。
> 副本核心（怎么进本 / 怎么结算 / 星级 / 掉落）见 [`dungeon.md`](dungeon.md)；
> 刷图任务的默认值 / 次数 / 背包闸见 [`dungeon-run.md`](dungeon-run.md)。

**扫荡**（可纯路由的只有 4 种）：`copyHandler.sweep {mid,type,passNum}`（普通/精英/噩梦）、
`chapterRoleHandler.chapterSweep {mid}`（战记挑战）、`copyHandler.sweepBuffCopy {mid,passNum}`（福禄寿）、
`arenaHandler.sweep`/`petArenaHandler.sweep`（**多人异步 PVP，不做**）。
消耗**速通能量**，次数 = `LevelRecordVO.dailyCountMax − dailyCount`。

* **两轮之间必须带新 `passNum`（2026-10-23 探针）**：扫荡成功后该关 `passNum` +1，回包 `dungeon.passNum`
  是新值；下一轮仍发旧值会被回 `500 重复请求请稍后再试`（**不是时间限流**，带新值后 0 秒连发也能过）。
  落地 `dungeon_run_sweep.dart::sweepPassNumOf`（回包没带就 +1 兜底）与 `fu_lu_shou.dart` 每轮成功后更新。
* **节奏**：扫荡两轮至少 **3 秒**（`kSweepMinIntervalSec`，2026-10-25 由 2 上调），并走 `requestWithBusyRetry`；
  限流类回包（「频繁」/「重复请求」/「稍后」）一律退避重试，其余失败不重试。
  **跨任务**也要隔 3 秒（`SweepPacer`：福星→禄星、刷图扫荡→福禄寿原来零间隔，
  第二发会被当重复请求）。
  探针 `tool/probe_sweep_gap.dart`（逐包时间戳；旧 passNum 在 0/1/2/3/5 秒与 150 秒都被拒，换新值后 0.04 秒通过）。

* **扫荡的三道门槛**（2026-10-18 核对反编译源码）：
 ① 按钮**出现** = 已通关 `Sweep.openSweepDungeonId` 那一关（`modules/BasicSweepModule.as:61-67`、
 `modules/createTeam/view/TeamDoorView.as:449-463`：`btnSweep.visible = isPassLevel(openSweepDungeonId)`）；
 ② 本关**已达星数** ≥ `Sweep.star`；③ **战力** ≥ `Sweep.powerMin`
 （②③ 都在 `modules/sweep/SweepModule.as:130-144` 里判）。
 我方落地 `dungeon_modes.dart::dungeonSweepDisabledReason`：门槛没过时**控件照样显示**、置灰并**下面补一行原因**
 （比官方"直接隐藏"更友好），且**只挡"打开"、不挡"关掉"**（否则用户一打开就再也关不掉）。
## 两个**会静默花钱**的位置

`SweepModule.as:283-311` 的原文逻辑（`scene.copyHandler.sweep` 的面板）：

```
if (剩余次数 == 0 || 当前能量 < 单次能量) {           // 要花钱了
    if (能量不足 && 没有月卡) 消耗 += Common.sweepEnergyTicket × (单次能量 − 当前能量)
    if (剩余次数 == 0)        消耗 += Dungeon.consume_count      // 买次数
    if (type == 4 && 剩余 == 0) 消耗 += DungeonTreasureShare[1400200].purchaseTicket  // 200 票/次
}
```

* `Sweep.consumeId → ConsumeConfig`，当前全部指向 `7`：`consume_subType=sweepEnergy`、
  `consume_count=10` → **每次扫荡 10 点速通能量**。
* `Common.sweepEnergyTicket = 2` → 能量不够时 **1 点能量 = 2 点券**。
  注意 `Common` 表是 `{"1": {...}}`，字段在 `"1"` 那一行里（见 [dungeon-run.md](dungeon-run.md) §8.1）。
* 剩余次数按 `Sweep.type` 分：`deductDungeonId` 有效 → 那一关的逐关剩余；
  `type∈{1,2}` → 组共享；`type==3` → 不限次；`type==4` → `CreateTeamProxy.nightmareCount`
  （= `dungeonTreasure[1400200].remainCnt`）；其余 → 自己的逐关剩余。
* **月卡免能量**：`BuffSceneManager.hasMonthCardBuff:118-131` —— `info.buffs` 里任一条
  `type == 999`。读不到就当**没有**（宁可拦错）。

我方闸门（`tasks/sweep_guard.dart`）：

1. 每轮发包**之前**判能量 / 剩余次数，不满足就停下并说清（"只够 N 次""宝箱已用完"）；
2. 每轮**回包之后**扫一眼 `consume`：出现 `coin` 的 `ticket`/`yuanbao` → **立即收手**
   （保命闸：就算前面判错，最多只烧一轮）。

> 2026-10-31 真号实测（`dist/windows/data/logs/zm5.log` 11:37 / 11:39）：
> `30050` 扫 1 轮成功 → 第 2 轮 `500 点券不足`；`40010` 扫 2 轮成功 → 第 3 轮同样。
> 那次是号上点券不够才没扣成 —— 收费路径是活的。

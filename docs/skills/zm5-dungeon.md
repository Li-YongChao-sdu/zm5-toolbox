# zm5-dungeon

> **用途**：《造梦西游5》单人副本 / 扫荡的机制与实现入口。想知道某副本怎么进 / 怎么结算 / 怎么领奖、关卡怎么解锁置灰、掉落在哪、星怎么算、扫荡怎么发，或要新增副本类功能时用（机制正文在 docs/mech/dungeon*.md、docs/mech/sweep.md 与 docs/archive/DUNGEON-PLAN.md）。
> **状态**：现行（流程正文）。流程正文唯一出处 = 本文件；各 agent 工具的 skill 目录只留指针（`.opencode/skills/zm5-dungeon/SKILL.md` 指向本文件）。

**副本机制分三份**：[`docs/mech/dungeon.md`](../mech/dungeon.md)（核心：进本 / 结算 / 四族 / 镇妖塔）、
[`docs/mech/dungeon-run.md`](../mech/dungeon-run.md)（运行参数：默认值 / 次数三道闸 / 背包闸）、
[`docs/mech/sweep.md`](../mech/sweep.md)（扫荡），都以 `docs/GAME-REF.md` §6 为入口；
更早的方案原文见 [`docs/archive/DUNGEON-PLAN.md`](../archive/DUNGEON-PLAN.md)。本 skill 只给「怎么查、怎么加」。

## 机制（去哪里查，别重挖）

`docs/mech/dungeon.md` 覆盖：

- 关卡主表 `Dungeon`（`mid` = 它的 id）与存档 `info.dungeon` / `info.chapter.dungeon`；
- 单人副本链 `createSinglePlayerCopy → finishSingleCopy → getCard`；「入口关 → BOSS 子关 / 随机房间」的走法
  （生成物 `DungeonRoute.json` + `dungeonRuns`）；`closeType` 的真实语义（**有没有结算门**）；
- 三档（普通 / 精英 / 噩梦）与「入口不在列表里」的四族（神兽森林 / 万象古树 / 九宫玄塔 / 天树王）——
  `DungeonHelper` 分组、共享次数、点券买次数、神兽森林额外一步 `getSelectMonster`；
- 星级本地逐位计算（`star` / `starInfo`）、掉落逐件领取、道具栏闸门、小怪房 / boss 房判定、镇妖塔；
- 不变量「地图有结算门 ⟺ 有 `DungeonGrade` 行」。

`dungeon-run.md` 覆盖参数默认值的唯一出处（含模板）、每日次数三道闸、背包闸（能不能开 / 够不够 / 满了挂起）；
`sweep.md` 覆盖四种可扫荡玩法、`passNum` 与节奏、门槛与「静默花钱」两处。

## 怎么查（命令）

> 先在仓库根执行 `. .\scripts\env.ps1`（之后的 `python` 才是本机 Python；否则是 Store 空壳）。

```powershell
# 某 mid 的配置（关卡数据）
python -c "import json;d=json.load(open(r'app/assets/gameinfo/Dungeon.json',encoding='utf-8'));print(json.dumps(d['30060'],ensure_ascii=False,indent=1))"
# 谁在调某条副本路由
Select-String -Path (Get-ChildItem -Recurse swf/decompiled/scripts -Filter *.as).FullName -Pattern 'finishSingleCopy'
# 星级阈值
python -c "import json;d=json.load(open(r'app/assets/gameinfo/DungeonGrade.json',encoding='utf-8'));print(d['30060'])"
```

## 实现入口（本仓库）

| 件 | 位置 |
|---|---|
| 模拟战斗（进本→结算，可复用） | `lib/battle/battle_sim.dart` |
| 通用时间线 | `lib/battle/timeline.dart` |
| 道具消耗模型 | `lib/battle/consumption.dart` |
| 用道具（最底层，独立） | `lib/battle/item_use.dart` |
| 星级逐位计算（完成 / 时间 / 血量；无连击） | `lib/battle/stars.dart`（`starInfoForGrade`） |
| 掉落领取（普通/精英/噩梦） | `lib/battle/drops.dart`（`claimDropsSync`/`claimDropsTreasure`） |
| 走法表（入口关 → BOSS 关 / 随机房间 / 结算关） | `lib/battle/dungeon_route.dart`（`dungeonRouteOf`/`dungeonRuns`）；生成物 `assets/gameinfo/DungeonRoute.json`，生成器 `swf/scripts/gen_dungeon_route.py` |
| 「刷隐藏关」勾选（流程表里的额外分支 `extra`） | `lib/tasks/dungeon_run.dart`（`dungeonHiddenParam`） |
| 随机房间抽法（照客户端洗牌） | `lib/tasks/dungeon_run.dart::_pickRooms` / `dungeon_route.dart::dungeonRuns(pickRooms:)` |
| 新玩法档（`DungeonHelper` 分组 / 共享次数 / 置灰 / `beast_` 判据） | `lib/tasks/dungeon_modes.dart` |
| 进度回写（`dungeon` 回包） | `lib/services/save_state.dart`（`_mergeDungeonRecord`） |
| 刷图任务 | `lib/tasks/dungeon_run.dart`（分类「刷图」） |
| 探针 | `app/tool/probe_dungeon.dart`（默认只读；`--create`/`--finish` 才真发） |
| 探针·停止 | `app/tool/probe_dungeon_stop.dart`（只验普通关「打到一半点停止 → `win:0` 退地图」：包被接受 / 没结算 / 还能再进同一关） |

## 加一个"副本类"功能

1. 先确认它属于**哪一族**（普通 `create`/`finish`？还是镇妖塔 / 天树王 tab1 / 战记 / 卡牌？）—— 查 `CreateBattleServerCmd.as` / `ExitBattleServerCmd.as` 的分支。
2. 普通族直接用 `BattleSim`（换 `createRoute`/`finishRoute` 即可）；"战斗进行中要做的事"挂到 `during`（通用时间线），别写进 `BattleSim`。
3. 关卡列表 / 置灰用 `Dungeon`（+`Scene` 分类）；配置表走 `runtime.gameInfo.table('Dungeon')`。
   **入口不在副本列表里的玩法**（`isShowList=0`）再加一步：把它的关**从 `DungeonHelper` 取出来**（按 `type` 分组、按 `shareDailyDungeonId` 算共享次数），见 `dungeon_modes.dart`（工厂 `dungeonModesOf`）。
4. 测试先行（`test/battle/*`、`test/tasks/dungeon_run_test.dart` 是范例）；`analyze` 0 + `test` 全绿 + `build.ps1`。

## 纪律

- **对正式服发 `create`/`finish` 是「模拟通关」（`docs/DEVIATIONS.md` = 对齐说明）**——用探针**手动**验证；**不要自动化发包**。
- 付费 / 不可逆：`turnCard` 用券、`*WithTicket` 不做；本族无不可逆动作（`getCard` 是通关翻牌，非付费）。**次数用完「花点券买次数」也不做**（入口层点券不足时如实失败）。
- **已落地**：① 天树王 tab1「噩梦天树王」`700601/700602/700603`（`type==12`）由 `lib/tasks/sky_tree.dart` 独立任务承接（每周 2 次、关卡由服务端下发），**不进刷图选择器**。
- **未决**：噩梦 `getCard` 依赖 `hasReward`（`getDungeonTreasureDrop`），**未实测**；噩梦组队不做；新玩法里那些无 `DungeonGrade` 行的关 = **入口关**（官方不结算），走法由 `DungeonRoute.json` 带到结算关（真服实测见 `docs/MAP-REF.md §4.2.1`）。

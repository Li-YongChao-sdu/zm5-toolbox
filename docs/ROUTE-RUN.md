# 回放磁带格式（`zm5.route-sniffer.run`）

> **用途**：抓包工具导出的「一局一条」JSON 长什么样、助手侧怎么把它变成真报文。
> **状态**：现行（2026-11-03 落地 v1，当日收敛为 v2；只覆盖蛮荒联机局）。
> **唯一出处**：本文。实现见 `tools/route-sniffer/lib/recording/`（`run_detector.dart` / `route_run.dart` / `run_export.dart`）。

## 1. 一句话

**一条磁带 = 一局里客户端真发出去的每一条包**，按时间排好，附带角色/地图/战果。
磁带只提供「这一次发生了什么」，**这一次才有的值由助手在运行时补齐**，两者拼起来
才是与抓包一致的完整报文。

## 2. 谁产出、放在哪

| 触发 | 命令 | 落盘 |
|---|---|---|
| 停止抓包（界面 / 无界面都会） | 自动 | `data\exports\runs\` |
| 事后重算已有抓包 | `dart run tool/export_runs.dart --capture=<抓包.json> [--out=<目录>] [--role=孙悟空]` | 默认 `<抓包目录>\runs\` |

角色名取自入场包 `entry.info.p1.name`；抓包从登录**中途**开始、手里没有入场包时写
「未知角色」，用 `--role=` 指定一个即可。

文件名：`孙悟空-168级-140w战力-蛮荒-北极柜山-46s.json`
= `角色-等级-战力(万，四舍五入)-玩法-地图-时长`；非法字符替换成 `_`，同名自动加 `-2`。
时长取全程（进房 → 结算），没有全程就用战斗时长。

## 3. 结构

```json
{
  "schema": "zm5.route-sniffer.run",
  "version": 2,
  "redaction": "standard",
  "run": {
    "mode": "蛮荒",
    "map": {"id": 1400108, "name": "北极柜山"},
    "character": {"name": "孙悟空", "level": 168, "power": 1396601},
    "battleResult": 5,
    "timing": {"totalMs": 45852, "battleMs": 33797, "source": "per-connection"}
  },
  "steps": [
    {"at":0,"route":"room.waitingRoomHandler.joinWaitingRoom","body":{"type":"dungeon3","fightPower":0,"dungeonId":1400108,"lock":false},"code":200},
    {"at":815,"route":"room.waitingRoomHandler.changePlayerStatus","body":{"status":1},"code":200},
    {"at":12055,"route":"copy.copyHandler.enter","body":{"abnormalFrameNum":0,"cg":"assets/data/cg1_20261102_1.swf"},"code":200},
    {"at":12135,"route":"copy.copyHandler.loadComplete"},
    {"at":12602,"route":"copy.copyHandler.keyOperation","body":{"keys":[84],"objs":[{"ready":true,"teamPs":1}]}},
    {"at":45852,"route":"scene.copyHandler.finishSingleCopy","body":{"win":true,"star":3,"maxCombo":38,"killMonsterCnt":2},"code":200},
    {"at":45852,"route":"copy.copyHandler.battleExit","body":{"battleResult":5}}
  ]
}
```

**排版约定**：头部缩进，`steps` **一条一行**。295 步的局是 320 行 / 27KB；整体缩进会变
64KB 且扫不出节奏，全压一行则没法 diff、没法肉眼跟。

| 字段 | 含义 |
|---|---|
| `schema` / `version` | 格式标识与版本（当前 `2`） |
| `redaction` | 脱敏档位（`standard`；`off` 仅用于排查，正常不留） |
| `run.mode` | 玩法短名（当前只有「蛮荒」） |
| `run.map.id` / `run.map.name` | 副本 ID 与名字（`Dungeon.json`） |
| `run.character` | **角色名**（`info.p1.name`）+ 等级 + 战力 |
| `run.battleResult` | 战果码：`5` 胜利、`4` 失败、`1` 主动退出 |
| `run.timing` | `totalMs`（全程）、`battleMs`（战斗服 `enter`→`battleExit`）、`source`（时间轴可信度） |
| `steps[].at` | 相对**本局第一条要重放的包**的毫秒偏移（第一条恒 `0`） |
| `steps[].route` | 原样路由名（压缩编号已在采集阶段还原） |
| `steps[].body` | 原样请求体（已脱敏、已裁掉运行时字段）；`null`/空对象不写这个键 |
| `steps[].code` | 对应回包的 `code`；**没有这个键 = notify（发完不管）** |

序号不写：数组下标就是序号。「第几步」只是人说话时的说法。

## 4. 分工：磁带给什么，助手补什么

这是本格式唯一的「约定」，也是最容易被漏掉的地方。**下表里「运行时补」的字段在磁带里
是不存在的**——导出时被直接裁掉，因为它们是「这一次运行」才有的值，照抄旧值必然失败
（房间早散了、副本实例早销毁了）。

| 路由 | 磁带里有的 | 运行时补 | 从哪来 |
|---|---|---|---|
| `room.waitingRoomHandler.createWaitingRoom` | `type`、`dungeonId` | — | 自建房用（`type` 固定 `dungeon3`） |
| `room.waitingRoomHandler.joinWaitingRoom` | `type`、`dungeonId`、`fightPower`、`lock` | `roomId` | 本次建房 / 进房回包 |
| `room.waitingRoomHandler.changePlayerStatus` | `status` | `roomId`、`type`、`data` | `data` = 本次 `room` 对象（`players[]` 换成当前账号的） |
| `room.waitingRoomHandler.loadingProgress` | `version`、`percent` | `roomId` | notify |
| `copy.copyHandler.enter` | `abnormalFrameNum`、`cg` | `instId`、`password` | 本次 `onCreateOnlineCopy` 推送 |
| `copy.copyHandler.loadComplete` | — | — | notify |
| `copy.copyHandler.keyOperation` | `keys`、`objs` | — | notify |
| `scene.copyHandler.getDungeonTreasureDrop` | — | — | request |
| `scene.copyHandler.getDungeonTreasureReward` | `i` | — | request（`i` = 第几个宝箱，0 起） |
| `scene.copyHandler.finishSingleCopy` | `win`、`star`、`starInfo`、`maxCombo`、`killMonsterCnt`、`useBossCardCnt`、`useMagicWeaponCnt`、`sceneBuffScore` | `rnd` | 本次 `dungeonInfo.rnd ^ 客户端 rnd` |
| `copy.copyHandler.battleExit` | `battleResult`、`data`、`playerInfo` | `frameNum` | 本次战斗自己数的帧 |

两条使用约定：

1. **谁是房主由助手决定**。磁带记录的是「当年这一局」，可能是加入别人的房；回放时让
   A 建、B 进、双方 ready 即可。所以第 1 步在自建策略下应改写为
   `createWaitingRoom {type:"dungeon3", dungeonId:1400108}`——真正有用的是 `dungeonId`，
   `roomId` 本来就没写进磁带。
2. **`cg` 原样保留**：资源包版本不影响能不能进，但能看出那局用的是哪一版资源。

## 5. 时间轴

* **新抓包**：每条消息带墙钟（`wallMs`），`at` 精确，`timing.source = "wall"`；
* **老抓包**（没有 `wallMs`）：按 `seq` 顺序推进，用每条连接自己的相对时间往前走，
  出现「回到过去」就把该连接整体后移——连接内节奏是真的，跨连接偏移是推算值，
  `timing.source = "per-connection"`。

`at` 只用于**排间隔**（`sleep(at - 上一条的 at)`），不是墙钟时间，也不含抓包日期。

## 6. 回放契约

磁带对应助手侧 `ReplayPacket`（`app/lib/domain/multiplayer_replay.dart`）：

| 磁带 | ReplayPacket |
|---|---|
| `steps[].at` | `at` |
| `steps[].route` | `route` |
| `steps[].body`（先按 §4 补齐运行时字段） | `body` |
| 没有 `code` | `notify = true`（发完不管） |
| 有 `code` | `notify = false`（发完等回包，`code` 用来对账） |

**走哪条连接由路由前缀决定**，磁带不写 `lane`：

* `copy.copyHandler.*` → 战斗服那条**另开**的 TCP；
* 其余（`room.*` / `scene.*` / `connector.*`）→ 主服。

依据是实测：两局蛮荒里 `copy.copyHandler.enter`/`loadComplete`/`keyOperation`/`battleExit`
只出现在战斗服连接上，`room.*`、`scene.*` 只出现在主服。

判定这局成了没有：`run.battleResult == 5`。

## 7. 不写什么

| 项 | 处理 |
|---|---|
| 玩家昵称（`playerInfos[].name`、房间 `players[].name`） | **连键都不写** |
| 队友名单 | 不写；人数只在退出时的那行日志里 |
| 装备 / 秘籍 / 宠物 / 阵法 / 联盟 / 称号 | 不写（房间快照整段不进磁带） |
| `uid` / `entityId` / `charId` / 服务器地址 | 不写 |
| 房间号 / 实例号 / 密码 / 随机数 / 帧号 | 不写（§4「运行时补」） |
| 帧推送 `onSendFrame`、心跳、列表刷新、房间快照 | 不进磁带，只在导出时打一行日志 |
| `skipped` / `counts` / `source.capture` / 段落耗时 | **不落盘**：能从 `steps` 或抓包推出来，或只对人有用 |

丢弃了什么，看**导出时的那行日志**：

```text
孙悟空-168级-140w战力-蛮荒-北极柜山-46s.json：丢弃 帧 990 · 心跳 100 · 心跳广播 100（共 22 类 1324 条）
```

段落耗时（进房 / 加载 / 战斗 / 结算）同样只进日志和 `stdout`。

## 8. 已知边界

* **单人副本**不导：`createSinglePlayerCopy` 一条请求带掉落，没有可回放的流程；
* **十绝阵**等其它联机玩法：识别只认 `copyType ∈ 1400101..1400113`（蛮荒 13 关），
  换玩法要补该玩法的地图表与结算路由；
* **换房重试**：只导最后成局那条链路，前面的尝试不进磁带（重放一个已散的房间必然失败）；
* **半局**：缺 `battleExit`（闪退 / 掉线）照导，`run.battleResult` 可能缺，日志会标「没打完」。

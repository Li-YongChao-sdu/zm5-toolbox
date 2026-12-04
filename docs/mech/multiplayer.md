# 机制 · 多人玩法（上古蛮荒）

> **用途**：上古蛮荒（官方模块 `teamThree`）的房间 / 战斗服 / 结算口径，以及它与单人副本的边界。
> **状态**：现行（2026-11-01 依据反编译源码 + `ref/` 参考实现整理；**多人路径尚未真服跑通**，见 §7）。
> **唯一出处**：本文。玩家面向的开关与配置在 `app/lib/domain/multiplayer.dart`；抓包验收见
> `tools/route-sniffer/verify/README.md`。

## 1. 是什么 / 边界

| 项 | 值 | 依据 |
|---|---|---|
| 官方名 | 上古蛮荒（模块 `teamThree`） | `modules/teamThree/**` |
| 房间 `type` | `dungeon3` | `TeamThreeProxy.setParam:32-36` |
| 多人关卡 id | `1400101`~`1400113`（九江穴→北冥） | `Dungeon` 表 |
| 单人关卡 id | 多人 id **+10000**（`1410101`~`1410113`） | `TeamThreeProxy.start:242-258` |
| 组队人数 | 最少 2、最多 3 | `Dungeon[1400101].teamMinNum=2 / teamMaxNum=3` |
| 战斗内宠物 | **关闭**（`closePet=1`） | `Dungeon[1400101]` |
| 每日次数 | 关卡本身不限（`dailyCountMax=-1`），**限的是共享宝箱** | `Dungeon` + `DungeonTreasureShare` |

**单人 ≠ 多人**：官方在房间里发现只有 1 个人时**不建联机副本**，而是直接进「单人版」
（`mid + 10000`）的普通单人副本，然后退房（`TeamThreeProxy.start:242-258`）。
所以「单人跑蛮荒」走的是 `scene.copyHandler.createSinglePlayerCopy`，**不碰战斗服**。

## 2. 两条连接

| 连接 | 连到哪 | 跑什么 | 帧格式 |
|---|---|---|---|
| 主服（connector） | `gate.queryEntry` 返回的 `host:port` | 房间、准备、加载上报、`finishSingleCopy`、宝箱 | pomelo-flash-tcp over TLS |
| 战斗服（team） | `onCreateOnlineCopy.message.ip:port` | `copy.copyHandler.*`（enter / loadComplete / keyOperation / battleExit）+ `onAllLoadComplete` / `onSendFrame` 推送 | 同一套 pomelo over TLS |

战斗服是**新的一条 TCP + TLS 连接**，由客户端主动发起（`SocketTeamProxy.reConnet:57-70`），
TLS 握手**不发 SNI**、证书不校验（与主服同款）。

## 3. 多人完整时序（官方口径）

```
房主:  createWaitingRoom {dungeonId, type:'dungeon3'}
房主:  setForWaitingRoom {roomId, pwd, fightPower}        // 密码 6 位数字；fightPower 是字符串
队友:  joinWaitingRoom {roomId}                            // 回包 seek==1 → 带 {roomId, pwd, seek:0} 重发
每人:  changePlayerStatus {roomId, status:1}               // **含房主**
房主:  prepareCreateOnlineCopy {roomId}
全员:  ← onPrepareCreateOnlineCopy
每人:  loadingProgress（notify）{roomId, percent, version:1} // 官方加载期间反复报 0~50，完成报 100
每人:  ← onCreateOnlineCopy {ip, port, instId, password, cg, playerInfos[], dungeonInfo{rnd, clientRnd}}
每人:  连战斗服 → copy.copyHandler.enter {instId, playerId, password, abnormalFrameNum:0, cg}
      ← {info:{sendKeyFrameNum}}                           // 1 或 2
每人:  copy.copyHandler.loadComplete（request，空 body）
全员:  ← onAllLoadComplete
每人:  copy.copyHandler.keyOperation（notify）{keys:[84], objs:[{ready:true, uid:座位号, teamPs:座位号}]}
       ← onSendFrame × N                                   // 实时帧
每人:  scene.copyHandler.finishSingleCopy {win, rnd, star}  // 主服结算（rnd = rnd ^ clientRnd）
每人:  copy.copyHandler.battleExit {battleResult, playerInfo[], data, frameNum}
```

证据：
* 时序与字段：`models/net/SocketTeamProxy.as:57-127`、`controllers/ExitBattleServerCmd.as:147-182`、
  `viewers/container/BattleMapBase.as:1131-1140, 1747`、`controllers/LoadTeamBattleAssetCmd.as:596-607`；
* 双账号参考实现：`ref/造五活动助手_源码_20261027/teacher_trial.py`（师徒试炼，同一条基建）。

## 4. 结算字段（`copy.copyHandler.battleExit`）

| 字段 | 口径 | 依据 |
|---|---|---|
| `battleResult` | 5 = 胜利，4 = 失败，1 = 退出 | `LevelResultParam` |
| `playerInfo[]` | **全员**，每项 `{playerId, hp, isme, campId, dead, exit, from}` | `ExitBattleServerCmd.as:158-170` |
| `data` | 蛮荒为空数组（十绝阵放各座位的分数） | 同上 / `halo_solo.py` |
| `frameNum` | **客户端本地帧号**（`QCOnServerFrame.cliCurrFrame`，30fps 递增，**≥1**） | `ExitBattleServerCmd.as:152` |

> `playerInfo` 的名单必须来自**战斗实例**（`onCreateOnlineCopy.message.playerInfos`），
> 不是等待房间快照——后者通常只有房主。

## 5. 共享宝箱（`DungeonTreasureShare`）

| 字段 | 值 |
|---|---|
| 池子 id | `1400100`（`DungeonGrade[1400101].treasureShareId`，`Dungeon.treasureShareId` 为空 → 两表回退） |
| 每日免费 | `challengeNumDaily=2`，初始 `initChallengeNum=2` |
| 存量上限 | `challengeNumMax=10` |
| 超出收费 | `purchaseTicket=300`（点券/次） |
| 覆盖关卡 | `1400101~1400113` **与** `1410101~1410113`（单人/多人共用一个池） |

流程：BOSS 死 → `scene.copyHandler.getDungeonTreasureDrop`（空 body）→ 对返回的每件
`scene.copyHandler.getDungeonTreasureReward {i: dropIndex}` → 最后 `finishSingleCopy`。

**次数读不到 = 0**（参考实现口径）：免费次数用完后再领，服务端按 `purchaseTicket` 扣点券。

## 6. 战力门槛

| 关卡 | `powerMin2`（入场） | `powerMin3` | 设计战力参考（`LevelBag.rolePower`） |
|---|---|---|---|
| 1400101 九江穴 | 530,000 | 660,000 | 110 级 ≈ 540,000 |
| 1400102 瑶碧山 | 570,000 | 710,000 | 110~120 级 |
| 1400113 北冥 | 1,890,000 | 1,143,936 | 160 级 ≈ 1,000,000（后期还要靠装备/养成） |

`LevelBag.rolePower` 是官方按等级给出的「预期战力」：20→3w、40→9w、60→17w、80→30w、
100→45w、110→54w、120→63w、140→80w、160→100w。蛮荒第一关（53w）大致对应 **105~110 级**。

战力公式（`FightPowerManager.as:189-195`，权重表 `PowerAttribute.id=1`）：

```
战力 = hpMax×1 + mpMax×2 + atk×12 + phyDef×40 + hit×4 + dodge×6
     + critical×6 + toughness×4 + lucky×6 + guardian×4 + reHP×180 + reMP×360
```

> 服务端才是权威（`scene.characterHandler.getPower` 回 `{p1, p2}`）；本地这份只用于「预览/排序」。
> 注意 `reHP/reMP`（回复）权重 180/360，是所有属性里**每点战力最高**的。

## 7. 现状与证据缺口

* 单人路径：照 `daily_auto.py::run_manhuang:1214-1279` 实现（建本→宝箱→结算），**未真服跑过**；
* 多人路径：按 §3 补齐（2026-11-01），**仍未真服跑通**——需要 2 个 ≥53w 战力的账号；
* 已知与官方/参考实现的剩余差异：`enter` 的 `cg` 只读实例级（官方优先座位上的 `cg`）、
  房间心跳比官方晚（进房后才每 5 秒）、建房失败时收尾会发 `exitWaitingRoom {roomId:''}`。

## 8. 抓包要点（抓多人）

* 战斗服是**新连接**：抓包必须在它建立**之前**启动（WinDivert 只接管新 SYN）；
  主服连接通常在登录时就建好了，后开抓包抓不到房间包；
* 战斗服的端口一般不是 80/443，会正常接管；导出里看 `endpoints`（每条连接的 `host:port`）；
* `onSendFrame` 是 30fps 帧推送，全量入账会撑爆导出：用 `--route-limit=onSendFrame:N` 限流，
  被丢的条数写在导出 `suppressed`；
* 停止抓包时会顺手把这一局切成**回放磁带**（一局一个 JSON，只留客户端发出的包）：
  格式与回放契约见 [`../ROUTE-RUN.md`](../ROUTE-RUN.md)；
* 路由名靠握手下发的 `sys.dict` 还原（战斗服也带字典）；没有字典时导出会出现 `route:123`。

## 9. 相关文件

| 关注点 | 文件 |
|---|---|
| 模型 / 报文 | `app/lib/domain/multiplayer.dart`、`app/lib/domain/multiplayer_replay.dart` |
| 房间 / 战斗服 / 执行 | `app/lib/services/multiplayer/{room_link,battle_link,runner}.dart`、`modes/manhuang.dart` |
| 页面 | `app/lib/ui/pages/multiplayer_page.dart` |
| 开关 | `MultiplayerConfig`… `kMultiplayerEnabled`（`domain/multiplayer.dart`） |
| 抓包验收 | `tools/route-sniffer/verify/README.md` |
